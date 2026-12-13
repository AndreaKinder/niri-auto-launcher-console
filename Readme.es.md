# niri-auto-launcher-console

Modo consola automático para **Niri** (compositor Wayland): al cerrar la tapa del portátil con una pantalla externa (TV/monitor por HDMI) conectada, lanza automáticamente tu launcher favorito a pantalla completa, pausa el bloqueo de inactividad y oculta la barra superior. Al abrir la tapa, restaura el escritorio.

## Requisitos

| Dependencia | Obligatoria | Notas |
|---|---|---|
| [Niri](https://github.com/YaLTeR/niri) 26.04+ | Sí, preinstalado | `niri --version` — el instalador aborta si no está |
| Python 3.10+ | Sí | **Única dependencia que instala el script**, si falta (pacman/apt/dnf). Solo usa la stdlib |
| Launcher elegido | Sí, preinstalado | Heronite, Steam Big Picture, EmulationStation o comando personalizado. El instalador comprueba que exista |

Opcionales (no se instalan; los scripts las usan solo si ya están presentes):

| Dependencia | Para qué sirve | Cómo comprobar |
|---|---|---|
| swayidle | Pausar el bloqueo de pantalla durante el modo consola | `pgrep -x swayidle` |
| waybar | Ocultar la barra superior durante el modo consola | `pgrep -x waybar` |
| libnotify | Mostrar notificaciones al entrar/salir | `which notify-send` |

## Instalación rápida

```bash
git clone <URL_DEL_REPO> niri-auto-launcher-console
cd niri-auto-launcher-console
./install.sh
```

El instalador:
1. Comprueba que **Niri** esté instalado (aborta si no).
2. Instala **`python3`** si falta (única dependencia que instala).
3. Te **pregunta qué launcher usar** en modo consola (debe estar instalado ya):
   - **Heronite** (por defecto, recomendado)
   - Steam Big Picture
   - EmulationStation
   - Otro (comando personalizado)
4. Comprueba que el launcher elegido exista (aborta si no).
5. Detecta tu salida HDMI automáticamente (p. ej. `HDMI-A-1`).
6. Copia los scripts a `~/.config/niri/scripts/`.
7. Escribe la configuración en `~/.config/niri/auto-console.conf`.
8. Registra el watcher en el arranque de Niri (`config.d/auto-console.kdl`).

### Opciones del instalador

```bash
./install.sh --non-interactive              # todo por defecto (Heronite + HDMI-A-1)
./install.sh --launcher emulationstation    # elige launcher sin preguntar
./install.sh --launcher custom              # te pedirá el comando personalizado
```

## Uso

1. Reinicia tu sesión de Niri (o lanza el watcher manualmente):
   ```bash
   python3 ~/.config/niri/scripts/lid-watcher.py &
   ```
2. Conecta la TV/monitor por HDMI.
3. **Cierra la tapa del portátil** → el launcher aparece a pantalla completa en la pantalla externa.
4. **Abre la tapa** → vuelves al escritorio.

### Prueba manual sin cerrar la tapa

```bash
~/.config/niri/scripts/lid-console.sh close   # entrar en modo consola
~/.config/niri/scripts/lid-console.sh open    # salir
```

## Componentes

| Componente | Ruta | Función |
|---|---|---|
| Instalador | `install.sh` | Instala python3 si falta, comprueba niri y launcher, copia scripts y registra el watcher |
| Desinstalador | `uninstall.sh` | Elimina todo lo instalado |
| Watcher de tapa | `~/.config/niri/scripts/lid-watcher.py` | Lee `/proc/acpi/button/lid/*/state`, detecta transiciones y ejecuta `lid-console.sh` |
| Script de modo consola | `~/.config/niri/scripts/lid-console.sh` | Entra/sale del modo consola según `auto-console.conf` |
| Funciones compartidas | `~/.config/niri/scripts/common.sh` | Carga la configuración y utilidades (notify, detección de salida) |
| Configuración | `~/.config/niri/auto-console.conf` | Salida externa, comando del launcher, app-id, opciones |
| Registro en Niri | `~/.config/niri/config.d/auto-console.kdl` | Lanza el watcher al inicio y pone el launcher a fullscreen |

## Configuración

Edita `~/.config/niri/auto-console.conf`:

| Variable | Descripción | Valor por defecto |
|---|---|---|
| `OUTPUT_NAME` | Salida externa (ver `niri msg outputs`) | `HDMI-A-1` |
| `LAUNCH_CMD` | Comando que se lanza al entrar en modo consola | `heronite-rs --console` |
| `LAUNCH_APP_ID` | App-id de la ventana del launcher (para cerrarla al salir) | `app.heronite.Heronite` |
| `PAUSE_LOCK` | Pausar swayidle en modo consola | `true` |
| `HIDE_BAR` | Ocultar waybar en modo consola | `true` |
| `GAME_APP_IDS` | App-ids de juegos a no interrumpir (coma separado, `*` = comodín) | `steam_app_*,gamescope,kodi` |
| `SCAN_INTERVAL` | Intervalo de sondeo de la tapa, en segundos | `0.7` |

## Cómo funciona

1. **Detección** — `lid-watcher.py` lee `/proc/acpi/button/lid/*/state`; al detectar tapa cerrada con la salida configurada presente, ejecuta `lid-console.sh close`.
2. **Preparación** — `lid-console.sh close` verifica idempotencia (flag en `/tmp`), confirma la salida externa y comprueba si hay un juego activo.
3. **Activación** — Pausa `swayidle` (SIGSTOP), oculta Waybar (SIGSTOP), crea el flag de estado.
4. **Ejecución** — Si hay juego activo (`steam_app_*`, `gamescope`, `kodi`), no interrumpe; si no, lanza el `LAUNCH_CMD` configurado.
5. **Salida / limpieza** — Al abrir la tapa, `lid-console.sh open` reanuda swayidle y Waybar (SIGCONT), cierra la ventana del launcher, elimina el flag y notifica.

```mermaid
flowchart TD
    A[install.sh] --> B[copia scripts + escribe auto-console.conf + registra en Niri]
    B --> C[lid-watcher.py corriendo al inicio de sesión]
    C --> D{¿Tapa cerrada?}
    D -- No --> C
    D -- Sí --> E{¿Salida externa conectada?}
    E -- No --> C
    E -- Sí --> F{¿Flag de consola existe?}
    F -- Sí --> C
    F -- No --> G[lid-console.sh close]
    G --> H[Pausar swayidle SIGSTOP]
    H --> I[Ocultar Waybar SIGSTOP]
    I --> J{¿Juego activo?}
    J -- Sí --> K[Notificar: juego en pantalla externa]
    J -- No --> L[Lanzar LAUNCH_CMD a fullscreen]
    K --> M[Modo consola activo]
    L --> M
    M --> N{¿Tapa abierta?}
    N -- No --> M
    N -- Sí --> O[lid-console.sh open]
    O --> P[Reanudar swayidle y Waybar SIGCONT]
    P --> Q[Cerrar ventana del launcher]
    Q --> R[Eliminar flag y notificar]
```

## Manejo de errores

| Error | Causa probable | Recuperación |
|---|---|---|
| No entra en modo consola al cerrar la tapa | watcher no corriendo o salida no detectada | `pgrep -f lid-watcher.py` y `niri msg outputs` |
| Bloqueo aparece durante el juego | swayidle no pausado | `pgrep -x swayidle`, revisar `PAUSE_LOCK` |
| El launcher no aparece | comando incorrecto o no instalado | probar `niri msg action spawn -- $LAUNCH_CMD` |
| No sale al abrir la tapa | transición perdida | `~/.config/niri/scripts/lid-console.sh open` manual |
| Waybar no reaparece | SIGCONT no enviado | `pkill -CONT -x waybar` |

## Verificación

```bash
# Watcher corriendo y solo una instancia
pgrep -f lid-watcher.py

# Estado de la tapa
cat /proc/acpi/button/lid/*/state

# Salida externa detectada
niri msg outputs | grep HDMI

# Prueba manual de entrada/salida
~/.config/niri/scripts/lid-console.sh close
ls /tmp/niri-auto-console-$USER.flag   # debe existir
~/.config/niri/scripts/lid-console.sh open

# Validar config de Niri
niri validate
```

## Desinstalar

```bash
./uninstall.sh
```

Mata el watcher, elimina los scripts de `~/.config/niri/scripts/`, la configuración `auto-console.conf`, el fragmento `config.d/auto-console.kdl` y el `include` añadido a `config.kdl`. No desinstala python3 ni el launcher.

## Limitaciones

- Niri 26.04 no expone eventos de tapa como keybinds: se usa un watcher en userspace (~0.7s de retardo).
- La detección de la pantalla externa depende del nombre de la salida (`HDMI-A-1` por defecto; configurable en `OUTPUT_NAME`).
- swayidle y Waybar se pausan con señales (SIGSTOP/SIGCONT), no se matan, para reanudarlos sin perder estado.
- El instalador es idempotente: se puede ejecutar varias veces sin romper nada.
- Probado en CachyOS/Arch con Niri 26.04.

## Licencia

MIT
