#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$HOME/Applications/Proxifier Switch.app"
if [[ -d "$APP" ]]; then
  osascript -e 'if application id "com.local.ProxifierSwitch" is running then tell application id "com.local.ProxifierSwitch" to quit'
fi
if [[ -e /Library/LaunchDaemons/com.local.ProxifierSwitch.Helper.plist ||
      -e /Library/PrivilegedHelperTools/com.local.ProxifierSwitch.Helper ]]; then
  sudo /bin/sh "$ROOT_DIR/Support/ManageHelper.sh" uninstall
fi
if [[ -d "$APP" ]]; then
  /bin/rm -r "$APP"
fi
