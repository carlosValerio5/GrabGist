#!/bin/zsh
# Builds dist/GrabGist.app from the SwiftPM GrabGistApp target.
#
#   scripts/build-app.sh            release build into dist/
#   scripts/build-app.sh --install  also install to /Applications (or ~/Applications) and launch
#   GRABGIST_SIGN_IDENTITY="Apple Development: …" scripts/build-app.sh
#
# macOS ties the Screen Recording permission to the signature. An ad-hoc signature
# changes on every build, so the permission would be lost after each rebuild. Without
# GRABGIST_SIGN_IDENTITY this signs with "GrabGist Local Signing" when that exists
# (create it once with scripts/create-signing-identity.sh), otherwise ad hoc.
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${GRABGIST_CONFIG:-release}"
LOCAL_IDENTITY="GrabGist Local Signing"
if [[ -n "${GRABGIST_SIGN_IDENTITY:-}" ]]; then
    IDENTITY="$GRABGIST_SIGN_IDENTITY"
elif security find-identity -p codesigning | grep -q "\"$LOCAL_IDENTITY\""; then
    IDENTITY="$LOCAL_IDENTITY"
else
    IDENTITY="-"
    echo "warning: ad-hoc signing; Screen Recording permission resets on every rebuild." >&2
    echo "         Run scripts/create-signing-identity.sh once to fix that." >&2
fi
VERSION="${GRABGIST_VERSION:-1.0.0}"
APP="dist/GrabGist.app"

swift build -c "$CONFIG" --product GrabGistApp
swift build -c "$CONFIG" --product grabgist
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/GrabGistApp" "$APP/Contents/MacOS/GrabGist"
cp "$BIN/grabgist" "$APP/Contents/Resources/grabgist"
# The app icon (Gist Drop). Rebuild it with scripts/icon/make-icon.sh.
cp assets/icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>dev.grabgist.GrabGist</string>
    <key>CFBundleName</key><string>GrabGist</string>
    <key>CFBundleDisplayName</key><string>GrabGist</string>
    <key>CFBundleExecutable</key><string>GrabGist</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --options runtime --sign "$IDENTITY" "$APP/Contents/Resources/grabgist"
codesign --force --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP (signed with: $IDENTITY)"

if [[ "${1:-}" == "--install" ]]; then
    # A fixed location matters: macOS caches Apple Vision's model per app path, so an
    # installed app loads it once and every later launch reads instantly.
    DEST_DIR="/Applications"
    [[ -w "$DEST_DIR" ]] || DEST_DIR="$HOME/Applications"
    mkdir -p "$DEST_DIR"
    DEST="$DEST_DIR/GrabGist.app"
    osascript -e 'quit app id "dev.grabgist.GrabGist"' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -f "GrabGist.app/Contents/MacOS/GrabGist" >/dev/null || break
        sleep 0.3
    done
    rm -rf "$DEST"
    ditto "$APP" "$DEST"
    open "$DEST"
    echo "Installed and launched $DEST"
fi
