#!/bin/sh
# Installs the latest HealthyMac release into /Applications.
#
# Releases from 0.3.1 on are signed with a Developer ID and notarized, so the DMG from a browser
# opens too. This script stays for a one-line install, and it still works for the older, ad hoc
# releases, because curl doesn't mark its download as quarantined.
set -eu

url="https://github.com/fernandevdaza/HealthyMac/releases/latest/download/HealthyMac-mac-arm64.dmg"

if [ "$(uname -m)" != "arm64" ]; then
    echo "This release is for Apple Silicon. On an Intel Mac, build it from source." >&2
    exit 1
fi
if pgrep -x HealthyMac >/dev/null; then
    echo "HealthyMac is running. Quit it and try again." >&2
    exit 1
fi

dest=/Applications
if [ ! -w "$dest" ]; then
    dest="$HOME/Applications"
    mkdir -p "$dest"
fi

work="$(mktemp -d)"
mount="$work/mount"
cleanup() {
    hdiutil detach "$mount" -quiet 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT

curl -fL --progress-bar "$url" -o "$work/HealthyMac.dmg"
hdiutil attach "$work/HealthyMac.dmg" -quiet -nobrowse -readonly -mountpoint "$mount"
rm -rf "$dest/HealthyMac.app"
ditto "$mount/HealthyMac.app" "$dest/HealthyMac.app"

echo "Installed in $dest/HealthyMac.app"
echo "Open it with: open \"$dest/HealthyMac.app\""
