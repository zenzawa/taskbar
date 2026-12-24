# Quickshell KDE-Style Taskbar

A KDE Plasma-style taskbar built with [Quickshell](https://quickshell.outfoxxed.me/)
for KDE Plasma 6 on Wayland (NixOS). Spec: *Quickshell KDE-Style Taskbar Spec &
Implementation Plan* v1.1 (521 lines).

## Status

| Phase | Status |
| --- | --- |
| 0 — Feasibility spike | **Done** (gates (a)–(e) passed; (b)/(d) as bypass-enabled diagnostics — see caveat below). Report: [archive/phase0-report.md](archive/phase0-report.md) |
| 1 — Panel skeleton + theming | **Done — user-approved 2026-12-22** (bar visible on all monitors, exclusive zone verified, live config + live color-scheme reload verified by eye) |
| 2–9 | Not started (gated on Phase 1 approval — now granted) |

Phase 1 exit criteria (spec §10), all verified:

- Bar appears on every monitor (`Variants { model: Quickshell.screens }`, one
  `PanelWindow` per screen).
- Reserves space: `exclusiveZone: thickness`; maximized windows stop above the
  bar (user-confirmed).
- Colors/font follow the KDE color scheme live (`core/Theme.qml` watches
  `~/.config/kdeglobals`; user confirmed a scheme switch updates the bar).
- `config.json` is live-reloaded (`core/Config.qml` FileView watcher; verified
  by changing `thickness` 48→64→48 while running, no restart).

## Running (development)

```sh
./run.sh            # discovers KDE QML paths, sets QT_QPA_PLATFORMTHEME=kde,
                    # runs the system `qs -p <this dir>`
```

Logs: `/run/user/<uid>/quickshell/by-id/<id>/log.qslog` (plain text) and
`log.log` (detailed). Quickshell's file watcher (`watchFiles`, default on)
full-reloads the shell when any `.qml` in this directory changes.

Final deployment target (Phase 9): `~/.config/quickshell/kde-taskbar/` with an
`install/install.sh` + `install/doctor.sh` (spec §4/§8/§9).

## Files

```
shell.qml                  # ShellRoot + per-screen PanelWindow (Phase 1 bar)
config.json                # user config — full spec §7.9 schema, live-reloaded
core/Config.qml            # Singleton: FileView+JsonAdapter over config.json
core/Theme.qml             # Singleton: kdeglobals parser (colors/font/scheme), watched
core/Log.qml               # Singleton: tagged console logging helper
core/LayoutEngine.js       # Pure layout math (tile widths, stripes, overflow)
services/TaskService.qml   # Singleton: shared + per-screen TasksModel, KWin action funnel
services/Actions.qml       # Click/wheel/menu/drop action implementations (stock parity)
services/DesktopService.qml# Singleton: virtual-desktop state + switching (KWinBridge)
services/KWinBridge.qml    # Singleton: busctl D-Bus calls to KWin (+ highlight/pager probes)
services/PinStore.qml      # Singleton: pinned-launcher order persistence
services/AppInfo.qml       # Singleton: app name/icon resolution
services/IpcService.qml    # Singleton: IPC surface (target "taskbar", Phase 7)
services/AudioService.qml  # Singleton: PipeWire stream-node volume/mute tracking (Phase 8e)
services/MediaService.qml  # Singleton: MPRIS player discovery + per-app matching (Phase 8e)
services/BadgeService.qml  # Singleton: urgent hint watcher → badge state (Phase 8d)
ui/Taskbar.qml             # Per-screen task list + drag/drop + pager (Phase 7)
ui/TaskTile.qml            # One task tile (icon/caption, indicator strip, geometry publish)
ui/TaskBadge.qml           # Urgency/count badge overlay on a tile (Phase 8d)
ui/PreviewController.qml   # Per-screen hover-preview state machine (+ peek wiring)
ui/PreviewPopup.qml        # Preview popup layer-shell surface
ui/PreviewCard.qml         # Live window thumbnail (PipeWire ScreencastingRequest)
ui/AudioGlyph.qml          # Speaker glyph with volume arc on tiles (Phase 8e)
ui/MediaCard.qml           # Now-playing card in the preview popup (Phase 8e)
ui/MenuController.qml      # Per-screen context-menu state + snapshot
ui/TaskContextMenu.qml     # Context-menu surface (stock-parity layout)
ui/DesktopPager.qml        # Optional numbered desktop pager (Phase 7)
ui/TaskIndicator.qml       # (dead code — superseded; see REPORT.md)
tools/badge-emitter.c      # Synthetic urgent-hint test source (binary removed)
tools/mpris-emitter.c      # Synthetic MPRIS test player (binary removed)
run.sh                     # dev runner (QML path discovery + env)
archive/phase0-spike.qml   # Phase 0 feasibility spike (historical)
archive/phase0-report.md   # Phase 0 evidence/report rev. 5 (historical)
REPORT.md                  # living status/handoff report
```

Phase 9 adds `install/` + `docs/` per spec §9.

## IPC (Phase 7)

The shell exposes an IPC surface via Quickshell's `IpcHandler`
(`services/IpcService.qml`, target `taskbar`). Any local process can call:

```sh
qs -p <this dir> ipc call taskbar activate 2      # activate row 2 (1-based)
qs -p <this dir> ipc call taskbar cycle 1         # next task (<= 0: previous)
qs -p <this dir> ipc call taskbar togglePreview   # toggle active-window preview
```

- **Stable binary path**: `qs`/`quickshell` are system packages; use bare `qs`
  when PATH is available, or the rebuild-stable symlink
  `/run/current-system/sw/bin/quickshell` (retargeted on every rebuild) when it
  isn't — e.g. inside KDE custom-shortcut commands. Never embed a hashed
  `/nix/store/...-quickshell-*/bin/...` path in anything the user runs later;
  it breaks on the next `nixos-rebuild`. (`run.sh` already resolves the system
  `qs` via `command -v`.)
- CLI arguments arrive as strings and are converted to the declared
  parameter types (`activate(n: int)`, `cycle(dir: int)`).
- With several quickshell instances running, `-p <shellDir>` selects this
  one; `-i <substr>` / `--pid <pid>` also work.
- Screen routing: `activate`/`cycle` operate on the shared model (row =
  first screen's list row when `showOnlyCurrentScreen` is on);
  `togglePreview` acts on the first screen. Unambiguous with one screen.
- Recommended use: bind KDE custom shortcuts (System Settings → Keyboard →
  Shortcuts → Add Command) to these calls. The taskbar deliberately does
  NOT register global shortcuts from QML — keyboard ownership stays with
  the desktop (spec §7.10).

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
  them through the generic `onPressed: (event) => {...}` checking `event.key` (plus `event.modifiers` for
  e.g. Shift+F10); unlike named handlers the generic one does NOT auto-accept — set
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
- Screenshots **cannot capture Quickshell surfaces** on this host — visual
  verification requires the user's eyes.
- After a color-scheme switch, kdeglobals may lose the `ColorScheme=` name key
  (only `ColorSchemeHash` remains); Theme tolerates an empty scheme name —
  the parsed color values are the source of truth.
- `kf.iconthemes: Icon theme "Breeze" not found` warnings appear when running
  with `QT_QPA_PLATFORMTHEME=kde`; harmless for Phase 1 (no icons yet) but
  must be resolved before Phase 2 tile icons (Breeze exists in
  `/run/current-system/sw/share/icons`; search-path/index issue to diagnose).

## Security caveat (open item, user action pending)

The global KWin debug bypass `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` is still
active in the running KWin (persistence mechanism unidentified; see
[archive/phase0-report.md](archive/phase0-report.md)). It disables KWin
permission checks for **every** client and must not be left enabled. Phase 0
criteria (b)/(d) were recorded as bypass-enabled diagnostics per the user's
instruction; normal KWin authorization via
`~/.local/share/applications/org.quickshell.desktop` remains unverified until
the bypass is removed (by the user, via its unknown mechanism) and the spike
is re-tested after a reboot. Per user direction, do not change or remove the
bypass or the authorization files without explicit direction.
