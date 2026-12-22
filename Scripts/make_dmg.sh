#!/bin/zsh
# Builds a Release copy of Media Organizer and packs it into a DMG in Releases/.
# Local only: no git, no upload, no publishing. Signs with a Developer ID when one is installed
# (set SIGN_IDENTITY), otherwise ad hoc, which other Macs block until the user allows it in
# System Settings > Privacy & Security. Finder lays out the install window, so run it while logged in.
# Everything is built in its own temp folder; the old DMG is replaced only after the new one verifies.
set -euo pipefail

ROOT="${0:A:h:h}"
VERSION=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' "$ROOT/Media Organizer.xcodeproj/project.pbxproj" | head -1)
OUT_DIR="$ROOT/Releases"
DMG="$OUT_DIR/Media-Organizer-v$VERSION.dmg"
IDENTITY="${SIGN_IDENTITY:--}"
[[ "$IDENTITY" == "-" ]] && SIGN_LABEL="ad hoc" || SIGN_LABEL="$IDENTITY"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/mo-release.XXXXXX")
cleanup() { [[ "$WORK" == */mo-release.* ]] && rm -r "$WORK"; }
trap cleanup EXIT

echo "Building Media Organizer $VERSION (Release, signing: $SIGN_LABEL)"
xcodebuild -project "$ROOT/Media Organizer.xcodeproj" -scheme "Media Organizer" -configuration Release \
  -derivedDataPath "$WORK/build" CODE_SIGN_IDENTITY="$IDENTITY" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  build -quiet

APP="$WORK/build/Build/Products/Release/Media Organizer.app"
codesign --verify --deep --strict "$APP"

VOLNAME="Media Organizer $VERSION"
VOLUME="/Volumes/$VOLNAME"
if [[ -e "$VOLUME" ]]; then
  echo "A disk named \"$VOLNAME\" is already open. Eject it in Finder, then run this again." >&2
  exit 1
fi

# Install window: the background from Scripts/dmg_background.png (1x and 2x in one TIFF),
# the app on the left and Applications on the right, matching the arrow in the picture.
mkdir -p "$WORK/stage/.background"
ditto "$APP" "$WORK/stage/Media Organizer.app"
ln -s /Applications "$WORK/stage/Applications"
sips -z 900 1200 "$ROOT/Scripts/dmg_background.png" --out "$WORK/bg1x.png" >/dev/null
tiffutil -cathidpicheck "$WORK/bg1x.png" "$ROOT/Scripts/dmg_background.png" -out "$WORK/stage/.background/background.tiff" 2>/dev/null

hdiutil create -volname "$VOLNAME" -srcfolder "$WORK/stage" -format UDRW -fs HFS+ "$WORK/rw.dmg" -quiet
hdiutil attach "$WORK/rw.dmg" -readwrite -noverify -noautoopen -quiet
# Finder on macOS 26 refuses a relative ".background:" path (error -10000), so pass the picture as a full path.
layout_window() {
osascript <<APPLESCRIPT
set bg to (POSIX file "$VOLUME/.background/background.tiff") as alias
tell application "Finder"
  tell disk "$VOLNAME"
    open
    delay 1
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 800, 580}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to bg
    set position of item "Media Organizer.app" of container window to {150, 200}
    set position of item "Applications" of container window to {450, 200}
    -- Only seen by people who show hidden files: park the helpers off to the right.
    -- Below the window, Finder would open scrolled down to them.
    try
      set position of item ".background" of container window to {900, 200}
    end try
    try
      set position of item ".VolumeIcon.icns" of container window to {1080, 200}
    end try
    delay 2
    update without registering applications
    delay 2
    close
    delay 2
  end tell
end tell
APPLESCRIPT
}

# Finder only saves the window settings on "update", and "update" deletes a custom disk icon.
# So: lay out with an empty stand-in icon file (Finder records its parking spot, then deletes it),
# keep the saved layout, then add the real disk icon on a mount Finder can't see, since setting
# the icon makes Finder reset .DS_Store to defaults.
: > "$VOLUME/.VolumeIcon.icns"
layout_window
for _ in {1..30}; do LC_ALL=C grep -qa pBBk "$VOLUME/.DS_Store" 2>/dev/null && break; sleep 0.5; done
if ! LC_ALL=C grep -qa pBBk "$VOLUME/.DS_Store" 2>/dev/null; then
  echo "Finder did not save the install window background. Nothing was replaced." >&2
  hdiutil detach "$VOLUME" -quiet
  exit 1
fi
cp "$VOLUME/.DS_Store" "$WORK/layout.DS_Store"
sync
hdiutil detach "$VOLUME" -quiet
# Finish the disk where Finder can't see it, so it can't reset the layout again.
mkdir "$WORK/rw"
hdiutil attach "$WORK/rw.dmg" -readwrite -nobrowse -noverify -noautoopen -mountpoint "$WORK/rw" -quiet
# Disk icon: the app's own icon as the build rendered it, so it always matches the current icon.
cp "$APP/Contents/Resources/AppIcon.icns" "$WORK/rw/.VolumeIcon.icns"
SetFile -a C "$WORK/rw"
cp "$WORK/layout.DS_Store" "$WORK/rw/.DS_Store"
chflags hidden "$WORK/rw/.background" "$WORK/rw/.VolumeIcon.icns" "$WORK/rw/.DS_Store"
[[ -d "$WORK/rw/.fseventsd" ]] && rm -r "$WORK/rw/.fseventsd" || true
sync
hdiutil detach "$WORK/rw" -quiet
hdiutil convert "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$WORK/new.dmg" -quiet
hdiutil verify "$WORK/new.dmg" -quiet
mkdir "$WORK/check"
hdiutil attach "$WORK/new.dmg" -readonly -nobrowse -noautoopen -mountpoint "$WORK/check" -quiet
LAYOUT_OK=0; ICON_OK=0
LC_ALL=C grep -qa pBBk "$WORK/check/.DS_Store" 2>/dev/null && LAYOUT_OK=1
[[ -f "$WORK/check/.VolumeIcon.icns" ]] && ICON_OK=1
hdiutil detach "$WORK/check" -quiet
if (( ! LAYOUT_OK || ! ICON_OK )); then
  echo "The finished DMG is missing its install window layout ($LAYOUT_OK) or disk icon ($ICON_OK). Nothing was replaced." >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
mv -f "$WORK/new.dmg" "$DMG"
echo "Made $DMG ($(du -h "$DMG" | cut -f1))"
shasum -a 256 "$DMG"
