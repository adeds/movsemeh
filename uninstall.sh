#!/bin/bash
# Removes MovseMeh. Your config (~/.config/movsemeh) is kept unless you pass --purge.
#
#   curl -fsSL https://raw.githubusercontent.com/adeds/movsemeh/main/uninstall.sh | bash
#   ./uninstall.sh [--purge]
set -uo pipefail

APP="$HOME/Applications/MovseMeh.app"
BUNDLE_ID="com.adeds.movsemeh"
PURGE=0
[ "${1:-}" = "--purge" ] && PURGE=1

pkill -x MovseMeh 2>/dev/null && sleep 1
[ -x "$APP/Contents/MacOS/MovseMeh" ] && "$APP/Contents/MacOS/MovseMeh" --unregister-login-item
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1
tccutil reset ListenEvent "$BUNDLE_ID" >/dev/null 2>&1
rm -rf "$APP"
defaults delete "$BUNDLE_ID" >/dev/null 2>&1
rm -rf "$HOME/.local/share/movsemeh"

if [ "$PURGE" -eq 1 ]; then
    rm -rf "$HOME/.config/movsemeh"
    echo "MovseMeh and its config were removed."
else
    echo "MovseMeh was removed. Your config is still in ~/.config/movsemeh (use --purge to delete it)."
fi
