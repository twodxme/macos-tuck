#!/usr/bin/env bash
# Build Tuck.app with only the Command Line Tools (no Xcode needed).
#   scripts/build-app.sh            -> build/Tuck.app (ad-hoc signed)
#   scripts/build-app.sh --zip      -> also build/Tuck.zip for a release
#   scripts/build-app.sh --dev      -> build/Tuck Dev.app: runs next to an
#                                      installed Tuck (own bundle ID, settings,
#                                      menu bar items, tuck-dev:// links, orange arrow)
set -euo pipefail
cd "$(dirname "$0")/.."
zip=false dev=false
for arg in "$@"; do
  case "$arg" in
    --zip) zip=true ;;
    --dev) dev=true ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

# One build per architecture, merged with lipo: a single multi-arch
# `swift build` needs Xcode's build system, which the CLT lack.
# -Osize: Tuck spends its life asleep, so size beats speed everywhere.
flags=(-c release -Xswiftc -Osize)
for arch in arm64 x86_64; do
  swift build "${flags[@]}" --triple "$arch-apple-macosx13.0"
done
mkdir -p build
bin=build/Tuck-universal
lipo -create -output "$bin" \
  "$(swift build "${flags[@]}" --triple arm64-apple-macosx13.0 --show-bin-path)/Tuck" \
  "$(swift build "${flags[@]}" --triple x86_64-apple-macosx13.0 --show-bin-path)/Tuck"
strip -x "$bin"   # local symbols only; nothing at runtime needs them

final=build/Tuck.app
$dev && final="build/Tuck Dev.app"
# Put together where macOS doesn't look for apps (no .app), and moved into
# place once its Info.plist is final: macOS registers an app the moment it
# appears, and a Dev build seen with Tuck's own Info.plist (before the edits
# below) stays registered for tuck:// links, so they'd launch it.
app=build/.assembling
rm -rf "$app" "$final"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Tuck"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Translations (scripts/strings.py writes them from scripts/translations.py).
cp -R Resources/*.lproj "$app/Contents/Resources/"
# CI passes the tag's version (VERSION=1.2.0) so the app matches its release,
# and a build number that only grows (BUILD_NUMBER=123, the commit count).
if [[ -n "${VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
  plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$app/Contents/Info.plist"
fi
bundle_id=com.twodxme.tuck
if $dev; then
  bundle_id=com.twodxme.tuck.dev
  plist="$app/Contents/Info.plist"
  plutil -replace CFBundleIdentifier -string "$bundle_id" "$plist"
  plutil -replace CFBundleName -string "Tuck Dev" "$plist"
  plutil -replace CFBundleDisplayName -string "Tuck Dev" "$plist"
  plutil -replace CFBundleURLTypes.0.CFBundleURLName -string "$bundle_id" "$plist"
  plutil -replace CFBundleURLTypes.0.CFBundleURLSchemes.0 -string "tuck-dev" "$plist"
fi
mv "$app" "$final"
app=$final

# Signed ad-hoc by default: enough to run locally. With SIGN_IDENTITY set
# (CI sets it when the signing secrets exist; see scripts/make-signing-cert.sh)
# it's signed with Tuck's own self-signed certificate instead. That doesn't
# satisfy Gatekeeper either, but it gives every build the same designated
# requirement, so macOS keeps Tuck's Accessibility permission across updates.
# Hardened runtime either way: no code injection (DYLD_INSERT_LIBRARIES) into
# a process that may hold Accessibility. Tuck needs no entitlements.
identity="${SIGN_IDENTITY:--}"
sign_args=(--force --options runtime --identifier "$bundle_id" --sign "$identity")
[[ -n "${SIGN_KEYCHAIN:-}" ]] && sign_args+=(--keychain "$SIGN_KEYCHAIN")
codesign "${sign_args[@]}" "$app"
codesign --verify --strict --verbose=2 "$app"
codesign --display --requirements - "$app" 2>&1 | grep designated || true

if $zip; then
  rm -f build/Tuck.zip
  ditto -c -k --keepParent "$app" build/Tuck.zip
  echo "built build/Tuck.zip"
fi
echo "built $app"
