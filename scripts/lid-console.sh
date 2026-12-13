#!/usr/bin/env bash
# Enter and exit automatic console mode.
#
# Usage: lid-console.sh close|open
#
# - close: with the external output present, pauses the idle lock, hides the
#          top bar and launches the configured launcher fullscreen. If a game
#          is already running, it does not interrupt it.
# - open:  restores the bar and the lock, closes the launcher and returns to
#          the desktop.
#
# All configuration (HDMI output, launcher command, app-id, etc.) is read
# from ~/.config/niri/auto-console.conf via common.sh.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/common.sh"
load_config

ACTION="${1:-}"
STATE="/tmp/niri-auto-console-$USER.flag"

# Is a fullscreen game running?
game_running() {
    niri msg -j windows 2>/dev/null | python3 -c '
import json, sys, os
try:
    windows = json.load(sys.stdin)
except Exception:
    sys.exit(0)
patterns = os.environ.get("GAME_APP_IDS", "steam_app_*,gamescope,kodi").split(",")
for w in windows:
    app = (w.get("app_id") or "").lower()
    for p in patterns:
        p = p.strip().lower()
        if p.endswith("*"):
            if app.startswith(p[:-1]):
                sys.exit(0)
        elif app == p:
            sys.exit(0)
sys.exit(1)
'
}

# Window ID of the configured launcher
launcher_window_id() {
    niri msg -j windows 2>/dev/null | python3 -c '
import json, sys, os
try:
    windows = json.load(sys.stdin)
except Exception:
    sys.exit(0)
target = os.environ.get("LAUNCH_APP_ID", "").lower()
for w in windows:
    if target and target in (w.get("app_id") or "").lower():
        print(w.get("id", ""))
        break
'
}

case "$ACTION" in
    close)
        # Idempotent: do not re-enter if already in console mode
        [ -f "$STATE" ] && exit 0
        output_present || exit 0
        touch "$STATE"

        # Pause the idle lock (swayidle) with SIGSTOP
        if [ "$PAUSE_LOCK" = "true" ]; then
            pids_of swayidle | xargs -r kill -STOP 2>/dev/null || true
        fi

        # Hide the top bar (waybar) with SIGSTOP, reversible
        if [ "$HIDE_BAR" = "true" ]; then
            pids_of waybar | xargs -r kill -STOP 2>/dev/null || true
        fi

        # If a game is active, leave it fullscreen on the external display
        if game_running; then
            notify "Console mode" "input-gaming" "Game active on the external display"
            exit 0
        fi

        notify "Console mode" "video-display" "Launcher active on the external display"
        niri msg action spawn -- $LAUNCH_CMD 2>/dev/null || true
        ;;

    open)
        # Always resume the lock and the bar (in case the state was lost)
        pids_of swayidle | xargs -r kill -CONT 2>/dev/null || true
        pids_of waybar   | xargs -r kill -CONT 2>/dev/null || true

        # Only exit console mode if it was entered by closing the lid
        if [ -f "$STATE" ]; then
            rm -f "$STATE"
            LID="$(launcher_window_id)"
            if [ -n "$LID" ]; then
                niri msg action close-window --id "$LID" >/dev/null 2>&1 || true
            fi
            notify "Desktop" "user-desktop" "Console mode closed"
        fi
        ;;

    *)
        echo "usage: lid-console.sh close|open" >&2
        exit 1
        ;;
esac
