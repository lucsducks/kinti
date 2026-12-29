#!/bin/bash
#
# release.sh — builds, signs and packages a Kinti version, and publishes it
# only when told to.
# SPDX-License-Identifier: GPL-3.0-only
#
#   Configuration/release.sh <version> <stable|beta> [--notes FILE] [--publish]
#
#   Configuration/release.sh 1.0.0 stable               # rehearsal: publishes nothing
#   Configuration/release.sh 1.0.0 stable --publish     # the real thing
#   Configuration/release.sh 1.1.0-beta.1 beta --publish
#
# Without --publish everything is produced and checked locally, and nothing
# leaves this Mac. With it, the script creates the GitHub release and then
# pushes the signed appcast to the "appcast" branch, which is what installed
# copies read (SUFeedURL in boringNotch/Info.plist).
#
# The build number is chosen here: one more than the highest one published.
#
# Environment:
#   BUILD_DIR   build folder       (default ~/Library/Caches/kinti-release)
#   SIGN_ID     signing identity   (default: first Apple Development one)

set -euo pipefail

APP_NAME=Kinti
APP_ID=com.lucsducks.kinti
REPO=lucsducks/kinti
FEED_BRANCH=appcast
FEED_FILE=appcast.xml
KEY_ACCOUNT=kinti
LAST_LEGACY_BUILD=272 # the last copies without an updater
BUILD_DIR="${BUILD_DIR:-$HOME/Library/Caches/kinti-release}"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
LOG="$BUILD_DIR/release.log"

fail() { echo "release: $*" >&2; exit 1; }
step() { echo "==> $*"; }
usage() { sed -n '7,11p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }

# --- Arguments

[ $# -ge 2 ] || usage
VERSION=$1
CHANNEL=$2
shift 2
NOTES=
PUBLISH=no
while [ $# -gt 0 ]; do
	case $1 in
	--publish) PUBLISH=yes ;;
	--notes) [ $# -ge 2 ] || usage; NOTES=$2; shift ;;
	*) usage ;;
	esac
	shift
done

number='(0|[1-9][0-9]*)'
case $CHANNEL in
stable) [[ $VERSION =~ ^$number\.$number\.$number$ ]] || fail "a stable version looks like 1.2.3" ;;
beta) [[ $VERSION =~ ^$number\.$number\.$number-beta\.$number$ ]] || fail "a beta version looks like 1.2.3-beta.1" ;;
*) usage ;;
esac
[ -z "$NOTES" ] || [ -s "$NOTES" ] || fail "release notes not found or empty: $NOTES"

TAG="v$VERSION"
DMG_NAME="$APP_NAME-$VERSION.dmg"
DOWNLOAD_PREFIX="https://github.com/$REPO/releases/download/$TAG/"

# --- Repository

step "Checking the repository"
cd "$ROOT"
[ -z "$(git status --porcelain)" ] || fail "the working tree has changes; commit them first"
COMMIT=$(git rev-parse HEAD)
# The configured URL, before any insteadOf rewriting.
origin=$(git config --get remote.origin.url || true)
[[ $origin =~ github\.com[:/]$REPO(\.git)?$ ]] || fail "origin is not github.com/$REPO"

refs=$(git ls-remote origin) || fail "could not read origin"
has_ref() { awk -v ref="$1" '$2 == ref { found = 1 } END { exit !found }' <<<"$refs"; }
! has_ref "refs/tags/$TAG" || fail "$TAG is already published"
if [ "$PUBLISH" = yes ]; then
	git fetch --quiet origin main
	git merge-base --is-ancestor "$COMMIT" FETCH_HEAD ||
		fail "this commit is not in origin/main; the published code must match the app (GPL-3.0)"
	[ "$(gh api "repos/$REPO" --jq .permissions.push)" = true ] || fail "gh has no write access to $REPO"
	! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1 ||
		fail "a release (maybe a draft) for $TAG already exists; delete it on GitHub first"
fi

mkdir -p "$BUILD_DIR"
OUT="$BUILD_DIR/out/$VERSION"
rm -rf "$OUT"
FEED_DIR="$OUT/feed"
mkdir -p "$FEED_DIR"

# --- Version

FEED_PARENT=
if has_ref "refs/heads/$FEED_BRANCH"; then
	git fetch --quiet origin "$FEED_BRANCH"
	FEED_PARENT=$(git rev-parse FETCH_HEAD)
	git show "$FEED_PARENT:$FEED_FILE" >"$FEED_DIR/$FEED_FILE" || fail "no $FEED_FILE in $FEED_BRANCH"
fi
last=$LAST_LEGACY_BUILD
if [ -s "$FEED_DIR/$FEED_FILE" ]; then
	# Stop on a feed we cannot read instead of reusing a build number.
	last=$(python3 - "$FEED_DIR/$FEED_FILE" "$last" <<'PY'
import sys, xml.etree.ElementTree as ET
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
items = ET.parse(sys.argv[1]).getroot().findall("channel/item")
print(max([int(sys.argv[2])] + [int(i.findtext(ns + "version")) for i in items]))
PY
	) || fail "could not read the published appcast"
fi
project_build=$(awk '/CURRENT_PROJECT_VERSION/ { gsub(";", ""); if ($3 + 0 > n) n = $3 + 0 } END { print n + 0 }' \
	boringNotch.xcodeproj/project.pbxproj)
BUILD=$((last + 1))
[ "$project_build" -le "$BUILD" ] || BUILD=$project_build
step "$APP_NAME $VERSION, build $BUILD, $CHANNEL channel (last published: $last)"

# --- Build

# shellcheck source=Configuration/build-lib.sh
. "$ROOT/Configuration/build-lib.sh"
KINTI_TIMESTAMP=--timestamp
SIGN_ID="${SIGN_ID:-$(kinti_identity)}"
[ -n "$SIGN_ID" ] || fail "no Apple Development identity in the Keychain; see Configuration/RELEASING.md"

step "Building for Apple silicon and Intel (log: $LOG)"
kinti_build "generic/platform=macOS" ONLY_ACTIVE_ARCH=NO "ARCHS=arm64 x86_64" \
	"MARKETING_VERSION=$VERSION" "CURRENT_PROJECT_VERSION=$BUILD"

SPARKLE_BIN="$BUILD_DIR/SourcePackages/artifacts/sparkle/Sparkle/bin"
[ -x "$SPARKLE_BIN/generate_appcast" ] || fail "Sparkle tools not found in $SPARKLE_BIN"

APP="$OUT/$APP_NAME.app"
ditto "$BUILD_DIR/Build/Products/Release/$APP_NAME.app" "$APP"
# A first install follows the channel it was downloaded from.
/usr/libexec/PlistBuddy -c "Set :BNUpdateChannel $CHANNEL" "$APP/Contents/Info.plist"

step "Signing"
kinti_sign "$APP" "$SIGN_ID" "$APP_ID"

# --- Checks

step "Checking the app"
[ "$(plist "$APP" CFBundleIdentifier)" = "$APP_ID" ] || fail "unexpected bundle identifier"
[ "$(plist "$APP" CFBundleShortVersionString)" = "$VERSION" ] || fail "unexpected version"
[ "$(plist "$APP" CFBundleVersion)" = "$BUILD" ] || fail "unexpected build number"
[ "$(plist "$APP" SUFeedURL)" = "https://raw.githubusercontent.com/$REPO/$FEED_BRANCH/$FEED_FILE" ] ||
	fail "the app reads another feed"
public_key=$("$SPARKLE_BIN/generate_keys" --account "$KEY_ACCOUNT" -p) || fail "no Sparkle key \"$KEY_ACCOUNT\" in the Keychain"
[ "$(plist "$APP" SUPublicEDKey)" = "$public_key" ] || fail "SUPublicEDKey is not the Keychain key"

team=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[ -n "$team" ] && [ "$team" != "not set" ] || fail "the signature has no team"
while IFS= read -r -d '' file; do
	case $(file -b "$file") in Mach-O*) ;; *) continue ;; esac
	info=$(codesign -dvv "$file" 2>&1) || fail "not signed: $file"
	grep -q "^TeamIdentifier=$team$" <<<"$info" || fail "signed by someone else: $file"
	[ "$(lipo -archs "$file" | tr ' ' '\n' | grep -cE '^(arm64|x86_64)$')" = 2 ] || fail "not universal: $file"
	entitlements=$(codesign -d --entitlements - --xml "$file" 2>/dev/null || true)
	! grep -q 'get-task-allow' <<<"$entitlements" || fail "debugging is allowed in: $file"
done < <(find "$APP/Contents" -type f -print0)

# --- Package

step "Making the DMG"
VENV="$BUILD_DIR/dmg-venv"
if ! "$VENV/bin/python3" -c 'import dmgbuild' 2>/dev/null; then
	python3 -m venv --clear "$VENV"
	"$VENV/bin/python3" -m pip install --quiet --disable-pip-version-check \
		--require-hashes -r Configuration/dmg/requirements.txt
fi
DMG="$OUT/$DMG_NAME"
PATH="$VENV/bin:$PATH" Configuration/dmg/create_dmg.sh "$APP" "$DMG" "$APP_NAME $VERSION" >>"$LOG" 2>&1 ||
	fail "could not make the DMG, see $LOG"
mount=$(mktemp -d "$OUT/mount.XXXXXX")
hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$mount" "$DMG"
dmg_ok=yes
codesign --verify --deep --strict "$mount/$APP_NAME.app" || dmg_ok=no
hdiutil detach -quiet "$mount" || true
[ "$dmg_ok" = yes ] || fail "the app inside the DMG is damaged"

# --- Appcast

step "Signing the appcast"
notes_file="$FEED_DIR/$APP_NAME-$VERSION.md"
if [ -n "$NOTES" ]; then cp "$NOTES" "$notes_file"; else echo "Kinti $VERSION" >"$notes_file"; fi
ln "$DMG" "$FEED_DIR/$DMG_NAME"
channel_args=()
[ "$CHANNEL" = stable ] || channel_args=(--channel "$CHANNEL")
"$SPARKLE_BIN/generate_appcast" --account "$KEY_ACCOUNT" ${channel_args[@]+"${channel_args[@]}"} \
	--download-url-prefix "$DOWNLOAD_PREFIX" --link "https://github.com/$REPO" \
	--embed-release-notes --maximum-versions 0 --maximum-deltas 0 "$FEED_DIR" >>"$LOG" 2>&1 ||
	fail "could not make the appcast, see $LOG"
FEED="$FEED_DIR/$FEED_FILE"
signature=$(python3 - "$FEED" "$VERSION" "$BUILD" "$CHANNEL" "$DOWNLOAD_PREFIX$DMG_NAME" "$(stat -f %z "$DMG")" <<'PY'
import sys, xml.etree.ElementTree as ET
feed, version, build, channel, url, size = sys.argv[1:]
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
items = ET.parse(feed).getroot().findall("channel/item")
found = [i for i in items if i.findtext(ns + "version") == build]
assert len(found) == 1, "expected exactly one item for this build"
item, enclosure = found[0], found[0].find("enclosure")
assert item.findtext(ns + "shortVersionString") == version, "wrong version"
assert item.findtext(ns + "channel") == (None if channel == "stable" else channel), "wrong channel"
assert enclosure.get("url") == url, "wrong download address"
assert enclosure.get("length") == size, "wrong size"
print(enclosure.get(ns + "edSignature"))
PY
) || fail "the appcast is not what we expected"
"$SPARKLE_BIN/sign_update" --account "$KEY_ACCOUNT" --verify "$DMG" "$signature" >/dev/null ||
	fail "the update signature does not match"

sha=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
RELEASE_NOTES="$OUT/release-notes.md"
{
	cat "$notes_file"
	printf '\n---\nCompilación %s · SHA-256 `%s`\n\n' "$BUILD" "$sha"
	printf 'Primera instalación: [pasos en el README](https://github.com/%s#instalar-por-primera-vez). ' "$REPO"
	printf 'Código fuente de esta versión: [%s](https://github.com/%s/tree/%s) (GPL-3.0).\n' "$TAG" "$REPO" "$TAG"
} >"$RELEASE_NOTES"

if [ "$PUBLISH" = no ]; then
	step "Rehearsal finished: nothing was published"
	echo "    DMG:     $DMG"
	echo "    Appcast: $FEED"
	echo "    Notes:   $RELEASE_NOTES"
	echo "    To publish: Configuration/release.sh $VERSION $CHANNEL${NOTES:+ --notes $NOTES} --publish"
	exit 0
fi

# --- Publish: the release first, the appcast only once the file is reachable.

step "Publishing $TAG on GitHub"
kind=(--latest)
[ "$CHANNEL" = stable ] || kind=(--prerelease --latest=false)
gh release create "$TAG" "$DMG" --repo "$REPO" --target "$COMMIT" --title "$APP_NAME $VERSION" \
	--notes-file "$RELEASE_NOTES" --draft ||
	fail "GitHub refused the release; if a draft for $TAG was left there, delete it and try again"
gh release edit "$TAG" --repo "$REPO" --draft=false "${kind[@]}" ||
	fail "the draft for $TAG was not published; delete it on GitHub and try again"

step "Publishing the appcast"
blob=$(git hash-object -w "$FEED")
tree=$(printf '100644 blob %s\t%s\n' "$blob" "$FEED_FILE" | git mktree)
feed_commit=$(git commit-tree "$tree" ${FEED_PARENT:+-p "$FEED_PARENT"} -m "Publish Kinti $VERSION ($BUILD)")
push="git push origin $feed_commit:refs/heads/$FEED_BRANCH"

downloaded=
for _ in 1 2 3 4 5 6; do
	downloaded=$(curl -fsSL "$DOWNLOAD_PREFIX$DMG_NAME" 2>/dev/null | shasum -a 256 | cut -d' ' -f1) || true
	[ "$downloaded" != "$sha" ] || break
	sleep 5
done
[ "$downloaded" = "$sha" ] ||
	fail "the release is up but its DMG cannot be downloaded yet. Nobody will be offered the update until you run: $push"
$push || fail "the release is up but the appcast is not. Nobody will be offered the update until you run: $push"

step "Published: https://github.com/$REPO/releases/tag/$TAG"
echo "    Installed copies will see it within a day, or with \"Check for Updates…\" (GitHub may take 5 minutes)."
