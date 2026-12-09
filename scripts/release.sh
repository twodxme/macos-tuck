#!/usr/bin/env bash
# Releases Tuck: scripts/release.sh 1.4.3
#
# 1. Checks: on main, clean, up to date with origin, the version is new and
#    CHANGELOG.md has an "## Unreleased" section with something in it.
# 2. Runs the tests.
# 3. Sets the version in Info.plist, renames "## Unreleased" to the version,
#    commits "Tuck <version>", tags v<version>, pushes both. The tag starts
#    the release workflow, which builds, signs and publishes.
# 4. Waits for that workflow, then makes sure the Homebrew cask is bumped:
#    the workflow does it when the TAP_TOKEN secret is set; otherwise this
#    opens the pull request on twodxme/homebrew-tap and merges it.
#
# --dry-run stops after the checks and tests, changing nothing.
# --resume picks up a release whose tag is already pushed (the workflow
# failed, or this script was stopped): reruns the workflow if the release
# isn't published yet, then bumps the cask.
# RELEASE_TRAILER, if set, is added to the release commit's message (a
# Co-Authored-By line, say).
set -euo pipefail
cd "$(dirname "$0")/.."

dry=false resume=false
[[ "${1:-}" == "--dry-run" ]] && { dry=true; shift; }
[[ "${1:-}" == "--resume" ]] && { resume=true; shift; }
version="${1:-}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: scripts/release.sh [--dry-run | --resume] <major.minor.patch>" >&2; exit 2; }
tag="v$version"
repo=twodxme/macos-tuck tap=twodxme/homebrew-tap

fail() { echo "release: $*" >&2; exit 1; }
step() { echo "==> $*"; }

command -v gh >/dev/null || fail "needs the GitHub CLI (gh)"
published() { [[ "$(gh release view "$tag" -R "$repo" --json isDraft -q .isDraft 2>/dev/null)" == false ]]; }

if $resume; then
  git fetch -q origin --tags
  git rev-parse -q --verify "refs/tags/$tag" >/dev/null || fail "$tag doesn't exist: nothing to resume"
else
step "Checking"
[[ "$(git branch --show-current)" == main ]] || fail "not on main"
[[ -z "$(git status --porcelain)" ]] || fail "uncommitted changes"
git fetch -q origin main --tags
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "main differs from origin/main: pull or push first"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && fail "$tag already exists"
current=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
[[ "$(printf '%s\n%s\n' "$current" "$version" | sort -V | tail -1)" == "$version" && "$current" != "$version" ]] \
  || fail "$version isn't newer than $current"
notes=$(awk '/^## Unreleased$/{on=1; next} /^## /{on=0} on' CHANGELOG.md | grep -v '^[[:space:]]*$' || true)
if [[ -z "$notes" ]]; then
  # Normal right after a release; a dry run (as in CI) just says so.
  $dry || fail "CHANGELOG.md has no \"## Unreleased\" section with notes"
  echo "warning: no \"## Unreleased\" notes yet; a real release would stop here"
else
  echo "$current → $version, with these notes:"
  echo "$notes"
fi

step "Testing"
testlog=$(mktemp)
scripts/test.sh >"$testlog" 2>&1 || { tail -40 "$testlog"; fail "tests failed (log: $testlog)"; }
grep -E "Test run with" "$testlog" | tail -1
rm -f "$testlog"
python3 scripts/strings.py --check || fail "strings are out of date (run scripts/strings.py)"

$dry && { echo "Dry run: nothing changed."; exit 0; }

step "Committing and tagging $tag"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" Resources/Info.plist
sed -i '' "s/^## Unreleased\$/## $version/" CHANGELOG.md
git commit -q -m "Tuck $version" ${RELEASE_TRAILER:+-m "$RELEASE_TRAILER"} Resources/Info.plist CHANGELOG.md
git tag "$tag"
git push -q origin main
git push -q origin "$tag"
fi

step "Waiting for the release workflow"
run=""
for _ in $(seq 30); do
  run=$(gh run list -R "$repo" --workflow Release --branch "$tag" --limit 1 --json databaseId -q '.[0].databaseId' 2>/dev/null || true)
  [[ -n "$run" ]] && break
  sleep 4
done
[[ -n "$run" ]] || fail "the release workflow didn't start; see https://github.com/$repo/actions"
if $resume && ! published; then
  status=$(gh run view -R "$repo" "$run" --json status,conclusion -q '.status + " " + .conclusion')
  if [[ "$status" == "completed "* && "$status" != "completed success" ]]; then
    echo "Running the release workflow again ($status)."
    gh run rerun -R "$repo" "$run" --failed
    sleep 5
  fi
fi
if ! gh run watch -R "$repo" "$run" --exit-status >/dev/null; then
  # Published, then a later step failed (the cask's pull request): the
  # release is out, so the cask still needs bumping.
  published || fail "the release workflow failed: https://github.com/$repo/actions/runs/$run
  fix it, then run: scripts/release.sh --resume $version"
  echo "warning: the workflow failed after publishing; bumping the cask anyway"
fi
echo "Released: https://github.com/$repo/releases/tag/$tag"

step "Homebrew cask"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gh repo clone "$tap" "$work/tap" -- -q --depth 1
cask="$work/tap/Casks/tuck.rb"
if grep -q "^  version \"$version\"" "$cask"; then
  echo "Already at $version."
  exit 0
fi
# The workflow opened one (TAP_TOKEN set): merge it.
pr=$(gh pr list -R "$tap" --search "tuck $version in:title" --state open --json number -q '.[0].number')
if [[ -z "$pr" ]]; then
  sha=$(gh release download "$tag" -R "$repo" -p Tuck.zip.sha256 -O - | awk '{print $1}')
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || fail "couldn't read the release's checksum"
  sed -i '' -E "/^cask \"tuck\"/,/^end/ { s/^  version \".*\"/  version \"$version\"/; s/^  sha256 \".*\"/  sha256 \"$sha\"/; }" "$cask"
  git -C "$work/tap" checkout -q -b "tuck-$version"
  git -C "$work/tap" commit -q -am "tuck $version"
  git -C "$work/tap" push -q -u origin "tuck-$version"
  gh pr create -R "$tap" --head "tuck-$version" --title "tuck $version" \
    --body "Bumps the Tuck cask to [$tag](https://github.com/$repo/releases/tag/$tag)." >/dev/null
  pr="tuck-$version"
fi
gh pr merge -R "$tap" "$pr" --squash --delete-branch
echo "Cask bumped: brew upgrade --cask twodxme/tap/tuck"
