#!/bin/bash
# MovseMeh installer — builds the app on your Mac and installs it to ~/Applications.
#
#   One line:  curl -fsSL https://raw.githubusercontent.com/adeds/movsemeh/main/install.sh | bash
#   Manual:    git clone https://github.com/adeds/movsemeh.git && cd movsemeh && ./install.sh
#
# Options:  --no-pull   don't update the source checkout before building
set -euo pipefail

REPO_URL="${MOVSEMEH_REPO:-https://github.com/adeds/movsemeh.git}"
DEFAULT_SRC="$HOME/.local/share/movsemeh"
APP_DIR="$HOME/Applications"
APP="$APP_DIR/MovseMeh.app"
BUNDLE_ID="com.adeds.movsemeh"

NO_PULL=0
for arg in "$@"; do
    case "$arg" in
        --no-pull) NO_PULL=1 ;;
        *) echo "unknown option: $arg" >&2; exit 1 ;;
    esac
done

say() { printf '\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || die "MovseMeh only runs on macOS."
OS_VER="$(sw_vers -productVersion)"
[ "${OS_VER%%.*}" -ge 13 ] || die "MovseMeh needs macOS 13 or newer (you have $OS_VER)."

# Xcode Command Line Tools provide git and the Swift compiler.
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
    say "Installing Xcode Command Line Tools (needed once to build MovseMeh)"
    xcode-select --install >/dev/null 2>&1 || true
    die "Finish the installer window that just opened, then run this command again."
fi

# Use this checkout if the script runs from one, otherwise keep a copy in $DEFAULT_SRC.
SRC=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    [ -f "$HERE/scripts/build.sh" ] && SRC="$HERE"
fi
if [ -z "$SRC" ]; then
    SRC="$DEFAULT_SRC"
    if [ -d "$SRC/.git" ]; then
        if [ "$NO_PULL" -eq 0 ]; then
            say "Updating source in $SRC"
            git -C "$SRC" pull --ff-only --quiet
        fi
    else
        say "Downloading source to $SRC"
        mkdir -p "$(dirname "$SRC")"
        git clone --quiet "$REPO_URL" "$SRC"
    fi
fi

say "Building MovseMeh"
bash "$SRC/scripts/build.sh"

say "Installing to $APP"
pkill -x MovseMeh 2>/dev/null && sleep 1 || true
mkdir -p "$APP_DIR"
rm -rf "$APP"
ditto "$SRC/build/MovseMeh.app" "$APP"

# A rebuilt app is a "new" app to macOS. Clear MovseMeh's old permission entries
# (only MovseMeh's) so the switches in System Settings aren't stale.
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
tccutil reset ListenEvent "$BUNDLE_ID" >/dev/null 2>&1 || true

say "Starting MovseMeh"
open "$APP"

cat <<MSG

MovseMeh is installed and running — look for the mouse icon in your menu bar.

  • Turn on Accessibility and Input Monitoring in the window that opens.
  • Pick your mouse in the menu: Presets ▸ …  (or Detect Buttons… to see what it sends)
  • Config file: ~/.config/movsemeh/config.json

To update later, run the same install command again (or use Check for Updates… in the menu).
MSG
