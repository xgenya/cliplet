#!/bin/zsh
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
cd "$ROOT_DIR"
VERSION="$(<VERSION)"
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { print -u2 'Invalid VERSION'; exit 2; }
[[ -z "$(git status --porcelain)" ]] || { print -u2 'Release requires a clean checkout'; exit 2; }
if [[ "$(git rev-parse --verify --quiet "refs/tags/v$VERSION^{commit}")" != "$(git rev-parse HEAD)" ]]; then
    print -u2 "Release requires tag v$VERSION on HEAD"
    exit 2
fi
OUTPUT_DIR="$ROOT_DIR/build/releases/$VERSION"
[[ ! -e "$OUTPUT_DIR" ]] || { print -u2 'Release output already exists; preserve or move it first'; exit 2; }

make check
# Isolate the ad-hoc build from the developer's locally signed Cliplet.app.
mkdir -p "${OUTPUT_DIR:h}"
WORK_DIR="$(mktemp -d "${OUTPUT_DIR:h}/.cliplet-release.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
SIGNING_IDENTITY=- ./scripts/build-app.sh release "$WORK_DIR"

ARTIFACTS="$WORK_DIR/artifacts"
mkdir "$ARTIFACTS"
ARCHIVE="Cliplet-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent "$WORK_DIR/Cliplet.app" "$ARTIFACTS/$ARCHIVE"
ditto -x -k "$ARTIFACTS/$ARCHIVE" "$WORK_DIR/unpacked"
APP="$WORK_DIR/unpacked/Cliplet.app"
SYMBOLS="$WORK_DIR/symbols/Cliplet.dSYM"
codesign --verify --deep --strict "$APP"
codesign -dv "$APP" 2>&1 | grep -Fx 'Signature=adhoc'
python3 scripts/check-binary.py "$APP/Contents/MacOS/Cliplet" "$SYMBOLS"
python3 scripts/smoke-app.py "$APP"

# Only the application ZIP and its checksum are attached to the GitHub release.
(cd "$ARTIFACTS" && shasum -a 256 "$ARCHIVE" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
ditto -c -k --keepParent "$SYMBOLS" "$ARTIFACTS/Cliplet-$VERSION.dSYM.zip"
{
    print "version=$VERSION"
    print "build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
    print "commit=$(git rev-parse HEAD)"
    print "architectures=$(lipo -archs "$APP/Contents/MacOS/Cliplet")"
    xcodebuild -version
    xcrun dwarfdump --uuid "$APP/Contents/MacOS/Cliplet"
    xcrun dwarfdump --uuid "$SYMBOLS"
} > "$ARTIFACTS/build-info.txt"
mv "$ARTIFACTS" "$OUTPUT_DIR"
print "Ad-hoc release artifacts: $OUTPUT_DIR"
