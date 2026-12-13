#!/usr/bin/env bash
# Shared configuration and helpers for automatic console mode.
# Loaded by lid-console.sh and other scripts with:
#   source "$(dirname "$0")/common.sh"

# Configuration file path (can be overridden with NIRI_AUTO_CONSOLE_CONF)
CONF_FILE="${NIRI_AUTO_CONSOLE_CONF:-$HOME/.config/niri/auto-console.conf}"

# Load configuration, falling back to defaults if the file does not exist
load_config() {
    # Defaults
    OUTPUT_NAME="${OUTPUT_NAME:-HDMI-A-1}"
    LAUNCH_CMD="${LAUNCH_CMD:-heronite-rs --console}"
    LAUNCH_APP_ID="${LAUNCH_APP_ID:-app.heronite.Heronite}"
    PAUSE_LOCK="${PAUSE_LOCK:-true}"
    HIDE_BAR="${HIDE_BAR:-true}"
    GAME_APP_IDS="${GAME_APP_IDS:-steam_app_*,gamescope,kodi}"
    SCAN_INTERVAL="${SCAN_INTERVAL:-0.7}"

    if [ -f "$CONF_FILE" ]; then
        # shellcheck disable=SC1090
        source "$CONF_FILE"
    fi

    export OUTPUT_NAME LAUNCH_CMD LAUNCH_APP_ID PAUSE_LOCK HIDE_BAR GAME_APP_IDS SCAN_INTERVAL
}

# Desktop notification (fails silently if there is no graphical session)
notify() {
    local title="$1" icon="$2" body="$3"
    notify-send -a "Niri Auto Console" -i "$icon" "$title" "$body" >/dev/null 2>&1 || true
}

# Check whether the configured external output is connected
output_present() {
    niri msg outputs 2>/dev/null | grep -q "$OUTPUT_NAME"
}

# PIDs of a process by exact name
pids_of() {
    pgrep -x "$1" 2>/dev/null || true
}
