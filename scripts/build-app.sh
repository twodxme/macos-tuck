#!/usr/bin/env bash
# Build Tuck.app with only the Command Line Tools (no Xcode needed).
#   scripts/build-app.sh            -> build/Tuck.app (ad-hoc signed)
#   scripts/build-app.sh --zip      -> also build/Tuck.zip for a release
set -euo pipefail
cd "$(dirname "$0")/.."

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

app=build/Tuck.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Tuck"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# CI passes the tag's version (VERSION=1.2.0) so the app matches its release,
# and a build number that only grows (BUILD_NUMBER=123, the commit count).
if [[ -n "${VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
  plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$app/Contents/Info.plist"
fi

# Signed ad-hoc by default: enough to run locally. With SIGN_IDENTITY set
# (CI sets it when the signing secrets exist; see scripts/make-signing-cert.sh)
# it's signed with Tuck's own self-signed certificate instead. That doesn't
# satisfy Gatekeeper either, but it gives every build the same designated
# requirement, so macOS keeps Tuck's Accessibility permission across updates.
# Hardened runtime either way: no code injection (DYLD_INSERT_LIBRARIES) into
# a process that may hold Accessibility. Tuck needs no entitlements.
identity="${SIGN_IDENTITY:--}"
sign_args=(--force --options runtime --identifier com.twodxme.tuck --sign "$identity")
[[ -n "${SIGN_KEYCHAIN:-}" ]] && sign_args+=(--keychain "$SIGN_KEYCHAIN")
codesign "${sign_args[@]}" "$app"
codesign --verify --strict --verbose=2 "$app"
codesign --display --requirements - "$app" 2>&1 | grep designated || true

if [[ "${1:-}" == "--zip" ]]; then
  rm -f build/Tuck.zip
  ditto -c -k --keepParent "$app" build/Tuck.zip
  echo "built build/Tuck.zip"
fi
echo "built $app"
