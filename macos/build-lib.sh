#!/bin/sh
#
# Builds GhosttyKit.xcframework and the resources the app needs. The Ghostty scheme runs this
# before every build, so building or archiving in Xcode needs no other steps. Unchanged code is
# cached by Zig.
#
# On failure we remove the framework so that no build can silently use an outdated one. The output
# is in macos/build/zig-build.log.

cd "$(dirname "$0")/.." || exit 1

framework=macos/GhosttyKit.xcframework
log=macos/build/zig-build.log
mkdir -p macos/build

# Builds running at the same time would overwrite each other's framework, so wait for our turn.
if [ -z "$GHOSTTY_BUILD_LIB_LOCKED" ]; then
    GHOSTTY_BUILD_LIB_LOCKED=1 exec lockf -k macos/build/zig-build.lock macos/build-lib.sh
fi

case "$CONFIGURATION" in
    Debug) optimize=Debug ;;
    *) optimize=ReleaseFast ;;
esac

# Apps don't inherit the PATH of the shell. Xcode's other variables would confuse the Zig build.
if env -i \
    HOME="${HOME:-$(eval echo ~)}" \
    PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
    ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} \
    zig build \
    -Demit-macos-app=false \
    -Dxcframework-target=native \
    -Doptimize="$optimize" >"$log" 2>&1
then
    exit 0
fi

rm -rf "$framework"
osascript -e "display notification \"See $log\" with title \"Building GhosttyKit failed\"" >/dev/null 2>&1
exit 1
