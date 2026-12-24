#!/bin/bash
# Builds Tsubomi in Release and packs it into build/release/Tsubomi-<version>.dmg:
# the app and a link to Applications, over fallen ginkgo leaves. It ends with
# the version and checksum for the Homebrew cask.
#
#   Release/make-dmg.sh
#
# Finder lays out the window (AppleScript is the only way Apple offers), so
# the first run asks to let the terminal control Finder, and a Finder window
# opens and closes while it works.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/release"
VOLUME="Tsubomi"
# The window and icon positions match Background.swift.
WIDTH=640 HEIGHT=380 ICON_SIZE=112
APP_POSITION="170, 150" APPLICATIONS_POSITION="470, 150"
# Finder's window bounds include its title bar.
TITLE_BAR=32

step() { printf '\n==> %s\n' "$*"; }

if [ -d "/Volumes/$VOLUME" ]; then
    echo "A volume named $VOLUME is mounted; eject it first." >&2
    exit 1
fi
rm -rf "$OUT/stage" "$OUT/work"
mkdir -p "$OUT/stage/.background" "$OUT/work"

step "Building Tsubomi (Release, Apple silicon)"
# Stripped as an archive would be, and signed without the entitlement that
# lets a debugger in, which Xcode adds to every other build.
xcodebuild -project "$ROOT/Tsubomi.xcodeproj" -scheme Tsubomi -configuration Release \
    -destination 'generic/platform=macOS' ARCHS=arm64 \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    -derivedDataPath "$OUT/DerivedData" -quiet build
APP="$OUT/DerivedData/Build/Products/Release/Tsubomi.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$OUT/Tsubomi-$VERSION.dmg"
codesign --verify --strict "$APP"
if codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q get-task-allow; then
    echo "It would let a debugger in." >&2
    exit 1
fi

step "Drawing the background"
swiftc -O -parse-as-library -swift-version 6 "$ROOT/Release/Background.swift" -o "$OUT/work/Background"
# The icon's own leaf, so the page follows the icon.
LEAF=("$ROOT"/App/AppIcon.icon/Assets/*.svg)
"$OUT/work/Background" "${LEAF[0]}" "$OUT/work/background.png" 1
"$OUT/work/Background" "${LEAF[0]}" "$OUT/work/background@2x.png" 2
# One file with both sizes: Finder picks the one for the display.
tiffutil -cathidpicheck "$OUT/work/background.png" "$OUT/work/background@2x.png" \
    -out "$OUT/stage/.background/background.tiff" 2>/dev/null

step "Laying out the disk image"
ditto "$APP" "$OUT/stage/Tsubomi.app"
ln -s /Applications "$OUT/stage/Applications"
SIZE_MB=$(( $(du -sm "$OUT/stage" | cut -f1) + 20 ))
hdiutil create -quiet -srcfolder "$OUT/stage" -volname "$VOLUME" -fs HFS+ \
    -format UDRW -size "${SIZE_MB}m" "$OUT/work/rw.dmg"
hdiutil attach -quiet -noverify -noautoopen "$OUT/work/rw.dmg"

osascript <<EOF
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set the bounds of container window to {200, 120, 200 + $WIDTH, 120 + $HEIGHT + $TITLE_BAR}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to $ICON_SIZE
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.tiff"
        set position of item "Tsubomi.app" of container window to {$APP_POSITION}
        set position of item "Applications" of container window to {$APPLICATIONS_POSITION}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF

# Finder writes .DS_Store when it likes; give it a moment, then let go.
sync
sleep 2
for attempt in 1 2 3 4 5; do
    hdiutil detach -quiet "/Volumes/$VOLUME" && break
    [ "$attempt" = 5 ] && hdiutil detach -force "/Volumes/$VOLUME"
    sleep 2
done

step "Compressing"
rm -f "$DMG"
hdiutil convert -quiet "$OUT/work/rw.dmg" -format ULFO -o "$DMG"
rm -rf "$OUT/stage" "$OUT/work"

# Once the image is uploaded, these two lines go into Casks/tsubomi.rb in
# Haruno19/homebrew-tap.
step "For the Homebrew cask"
echo "  version \"$VERSION\""
echo "  sha256 \"$(shasum -a 256 "$DMG" | cut -d ' ' -f 1)\""

step "Done"
echo "$DMG"
shasum -a 256 "$DMG"
