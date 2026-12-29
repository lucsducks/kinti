#!/bin/sh
#
# install-local.sh — builds Kinti from this checkout and installs it in
# /Applications. The previous copy goes to the Trash.
# SPDX-License-Identifier: GPL-3.0-only
#
#   Configuration/install-local.sh
#
# Environment:
#   BUILD_DIR   DerivedData folder   (default ~/Library/Caches/kinti-build)
#   SIGN_ID     signing identity     (default: first Apple Development one)
#
# A stable identity keeps macOS permissions across rebuilds. Without one the
# app is signed ad hoc and macOS asks again after every build.

set -eu

APP_NAME=Kinti
APP_ID=com.lucsducks.kinti
BUILD_DIR="${BUILD_DIR:-$HOME/Library/Caches/kinti-build}"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TARGET="/Applications/$APP_NAME.app"
LOG="$BUILD_DIR/install-local.log"

fail() { echo "install-local: $*" >&2; exit 1; }

bundle_id() { /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist"; }
if [ -e "$TARGET" ] && [ "$(bundle_id "$TARGET")" != "$APP_ID" ]; then
	fail "$TARGET exists and is a different app"
fi

. "$ROOT/Configuration/build-lib.sh"

SIGN_ID="${SIGN_ID:-$(kinti_identity)}"
[ -n "$SIGN_ID" ] || SIGN_ID=-
mkdir -p "$BUILD_DIR"

echo "Building…"
kinti_build "platform=macOS,arch=$(uname -m)" ONLY_ACTIVE_ARCH=YES

STAGE=$(mktemp -d "$BUILD_DIR/stage.XXXXXX")
APP="$STAGE/$APP_NAME.app"
ditto "$BUILD_DIR/Build/Products/Release/$APP_NAME.app" "$APP"

[ "$(bundle_id "$APP")" = "$APP_ID" ] || fail "unexpected bundle identifier"

echo "Signing…"
kinti_sign "$APP" "$SIGN_ID" "$APP_ID"

if [ -e "$TARGET" ]; then
	osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
	sleep 2
	mv "$TARGET" "$HOME/.Trash/$APP_NAME $(date +%Y%m%d%H%M%S).app"
fi
ditto "$APP" "$TARGET"
# macOS caches icons by app; without this an old one can linger.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET" || true
touch "$TARGET"
echo "Installed: $TARGET"
