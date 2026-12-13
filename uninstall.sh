#!/usr/bin/env bash
# Uninstalls the automatic console mode from Niri.
# Removes scripts, configuration and the Niri startup registration.
set -euo pipefail

NIRI_CONFIG_DIR="${NIRI_CONFIG_DIR:-$HOME/.config/niri}"
SCRIPTS_DIR="$NIRI_CONFIG_DIR/scripts"
CONF_FILE="$NIRI_CONFIG_DIR/auto-console.conf"
AUTO_CONSOLE_KDL="$NIRI_CONFIG_DIR/config.d/auto-console.kdl"
MAIN_KDL="$NIRI_CONFIG_DIR/config.kdl"

info() { printf '\033[1;34m[info]\033[0m  %s\n' "$*"; }
ok()   { printf '\033[1;32m[ok]\033[0m    %s\n' "$*"; }

# Stop the watcher if it is running
pkill -f "lid-watcher.py" 2>/dev/null && ok "Watcher stopped" || true
rm -f "/tmp/niri-auto-console-watcher-$(id -u).lock" 2>/dev/null || true
rm -f "/tmp/niri-auto-console-$USER.flag" 2>/dev/null || true

# Remove scripts
for f in common.sh lid-console.sh lid-watcher.py; do
    if [ -f "$SCRIPTS_DIR/$f" ]; then
        rm -f "$SCRIPTS_DIR/$f"
        ok "Removed $SCRIPTS_DIR/$f"
    fi
done

# Remove configuration
if [ -f "$CONF_FILE" ]; then
    rm -f "$CONF_FILE"
    ok "Removed $CONF_FILE"
fi

# Remove Niri fragment
if [ -f "$AUTO_CONSOLE_KDL" ]; then
    rm -f "$AUTO_CONSOLE_KDL"
    ok "Removed $AUTO_CONSOLE_KDL"
fi

# Remove the include from config.kdl
if [ -f "$MAIN_KDL" ] && grep -q "auto-console.kdl" "$MAIN_KDL"; then
    # Delete the include line and its associated comment
    sed -i '/niri-auto-launcher-console/d; /include "config.d\/auto-console.kdl"/d' "$MAIN_KDL"
    ok "Include removed from $MAIN_KDL"
fi

echo
ok "Uninstall complete."
