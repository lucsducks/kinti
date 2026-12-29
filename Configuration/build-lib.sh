# build-lib.sh — build and signing steps shared by install-local.sh and
# release.sh. Source it; it does nothing on its own.
# SPDX-License-Identifier: GPL-3.0-only
#
# Expects: ROOT, APP_NAME, BUILD_DIR, LOG and a fail() function.

# Points xcodebuild at Xcode when xcode-select uses the command line tools.
kinti_use_xcode() {
	xcodebuild -version >/dev/null 2>&1 && return 0
	export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
	xcodebuild -version >/dev/null 2>&1 || fail "Xcode not found"
}

# The first Apple Development identity, or nothing.
kinti_identity() {
	security find-identity -v -p codesigning | awk '/"Apple Development/ { print $2; exit }'
}

# kinti_build <destination> [xcodebuild settings…] — Release build, signed ad hoc.
kinti_build() {
	kinti_destination=$1
	shift
	kinti_use_xcode
	xcodebuild build -project "$ROOT/boringNotch.xcodeproj" -scheme boringNotch \
		-configuration Release -destination "$kinti_destination" \
		-derivedDataPath "$BUILD_DIR" \
		CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
		CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO "$@" >"$LOG" 2>&1 ||
		{ grep -E 'error:' "$LOG" | tail -n 20 >&2; fail "build failed, see $LOG"; }
}

kinti_sign_item() {
	codesign --force "$KINTI_TIMESTAMP" --sign "$1" \
		--preserve-metadata=identifier,entitlements,flags "$2" ||
		fail "could not sign $2"
}

# kinti_sign <app> <identity> <bundle id> [entitlements] — signs inside out:
# nested code first, the app itself last. Never --deep: Sparkle's helpers and
# our XPC service each keep their own entitlements.
kinti_sign() {
	kinti_list=$(mktemp)
	find "$1/Contents" -type f -perm -u+x \
		\( -name Autoupdate -o -name MediaRemoteAdapterTestClient \) -print >"$kinti_list"
	find "$1/Contents" -depth \( -name '*.xpc' -o -name '*.app' -o -name '*.framework' -o -name '*.dylib' \) \
		! -type l -print >>"$kinti_list"
	while IFS= read -r kinti_item; do
		kinti_sign_item "$2" "$kinti_item"
	done <"$kinti_list"
	rm -f "$kinti_list"
	if [ -n "${4:-}" ]; then
		codesign --force "$KINTI_TIMESTAMP" --sign "$2" --identifier "$3" \
			--preserve-metadata=flags --entitlements "$4" "$1" || fail "could not sign $1"
	else
		codesign --force "$KINTI_TIMESTAMP" --sign "$2" --identifier "$3" \
			--preserve-metadata=entitlements,flags "$1" || fail "could not sign $1"
	fi
	codesign --verify --deep --strict "$1" || fail "signature check failed"
}

# --timestamp needs Apple's timestamp server; local installs do without it.
KINTI_TIMESTAMP="${KINTI_TIMESTAMP:---timestamp=none}"
