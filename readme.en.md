# niri-auto-launcher-console

Automatic "console mode" for **Niri** (Wayland compositor): when you close the laptop lid with an external display (TV/monitor over HDMI) connected, it automatically launches your favorite launcher fullscreen on the external display, pauses the idle lock and hides the top bar. When you open the lid, the desktop is restored.

## Requirements

| Dependency | Required | Notes |
|---|---|---|
| [Niri](https://github.com/YaLTeR/niri) 26.04+ | Yes, preinstalled | `niri --version` — the installer aborts if missing |
| Python 3.10+ | Yes | **The only dependency the script installs**, if missing (pacman/apt/dnf). Stdlib only |
| Chosen launcher | Yes, preinstalled | Heronite, Steam Big Picture, EmulationStation or a custom command. The installer checks it exists |

Optional (not installed; the scripts only use them if already present):

| Dependency | Purpose | How to check |
|---|---|---|
| swayidle | Pause screen locking during console mode | `pgrep -x swayidle` |
| waybar | Hide the top bar during console mode | `pgrep -x waybar` |
| libnotify | Show notifications on enter/exit | `which notify-send` |

## Quick install

```bash
git clone <REPO_URL> niri-auto-launcher-console
cd niri-auto-launcher-console
./install.sh
```

The installer:
1. Checks that **Niri** is installed (aborts if not).
2. Installs **`python3`** if missing (the only dependency it installs).
3. **Asks which launcher** to use in console mode (must already be installed):
   - **Heronite** (default, recommended)
   - Steam Big Picture
   - EmulationStation
   - Other (custom command)
4. Checks that the chosen launcher exists (aborts if not).
5. Auto-detects your HDMI output (e.g. `HDMI-A-1`).
6. Copies the scripts to `~/.config/niri/scripts/`.
7. Writes the configuration to `~/.config/niri/auto-console.conf`.
8. Registers the watcher at Niri startup (`config.d/auto-console.kdl`).

### Installer options

```bash
./install.sh --non-interactive              # all defaults (Heronite + HDMI-A-1)
./install.sh --launcher emulationstation    # pick launcher without prompting
./install.sh --launcher custom              # asks for the custom command
```

## Usage

1. Restart your Niri session (or start the watcher manually):
   ```bash
   python3 ~/.config/niri/scripts/lid-watcher.py &
   ```
2. Connect the TV/monitor over HDMI.
3. **Close the laptop lid** → the launcher appears fullscreen on the external display.
4. **Open the lid** → back to the desktop.

### Manual test without closing the lid

```bash
~/.config/niri/scripts/lid-console.sh close   # enter console mode
~/.config/niri/scripts/lid-console.sh open    # exit
```

## Components

| Component | Path | Function |
|---|---|---|
| Installer | `install.sh` | Installs python3 if missing, checks niri and launcher, copies scripts and registers the watcher |
| Uninstaller | `uninstall.sh` | Removes everything that was installed |
| Lid watcher | `~/.config/niri/scripts/lid-watcher.py` | Reads `/proc/acpi/button/lid/*/state`, detects transitions and runs `lid-console.sh` |
| Console mode script | `~/.config/niri/scripts/lid-console.sh` | Enters/exits console mode according to `auto-console.conf` |
| Shared helpers | `~/.config/niri/scripts/common.sh` | Loads the configuration and utilities (notify, output detection) |
| Configuration | `~/.config/niri/auto-console.conf` | External output, launcher command, app-id, options |
| Niri registration | `~/.config/niri/config.d/auto-console.kdl` | Starts the watcher at boot and sets the launcher fullscreen |

## Configuration

Edit `~/.config/niri/auto-console.conf`:

| Variable | Description | Default |
|---|---|---|
| `OUTPUT_NAME` | External output (see `niri msg outputs`) | `HDMI-A-1` |
| `LAUNCH_CMD` | Command launched on entering console mode | `heronite-rs --console` |
| `LAUNCH_APP_ID` | Launcher window app-id (to close it on exit) | `app.heronite.Heronite` |
| `PAUSE_LOCK` | Pause swayidle in console mode | `true` |
| `HIDE_BAR` | Hide waybar in console mode | `true` |
| `GAME_APP_IDS` | Game app-ids not to interrupt (comma separated, `*` = wildcard) | `steam_app_*,gamescope,kodi` |
| `SCAN_INTERVAL` | Lid polling interval, in seconds | `0.7` |

## How it works

1. **Detection** — `lid-watcher.py` reads `/proc/acpi/button/lid/*/state`; when it detects a closed lid with the configured output present, it runs `lid-console.sh close`.
2. **Preparation** — `lid-console.sh close` checks idempotency (flag in `/tmp`), confirms the external output and checks whether a game is running.
3. **Activation** — Pauses `swayidle` (SIGSTOP), hides Waybar (SIGSTOP), creates the state flag.
4. **Execution** — If a game is active (`steam_app_*`, `gamescope`, `kodi`), it does not interrupt; otherwise it launches the configured `LAUNCH_CMD`.
5. **Exit / cleanup** — When the lid opens, `lid-console.sh open` resumes swayidle and Waybar (SIGCONT), closes the launcher window, removes the flag and notifies.

```mermaid
flowchart TD
    A[install.sh] --> B[copies scripts + writes auto-console.conf + registers in Niri]
    B --> C[lid-watcher.py running at session start]
    C --> D{Lid closed?}
    D -- No --> C
    D -- Yes --> E{External output connected?}
    E -- No --> C
    E -- Yes --> F{Console flag exists?}
    F -- Yes --> C
    F -- No --> G[lid-console.sh close]
    G --> H[Pause swayidle SIGSTOP]
    H --> I[Hide Waybar SIGSTOP]
    I --> J{Game running?}
    J -- Yes --> K[Notify: game on external display]
    J -- No --> L[Launch LAUNCH_CMD fullscreen]
    K --> M[Console mode active]
    L --> M
    M --> N{Lid open?}
    N -- No --> M
    N -- Yes --> O[lid-console.sh open]
    O --> P[Resume swayidle and Waybar SIGCONT]
    P --> Q[Close launcher window]
    Q --> R[Remove flag and notify]
```

## Error handling

| Error | Likely cause | Recovery |
|---|---|---|
| Console mode doesn't start when closing the lid | watcher not running or output not detected | `pgrep -f lid-watcher.py` and `niri msg outputs` |
| Screen locks during gameplay | swayidle not paused | `pgrep -x swayidle`, check `PAUSE_LOCK` |
| Launcher doesn't appear | wrong command or not installed | try `niri msg action spawn -- $LAUNCH_CMD` |
| Doesn't exit when opening the lid | missed transition | run `~/.config/niri/scripts/lid-console.sh open` manually |
| Waybar doesn't come back | SIGCONT not sent | `pkill -CONT -x waybar` |

## Verification

```bash
# Watcher running, single instance
pgrep -f lid-watcher.py

# Lid state
cat /proc/acpi/button/lid/*/state

# External output detected
niri msg outputs | grep HDMI

# Manual enter/exit test
~/.config/niri/scripts/lid-console.sh close
ls /tmp/niri-auto-console-$USER.flag   # must exist
~/.config/niri/scripts/lid-console.sh open

# Validate Niri config
niri validate
```

## Uninstall

```bash
./uninstall.sh
```

Kills the watcher, removes the scripts from `~/.config/niri/scripts/`, the `auto-console.conf` file, the `config.d/auto-console.kdl` fragment and the `include` added to `config.kdl`. It does not uninstall python3 or the launcher.

## Limitations

- Niri 26.04 does not expose lid events as keybinds: a userspace watcher is used (~0.7s delay).
- External display detection depends on the output name (`HDMI-A-1` by default; configurable via `OUTPUT_NAME`).
- swayidle and Waybar are paused with signals (SIGSTOP/SIGCONT), not killed, so they can be resumed without losing state.
- The installer is idempotent: it can be run multiple times safely.
- Tested on CachyOS/Arch with Niri 26.04.

## License

MIT
