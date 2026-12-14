#!/usr/bin/env bash
# Integration tests for install.sh with a mocked niri and launcher.
# Guards against regressions in the generated KDL fragment and output detection.
# Run with: bash tests/test_install.sh
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

WORK="$(mktemp -d)"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

BIN="$WORK/bin"
HOME_DIR="$WORK/home"
CONF_DIR="$HOME_DIR/.config/niri"
mkdir -p "$BIN" "$CONF_DIR"

# Fake niri: external output is DP-3 with attributes after the connector
# name, as real `niri msg outputs` prints. Internal panel is eDP-1.
cat > "$BIN/niri" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    --version) echo "niri 25.08" ;;
    msg)
        printf 'Output "LG Electronics LG ULTRAFINE" (DP-3) connected 2560x1440@60\n'
        printf 'Output "Sharp LCD" (eDP-1) connected 1920x1080@60\n'
        ;;
    validate) exit 0 ;;
esac
exit 0
EOF
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/heronite-rs"
chmod +x "$BIN/niri" "$BIN/heronite-rs"

run_install() {
    HOME="$HOME_DIR" PATH="$BIN:$PATH" NIRI_CONFIG_DIR="$CONF_DIR" \
        WAYLAND_DISPLAY=wayland-1 bash "$REPO_ROOT/install.sh" \
        --non-interactive --launcher heronite
}

PASS=0
FAIL=0
ok()     { PASS=$((PASS + 1)); echo "ok      - $1"; }
not_ok() { FAIL=$((FAIL + 1)); echo "not ok  - $1"; }
check() { # <desc> <expected> <actual>
    if [ "$2" = "$3" ]; then ok "$1"; else not_ok "$1 (expected '$2', got '$3')"; fi
}

run_install >"$WORK/install1.log" 2>&1
check "install exits 0" "0" "$?"

KDL="$CONF_DIR/config.d/auto-console.kdl"
CONF="$CONF_DIR/auto-console.conf"

# Generated KDL must match the repo reference: plain quotes and one
# backslash per dot in the raw-string regex.
EXPECTED_MATCH='    match app-id=r#"^app\.heronite\.Heronite$"#'
if grep -qF "$EXPECTED_MATCH" "$KDL"; then
    ok "generated window-rule regex is correctly escaped"
else
    not_ok "generated window-rule regex is correctly escaped"
    grep 'match app-id' "$KDL" | sed 's/^/        got: /'
fi
if grep -qF 'spawn-sh-at-startup "python3' "$KDL"; then
    ok "generated spawn-sh line uses plain quotes"
else
    not_ok "generated spawn-sh line uses plain quotes"
fi

# Output detection must find DP-3 even with attributes after the connector.
check "external output detected as DP-3" 'OUTPUT_NAME="DP-3"' "$(grep '^OUTPUT_NAME=' "$CONF")"

# Scripts must be installed.
for f in common.sh lid-console.sh lid-watcher.py; do
    [ -f "$CONF_DIR/scripts/$f" ] && ok "script $f installed" || not_ok "script $f installed"
done

# Re-running with an existing config.kdl must add the include exactly once.
printf '// existing config\n' > "$CONF_DIR/config.kdl"
run_install >"$WORK/install2.log" 2>&1
check "second install exits 0" "0" "$?"
INCLUDES="$(grep -c 'include "config.d/auto-console.kdl"' "$CONF_DIR/config.kdl")"
check "include added exactly once" "1" "$INCLUDES"

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
