#!/usr/bin/env bash
# Builds Tuck, signs it with Tuck's own certificate from ~/tuck-signing (so
# macOS keeps its Accessibility permission across builds), installs it to
# /Applications, relaunches it and tucks it away.
#   scripts/install-local.sh
# Needs ~/tuck-signing/tuck-signing.p12 and tuck-signing.p12.password.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d); KC=$dir/build.keychain-db; PW=$(openssl rand -hex 12)
cleanup() { security delete-keychain "$KC" 2>/dev/null || true; rm -rf "$dir"; }
trap cleanup EXIT
security create-keychain -p "$PW" "$KC"; security unlock-keychain -p "$PW" "$KC"; security set-keychain-settings "$KC"
security import ~/tuck-signing/tuck-signing.p12 -k "$KC" -P "$(cat ~/tuck-signing/tuck-signing.p12.password)" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -k "$PW" "$KC" >/dev/null
ID=$(grep -m1 -oE '[0-9A-F]{40}' <<<"$(security find-identity -p codesigning "$KC")")
BUILD_NUMBER=$(git rev-list --count HEAD) SIGN_IDENTITY=$ID SIGN_KEYCHAIN=$KC scripts/build-app.sh >/dev/null 2>&1 || { echo "build failed: run scripts/build-app.sh to see why"; exit 1; }
osascript -e 'quit app "Tuck"' 2>/dev/null || true; sleep 1.5
rm -rf /Applications/Tuck.app && ditto build/Tuck.app /Applications/Tuck.app && open /Applications/Tuck.app
sleep 3; open -g "tuck://collapse"
plist=/Applications/Tuck.app/Contents/Info.plist
echo "Installed $(defaults read "$plist" CFBundleShortVersionString) (build $(defaults read "$plist" CFBundleVersion))"
