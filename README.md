# Quickshell KDE-Style Taskbar

A KDE Plasma-style taskbar built with [Quickshell](https://quickshell.outfoxxed.me/)
for KDE Plasma 6 on Wayland. Spec: *Quickshell KDE-Style Taskbar Spec &
Implementation Plan* v1.1 (521 lines). Phases 0–9 are complete; per-change
verifications live in [REPORT.md](REPORT.md) and the formal manual acceptance
matrix is [TESTING.md](TESTING.md).

## Status

| Phase | Status |
| --- | --- |
| 0 — Feasibility spike | **Done** (gates (a)–(e); (b)/(d) as bypass-enabled diagnostics — see Security caveat below). Report: [archive/phase0-report.md](archive/phase0-report.md) |
| 1 — Panel skeleton + theming | **Done — user-approved 2026-12-22** |
| 2 — Task list and tile rendering | **Done** |
| 3 — Pinning | **Done** |
| 4 — Hover preview + window closing | **Done** |
| 5 — Virtual desktop / activity sync | **Done** |
| 6 — Context menu + jump lists | **Done** |
| 7 — Polish and stretch (IPC, pager, drag) | **Done** |
| 8 — Feature parity 8a–8g | **Done** |
| 9 — Packaging and docs | **Done** (`install.sh`, `doctor.sh`, this README, `TESTING.md`; install/doctor/uninstall verified live 2026-12-26) |

Per-phase exit verifications are recorded in REPORT.md. The §11 acceptance
matrix has not yet been run as a formal pass — that is what TESTING.md is for.

## Quick start

```sh
./install.sh    # one-time KWin authorisation (idempotent; re-run after nixos-rebuild)
./doctor.sh     # prerequisite + authorisation pass/fail table (exit 1 on any FAIL)
./run.sh        # dev runner: discovers KDE QML paths, sets env, runs `qs -p <dir>`
```

Logs go to run.sh's stdout/stderr; Quickshell also writes
`/run/user/<uid>/quickshell/by-id/<id>/log.qslog`. The file watcher
(`watchFiles`, default on) full-reloads the shell when any `.qml` in this
directory changes — that is the dev loop.

## Prerequisites (spec §4)

- KDE Plasma 6 Wayland session with KWin as compositor (wlr-layer-shell support,
  so `PanelWindow` + `exclusiveZone` works).
- Quickshell linked against the **same Qt** as `plasma-workspace` (the NixOS
  system package qualifies; mismatched or Flatpak builds fail to load the KDE
  plugins).
- QML modules `org.kde.taskmanager` (plasma-workspace) and `org.kde.pipewire`
  (kpipewire). `run.sh` discovers them under `/run/current-system/sw/lib/qt-6/qml`
  with a `/nix/store` scan fallback and exports `QML_IMPORT_PATH`; nothing needs
  manual pinning.
- `QT_QPA_PLATFORMTHEME=kde` in the bar's environment so Qt resolves the user's
  KDE icon theme and fonts (run.sh sets it; doctor checks a running bar).
- The stock Plasma panel should be removed or hidden (right-click desktop →
  Edit Mode → Remove Panel) or you will have two bars. Keep `plasmashell`
  running — it still owns the wallpaper and desktop.

## KWin authorisation (spec §8 — the critical setup step)

KWin restricts `org_kde_plasma_window_management` and the screencast interface
to clients recognised by executable path, via the `X-KDE-Wayland-Interfaces`
key of an installed `.desktop` file (plasmashell is authorised this way).
Quickshell must be too, or the task list stays empty.

`./install.sh` does this idempotently: resolves the binary, writes
`~/.local/share/applications/org.quickshell.kde-taskbar.desktop`, runs
`kbuildsycoca6`, prints next steps. Constraints it honours (learned from KDE's
own fixes): `Exec=` must be an **absolute path** with **no `%u`/arguments**,
otherwise KWin won't match the process. On NixOS it writes the rebuild-stable
`/run/current-system/sw/bin/qs`; the running bar's `/proc/<pid>/exe` resolves
through the wrapper into the same store closure, which `doctor.sh` confirms and
re-flags if a system update invalidates it (then just re-run install.sh).

Verification after install + bar restart: `./doctor.sh` passes the authorisation
rows, window tiles appear, and the journal shows no "PlasmaWindowManagement
protocol hasn't activated in time". If still denied, log out/in once so KWin
reloads its index. The same startup-only registration caveat applies to new
command-shortcut `.desktop` files (see below).

**Security implications (explicit, spec §8):** this authorises *every*
Quickshell process run from that binary to list windows and screencast them.
Acceptable for a personal setup; optional hardening is a dedicated copy of the
binary used only by this config (refresh it on package updates) and authorising
that copy instead.

## Meta / start-menu shortcut (optional)

The bar exposes `qs -p <dir> ipc call taskbar startMenu` over IPC. To bind the
Super key to open/close the start menu:

1. Write `~/.local/share/applications/taskbar-start-menu.desktop`:

```ini
[Desktop Entry]
Type=Application
Name=Taskbar Start Menu
Comment=Open or close the taskbar start menu (Meta key)
Exec=/run/current-system/sw/bin/qs -p /home/zenzawa/Documents/clankers/workspaces/taskbar ipc call taskbar startMenu
NoDisplay=true
X-KDE-GlobalAccel-CommandShortcut=true
```

2. Bind it, either way:
   - **System Settings → Keyboard → Shortcut Keys** → add a command shortcut →
     "Taskbar Start Menu" → press Meta. Live, no logout (the KCM calls
     `setForeignShortcutKeys`). Recommended.
   - Or via config: `kwriteconfig6 --file kglobalshortcutsrc --group services
     --group taskbar-start-menu.desktop --key _launch "Meta,,Open or close the
     taskbar start menu"`. Two gotchas, both verified live: the action key must
     be **`_launch`** (any other name is silently ignored), and kglobalaccel
     components register only at KWin startup — log out/in once after adding.
3. Make sure bare Meta is free first (unbind plasmashell's/KRunner's Meta
   accelerator in System Settings) so Super has exactly one owner.
4. Verify: press Meta → the menu toggles. If silent, check
   `busctl --user tree org.kde.KWin | grep taskbar` for the component.

## Autostart

Without autostart the bar dies at every logout (observed repeatedly during
development). Two options:

**A. `~/.config/autostart/taskbar.desktop`** — simplest; starts with the desktop
session in the right order:

```ini
[Desktop Entry]
Type=Application
Name=KDE Taskbar (Quickshell)
Exec=/home/zenzawa/Documents/clankers/workspaces/taskbar/run.sh
Terminal=false
```

**B. systemd user unit** — the spec suggests setting `QT_QPA_PLATFORMTHEME=kde`
explicitly here (run.sh already exports it; the unit keeps it even if run.sh
changes):

```ini
# ~/.config/systemd/user/quickshell-taskbar.service
[Unit]
Description=Quickshell KDE-style taskbar
After=plasma-plasmashell.service

[Service]
ExecStart=/home/zenzawa/Documents/clankers/workspaces/taskbar/run.sh
Environment=QT_QPA_PLATFORMTHEME=kde
Restart=on-failure

[Install]
WantedBy=default.target
```

Then `systemctl --user daemon-reload && systemctl --user enable --now quickshell-taskbar.service`.

## Uninstall

```sh
./install.sh --uninstall    # removes the authorising desktop file + kbuildsycoca6
```

Then stop the bar (`kill <pid>`, or disable/remove the autostart entry above),
and optionally remove the Meta shortcut: delete
`~/.local/share/applications/taskbar-start-menu.desktop` and the
`[services][taskbar-start-menu.desktop]` group from `~/.config/kglobalshortcutsrc`.
Pins and config live in this directory (`state.json`, `config.json`) — removing
the directory removes them.

## Configuration

- `config.json` — user config, **live-reloaded** (edits apply without restart;
  the shell never writes it back, so your edits are never clobbered). Schema is
  spec §7.9; the shipped file lists every key with its default and is the
  reference. Notable toggles: `thickness`, `displayMode`, `sortMode`,
  `groupApplications`, `showOnlyCurrentDesktop/Activity/Screen`, `peekOnHover`,
  `previewDelayMs`, `leftClickGroupAction`, `middleClickAction`, `wheelAction`,
  `touchMode`, `keyboardFocus`, plus tile/bar colour overrides.
- `state.json` — pinned launcher order (PinStore).

## IPC

The shell exposes an IPC surface via Quickshell's `IpcHandler`
(`services/IpcService.qml`, target `taskbar`). Any local process can call:

```sh
qs -p <this dir> ipc call taskbar <method> [args...]
```

- **Tasks/preview:** `activate(n)`, `cycle(dir)`, `togglePreview()`
- **Focus mode (§7.18):** `focus()`, `unfocus()` — enter/exit keyboard
  navigation (←/→ move, Enter activate, Menu context menu, Esc/Tab exit)
- **Start menu:** `startMenu()` (toggle), `openMenu(n)`, `closeMenu()`,
  `probeMenu(n, kind)`
- **Status queries:** `badgeStatus()`, `audioStatus()`, `mediaStatus()`,
  `audioState(appId, appName)`, `iconResolve(name)`
- **Audio/media control:** `audioMute(appId)`, `mediaFor(appId, appName)`,
  `mediaControl(appId, action)`

Notes:

- **Stable binary path:** use bare `qs` when PATH is available, or the
  rebuild-stable symlink `/run/current-system/sw/bin/qs` when it isn't — e.g.
  inside KDE command-shortcut Exec lines. Never embed a hashed
  `/nix/store/...` path in anything the user runs later; it breaks on the next
  `nixos-rebuild`. (`install.sh` and the snippets above already use the stable path.)
- CLI arguments arrive as strings and are converted to the declared parameter
  types (`activate(n: int)`, …).
- With several quickshell instances running, `-p <shellDir>` selects this one;
  `-i <substr>` / `--pid <pid>` also work.
- Screen routing: `activate`/`cycle` operate on the shared model (row = first
  screen's list row when `showOnlyCurrentScreen` is on); other calls act on the
  first screen. Unambiguous with one screen.
- Recommended use: bind KDE custom shortcuts to these calls. The taskbar
  deliberately does NOT register global shortcuts from QML — keyboard ownership
  stays with the desktop (spec §7.10).

## Files

```
shell.qml                  # ShellRoot + per-screen PanelWindow(s)
config.json                # user config — spec §7.9 schema, live-reloaded
state.json                 # pinned launchers (runtime)
core/Config.qml            # Singleton: FileView+JsonAdapter over config.json
core/Theme.qml             # Singleton: kdeglobals parser (colors/font/scheme), watched
core/Log.qml               # Singleton: tagged console logging helper
core/LayoutEngine.js       # Pure layout math (tile widths, stripes, overflow)
services/TaskService.qml   # Shared + per-screen TasksModel, KWin action funnel
services/Actions.qml       # Click/wheel/menu/drop action implementations (stock parity)
services/DesktopService.qml# Virtual-desktop state + switching (KWinBridge)
services/KWinBridge.qml    # busctl D-Bus calls to KWin (+ highlight/pager probes)
services/PinStore.qml      # Pinned-launcher order persistence
services/AppInfo.qml       # App name/icon resolution
services/IpcService.qml    # IPC surface (target "taskbar")
services/FocusService.qml  # Keyboard focus mode (§7.18), on-demand only
services/AudioService.qml  # PipeWire stream-node volume/mute tracking (8e)
services/MediaService.qml  # MPRIS player discovery + per-app matching (8e)
services/BadgeService.qml  # Urgent-hint watcher → badge state (8d)
ui/Taskbar.qml             # Per-screen task list, clock tile, drag/drop, pager host
ui/TaskTile.qml            # One task tile (icon/caption, indicator strip)
ui/TaskBadge.qml           # Urgency/count badge overlay on a tile (8d)
ui/AudioGlyph.qml          # Speaker glyph with volume arc on tiles (8e)
ui/PreviewController.qml   # Per-screen hover-preview state machine (+ peek wiring)
ui/PreviewPopup.qml        # Preview popup layer-shell surface
ui/PreviewCard.qml         # Live window thumbnail (PipeWire ScreencastingRequest)
ui/MediaCard.qml           # Now-playing card in the preview popup (8e)
ui/StartMenu.qml           # Start-menu surface (per screen, Super-key toggled)
ui/MenuController.qml      # Per-screen context-menu state + snapshot
ui/TaskContextMenu.qml     # Context-menu surface (stock-parity layout)
ui/DesktopPager.qml        # Optional numbered desktop pager
ui/TaskIndicator.qml       # (dead code — superseded; see REPORT.md)
tools/badge-emitter.c      # Synthetic urgent-hint test source (binary removed)
tools/mpris-emitter.c      # Synthetic MPRIS test player (binary removed)
run.sh                     # dev runner (QML path discovery + env)
install.sh                 # KWin authorisation setup (spec §8), idempotent
doctor.sh                  # prerequisite/authorisation checker (spec §4+§8)
TESTING.md                 # manual acceptance matrix (spec §11)
archive/phase0-spike.qml   # Phase 0 feasibility spike (historical)
archive/phase0-report.md   # Phase 0 evidence/report rev. 5 (historical)
REPORT.md                  # living status/handoff report
```

## Verified Quickshell 0.3.0 APIs and gotchas

Source: quickshell 0.3.0 source — the nix store `*-source` snapshot as of
writing (hashed paths go stale on upgrades; re-derive or use the upstream
mirror repo). The rebuild-stable API reference on this system is the
qmltypes/plugins under `/run/current-system/sw/lib/qt-6/qml/Quickshell/`.
Runtime-verified items marked ✓.

- **`qs.*` imports**: `import qs.core` maps to the `core/` subdirectory via
  synthesized qmldirs (`module qs.core`, `singleton Config 1.0 Config.qml`). ✓
  **GOTCHA**: the scanner stops collecting imports at the first line containing
  `{` while still in the file header (`scan.cpp` `inHeader`). Keep imports
  **above** any comment line containing a brace, or the import silently fails
  with `module "qs.core" is not installed`. (Hit this in Phase 1.)
- **`Variants`**: delegate must declare its own `property var modelData`;
  without it, `createWithInitialProperties` throws a ReferenceError. ✓
  During startup the screen list populates asynchronously, so delegates may be
  destroyed/recreated once — not duplicate panels (verified with instance
  counters; final state is one panel per screen).
- **`PanelWindow`**: `anchors{left,right,top,bottom}`, `margins`,
  `exclusiveZone` (qint32), `exclusionMode` (`ExclusionMode.Normal` default),
  `screen`, `color`, `implicitWidth/Height`. Transparent window color + a QML
  `Rectangle` child is the ADR-3 pattern. ✓ exclusiveZone verified with
  maximized windows.
- **`Quickshell`**: `screens`, `shellDir`, `env("HOME")` ✓, `configDir`,
  `watchFiles` (default true → full reload on file edits ✓).
- **`FileView`** (Quickshell.Io): `preload`, `watchChanges` (default false),
  `reload()`, signals `fileChanged`/`loaded`/`loadFailed(error)`/`saved`;
  `text()` force-loads synchronously when unprepared. `~` is NOT expanded —
  use absolute paths (`Quickshell.env("HOME") + ...`). ✓
- **`JsonAdapter`**: JSON key → QML property mapping; property defaults apply
  when a key is missing; `onAdapterUpdated: writeAdapter()` persists (we
  deliberately never write config.json, so user edits are never clobbered). ✓
- **Singletons**: files with `pragma Singleton` + `Singleton { }` root in shell
  subdirs get synthesized qmldirs; consume after `import qs.core`. ✓
  **GOTCHA**: a singleton file that itself uses Quickshell types (e.g.
  `Process`, `IpcHandler`) needs `import Quickshell` — without it the root
  fails with `Singleton is not a type` and every consumer cascades (hit in
  Phase 8f with PeekService).
- **`WinIdList` / window uuids**: task-model window id lists arrive as
  **braced** strings (`["{uuid}"]`) in Quickshell 0.3.0 (verified live,
  Phase 8f). Qt's `QUuid` string ctor accepts both forms ("curly braces are
  optional"), but external D-Bus consumers proven in the wild (stock KDE)
  use the bare form — normalize when talking to them. PreviewCard /
  ScreencastingRequest handle the braces internally; don't strip there. ✓
- **Qt 6 `MouseArea` hover delivery**: **topmost-consumption**, not containment —
  when the cursor moves onto a nested hoverEnabled MouseArea, an ancestor's
  `onExited` fires (`containsMouse` flips false). Don't stack hover trackers
  assuming containment (lead-dev review + live diagnosis 2026-12-24; corroborated
  by the submenu-vanish fix `4dda385`). **GOTCHA**: `mouse` is NOT an identifier
  inside hover-transition handlers (`onEntered`/`onExited`) — reading `mouse.x`
  there throws ReferenceError and aborts the rest of the handler body; coordinates
  exist only in event-bearing handlers via the arrow-parameter form
  (`onPositionChanged: (mouse) => ...`, see PreviewCard). ✓ (ReferenceError
  observed live during diagnosis).
- **QML `Keys` attached type**: named handlers exist ONLY for arrows, Esc/Tab/Backtab, Return/Enter, Space,
  Menu, Delete and digit/letter keys — **Home, End, PageUp/Down and F1–F12 have no named handler**. Route
  them through the generic `onPressed: (event) => {...}` checking `event.key` (plus
  `event.modifiers` for e.g. Shift+F10); unlike named handlers the generic one does NOT auto-accept — set
  `event.accepted = true` yourself. ✓ (Phase 8g bar navigation.)
- **Layer-shell keyboard focus (KWin Plasma 6.6)**: `PanelWindow.focusable` maps to
  `WlrKeyboardFocus::OnDemand`; `aboveWindows` unset defaults to `WlrLayer.Top`. KWin auto-activates
  Top/Overlay layer surfaces when the surface's keyboard interactivity **changes**
  (`handleAcceptsFocusChanged`, layershellv1window.cpp) — an off→on toggle within one frame can coalesce
  into a single commit and never activate, so re-granting focus after a toggle must cross a real time gap
  (FocusService uses an 80 ms timer). ✓ (Phase 8g.)

- **`find` under `set -e` + `pipefail`**: a full `/nix/store` scan exits **1**
  once any directory is unreadable (and `2>/dev/null` hides why); piping the
  scanner to `head -1` adds SIGPIPE risk when it keeps writing after head exits.
  Either silently kills a script running under `set -euo pipefail`. Use
  `find ... -print -quit` (GNU findutils — stops at the first match) and `|| true`
  inside command substitutions. ✓ (Hit on the 2026-12-24 session resume — run.sh
  died before its first log line; store state had changed since the last good run.)

## Phase 0 carry-forward notes (still relevant)

- KWin lacks wlr/ext foreign-toplevel → window data must come from
  `org.kde.taskmanager` `TasksModel` (ADR-1). QML import paths for
  `org.kde.taskmanager`/`org.kde.pipewire` are discovered by `run.sh`.
- `PipeWireSourceItem`: never bind `visible: ready` (stream deadlock); never
  call `error()` before a stream exists (kpipewire 6.6.6 SIGSEGV).
- `launcherCount` is unreliable; count rows with the `IsLauncher` role.
- Screenshots: `spectacle -b -n -o /tmp/x.png` **does** capture the bar on this
  host (verified 2026-12-26, IST-clock crop) — earlier notes claiming Quickshell
  surfaces were uncapturable are superseded.
- After a color-scheme switch, kdeglobals may lose the `ColorScheme=` name key
  (only `ColorSchemeHash` remains); Theme tolerates an empty scheme name —
  the parsed color values are the source of truth.
- The `kf.iconthemes: Icon theme "Breeze" not found` warning seen early on
  resolved itself once icons shipped (Phase 2+); tile icons resolve correctly.

## Security caveat (open item, user action pending)

The global KWin debug bypass `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` is **still
active** as of 2026-12-26 ~03:35 JST — checked live in the KWin wrapper's
environment (and the bar inherits it); `doctor.sh` reports it as FAIL. Its
persistence mechanism is still unidentified (see
[archive/phase0-report.md](archive/phase0-report.md)). It disables KWin
permission checks for **every** client, so normal authorisation via the desktop
files remains unverified until the bypass is removed (by the user) and the bar
is re-tested after a relogin. Per user direction, do not change or remove the
bypass or the authorisation files without explicit direction.

Note: `install.sh` adds a second authorising file
(`org.quickshell.kde-taskbar.desktop`) alongside the Phase-0-era
`org.quickshell.desktop`; the duplicate is harmless — either may be removed.