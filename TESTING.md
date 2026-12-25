# TESTING.md — manual test matrix (spec §11)

No automated harness exists for a live compositor, so this matrix is run by
hand at the end of each phase and for final acceptance. The verifications done
during development are recorded per-change in `REPORT.md`; this file is the
formal regression / acceptance pass ("definition of done", spec §11).

## How to run

- Start the bar: `<taskbar dir>/run.sh` (dev) or your autostart entry.
- Test windows: `setsid xterm -e sleep 1200 &`; find/clean up with
  `pgrep -af "^sleep 1200"` then kill the xterm pids.
- Desktop switching from the CLI:
  `busctl --user set-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager current s "<uuid>"`
  (list uuids via `busctl --user introspect org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager`).
- Screenshots: `spectacle -b -n -o /tmp/x.png` captures the bar reliably on this
  host (verified 2026-12-26 with the IST-clock crop); crop bands with ffmpeg,
  e.g. `ffmpeg -i /tmp/x.png -vf "crop=900:260:1660:1400" /tmp/crop.png`.
- **Meta cannot be synthesised** (`wtype` fails for it) — start-menu and focus
  tests need physical key presses.
- Authorisation rows (deny-case, §7 below) require `KWIN_WAYLAND_NO_PERMISSION_CHECKS`
  to be **unset** in KWin's environment. While the Phase-0 debug bypass is active
  they cannot be meaningfully run (`./doctor.sh` reports the bypass as FAIL).

## Core matrix (spec §11)

- [ ] **Window counts and tiles** — open/close 1, 2, 5 windows of one app; same
  with 3 different apps. *Expected:* tile count tracks windows each time;
  indicator + hover-preview content correct per tile.
- [ ] **Pinning** — pin/unpin running and non-running apps; restart Quickshell;
  logout/login equivalent. *Expected:* pins survive both; order persists
  (`state.json`); non-running launchers resolve icons.
- [ ] **Virtual desktops** — switch via Meta+Ctrl+Arrow, via System Settings,
  via the pager/menu; windows on "All Desktops". *Expected:* tile list filters
  per `showOnlyCurrentDesktop`; pager numbers track; all-desktops windows always
  shown.
- [ ] **Window states** — minimized, maximised, fullscreen, always-on-top;
  demands-attention (e.g. a messaging app). *Expected:* indicator strip +
  tile state match; attention badge appears and clears.
- [ ] **Multi-monitor** — two monitors; unplug/replug one; different scaling per
  monitor. *Expected:* one bar per screen, exclusive zone correct after replug,
  no geometry glitches at mixed scale.
- [ ] **Theme/icon live switch** — change colour scheme and icon theme while the
  bar runs. *Expected:* colours/font update without restart (Theme.qml watches
  kdeglobals); icons re-resolve.
- [ ] **Deny-case** *(blocked while the bypass is active)* — temporarily remove
  the authorising desktop file + `kbuildsycoca6` + relogin. *Expected:* bar shows
  pinned launchers only and a clear log/on-screen hint; no crash.

## Feature-parity additions (spec §11, Phase 8)

- [ ] **Display** — switch `displayMode` icons-only ↔ icons-and-text live; shrink
  bar thickness to force 1 ↔ 2 stripes; `minTileWidth`/`maxTileWidth` extremes;
  `fillFreeSpace` on/off. *Expected:* output matches stock layout rules.
- [ ] **Sorting/grouping** — every `sortMode` with 6+ windows open;
  `ungroupWhenFull` without flapping (hysteresis); each `leftClickGroupAction`
  value, including Present Windows and the text list. *Expected:* documented
  behaviour per value; invalid values fall back with one log line.
- [ ] **Input** — each `middleClickAction`; wheel on smooth-scroll touchpad and
  notched mouse; `wheelSkipsMinimized`. *Expected:* per-config behaviour; no
  double-fire on smooth scroll.
- [ ] **Badges/progress** — a browser download, a chat unread count, an urgent
  hint. *Expected:* right-tile badge/progress matches source and clears correctly.
- [ ] **Audio/media** — play + mute in a browser, a native player, a Flatpak app;
  media-card buttons, seek bar, multi-player apps. *Expected:* glyph on the right
  tile; card controls work; unmatched Flatpak degrades silently (never wrong tile).
- [ ] **Peek** — hover cards across several windows quickly; close the popup;
  kill a window mid-hover; restart Quickshell. *Expected:* no highlight survives
  any of those (watchdog clears within 5 s worst case).
- [ ] **Context menu** — Move to Activity; per-activity pinning surviving
  restart; Fullscreen; Move/Resize; Keep Below; each best-effort item's
  documented outcome. *Expected:* stock-parity items present; omitted items have
  a logged reason, not faked behaviour.
- [ ] **Keyboard/accessibility** — full operation without a mouse (focus mode via
  IPC `taskbar focus`: ←/→ move, Enter activate, Menu context, Esc/Tab exit);
  Orca reads sensible names; animation factor 0. *Expected:* everything operable;
  no focus theft from other apps when idle.
- [ ] **Touch** — tap, long-press menu (`longPressMs`), press-and-hold reorder,
  touch-sized targets (touchscreen or virtual touch device). *Expected:* per §7.19.
- [ ] **RTL** — `LANG=ar_EG.UTF-8` and forced `layoutDirection: "rtl"` on an
  English locale. *Expected:* order/badges/drag-reorder/popups/elision mirrored;
  wheel cycling stays tied to list order.

## Definition of done (spec §11)

- [ ] Every FR in spec §3.1 verified on a clean user account following only
  `README.md`.
- [ ] Idle CPU under 1% for five minutes with no popup open — measure with
  `ps -o %cpu= -p <bar pid>` sampled over 5 min (or htop).
- [ ] No QML warnings in the bar log during the matrix (`run.sh` log output or
  `/run/user/<uid>/quickshell/by-id/<id>/log.qslog`).

## Recorded results

| Date | Rows run | Result | By |
| --- | --- | --- | --- |
| *(fill in per run)* | | | |
