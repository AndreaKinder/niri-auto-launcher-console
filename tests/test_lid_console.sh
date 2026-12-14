#!/usr/bin/env bash
# Integration tests for scripts/lid-console.sh.
# Mocks niri, pgrep and notify-send so no Wayland session is needed.
# Run with: bash tests/test_lid_console.sh
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/scripts/lid-console.sh"

TEST_USER="niri-test-$$"
export USER="$TEST_USER"
FLAG="/tmp/niri-auto-console-$TEST_USER.flag"

WORK="$(mktemp -d)"
cleanup() {
    rm -rf "$WORK"
    rm -f "$FLAG"
}
trap cleanup EXIT

BIN="$WORK/bin"
mkdir -p "$BIN"
export PATH="$BIN:$PATH"

# Fake niri: outputs listing, windows JSON and action logging come from env.
cat > "$BIN/niri" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    msg)
        case "$2" in
            outputs)
                printf '%s\n' "${NIRI_FAKE_OUTPUTS:-}"
                ;;
            -j)
                printf '%s' "${NIRI_FAKE_WINDOWS:-[]}"
                ;;
            action)
                echo "$*" >> "${NIRI_FAKE_LOG:-/dev/null}"
                ;;
        esac
        ;;
esac
exit 0
EOF

# Fake pgrep: report no processes.
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN/pgrep"
# Fake notify-send: succeed silently.
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/notify-send"
chmod +x "$BIN/niri" "$BIN/pgrep" "$BIN/notify-send"

# Isolated configuration.
cat > "$WORK/auto-console.conf" <<'EOF'
OUTPUT_NAME=HDMI-A-1
LAUNCH_CMD="echo launcher"
LAUNCH_APP_ID=app.test.Launcher
PAUSE_LOCK=true
HIDE_BAR=true
GAME_APP_IDS=steam_app_*,gamescope,kodi
EOF
export NIRI_AUTO_CONSOLE_CONF="$WORK/auto-console.conf"
export NIRI_FAKE_LOG="$WORK/niri-actions.log"
: > "$NIRI_FAKE_LOG"

PASS=0
FAIL=0
ok()     { PASS=$((PASS + 1)); echo "ok      - $1"; }
not_ok() { FAIL=$((FAIL + 1)); echo "not ok  - $1"; }
check() { # <desc> <expected> <actual>
    if [ "$2" = "$3" ]; then ok "$1"; else not_ok "$1 (expected '$2', got '$3')"; fi
}

# 1. No argument -> usage error, exit 1.
OUT="$("$SCRIPT" 2>&1)"; RC=$?
check "no-arg exits 1" "1" "$RC"
case "$OUT" in *usage:*) ok "no-arg prints usage";; *) not_ok "no-arg prints usage";; esac

# 2. close without the external output -> no flag, no spawn.
rm -f "$FLAG"; : > "$NIRI_FAKE_LOG"
NIRI_FAKE_OUTPUTS='"eDP-1" connected' NIRI_FAKE_WINDOWS='[]' "$SCRIPT" close
check "close w/o output exits 0" "0" "$?"
[ ! -f "$FLAG" ] && ok "close w/o output creates no flag" || not_ok "close w/o output creates no flag"

# 3. close with the external output -> flag created, launcher spawned.
rm -f "$FLAG"; : > "$NIRI_FAKE_LOG"
NIRI_FAKE_OUTPUTS='"HDMI-A-1" connected' NIRI_FAKE_WINDOWS='[]' "$SCRIPT" close
check "close with output exits 0" "0" "$?"
[ -f "$FLAG" ] && ok "close with output creates flag" || not_ok "close with output creates flag"
if grep -q "action spawn" "$NIRI_FAKE_LOG"; then
    ok "close with output spawns launcher"
else
    not_ok "close with output spawns launcher"
fi

# 4. close again while flag exists -> idempotent, no second spawn.
SPAWNS_BEFORE="$(grep -c 'action spawn' "$NIRI_FAKE_LOG")"
NIRI_FAKE_OUTPUTS='"HDMI-A-1" connected' NIRI_FAKE_WINDOWS='[]' "$SCRIPT" close
check "repeated close exits 0" "0" "$?"
SPAWNS_AFTER="$(grep -c 'action spawn' "$NIRI_FAKE_LOG")"
check "repeated close does not spawn again" "$SPAWNS_BEFORE" "$SPAWNS_AFTER"

# 5. close with a game running -> flag set but launcher not spawned.
rm -f "$FLAG"; : > "$NIRI_FAKE_LOG"
NIRI_FAKE_OUTPUTS='"HDMI-A-1" connected' \
NIRI_FAKE_WINDOWS='[{"id": 7, "app_id": "steam_app_1234"}]' \
    "$SCRIPT" close
check "close with game exits 0" "0" "$?"
[ -f "$FLAG" ] && ok "close with game creates flag" || not_ok "close with game creates flag"
if grep -q "action spawn" "$NIRI_FAKE_LOG"; then
    not_ok "close with game does not spawn launcher"
else
    ok "close with game does not spawn launcher"
fi

# 6. open removes the flag and closes the launcher window.
: > "$NIRI_FAKE_LOG"
NIRI_FAKE_WINDOWS='[{"id": 42, "app_id": "app.test.Launcher"}]' "$SCRIPT" open
check "open exits 0" "0" "$?"
[ ! -f "$FLAG" ] && ok "open removes flag" || not_ok "open removes flag"
if grep -q "action close-window --id 42" "$NIRI_FAKE_LOG"; then
    ok "open closes launcher window"
else
    not_ok "open closes launcher window"
fi

# 7. open without flag -> exit 0, nothing happens.
rm -f "$FLAG"; : > "$NIRI_FAKE_LOG"
"$SCRIPT" open
check "open w/o flag exits 0" "0" "$?"
[ ! -f "$FLAG" ] && ok "open w/o flag creates no flag" || not_ok "open w/o flag creates no flag"
if grep -q "action close-window" "$NIRI_FAKE_LOG"; then
    not_ok "open w/o flag closes no window"
else
    ok "open w/o flag closes no window"
fi

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
