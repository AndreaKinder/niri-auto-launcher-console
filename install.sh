#!/usr/bin/env bash
# Automatic console mode installer for Niri.
#
# Usage:
#   ./install.sh                 # interactive installation
#   ./install.sh --launcher ID   # skip the launcher menu (heronite|steam|emulationstation|custom)
#   ./install.sh --non-interactive  # use all defaults
#
# Installs python3 if missing, checks that niri and the launcher exist,
# copies the scripts, writes the configuration and registers the watcher
# at Niri startup.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NIRI_CONFIG_DIR="${NIRI_CONFIG_DIR:-$HOME/.config/niri}"
SCRIPTS_DIR="$NIRI_CONFIG_DIR/scripts"
CONF_FILE="$NIRI_CONFIG_DIR/auto-console.conf"
AUTO_CONSOLE_KDL="$NIRI_CONFIG_DIR/config.d/auto-console.kdl"

NON_INTERACTIVE=false
LAUNCHER_ARG=""

while [ $# -gt 0 ]; do
    case "$1" in
        --non-interactive) NON_INTERACTIVE=true ;;
        --launcher)
            shift
            if [ $# -eq 0 ]; then
                err "--launcher requires a value (heronite|steam|emulationstation|custom)"
                exit 1
            fi
            LAUNCHER_ARG="$1"
            ;;
        --launcher=*)      LAUNCHER_ARG="${1#--launcher=}" ;;
        -h|--help)
            echo "Usage: $0 [--launcher heronite|steam|emulationstation|custom] [--non-interactive]"
            exit 0
            ;;
        *)
            err "Unknown argument: $1"
            exit 1
            ;;
    esac
    shift
done

# ---------- helpers ----------

info()  { printf '\033[1;34m[info]\033[0m  %s\n' "$*"; }
ok()    { printf '\033[1;32m[ok]\033[0m    %s\n' "$*"; }
warn()  { printf '\033[1;33m[warn]\033[0m  %s\n' "$*"; }
err()   { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; }
ask()   { printf '\033[1;36m[?]\033[0m    %s ' "$*"; }

detect_pkg_manager() {
    if command -v pacman >/dev/null 2>&1; then
        echo "pacman"
    elif command -v apt-get >/dev/null 2>&1; then
        echo "apt"
    elif command -v dnf >/dev/null 2>&1; then
        echo "dnf"
    else
        echo "unknown"
    fi
}

install_packages() {
    local pm
    pm="$(detect_pkg_manager)"
    local pkgs=("$@")

    case "$pm" in
        pacman)
            if ! command -v sudo >/dev/null 2>&1; then
                warn "sudo not found; skipping package installation. Install manually: ${pkgs[*]}"
                return 0
            fi
            info "Installing with pacman: ${pkgs[*]}"
            sudo pacman -S --needed --noconfirm "${pkgs[@]}" || warn "pacman failed for some of: ${pkgs[*]}"
            ;;
        apt)
            info "Installing with apt: ${pkgs[*]}"
            sudo apt-get update -qq && sudo apt-get install -y "${pkgs[@]}" || warn "apt failed for some of: ${pkgs[*]}"
            ;;
        dnf)
            info "Installing with dnf: ${pkgs[*]}"
            sudo dnf install -y "${pkgs[@]}" || warn "dnf failed for some of: ${pkgs[*]}"
            ;;
        *)
            warn "Unsupported package manager. Install manually: ${pkgs[*]}"
            ;;
    esac
}

# ---------- 1. requirements ----------

info "Checking requirements..."

if ! command -v niri >/dev/null 2>&1; then
    err "niri is not installed. This project requires Niri (Wayland compositor)."
    exit 1
fi
ok "niri $(niri --version 2>/dev/null | head -1) found"

if ! command -v python3 >/dev/null 2>&1; then
    install_packages python3
fi
if ! command -v python3 >/dev/null 2>&1; then
    err "python3 is required but could not be installed. Install it manually and run install.sh again."
    exit 1
fi
ok "python3 found"

# swayidle, waybar and libnotify are optional: the scripts already check
# whether they exist (pgrep / notify-send) and only act when present.
for opt in swayidle waybar notify-send; do
    command -v "$opt" >/dev/null 2>&1 && ok "$opt present (will be used)" || info "$opt not installed (optional, skipped)"
done

# ---------- 2. choose launcher ----------

choose_launcher() {
    if [ -n "$LAUNCHER_ARG" ]; then
        echo "$LAUNCHER_ARG"
        return
    fi
    if [ "$NON_INTERACTIVE" = true ]; then
        echo "heronite"
        return
    fi

    echo
    echo "Which launcher do you want to use in console mode?"
    echo "  1) Heronite (recommended, default)"
    echo "  2) Steam Big Picture"
    echo "  3) EmulationStation"
    echo "  4) Other (custom command)"
    echo
    ask "Choose [1-4] (Enter = 1): "
    read -r choice
    case "${choice:-1}" in
        1) echo "heronite" ;;
        2) echo "steam" ;;
        3) echo "emulationstation" ;;
        4) echo "custom" ;;
        *) echo "heronite" ;;
    esac
}

LAUNCHER="$(choose_launcher)"

case "$LAUNCHER" in
    heronite)
        LAUNCH_CMD="heronite-rs --console"
        LAUNCH_APP_ID="app.heronite.Heronite"
        LAUNCH_BIN="heronite-rs"
        ;;
    steam)
        LAUNCH_CMD="steam -bigpicture"
        LAUNCH_APP_ID="steam"
        LAUNCH_BIN="steam"
        ;;
    emulationstation)
        LAUNCH_CMD="emulationstation"
        LAUNCH_APP_ID="org.emulationstation.EmulationStation"
        LAUNCH_BIN="emulationstation"
        ;;
    custom)
        if [ "$NON_INTERACTIVE" = true ]; then
            err "--non-interactive requires --launcher heronite|steam|emulationstation"
            exit 1
        fi
        ask "Command to run in console mode: "
        read -r LAUNCH_CMD
        if [ -z "$LAUNCH_CMD" ]; then
            err "Custom launcher requires a non-empty command."
            exit 1
        fi
        ask "Window app-id (to close it on exit; empty = don't close): "
        read -r LAUNCH_APP_ID
        LAUNCH_BIN=""
        ;;
    *)
        err "Unknown launcher: '$LAUNCHER'. Valid: heronite|steam|emulationstation|custom"
        exit 1
        ;;
esac

info "Launcher chosen: $LAUNCHER -> $LAUNCH_CMD"

# The launcher is the user's responsibility: only check that it exists
if [ -n "${LAUNCH_BIN:-}" ] && ! command -v "$LAUNCH_BIN" >/dev/null 2>&1; then
    err "Launcher '$LAUNCH_BIN' is not installed. Install it first and run install.sh again."
    exit 1
fi
if [ -n "${LAUNCH_BIN:-}" ]; then ok "launcher '$LAUNCH_BIN' found"; fi

# ---------- 3. detect external output ----------

OUTPUT_NAME="HDMI-A-1"
# niri msg outputs prints: Output "make model" (HDMI-A-1)  -> name is in parens
if command -v niri >/dev/null 2>&1 && [ -n "${WAYLAND_DISPLAY:-}" -o -n "${XDG_SESSION_TYPE:-}" ]; then
    DETECTED="$(niri msg outputs 2>/dev/null | grep -E '^Output ' | grep -oE '\([A-Za-z0-9-]+\)' | tr -d '()' | grep -iv '^eDP\|^LVDS\|^DSI' | head -1 || true)"
    if [ -n "$DETECTED" ]; then
        OUTPUT_NAME="$DETECTED"
    fi
fi
if [ "$NON_INTERACTIVE" = false ]; then
    ask "External output detected: $OUTPUT_NAME (Enter to accept or type another): "
    read -r custom_out
    if [ -n "$custom_out" ]; then OUTPUT_NAME="$custom_out"; fi
fi
info "External output configured: $OUTPUT_NAME"

# ---------- 4. copy scripts ----------

info "Copying scripts to $SCRIPTS_DIR ..."
mkdir -p "$SCRIPTS_DIR"
install -m 755 "$REPO_DIR/scripts/common.sh"      "$SCRIPTS_DIR/common.sh"
install -m 755 "$REPO_DIR/scripts/lid-console.sh" "$SCRIPTS_DIR/lid-console.sh"
install -m 755 "$REPO_DIR/scripts/lid-watcher.py"  "$SCRIPTS_DIR/lid-watcher.py"
ok "Scripts copied"

# ---------- 5. write configuration ----------

info "Writing $CONF_FILE ..."
cat > "$CONF_FILE" <<EOF
# Automatic console mode configuration for Niri.
# Generated by install.sh - edit to your liking and restart your Niri session.

# External video output (TV/monitor). Detected: $OUTPUT_NAME
OUTPUT_NAME="$OUTPUT_NAME"

# Command launched when entering console mode
LAUNCH_CMD="$LAUNCH_CMD"

# Launcher window app-id (to close it on exit)
LAUNCH_APP_ID="$LAUNCH_APP_ID"

# Pause the idle lock (swayidle) during console mode
PAUSE_LOCK=true

# Hide the top bar (waybar) during console mode
HIDE_BAR=true

# App-ids that count as "active game" (do not interrupt, comma separated)
GAME_APP_IDS="steam_app_*,gamescope,kodi"

# Lid polling interval in seconds
SCAN_INTERVAL=0.7
EOF
ok "Configuration written to $CONF_FILE"

# ---------- 6. register in Niri ----------

info "Registering the watcher at Niri startup ..."
mkdir -p "$NIRI_CONFIG_DIR/config.d"

# Escape regex metacharacters in the app-id for the KDL raw string (backslash
# is literal in r#"..."#, so one backslash per dot is needed)
ESCAPED_APP_ID="${LAUNCH_APP_ID//./\\.}"

cat > "$AUTO_CONSOLE_KDL" <<EOF
// BEGIN niri-auto-launcher-console
// Automatic console mode: close the lid with an external display -> launcher fullscreen
spawn-sh-at-startup "python3 \"$SCRIPTS_DIR/lid-watcher.py\""

// Launcher always fullscreen
window-rule {
    match app-id=r#"^${ESCAPED_APP_ID}\$"#
    open-fullscreen true
}
// END niri-auto-launcher-console
EOF

# Include the fragment from config.kdl if not already present
MAIN_KDL="$NIRI_CONFIG_DIR/config.kdl"
if [ -f "$MAIN_KDL" ] && ! grep -q "auto-console.kdl" "$MAIN_KDL"; then
    printf '\n// niri-auto-launcher-console\ninclude "config.d/auto-console.kdl"\n' >> "$MAIN_KDL"
    ok "Added include to $MAIN_KDL"
else
    ok "Include already present or config.kdl does not exist yet"
fi

# ---------- 7. validate ----------

if niri validate >/dev/null 2>&1; then
    ok "niri validate: configuration is valid"
else
    warn "niri validate returned an error; review the configuration manually"
fi

echo
ok "Installation complete!"
echo "  - Restart your Niri session (or run: pkill -f lid-watcher.py && python3 ~/.config/niri/scripts/lid-watcher.py &)"
echo "  - Close the laptop lid with $OUTPUT_NAME connected to test console mode"
echo "  - Config: $CONF_FILE"
echo "  - Uninstall: ./uninstall.sh"
