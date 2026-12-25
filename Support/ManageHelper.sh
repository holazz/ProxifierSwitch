#!/bin/sh
# Run by the app after macOS administrator authorization, or by the uninstaller.
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022
[ "$(id -u)" = 0 ] || exit 1
label=com.local.ProxifierSwitch.Helper
tools=/Library/PrivilegedHelperTools
binary="$tools/$label"
plist="/Library/LaunchDaemons/$label.plist"

unload() {
    if launchctl print "system/$label" >/dev/null 2>&1; then
        launchctl bootout "system/$label"
    fi
}

case "$1" in
    uninstall)
        unload
        for file in "$plist" "$binary"; do
            if [ -f "$file" ]; then unlink "$file"; fi
        done
        exit 0
        ;;
    install) [ "$#" = 5 ] || exit 1 ;;
    *) exit 1 ;;
esac

source="$2"
digest="$3"
client_uid="$4"
client_hash="$5"
case "$client_uid" in ''|0|*[!0-9]*) exit 1 ;; esac
case "$client_hash$digest" in *[!0-9a-f]*) exit 1 ;; esac
[ "${#client_hash}" = 40 ] && [ "${#digest}" = 64 ] || exit 1
[ -f "$source" ] && [ ! -L "$source" ] || exit 1
[ -d "$tools" ] || install -d -o root -g wheel -m 755 "$tools"
stage=$(mktemp -d "$tools/.ProxifierSwitch.XXXXXXXX")
trap 'rm -f "$stage/helper" "$stage/job.plist"; rmdir "$stage"' EXIT

# Never execute the user-writable copy. Verify the staged bytes before enabling the job.
install -o root -g wheel -m 755 "$source" "$stage/helper"
actual=$(openssl dgst -sha256 -r "$stage/helper")
[ "${actual%% *}" = "$digest" ] || exit 1
codesign --verify --strict --all-architectures "$stage/helper"
cat > "$stage/job.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>Label</key><string>$label</string>
    <key>ProgramArguments</key>
    <array>
        <string>$binary</string>
        <string>$client_uid</string>
        <string>$client_hash</string>
    </array>
    <key>MachServices</key><dict><key>$label</key><true/></dict>
    <key>ThrottleInterval</key><integer>1</integer>
</dict>
</plist>
PLIST
plutil -lint "$stage/job.plist" >/dev/null
unload
mv -f "$stage/helper" "$binary"
mv -f "$stage/job.plist" "$plist"
if ! launchctl bootstrap system "$plist"; then
    unlink "$plist"
    unlink "$binary"
    exit 1
fi
