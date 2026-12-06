#!/bin/sh
# Builds Palit.app for this Mac (entry 304): the Swift shell, with v3 and the files it reads copied inside, so the app runs on
# its own. Run it again after changing v3. It isn't signed for other Macs: that needs an Apple Developer membership.
#
#   sh Palette/build.sh            then: open Palette/build/Palit.app
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
D="$ROOT/design"

swift build -c release --package-path "$HERE"
BIN="$(swift build -c release --package-path "$HERE" --show-bin-path)/Palit"

APP="$HERE/build/Palit.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Palit"
cp "$HERE/Info.plist" "$APP/Contents/Info.plist"

# v3 and what it loads, at the same paths, so its own relative links work
W="$APP/Contents/Resources/web"
mkdir -p "$W/v3" "$W/system" "$W/brand" "$W/v2/screens"
cp "$D/v3/index.html" "$D/v3/archive.js" "$W/v3/"
cp "$D/system/components.css" "$D/system/color.js" "$D/system/components.js" "$D/system/sample.js" "$W/system/"
cp "$D/brand/brand.js" "$D/brand/card.svg" "$D/brand/mark.svg" "$D/brand/palit-logo.svg" "$W/brand/"
cp "$D/v2/screens/screens.js" "$W/v2/screens/"

# Signed with "Palit Local" when this Mac has it (sh Palette/signing.sh, entry 381), so the signature stays the same from
# build to build and the Mac keeps Palit's Screen Recording permission: the pictures of where each pick was made (entry 380)
# and the window titles need it. Its keychain joins the search list only while codesign runs, then the list is put back.
# Without it, ad hoc, as before: a new signature every build, and the permission has to be allowed again each time.
SIGN="$HOME/Library/Application Support/Palit Signing"
KC="$SIGN/palit-local.keychain-db"
SIGNED=""
LIST="$(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')"
NL='
'
if [ -n "$LIST" ] && [ -f "$KC" ] && [ -f "$SIGN/password" ] && security unlock-keychain -p "$(cat "$SIGN/password")" "$KC" 2>/dev/null; then
  restore() { IFS="$NL"; security list-keychains -d user -s $LIST; unset IFS; }
  trap restore EXIT INT TERM
  IFS="$NL"; security list-keychains -d user -s $LIST "$KC"; unset IFS
  codesign --force --sign "Palit Local" --keychain "$KC" "$APP" >/dev/null 2>&1 && SIGNED=1
  restore
  trap - EXIT INT TERM
  security lock-keychain "$KC" 2>/dev/null || true
fi
if [ -n "$SIGNED" ]; then
  echo "Signed with Palit Local: Screen Recording, once allowed, stays allowed"
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "Couldn't sign it for this Mac; it may still open."
  echo "Signed ad hoc: allow Screen Recording for Palit again (System Settings, Privacy & Security)"
fi
echo "Built $APP"
