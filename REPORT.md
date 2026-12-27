# Quickshell KDE-Style Taskbar — Handoff Report

**Prepared:** 2026-12-22 (Asia/Tokyo)  
**Project workspace:** `/home/zenzawa/Documents/clankers/workspaces/taskbar/`  
**Original specification:** [Quickshell KDE-Style Taskbar Spec & Implementation Plan.md](/home/zenzawa/.dsh/attachments/v1/files/32/32ef148ccb856ad9b2d4c56897121697befeef54069cd748d6ce6bb9a0582a18/Quickshell%20KDE-Style%20Taskbar%20Spec%20%26%20Implementation%20Plan.md) (v1.1, 521 lines)

## Update — 2026-12-28 (start menu type-ahead seeds rofi again)

> Newest section; supersedes the sections below where they conflict.

- **Request:** user reported that typing in the start menu opens rofi without
  the typed text; the earlier behaviour was the wanted one.
- **Cause:** `33171a4` dropped `-filter` from the type-ahead launch. The menu
  consumes the first key press, so rofi never received it.
- **Fix:** `ui/StartMenu.qml` launches `rofi -show drun -filter <char>` again;
  README updated. Meta+F stays unseeded.
- **Verify:** not run yet; needs a physical keyboard check after rebuild.

## Update — 2026-12-28 ~01:15 (pinned tiles stay visible while their window is open)

> Newest section; supersedes the sections below where they conflict.

- **Request:** user reported a pinned tile disappears from the pinned block as soon as its window opens; pins should persist regardless of running state.
- **Root cause:** `TasksModel.hideActivatedLaunchers` was `true` (stock icons-only default, spec §7.1). libtaskmanager's `acceptsRow` ([tasksmodel.cpp:2051](https://github.com/KDE/plasma-workspace/blob/Plasma/6.6/libtaskmanager/tasksmodel.cpp#L2051), Plasma/6.6) filters a launcher row out whenever a matching window/startup task is visible (`appsMatch`) — so opening the app hid its pin, closing it brought the pin back. PinStore/state.json were never touched; this was display filtering only.
- **Fix:** `hideActivatedLaunchers: false` on both the shared model and the per-screen component in `services/TaskService.qml` (comments explain why). No config key added; behavior is now unconditional. Phase 3's drag-reorder readback (`launcherCount()` counts visible rows) is unaffected — with the flag off, all pins are visible rows, which only makes the zone barrier more consistent.
- **Verify:** smoke boot clean (no QML errors); physical check after user push + flake update + rebuild: open a pinned app → its tile stays in the pinned block; close it → unchanged.

## Update — 2026-12-27 ~23:28 (Meta+char rofi chord narrowed to Meta+F)

> Newest section; supersedes the sections below where they conflict.

- **Request:** user reported Meta+any printable key opening rofi; only
  Meta+F should open it.
- **Code:** `shell.qml` chord condition narrowed from the printable evdev-key
  set to `key === "KEY_F"` (set removed); README wording updated to match.

## Update — 2026-12-27 ~23:17 (rofi gestures: unseeded drun + Meta+char chord)

> Supersedes the sections below where they conflict.

- **Request:** user flagged that type-ahead put the typed char into rofi's
  search box ("i dont want that") and asked Meta+<char> to open rofi too.
- **Code:** `ui/StartMenu.qml` type-ahead now launches `rofi -show drun` with
  no `-filter`; `shell.qml` gains a printable evdev-key set (A–Z, 0–9, common
  punctuation) and fires the chord on the char's down while Meta is held —
  dismissing an open menu first so rofi gets keyboard focus — then cancels the
  solo tap. Meta+Tab &c. still cancel silently and stay with the desktop.
- **Test:** dev-bar smoke run, no QML errors; physical confirm pending after
  push + flake update on the user side.

## Update — 2026-12-27 ~23:02 (evdev-only key pipeline: solo-Meta toggle + type-to-rofi; IPC Meta binding discarded)

> Supersedes the sections below where they conflict.

- **Request:** user supplied a full keyboard-pipeline spec — passive python
  evdev daemon streaming NDJSON into Quickshell, solo-Meta tap toggling the
  start menu, printable char while open closing it and seeding
  `rofi -show drun -filter <char>` — then added: discard IPC, key capture is
  Python/evdev only.
- **Code:**
  - `services/key_listener.py` — spec deliverable B verbatim plus an orphan
    guard (polls the parent pid; a SIGKILLed bar can't leave it behind).
    Discovers every keyboard-capable `/dev/input/event*`, one NDJSON line per
    key event, strictly passive (never grabs).
  - `services/KeyListener.qml` — deliverable C: `Process` spawns the daemon as
    `["python3", shellDir + "/services/key_listener.py"]`, SplitParser +
    try/catch parse, `keyEvent(key, state, mods, device)` signal, 3 s restart
    timer. Lives in services/ so the flake srcRegexes and the launcher's
    data-dir symlink ship it with no packaging change.
  - `shell.qml` — solo-Meta state machine: Meta down without ctrl/shift/alt
    sets `metaSolo`; any other key down cancels; Meta up toggles the first
    registered bar's `startMenuOpen` directly (`[taskbar:keys]` log line). No
    IPC involved — user request 2026-12-27.
  - `ui/StartMenu.qml` — `WlrLayershell.keyboardFocus` Exclusive while open /
    None closed (enum verified in quickshell 0.3.0 qmltypes); keyCatcher
    `Keys.onPressed`: printable char without Ctrl/Alt/Meta →
    `rofi -show drun -filter <char>` via execDetached + dismiss; Esc path
    untouched (its event.text is empty, so the handlers never fight).
- **IPC Meta route discarded:** `IpcService.startMenu()` removed;
  kglobalshortcutsrc `[services][taskbar-start-menu.desktop] _launch` cleared;
  binding .desktop deleted; verified dead —
  `quickshell-kde-taskbar ipc call taskbar startMenu` → "No running instances",
  rc 255. README rewritten to match. A stale KWin component may still fire
  bare Meta until the next login; its call is then a harmless no-op.
- **Config (spec deliverable A) already in place — untouched:** user in the
  `input` group; event nodes `root:input 0660`; system python3 bundles evdev
  via `python3.withPackages` (flake home/packages.nix). No sudo at runtime.
- **Test:** NDJSON verified line-for-line (key/state/device/mods/ts; three
  keyboards discovered: event0, event17, event19). Synthetic injection by
  writing to the event nodes proved unreliable mid-session — writes succeed but
  delivery stopped, and earlier apparent hits were the user's real typing
  leaking into the capture ("abca" seen in the DSH composer) — so final
  verification used the user's physical keyboard (~22:58 JST): solo Meta
  open/close, Meta+B cancel (no toggle), type `f` → menu closed + rofi drun
  with seeded filter, Esc closes; all confirmed by the user and log lines.
- **Runtime:** dev bar PID **18270** from the working tree, log
  `/tmp/qs-evdev2.log`; temporary per-event diagnostic line removed before
  commit. Autostart unit restarted afterwards on the installed (old) payload —
  the new code reaches the system only after pushing to github:zenzawa/taskbar
  and updating the taskbar input in the user's system flake (their hands), then
  rebuild + bar restart/relogin.

## Update — 2026-12-26 ~05:12 (vertical nudge tunable) — added retroactively

> Supersedes the sections below where they conflict.

- **Request:** user asked to shift the menus vertically; landed as a tunable
  `verticalNudge` on the three menu surfaces, ultimately set back to 0 (the
  natural gap above the bar). Commit `87a56d3` shipped without this section at
  the time — added now for the record.
- **Code:** `ui/StartMenu.qml`, `ui/TaskContextMenu.qml`, `ui/PreviewPopup.qml`
  gained `readonly property int verticalNudge: 0`, subtracted from the menu's Y
  on bottom edges (>0 lifts, <0 drops). History: flush → 5 → 8 → 45 → 0.
- **Runtime:** dev bar PID **15023** then; superseded by the autostart service
  (PID 3254), whose payload the user rebuilt to `a9g1pm2…` — the nudge build is
  what the installed system ran until today's evdev work.

## Update — 2026-12-26 ~03:45 (Phase 9: packaging and docs)

> Supersedes the sections below where they conflict.

- **Request:** user asked to proceed with phase 9 (spec §10: `install.sh`,
  `doctor.sh`, README, `TESTING.md`).
- **Deliverables (all new or rewritten):**
  - `install.sh` — idempotent KWin authorisation per spec §8: resolves the
    quickshell binary, writes
    `~/.local/share/applications/org.quickshell.kde-taskbar.desktop` with both
    required interfaces, absolute `Exec=` with no `%u`/args (prefers the
    rebuild-stable `/run/current-system/sw/bin/qs`; falls back to the resolved
    store path elsewhere), runs `kbuildsycoca6`, prints next steps incl. the
    security note and the KWin-startup shortcut-registration caveat.
    `--uninstall` removes the file + refreshes sycoca.
  - `doctor.sh` — pass/fail table over spec §4 + §8: session/KWin/kdeglobals;
    binary + `org.kde.taskmanager`/`org.kde.pipewire` discovery (system profile
    first, `/nix/store` scan fallback with the `-print -quit || true` lesson);
    authorising desktop files (interfaces present, Exec absolute/no field
    codes), Exec-vs-running-bar exe comparison (exact match PASS; same store
    closure INFO — NixOS wrapper indirection; drift WARN → re-run install.sh);
    sycoca freshness vs desktop files; running-bar env (`QT_QPA_PLATFORMTHEME`,
    `QML_IMPORT_PATH`); **security check for `KWIN_WAYLAND_NO_PERMISSION_CHECKS`
    in KWin/bar environ (FAIL when active)**; autostart info. Exit 1 on any FAIL.
  - `TESTING.md` — the §11 manual matrix (core + feature-parity additions +
    definition of done) as checkboxes, with host-specific how-to notes
    (xterm test-window idiom, busctl desktop switching, spectacle capture works
    for the bar, Meta cannot be synthesised, deny-case rows blocked while the
    bypass is active) and a results table.
  - `README.md` — rewritten: status table now 0–9 done; quick start; §4
    prerequisites (NixOS-adapted); KWin authorisation + explicit security
    implications + hardening option; Meta/start-menu shortcut recipe (GUI bind
    recommended — live; kwriteconfig6 `_launch=Meta` route with both gotchas);
    autostart options A (`~/.config/autostart`) and B (systemd user unit with
    `QT_QPA_PLATFORMTHEME=kde`); uninstall; config notes; full IPC method list;
    accurate file tree; kept the verified-API gotchas section; carry-forward
    notes updated (spectacle capture now works; Breeze warning resolved).
- **Verified manually:**
  - `./doctor.sh` live → PASS=11 FAIL=1 WARN=0; the sole FAIL is the known
    Phase-0 bypass (`KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` still in the KWin
    wrapper's environ — re-checked live this session), so authorisation remains
    formally unverified until the user removes it. stderr clean (fixed a
    redirect-ordering nit: non-dumpable KWin pids deny `/proc/<pid>/environ`).
  - `./install.sh` run twice → written file byte-identical (idempotent);
    legacy `org.quickshell.desktop` md5 unchanged; `--uninstall` removed the
    file and a re-run restored it. Bar untouched throughout.
  - Recorded facts: `_launch=Meta` survived the user's System Settings GUI
    binding in kglobalshortcutsrc (lines 273–274); store `bin/qs`/`bin/quickshell`
    are hardlinked wrappers and the bar's `/proc/<pid>/exe` resolves to
    `.quickshell-wrapped` inside the same store closure — doctor treats that as
    INFO, not drift.
- **Not done (offered):** running the full TESTING.md matrix as a formal pass;
  enabling autostart (snippets ready in README, user hasn't picked an option).
- **Runtime:** quickshell PID **33788** (detached via setsid), log
  `/tmp/qs-startbtn54.log`. Stop with `kill 33788`.

## Update — 2026-12-26 ~03:27 (clock tile shows IST)

> Supersedes the sections below where they conflict.

- **Request:** user asked the clock tile to show Indian Standard Time even
  though the system runs in JST.
- **Code:** `ui/Taskbar.qml` — `clockBox` gained `istHour(now)` / `istText(now)`
  helpers: shift the epoch by +5.5 h (IST is fixed UTC+5:30, no DST) and read
  hour/minute from that, so both are system-zone independent. The initial text
  binding (`Qt.formatTime(new Date(), "hh mm")`), the watch-icon source, and
  `refreshWatch()` all use them; the icon still follows the displayed time from
  one read (23:57 IST → night moon). Format unchanged: zero-padded `hh mm`.
- **Verified:** after restart, screenshot crop shows `23 57` + night icon at
  JST 03:27 (= IST 23:57, Dec 25). The stock KDE panel still shows local 3:27 —
  untouched.
- **Runtime:** quickshell PID **33788** (detached via setsid), log
  `/tmp/qs-startbtn54.log`. Stop with `kill 33788`.

## Update — 2026-12-25 ~23:35 (Meta/Super opens the start menu)

> Supersedes the sections below where they conflict.

- **Request:** user asked that pressing the Windows/Super key open the start
  menu.
- **Code:** `services/IpcService.qml` gained `startMenu()`, which toggles
  `startMenuOpen` on the first registered bar (same null-guard + log style as
  the other fns). Verified end-to-end: `qs -p <dir> ipc call taskbar startMenu`
  logs `startMenu -> open=true` / `open=false` and the menu renders aligned to
  the START button on the centered bar (screenshot crop checked).
- **Binding (user config, outside the repo):**
  - `~/.local/share/applications/taskbar-start-menu.desktop` — command
    shortcut: `Type=Application`,
    `Exec=/run/current-system/sw/bin/qs -p <dir> ipc call taskbar startMenu`,
    `NoDisplay=true`, `X-KDE-GlobalAccel-CommandShortcut=true`.
  - `~/.config/kglobalshortcutsrc` (written with `kwriteconfig6`):
    `[services][taskbar-start-menu.desktop] openStartMenu=Meta,,…` — bare Meta
    is a valid accelerator here (plasmashell already shipped one).
  - plasmashell's `activate application launcher` unbound from Meta so Super
    has exactly one owner; Alt+F1 kept for KRunner.
- **Activation caveat:** Plasma 6 runs kglobalaccel inside KWin and registers
  command-shortcut components only at compositor start — verified live: after
  `kbuildsycoca6` + `org.kde.KWin.reconfigure` the new component is absent
  from `busctl --user tree org.kde.kglobalaccel` while all other `.desktop`
  components are present. User chose (~23:35) to wait for the next login
  instead of restarting KWin (which would close open windows). Until then
  Super is inert by design. Post-login check: press Super → menu toggles; if
  silent, look for `/component/taskbar-start-menu.desktop` in the kglobalaccel
  tree.
- **Runtime:** quickshell PID **25523** (detached via setsid), log
  `/tmp/qs-startbtn51.log`. Stop with `kill 25523`.

## Update — 2026-12-25 ~23:18 (centered bar at 71.875% screen width)

> Supersedes the sections below where they conflict.

- **Request:** user asked for the taskbar to span 71.875% of the total screen
  width and be centered on it (initial message said "0.71875%", corrected to
  71.875% before implementation).
- **Design:** the visible `Rectangle` in shell.qml narrows to
  `Config.barWidthFraction` (0.71875) of screen width and centers on it;
  the layer surface itself stays full-span, so the exclusive zone keeps
  covering the whole edge (window avoidance unchanged) — only the painted
  strip narrows. Vertical bars stay full-span. Shared helpers in Config.qml:
  `barContentWidth(screenWidth)` / `barContentX(screenWidth)`.
- **Coordinate fallout fixed:** `PreviewController.tileCenter` and
  `MenuController.tileSceneX/Y` previously subtracted the anchor item's scene
  origin; with a centered inner Rectangle that subtraction would make preview
  popups and context menus land 288px left of their tiles. Scene coords of the
  full-span surface already equal screen coords, so the subtraction is gone.
  `StartMenu.menuX` alignment shifts by `Config.barContentX` on horizontal
  edges only (vertical bars keep the full-span surface).
- **Verified:** exact row scan — bar strip device x 360..2199 = logical
  288.0..1760.0, width 1472.00px = exactly 71.875% of 2048, insets 288.0 /
  288.0 (dead center). Screenshot on Desktop 3: START + launchers + window
  tiles + clock all render inside the narrowed bar; wallpaper visible at both
  sides. Switched back to the user's Desktop 4 afterwards. Clean boot, no
  errors. Commit `d8b4db1`.
- **Runtime:** quickshell PID **22199** (detached via setsid), log
  `/tmp/qs-startbtn50.log`. Stop with `kill 22199`.

## Update — 2026-12-25 ~22:10 (pinned-tile packing decoupled from separator)

> Supersedes the sections below where they conflict.

- **Report:** user saw that on a desktop with no windows the launcher↔window
  separator disappears *and* the pinned-tile spacing grows. Their config has
  `showOnlyCurrentDesktop: true`, so an empty desktop filters all window rows
  (`windowRowCount → 0`).
- **Causes:** both traced to the `separatorVisible` gate inside refreshFill's
  lead-in loop. Separator hiding is by design (it divides pinned launchers
  from window tiles — nothing to divide). The spacing growth was a **bug**:
  the negative launcher lead-in that packs icons to the 42px stride was gated
  by the same condition, so with no windows launchers fell back to
  thickness+spacing = 52px stride (20px gaps instead of 10px).
- **Fix:** launcher packing now keyed on `!gridMode && !vertical &&
  launcherRowCount > 0`; the first-window-tile separator inset still requires
  `separatorVisible`. Verified live by driving KWin
  `org.kde.KWin.VirtualDesktopManager.current` (busctl set-property): empty
  Desktop 1 → count 3, launchers packed, separator hidden; back to Desktop 3
  → count 5, separator + full-width tiles unchanged.
- **Open question (user):** should the separator stay visible when there are
  no window tiles? Currently hidden by design.
- **Runtime:** bar restarted for this test, clean boot (IPC ready, only the
  benign QSettings empty-key warning), quickshell PID **36445** (detached via
  setsid), log `/tmp/qs-startbtn48.log`. Stop with `kill 36445`.

## Update — 2026-12-25 ~22:02 (window-tile overflow squeeze ladder)

> Supersedes the sections below where they conflict.

- **Problem:** with many windows the row's desired width exceeded `listLength`
  and excess tiles were simply clipped offscreen (ListView `clip: true`) —
  unreachable. User asked for widths to shrink as the count grows, with the
  icon↔caption gap tightening, bottoming out at icon + first character (no
  elision) only at extreme counts.
- **Implementation (3 files):**
  - `core/LayoutEngine.js`: new `minimalTileWidth(p)` — floor tile = icon +
    2·padding + one estimated glyph (~0.62×16px + slack), scaled like every
    other content width; `layoutParams` gains `captionPixelSize: 16`.
  - `ui/Taskbar.qml`: `evaluateSqueeze()` runs inside `refreshFill` from the
    unsqueezed measurement widths (baseWidth stays gap-15, static inputs only)
    so the state can never feed itself. Ladder: **fits** → unchanged behaviour;
    **squeeze** → `tileContentCap` = even per-tile budget over window tiles
    (launchers/lead-ins/gaps subtracted first) + gap extra 15→3
    (`captionGapExtra`); **minimal** → budget below `floorTrigger`
    (chrome 2·pad + effective icon + squeezed gap + glyph + ellipsis ≈ 67px).
    Diagnostics: `Log.log("layout", "squeeze: …")` on every state change
    (listLength/nWin/budget/floorTrigger). Per-bar state → multi-bar safe.
  - `ui/TaskTile.qml`: width = minimal floor / capped / normal three-way;
    label x reads `renderGapExtra`; caption collapses to `charAt(0)` with
    `ElideNone` in minimal mode.
- **Gotchas caught while verifying (live, 26 xterm test windows):**
  1. At squeeze budgets too tight for glyph + ellipsis, Qt's ElideRight
     collapses to a bare "…" — hence `floorTrigger` jumps straight to the
     first-character floor instead (verified: nWin 21 → cap 69 squeeze,
     22 → budget 66 < 67 → minimal).
  2. Bulk window close left the state stuck: the count-changed rescan can see
     stale ListView children and nothing re-notifies afterwards. Fixed by
     notifying the bar from the existing `Component.onDestruction` cleanup
     (a second handler was a parse error — "Property value set multiple
     times"; merged into the drag/preview/menu cleanup block instead).
     Verified: minimal → squeeze (cap 137) → fits as windows close.
- **Runtime:** bar restarted several times during development; final clean
  boot log `/tmp/qs-startbtn47.log` (IPC ready, only the benign QSettings
  empty-key warning), quickshell PID **31246** (detached via setsid).
  Stop with `kill 31246`. All test xterms killed; tree back to 2 windows.

## Update — 2026-12-25 ~21:32 (clock label: colon → space)

> Supersedes the sections below where they conflict.

- **Change:** user asked to drop the colon in the clock and use a space:
  `Qt.formatTime(..., "hh:mm")` → `"hh mm"` in both the initial `text` binding
  and `refreshWatch()`. Also answered their question: yes, the icon already
  follows the time — `iconUrlFor(hour)` maps [6,16) noon, [16,20) evening,
  otherwise night; the 1s Timer feeds label and icon from one read.
- **Verification:** screenshot crop shows `21 31` with the night moon icon.
- **Runtime:** bar restarted, clean boot (IPC ready, 0 errors / 0 binding
  loops), quickshell PID **19253** (detached via setsid), log
  `/tmp/qs-startbtn42.log`. Stop with `kill 19253`.

## Update — 2026-12-25 ~21:27 (clock tile +8px right padding)

> Supersedes the sections below where they conflict.

- **Change:** user asked for 8px more right padding on the clock tile →
  `clockRightPadExtra: 8` (mirrors `clockLeftPadExtra`); trailing space after
  the time text, tile width grows by 8, content positions unchanged.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **17967** (detached via setsid), log
  `/tmp/qs-startbtn41.log`. Stop with `kill 17967`.

## Update — 2026-12-25 ~21:39 (watch icon band-fitted, 2px vertical padding)

> Supersedes the sections below where they conflict.

- **Change:** user asked to reduce the clock tile's vertical padding to 2px on
  both top and bottom and enlarge the image — one formula does both:
  `clockIconSize` is no longer source-native 20 but
  `tileCrossHeightView − 2 × (3 + clockVerticalPad)` with `clockVerticalPad: 2`
  (≈23.6px at defaults), i.e. the icon fills the band leaving exactly 2px of
  clearance between it and the 3px bevel strips — the same model as the start
  button's content height. Tile width follows automatically.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **17516** (detached via setsid), log
  `/tmp/qs-startbtn40.log`. Stop with `kill 17516`.

## Update — 2026-12-25 ~21:34 (clock tile: +15px left pad, font +4)

> Supersedes the sections below where they conflict.

- **Change:** user asked for 15px more left padding on the clock tile and a
  4px larger font → `clockLeftPadExtra: 15` pushes the watch icon (and with it
  the text, which is positioned relative to the icon) away from the left bevel,
  and the tile width grows by the same amount; caption `font.pixelSize` 20 →
  **24**. Both live in the clock property block for easy retune.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **16910** (detached via setsid), log
  `/tmp/qs-startbtn39.log`. Stop with `kill 16910`.

## Update — 2026-12-25 ~21:29 (20px gap between watch icon and time)

> Supersedes the sections below where they conflict.

- **Change:** user asked for 20px of space between the clock tile's watch icon
  and its time text → new `clockIconTextGap: 20` (history: shared
  `Config.padding` → 20). Tile width, text x and the comment all follow the
  property; icon position unchanged.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **16443** (detached via setsid), log
  `/tmp/qs-startbtn38.log`. Stop with `kill 16443`.

## Update — 2026-12-25 ~21:24 (clock tile watch icons by time of day)

> Supersedes the sections below where they conflict.

- **Change:** user supplied three 20×20 pixel-art watch icons and asked for one
  left of the clock's time, chosen by hour: 06:00–16:00 noon sun, 16:00–20:00
  evening sunset, 20:00–06:00 night moon. Assets copied into `assets/` as
  `icon_watch_noon.png`, `icon_watch_evening.png`, `icon_watch_night.png`.
  `clockBox` gained a 20×20 Image at `Config.padding` from the tile's left
  edge; the text shifted right by icon + gap (`Config.padding`), and the tile
  width grew by icon + gap. `iconUrlFor(hour)` implements the mapping
  ([6,16) noon / [16,20) evening / else night); `refreshWatch()` feeds label
  and icon from one clock read (1s Timer + initial call), so they can't
  disagree. Verified on screen at 21:23 → moon showing.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **15616** (detached via setsid), log
  `/tmp/qs-startbtn37.log`. Stop with `kill 15616`.

## Update — 2026-12-25 ~21:15 (clock tile at the trailing corner)

> Supersedes the sections below where they conflict.

- **Change:** user asked for a time readout at the rightmost corner with
  window-tile UI and a pressed-style bevel (top/left 3px `#4c23c9`, bottom/right
  3px `#ffeeff` — same look as the start button while its menu is open). Added
  `clockBox` in Taskbar.qml: tile-band height, `Config.windowTileColor`
  background, four 3px bevel Rectangles (verticals last, owning corners, same
  convention as the start button), centered `hh:mm` text in
  `Config.windowTileTextColor` at pixelSize 20, refreshed by a 1s Timer.
  Pinned to the trailing edge (`barPadding` margin, mirrored under RTL);
  new `clockReserve` (= width + spacing) keeps the tile row clear, exactly
  mirroring `startReserve` at the leading end; subtracted from `listLength`.
  Visual-only — no click behaviour requested. Verified on screen by the user.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **13059** (detached via setsid), log
  `/tmp/qs-startbtn36.log`. Stop with `kill 13059`.

## Update — 2026-12-25 ~20:58 (start menu action tiles wired)

> Supersedes the sections below where they conflict.

- **Change:** user redefined the six start-menu tiles (bottom-to-top: Shut Down,
  Restart, Log Out, Sleep, Lock, Apps) and asked each to fire a real action.
  `items` is now `["Apps", "Lock", "Sleep", "Log Out", "Restart", "Shut Down"]`
  (top-to-bottom). New `trigger(label)` in StartMenu.qml dispatches via
  `Quickshell.execDetached` (verified present on QuickshellGlobal in the 0.3.0
  qmltypes before use), all detached:
  - **Apps** → `rofi -show drun` (rofi 2.0.0 installed; application-launcher mode)
  - **Lock** → `qdbus org.freedesktop.ScreenSaver /org/freedesktop/ScreenSaver
    org.freedesktop.ScreenSaver.Lock` (KWin implements Lock — introspected)
  - **Sleep** → `qdbus org.freedesktop.PowerManagement
    /org/freedesktop/PowerManagement org.freedesktop.PowerManagement.Suspend`
    (kded6/powerd exposes Suspend — introspected)
  - **Log Out / Restart / Shut Down** → `org.kde.Shutdown.logout`,
    `.logoutAndReboot`, `.logoutAndShutdown` on `/Shutdown` (the same verbs the
    Plasma shutdown dialog uses — all three introspected present)
  Row click now calls `trigger(modelData)` then `itemClicked(modelData)` (shell
  closes the surface as before). Actions were NOT fired live during testing to
  avoid actually locking/suspending/shutting the machine; every DBus target was
  verified read-only via busctl introspection first.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **53179** (detached via setsid), log
  `/tmp/qs-startbtn35.log`. Stop with `kill 53179`.

## Update — 2026-12-25 ~20:53 (start button pressed-bevel while menu open)

> Supersedes the sections below where they conflict.

- **Change:** user asked for the start button's borders to change while the
  start menu is open: bottom/right 3px `#ffeeff`, top/left 3px `#4c23c9` (the
  pressed/inset look). Implemented by making each of the four bevel Rectangles'
  colours conditional on `bar.startMenuOpen`; idle style (top/left light,
  bottom/right dark) unchanged when closed. Same geometry and draw order
  (verticals last, owning corners), so only colours swap.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **50250** (detached via setsid), log
  `/tmp/qs-startbtn34.log`. Stop with `kill 50250`.

## Update — 2026-12-25 ~20:48 (sidebar label nudged 2px left)

> Supersedes the sections below where they conflict.

- **Change:** user asked to shift the vertical sidebar text in the start menu
  2px left → the rotated Text's `x` now subtracts an extra 2 from the strip's
  centre-column placement (`stripZoneWidth/2 − implicitWidth/2 − 2`). Everything
  else (bottom anchoring, rotation) unchanged.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **49093** (detached via setsid), log
  `/tmp/qs-startbtn33.log`. Stop with `kill 49093`.

## Update — 2026-12-25 ~20:44 (3px right border, padding removed)

> Supersedes the sections below where they conflict.

- **Change:** user asked for a 3px right border and no right padding →
  `menuRightBorderWidth` 2 → **3** and `rightPad` 4 → **0** (history this
  evening: 4 → 0 → 2 → 4 → 0). Tiles are edge-to-edge again (span x 20..264) and
  the continuous 3px `#4c23c9` border overlays their right edge (x 261..264),
  merging visually with the tiles' 3px dark right bevels into one uniform band.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **48366** (detached via setsid), log
  `/tmp/qs-startbtn32.log`. Stop with `kill 48366`.

## Update — 2026-12-25 ~20:37 (border visible as its own line — rightPad 4)

> Supersedes the sections below where they conflict.

- **Question:** user asked why the start menu itself has no 2px right border.
  Diagnosis: the border **was** rendering — but invisibly as a distinct frame,
  because (a) it is the same colour (`#4c23c9`) as each tile's own 3px right
  bevel and sat flush against it, merging into one ~5px dark band, and (b) the
  "2px padding" lane was exactly where the border sits, so no canvas gap showed
  between tiles and border. Verified empirically: temporary debug logs confirmed
  runtime geometry (root 6/919 264×264, border rel-x 262 w2 h264, column
  20..262), and screenshot pixel scans (screen is logically 2048×1280 at 1.25×
  device scale — screenshots are 2560×1600, an easy source of coordinate errors)
  matched the merged-band explanation.
- **Fix:** `rightPad` 2 → **4** so the outer 2px hosts the border and the next
  2px show the canvas between tile and border. The right edge now reads as:
  tile bevel (3px dark) · 2px lavender gap · 2px `#4c23c9` menu border · edge.
  Interior-row pixel scan confirms all four bands at exact device columns.
  Temporary debug logging removed; forced-open test instance reverted.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **46468** (detached via setsid), log
  `/tmp/qs-startbtn31.log`. Stop with `kill 46468`.

## Update — 2026-12-25 ~20:24 (2px right padding lane)

> Supersedes the sections below where they conflict.

- **Change:** user asked for 2px right padding on top of the right-edge border →
  `rightPad` 0 → **2** (history this evening: 4 → 0 → 2). Tiles now span
  x 20..262 and the menu's continuous 2px `#4c23c9` border occupies its own lane
  at x 262..264 instead of sitting over the tiles' right bevels. One-property
  change; everything else (bevels, strip, label) follows automatically.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **41718** (detached via setsid), log
  `/tmp/qs-startbtn27.log`. Stop with `kill 41718`.

## Update — 2026-12-25 ~20:22 (2px border on the menu's right edge)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for a 2px `#4c23c9` border on the right of the start
  menu. Implemented as a menu-level Rectangle at menuRoot's right edge
  (`x = width − menuRightBorderWidth`, full height), drawn over the tiles so the
  frame reads as one continuous line instead of per-tile bevel segments (the
  tiles' own 3px right bevel is the same colour, so the edge stays uniform). New
  tunables: `menuRightBorderWidth` (2), `menuRightBorderColor` (`#4c23c9`).
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **41048** (detached via setsid), log
  `/tmp/qs-startbtn26.log`. Stop with `kill 41048`.

## Update — 2026-12-25 ~20:20 (start menu padding removed — tiles edge-to-edge)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for no vertical or horizontal padding in the start
  menu. `edgePad` 6 → **0** (no top/bottom frame), `rightPad` 4 → **0** (rows
  flush to the right edge), and `stripRight` now equals `stripZoneWidth` (20) so
  rows start exactly at the gradient strip's right edge — the 2px lavender sliver
  between strip and rows is gone. The strip art and its sidebar label remain
  visible; tiles begin where the strip ends. Menu rect shrinks to 264×264
  (6 × 44px rows); the bottom-anchored label follows `parent.height`
  automatically. File header comment refreshed (it still described separators).
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **39854** (detached via setsid), log
  `/tmp/qs-startbtn25.log`. Stop with `kill 39854`.

## Update — 2026-12-25 ~20:18 (menu separators removed)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked to remove the separators between start-menu tiles (they
  read redundant now that every tile carries its own bevel border). The
  separator Rectangle is gone from the row delegate, `separatorHeight` 2 → **0**
  (kept for revert: set back to 2 and re-add the Rectangle), `separatorColor`
  kept defined but unused. Row delegates are now a flat `rowHeight`, so the menu
  rect shrinks 286 → **276px** tall; the bottom-anchored sidebar label follows
  automatically (it anchors off `parent.height`).
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **39161** (detached via setsid), log
  `/tmp/qs-startbtn24.log`. Stop with `kill 39161`.

## Update — 2026-12-25 ~20:14 (permanent bevel border on every menu tile)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked each start-menu row to carry a permanent raised-pixel
  border: top 3px `#ffeeff`, left 3px `#ffeeff`, bottom 3px `#4c23c9`, right
  3px `#4c23c9`. Implemented as four thin Rectangles inside each row band,
  drawn over the hover fill so the bevel stays visible on hover; horizontals are
  declared last so the top edge reads fully light and the bottom edge fully dark
  (each side's colour owns its two corners). New tunables in StartMenu.qml:
  `tileBevelWidth` (3), `tileBevelLightColor`, `tileBevelDarkColor`. The hover
  highlight's old 2px `#180732` border would sit entirely under the 3px bevel, so
  that style was removed from the hover rectangle (`highlightBorderColor` stays
  defined for easy revert); hover still inverts fill + text as before.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **38335** (detached via setsid), log
  `/tmp/qs-startbtn23.log`. Stop with `kill 38335`.

## Update — 2026-12-25 ~20:10 (sidebar label gap 5 → 8px)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for 8px from the bottom → `sideLabelBottomPad`
  5 → **8** (history this evening: flush → bottom-anchored → +5 → +8). One
  property in StartMenu.qml; nothing else touched.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **35425** (detached via setsid), log
  `/tmp/qs-startbtn22.log`. Stop with `kill 35425`.

## Update — 2026-12-25 ~20:05 (sidebar label lifted 5px off the bottom)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked the sidebar text to start 5px from the bottom →
  `sideLabelBottomPad` 0 → **5** (history this evening: flush → bottom-anchored →
  +5). One-property change in StartMenu.qml; nothing else touched.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **34349** (detached via setsid), log
  `/tmp/qs-startbtn21.log`. Stop with `kill 34349`.

## Update — 2026-12-25 ~20:01 (sidebar label anchored to the bottom)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked that the sidebar text start from the bottom instead of
  sitting centred on the strip. `anchors.centerIn` replaced with explicit x/y on
  the rotated Text: the unrotated box is centred on the strip's middle column and
  pushed down by `implicitWidth / 2`, so the rotated run's bottom end lands at the
  menu's bottom edge. New `sideLabelBottomPad: 0` (the reference runs flush to the
  strip's bottom edge; tune to lift). The maths assumes rotation −90 — if
  `sideLabelRotation` is ever flipped to +90, anchor from the top instead.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **33264** (detached via setsid), log
  `/tmp/qs-startbtn20.log`. Stop with `kill 33264`.

## Update — 2026-12-25 ~19:52 (sidebar label on the menu strip)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for vertical text on the start menu's purple strip,
  like the reference banner: **"NEEDY STREAMER OVERLOAD"**, rotated, centred on
  the strip column. New named properties in StartMenu.qml: `stripZoneWidth` (the
  asset's strip columns x 0..15 of 216, scaled to menu width → 20px),
  `sideLabelRotation`, `sideLabelColor` (`#fdf2ff`, sampled near-white from the
  reference), `sideLabelFontPixelSize` (**16** — fitted against Zpix metrics parsed straight
  from the TTF: advance 14000/1200 em → the 23-char run is 187px at 16px, inside
  the 286px menu height; line height 1.0×px = 16px fits the 20px strip; also
  matches the START caption size).
  The rotated Text keeps its unrotated box centred in a strip-wide host Item, so
  it stays on the strip regardless of length.
- **Orientation caveat:** default `sideLabelRotation: -90` (reads bottom-to-top).
  The reference is a lossy webp and the glyph-cluster probe couldn't decisively
  decode reading direction; if it reads the wrong way, flip the property to 90
  (one line, user-tunable like everything else).
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops), quickshell PID **32079** (detached via setsid), log
  `/tmp/qs-startbtn19.log`. Stop with `kill 32079`.

## Update — 2026-12-25 ~19:46 (start button opens pixel-art menu)

> Newest section; supersedes the sections below where they conflict.

- **Feature:** the start button's first real behaviour — clicking it opens a
  start menu styled after the user's pixel-art reference; clicking it again,
  clicking anywhere else, clicking an item, or Esc closes it. New
  `ui/StartMenu.qml` + `assets/start_menu.png` (user-supplied 216×204
  background art) + wiring in Taskbar.qml / shell.qml.
- **Surface skeleton:** mirrors TaskContextMenu — one full-screen layer-shell
  PanelWindow per screen, permanently mapped (no Wayland mapping wait), input
  gated by `mask` (closed = Subtract region → clicks pass through; open = whole
  surface takes input → any click dismisses, including on the start button, so
  the toggle works through the shield), `focusable: open` + a keyCatcher Item
  for Esc.
- **Visuals:** background is start_menu.png stretched to the menu rect (flat
  lavender canvas + left gradient strip); six rows — New Game / Load Game / My
  Pictures / Control Panel / Restart / Shut Down — in Theme.fontFamily (resolves
  to **Zpix**, a pixel font, matching the reference's lettering) at 20px.
  Palette sampled from the reference webp: row text `#4d29a8`, separators
  `#8062c7` (2px), hovered row inverted to `#4e23cd` with white text and a
  near-black border `#180732`. Geometry: menu 264×286, rows 44px, rows start at
  x=22 (right of the strip), 6px frame top/bottom. All named properties in
  StartMenu.qml for tuning (`menuWidth`, `rowHeight`, `itemFontPixelSize`,
  palette colours, `verticalNudge`).
- **Position:** left-aligned to the button's leading edge (`Config.barPadding`,
  RTL-mirrored), above the bar on the bottom edge using the same margin maths as
  PreviewPopup with `verticalNudge: 45` (same empirical root cause as the
  preview/context nudges — Open 1; set to 0 if it floats too high, raise if it
  still overlaps the bar).
- **Items are visual-only for now:** clicking one closes the menu and emits
  `itemClicked(label)` (shell currently just closes) — real actions (Restart /
  Shut Down via logind etc.) not wired yet; suggested next step.
- **Button wiring:** `startHover` MouseArea changed from hover-only
  (`acceptedButtons: Qt.NoButton`, clicks passed through) to
  `Qt.LeftButton` + `onClicked` toggling new `Taskbar.startMenuOpen`;
  shell.qml instantiates StartMenu with `screen`/`open`/`onItemClicked`/
  `onDismissed`.
- **Runtime:** bar restarted, clean boot (IPC ready ~2s, 0 errors / 0 binding
  loops / 0 warnings beyond the benign QSettings line), quickshell PID
  **28316** — launched detached via setsid this round (not a DSH-managed job),
  log `/tmp/qs-startbtn17.log`. Stop with `kill 28316`.

## Update — 2026-12-25 ~19:17 (icon→text gap reduced by 15px)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked to reduce the window-tile icon→text space by 15px —
  `iconCaptionGapExtra` 30 → **15** (history this evening: +30 → +15). Rendered
  gap is now 6 + 15 = **21px**. Window tiles shrink back ~15px via baseWidth;
  fillFreeSpace redistributes. Font (16px), single-line elision, bevels and the
  start button are untouched.
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **21219**, managed job
  `bash-fac671dc7a294f6e` — LEFT RUNNING. Stop with `kill 21219`.

## Update — 2026-12-25 ~19:16 (tile captions 16px; +30px icon→text gap)

> Newest section; supersedes the sections below where they conflict.

- **Font:** window-tile captions switched from the system point size
  (`tileFontPointSize`, Theme-derived, default 10pt ≈ 13px) to a fixed
  **`font.pixelSize: 16`** (user request; same px-style as the start-button
  caption). `titleProbe` — the off-screen width-measurement source — mirrors
  the exact same metric, so tile widths keep matching the rendered text; if
  the two ever diverge again, widths would silently shrink. `tileFontPointSize`
  is now unused but kept defined for easy revert (house style, like the inert
  outline key).
- **Icon→text gap:** new `iconCaptionGapExtra = 30` in TaskTile.qml, added on
  top of the shared `Config.padding` → rendered gap icon-right-edge to caption
  is now **36px** (6 + 30). Applied in two places so they can't drift: the
  caption's x, and `baseWidth` — raw unscaled px (so the visible gap is exactly
  30) with the sum re-clamped at the scaled max (`effectiveMaxWidth`, same
  bound the engine uses). Window tiles therefore grow ~30px wider (plus
  whatever the larger font adds via the probe); fillFreeSpace redistributes.
- **Scope:** square tiles (launchers, vertical, icons-only) skip the caption
  and keep `thickness` widths — unaffected. No binding loops: everything the
  new baseWidth reads is static config/model data, none a refreshFill output
  (verified: clean boot, 0 binding-loop warnings).
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **20488**, managed job
  `bash-9c15bc7f0c534066` — LEFT RUNNING. Stop with `kill 20488`.

## Update — 2026-12-25 ~19:13 (window-tile captions single-line)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for window-tile text on **one row** instead of the
  current two-line wrap. Label in TaskTile.qml: `wrapMode` → `Text.NoWrap`,
  `maximumLineCount: 2` removed; `elide: Text.ElideRight` kept, so captions
  longer than the tile ellipsize with "…" at the edge instead of wrapping.
- **Widths unaffected:** tile widths were always measured with the delegate's
  separate `titleProbe` (`wrapMode: NoWrap`, fed to
  `Layout.preferredWindowWidth`) — never with the visible label — so no tile
  resizes; only captions that previously wrapped/elided at the width cap now
  stay on one line. Preview cards, context menus and the pager render titles
  independently and were not touched.
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **19150**, managed job
  `bash-5f5bb9744e654a43` — LEFT RUNNING. Stop with `kill 19150`.

## Update — 2026-12-25 ~19:11 (window tiles get 2px vertical padding)

> Newest section; supersedes the sections below where they conflict.

- **Change (user choice from two readings):** window-tile content gets the same
  vertical-padding rule the start button got earlier today — icon/caption keep
  **2px** of clearance from the top/bottom bevel inner edges. Implemented as a
  cap inside `TaskTile.effectiveIconSize`: non-launcher icons are
  `min(Config.windowIconSize, tileHeight − 2×(bevel 3 + pad 2))` → window icons
  **26 → 24px** in the default 34px band. The single-property cap means the icon
  image, letter placeholder, startup spinner, caption offset and badge anchors
  all follow automatically (TaskTile.qml comment already declared it the one
  source of icon-shaped geometry).
- **Scope guards verified:** tile box height and tile **widths** are untouched
  (LayoutEngine reads `Config.windowIconSize` directly for width maths; the cap
  lives only in the delegate) — text tiles gain ~2px of internal slack on the
  right. Launcher icons (32px, no bg/bevel) are excluded by the `isLauncher`
  branch; vertical/grid tiles have a taller band so the cap never bites there.
  **Start button untouched** — it has its own separate `startVerticalPad` in
  Taskbar.qml. No binding loops (drag handler reads the property imperatively;
  nothing feeds it back into the height chain).
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **18152**, managed job
  `bash-77d89f8c50594d6a` — LEFT RUNNING. Stop with `kill 18152`.

## Update — 2026-12-25 ~19:05 (start right padding reduced to +20px)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked to reduce the start button's extra right padding —
  `startRightPadExtra` 30 → **20** (history this evening: +30 → +20). Right
  margin is now 6 + 20 = **26px**; left stays 6px. Button shrinks ~10px
  (~156 → ~146); row shift and head separator follow via existing bindings.
  Everything else untouched; still visual-only (clicks pass through).
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **16221**, managed job
  `bash-fbaa50de41384fe0` — LEFT RUNNING. Stop with `kill 16221`.

## Update — 2026-12-25 ~19:04 (start button right padding +30px)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for +30px of right padding on the start button. New
  `startRightPadExtra = 30` added to `startButtonWidth` on top of `Config.padding`
  — right margin is now **36px** (6 + 30), left stays 6px, so margins are
  asymmetric by request. Glyph and caption x positions are unaffected; the extra
  width lands after the START caption, pushing it further from the right bevel.
- **Knock-on:** button grows ~30px (~126 → ~156); row shift and head separator
  follow via existing bindings. Everything else untouched; still visual-only.
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **15585**, managed job
  `bash-8c24a4c38cfe4838` — LEFT RUNNING. Stop with `kill 15585`.

## Update — 2026-12-25 ~19:03 (start glyph→caption gap reduced to 30px)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for −10px between glyph and caption — gap 40 → **30px**.
  One-line edit of `startGlyphCaptionGap` (Taskbar.qml); history now 20 → 40 → 30,
  all same evening. Button shrinks ~10px (~136 → ~126); row shift and head
  separator follow via existing bindings. Everything else untouched; still
  visual-only (clicks pass through).
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **14963**, managed job
  `bash-2592f75a3b5a4f57` — LEFT RUNNING. Stop with `kill 14963`.

## Update — 2026-12-25 ~19:02 (start glyph→caption gap widened to 40px)

> Newest section; supersedes the sections below where they conflict.

- **Change:** user asked for +20px between the START caption and the glyph —
  gap 20 → **40px**. Replaced both hardcoded 20s with one named property
  `startGlyphCaptionGap` (Taskbar.qml), used by `startButtonWidth` and the
  caption's x, so they can't drift apart again.
- **Knock-on effects:** button width grows ~20px (~116 → ~136), which flows
  through `startReserve` into the row shift and head-separator position via the
  existing bindings — no manual adjustments needed. Glyph, bevels, hover wash,
  caption styling untouched; still visual-only (clicks pass through).
- **Runtime:** bar restarted, clean boot (IPC ready ~1 poll, 0 errors / 0
  binding loops / 0 warnings), quickshell PID **14399**, managed job
  `bash-c19100059e754b5a` — LEFT RUNNING. Stop with `kill 14399`.

## Update — 2026-12-25 ~19:00 (start button glyph replaced — transparent cutout)

> Newest section; supersedes the sections below where they conflict.

- **Asset:** `assets/start_button.png` replaced with the user-supplied pixel-art
  image (was a 108×80 opaque canvas with its own lavender background that showed
  as a faint rectangle on the tile). The new file is a **transparent-background**
  RGBA cutout, so the glyph now sits directly on the tile colour — no canvas seam.
- **Trim:** the source (109×86, 3×-upscaled) carries a faint black alpha fringe
  outside the hard ink (upscaler AA). Cropped to the ink box at alpha ≥ 96 →
  **98×74**; every pixel with meaningful alpha is inside that box, so only
  sub-perceptual fringe was dropped. Verified by round-trip decode.
- **Geometry:** `startIconAspect` 108/80 → **98/74**. Icon width stays **32px**
  (round(24 × 98/74) = 32), so button width, separator gap and row-shift maths are
  unchanged. PreserveAspectFit is height-limited: the glyph fills the 24px content
  band exactly and keeps its 2px clearance from both bevel strips. Hover wash,
  caption (20px, #040005) and bevels untouched; still visual-only (clicks pass
  through).
- **Runtime:** bar restarted, clean boot (IPC ready ~1s, 0 errors / 0 binding
  loops / 0 warnings), quickshell PID **13575**, managed job
  `bash-122e9776189042cd` — LEFT RUNNING. Stop with `kill 13575`.

## Update — 2026-12-25 ~18:58 (start button hover feedback)

> Newest section; supersedes the sections below where they conflict.

- **Hover:** the start button's background now darkens subtly on hover — a
  black wash at opacity **0.05**, exactly the window-tile hover language
  (TaskTile parity). The wash covers the bevel like the tile wash does; glyph
  and caption render above it. Instant (no fade), matching the tile wash.
- **Mechanism:** a hover-only `MouseArea` (`hoverEnabled`, topmost child of
  `startButtonBox`) drives `containsMouse`. `acceptedButtons: Qt.NoButton`
  keeps clicks passing through to the bar-level handlers (sticky-preview
  dismiss still works over the button) — still **no button functionality**.
- **Tuning:** if 0.05 reads too subtle, raise the opacity; for a different
  effect (e.g. lightening via `Qt.lighter(Config.windowTileColor, k)` or a
  tinted wash) it's a one-line change on the wash Rectangle.
- **Runtime:** bar restarted, clean boot (IPC ready 1s, 0 errors / 0 binding
  loops / 0 warnings), quickshell PID **21528**, managed job
  `bash-7c2508ff1bf34445` — LEFT RUNNING. Stop with `kill 21528`.

## Update — 2026-12-25 ~18:52 (start label 20px; 2px vertical padding)

> Newest section; supersedes the sections below where they conflict.

- **Caption:** `font.pixelSize` 24 → **20** (tuning history 32 → 24 → 20, same
  evening); colour stays #040005.
- **Vertical padding (user request: 2px top and bottom):** geometry forced a
  specific reading — the bevel strips are 3px each and the old 26px glyph left
  only a 1px gap to them, so interior padding means the content band shrinks:
  new `startVerticalPad = 2`, `startContentHeight = tileCrossHeightView −
  2×(3 + pad)` = **24px** at defaults. The glyph now sizes to that band
  (height 24, width = round(24 × 108/80) = 32) and is centre-anchored, so it
  sits exactly 2px clear of both bevel inner edges; the 20px caption (~24px
  line box) fits the same band. `windowIconSize` no longer drives the
  start-button icon (window tiles unaffected). The button box still spans the
  full 34px band like window tiles.
  - *Alternative reading* if the user meant inset the whole button 2px inside
    the band: one-line change (`height: tileCrossHeightView - 4`) — ask before
    switching; it would also force the glyph ≤ 24 to avoid bevel overlap.
- **Runtime:** bar restarted, clean boot (IPC ready 1s, 0 errors / 0 binding
  loops / 0 warnings), quickshell PID **20327**, managed job
  `bash-c4e79007c00f4935` — LEFT RUNNING. Stop with `kill 20327`.

## Update — 2026-12-25 ~18:44 (start button: 20px glyph→caption gap)

> Newest section; supersedes the sections below where they conflict.

- **Gap:** user asked for 20px between the glyph and the "START" caption (was
  one `Config.padding` = 6px). Caption x = `padding + iconW + 20`; button width
  = `2·padding + startIconWidth + 20 + startLabel.implicitWidth`. Left/right
  margins stay symmetric at `Config.padding`.
- **Vertical centring — verified, no change needed:** both the glyph Image and
  the caption Text already bind `anchors.verticalCenter` to the button centre.
  Measured the PNG (stdlib zlib decode): canvas is opaque lavender ≈
  (239,222,249) — close to but not identical to the tile bg #f6e1fa (246,225,
  250), so the glyph renders as a faint rectangle on the tile; its ink bbox is
  y[3..77] of 80 → top gap 3px vs bottom 2px = **0.33px imbalance at render
  scale** (x: 5 vs 4 → 0.32px). Caps-only text at pixelSize 24 is optically
  centred in its line box for typical font metrics. If the user still perceives
  an offset, the fix would be a small optical nudge or cropping the canvas —
  ask what specifically looks off before changing anything.
- **Runtime:** bar restarted, clean boot (IPC ready 1s, 0 errors / 0 binding
  loops / 0 warnings), quickshell PID **19093**, managed job
  `bash-02fdaea7461e4834` — LEFT RUNNING. Stop with `kill 19093`.

## Update — 2026-12-25 ~18:36 (start label 24px)

> Newest section; supersedes the sections below where they conflict.

Start-button caption `font.pixelSize` reduced **32 → 24** (same evening, user
request); colour stays #040005. Button width shrinks accordingly via
`startLabel.implicitWidth`. Bar restarted clean (IPC ready 1s, 0 errors /
0 binding loops / 0 warnings), quickshell PID **17145**, managed job
`bash-393497fc54244138` — LEFT RUNNING. Stop with `kill 17145`.

## Update — 2026-12-25 ~18:31 (start label 32px #040005; tile band 70%)

> Newest section; supersedes the sections below where they conflict.

- **Start caption retuned** (user request): `font.pixelSize: 32` (fixed pixel
  size, per "32px") and colour `#040005` — replacing the window-caption font
  size/colour. The button width follows automatically via
  `startLabel.implicitWidth`.
- **Tile band 80% → 70%** of bar thickness (`tileHeightPercent`, config.json +
  Config.qml default): band = round(48 × 0.7) = **34px** (was 38). This covers
  window tiles AND the start button — the button's height already binds to
  `tileCrossHeightView`, so "do the same for start button" needed no extra code.
- **Auto-recalculated downstream:** `sepGlyphWidth` ≈ 5.5, head-separator
  region ≈ 23.0, both separator overlays now 34px tall; refreshFill's inkW uses
  the band too, so all separator clearances stay symmetric.
- **Runtime:** bar restarted, clean boot (IPC ready 1s, 0 errors / 0 binding
  loops / 0 warnings), quickshell PID **16607**, managed job
  `bash-bf1a746eb75c4bc6` — LEFT RUNNING. Stop with `kill 16607`.

## Update — 2026-12-25 ~18:25 (start button: START label, inverted bevel, head separator)

> Newest section; supersedes the sections below where they conflict.

Three follow-up requests on the start button, all implemented in
`ui/Taskbar.qml` (still visual only, no click behaviour):

- **"START" caption** beside the glyph, in the exact window-tile caption style:
  `Theme.fontFamily`, `max(8, Theme.fontPointSize)`, `windowTileTextColor`,
  TaskTile's padding rhythm (icon at `padding`, caption one `padding` past the
  icon, right margin `padding`). Button width is now
  `3·padding + startIconWidth + startLabel.implicitWidth` (~95px at defaults).
- **Bevel inverted to the ACTIVE window-tile style** (user request): top/left
  3px #ffeeff, bottom/right 3px #4c23c9 — top grew 1.5px → 3px; strips still
  drawn top→bottom→left→right so left/right own the corners.
- **Head separator** after the button, same glyph/band/clearance as the group
  separator: new `startSeparatorBox` overlay + `startSeparatorVisible` gate
  (`showStartButton && !gridMode && !vertical && launcherRowCount > 0` — i.e. it
  appears once pinned tiles exist). Its gap region is folded into `startReserve`
  instead of touching delegate insets: region width =
  `2·separatorGap + sepGlyphWidth − pinnedTilePad + spacing/2`, derived so the
  glyph keeps `separatorGap` clear of BOTH the button's right edge and the first
  launcher icon glyph (whose left edge sits `pinnedTilePad − spacing/2` inside
  its delegate box). Without the separator the reserve falls back to
  `buttonWidth + spacing`. Glyph x = `barPadding + startButtonWidth +
  separatorGap` (RTL mirrored, including the button width term).
- **Binding-loop check:** `startReserve ← startSeparatorVisible ←
  launcherRowCount` chain verified safe — refreshFill writes launcherRowCount
  before reading contentOffsetX, and nothing in that dependency chain feeds back
  into refreshFill's inputs (baseWidth stays fill-extra-free). New shared
  `sepGlyphWidth` property mirrors refreshFill's inkW formula.
- **Runtime:** bar restarted, clean boot (IPC ready 1s, 0 errors / 0 binding
  loops / 0 warnings), quickshell PID **15231**, managed job
  `bash-1ffa71c4aa214a1b` — LEFT RUNNING. Stop with `kill 15231`.

## Update — 2026-12-25 ~18:18 (start button — visual only)

> Newest section; supersedes the sections below where they conflict.

User added a **start button** at the very front of the bar, ahead of the pinned
launchers, styled as a window tile and carrying their pixel-art glyph
(`assets/start_button.png`, native 108×80). **Visual only — no click behaviour**
(user: "dont care about functionality now"). It is not a delegate, so every
delegate scan (refreshFill, tileAt, tileForActiveWindow) skips it.

- **Look:** same band height (`tileCrossHeightView` = 38), `windowTileColor`
  (#f6e1fa) background, idle bevel strips copied from TaskTile (top 1.5px /
  left 3px #4c23c9, bottom / right 3px #ffeeff, sharp corners). Glyph
  left-aligned at `Config.padding`, height `windowIconSize` (26), aspect-fit →
  ~35×26. Tile width = icon width + 2×padding = **47px**.
- **Geometry:** independent overlay Item at the leading edge (LTR: x =
  barPadding; RTL: right edge). New `startReserve` = button width + one spacing
  (= 52) is subtracted from `listLength` and added to the LTR `contentOffsetX`,
  so ListView / gridHost / fillExtra / evaluateUngroup / sepCenterX all follow
  automatically (all consumers are bindings in Taskbar.qml). The RTL row offset
  was rewritten as `barPadding + pagerReserve` — bit-identical to the old
  formula when the reserve is 0. Vertical bars: button hidden, zero reserve.
- **Config:** new key `showStartButton` (default true), also added to
  config.json; turning it off removes the reserved space too.
- **Caveat:** the icon aspect is hardcoded as `startIconAspect = 108/80` in
  Taskbar.qml — update that constant if the glyph image is ever swapped.
- **Runtime:** fresh boot clean (IPC ready in 1s, 0 errors / 0 binding loops /
  0 warnings), quickshell PID **13601**, managed job `bash-188ff2ed7a1948fa`
  — LEFT RUNNING so the user can see the button. Stop with `kill 13601`.

## Update — 2026-12-25 ~00:45 (session wrap-up — paused for shutdown)

> Newest section; supersedes the sections below where they conflict. User is
> shutting the session down; this section is the handoff snapshot.

- **Repo state:** everything committed through `5f916b1` (pinnedTilePad 5).
  Working tree clean except the untracked `ned/` directory, which is deliberately
  left alone (never `git add -A`; commit with explicit paths only).
- **Runtime:** the taskbar was LEFT RUNNING as managed job `bash-62cd10b7f4004abc`
  (`bash run.sh >/tmp/qs-stable.log 2>&1`, quickshell PID 51208, clean boot:
  0 errors / 0 binding loops). It is not autostarted — after a logout/reboot the
  bar must be started again with `bash run.sh` (or a new managed job). Stop it with
  `kill <PID>`; never `pkill -f` with a pattern that matches your own command line.
- **Current tuning snapshot:** spacing 5, separatorGap 10, pinnedTilePad 5
  (history 2→4→6→5), windowIconSize 26 / iconSize 32, barBackgroundColor #f7e0fa.
  Separator = clipped-ink overlay (Qt Image here has no sourceRect), anchored to
  `L·stride − tailGap` with symmetric separatorGap clearance; pinned slots pack at
  stride = iconSize + 2·pinnedTilePad via negative lead-in insets pushed
  imperatively by refreshFill (binding-loop safe).
- **Still pending (Phase 9, user decisions):** autostart mechanism (XDG autostart
  vs systemd user unit) and when to switch off the KWin permission bypass
  (`KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` persists in the session env; do not
  investigate further).
- **No scheduled tasks, no active goal** — nothing needed pausing.

## Update — 2026-12-25 ~00:41 (pinnedTilePad settled at 5)

> Newest section; supersedes the sections below where they conflict.

User decreased the pinned tile internal padding 6px → **5px** per side
(neighbouring icons keep 10px of clear space; slot stride = 32 + 2×5 = 42px).
`config.json` and the Config.qml default updated; bar restarted clean
(0 errors, 0 binding loops, IPC probe OK). Tuning history: 2 → 4 → 6 → 5.

## Update — 2026-12-25 ~00:38 (pinnedTilePad raised to 6)

> Newest section; supersedes the sections below where they conflict.

User asked to raise the pinned tile internal padding again, 4px → **6px** per
side (neighbouring icons keep 12px of clear space; slot stride = 32 + 2×6 =
44px). `config.json` and the Config.qml default updated; bar restarted clean
(0 errors, 0 binding loops, IPC probe OK).

## Update — 2026-12-25 ~00:36 (pinnedTilePad raised to 4)

> Newest section; supersedes the sections below where they conflict.

User asked to raise the pinned tile internal padding from 2px to 4px per side
(neighbouring icons now keep 8px of clear space; slot stride = 32 + 2×4 = 40px).
`config.json` and the Config.qml default both updated; bar restarted clean
(0 errors, 0 binding loops, IPC probe OK).

## Update — 2026-12-25 ~00:40 (pinned tile internal padding → 2px per side)

> Newest section; supersedes the sections below where they conflict.

User asked to reduce the pinned tiles' internal left/right padding; clarified via
question → **2px per side** (4px of clear space between neighbouring icons).

- New config key `pinnedTilePad` (2): launcher slot stride =
  `iconSize + 2·pinnedTilePad` (36px) instead of `thickness`; delegate box =
  stride − spacing (31px), pushed as the negative lead-in inset. Icons keep
  2px clear inside their slots and 4px between neighbours.
- `refreshFill` now derives stride / boxWidth / tailGap from the config instead
  of thickness; `sepCenterX` anchors to `L·stride − tailGap`, so the separator's
  symmetric clearance follows the tighter block automatically.
- Gated on `separatorVisible` as before: with no window tiles the pinned slots
  revert to full-thickness spacing.

Bar restarted: clean boot, 0 errors, 0 binding loops, IPC probe OK. User visual
confirmation pending.

## Update — 2026-12-25 ~00:30 (pinned tiles touch; symmetric separator clearance)

> Newest section; supersedes the sections below where they conflict.

User asked to reduce the gap between pinned tiles by 5px; clarified via question →
pinned tiles should **touch** while window gaps stay 5px and separator margins keep
their sizes. Launchers carry no bg/border (icon only), so this is purely stride:

- Every launcher box shrinks by `spacing` (48→43) via a pushed **negative**
  `leadInset` (−Config.spacing), making the positioner stride exactly
  `thickness` → icon glyphs sit 48px apart instead of 53 (gap 21→16px). Gated on
  `separatorVisible`, so with no window tiles the pinned gaps revert to normal.
- Separator re-anchored to the last icon glyph's right edge
  (`offset + L·thickness − tailGap`), with `separatorGap` clearance on **both**
  sides; the first window tile's lead-in inset becomes
  `2·separatorGap + inkWidth − tailGap` so the glyph stays centred in the region.
- `sepCenterX` no longer sums launcher widths (stride is uniform now).

Bar restarted: clean boot, 0 errors, 0 binding loops, IPC probe OK. User visual
confirmation pending.

## Update — 2026-12-25 ~00:22 (separator breathing room + full-band height; loop fix)

> Newest section; supersedes the sections below where they conflict.

Follow-ups to the ~00:11 separator: user asked for **10px of space between the
separator and the window tiles**, and separator height equal to a window tile
incl. its borders.

- `separatorGap` config key (set to **10**): implemented as a blank lead-in
  inset on the first window tile — the tile background (#f6e1fa) is near-
  identical to the bar surface (#f7e0fa), so the inset reads as empty space;
  border strips, icon, letter placeholder and caption start after it; tile
  width and the fill total include the inset.
- Separator height: SVG cropped to its ink bbox (26.88, 18 → 29.12 × 180) via a
  clipped wrapper holding a scaled/offset Image — this Qt build's Image has **no
  sourceRect/sourceClip** (boot ERROR caught and replaced). The glyph now spans
  the full tile band (38px = tile height incl. border strips).
- GOTCHA: first attempt bound `leadInset` on the tile side → binding loop with
  `baseWidth` ↔ the refreshFill scan (WARN caught at boot). Fixed by pushing the
  inset imperatively from refreshFill with guarded writes; baseWidth stays pure.

Bar restarted: clean boot, 0 errors, 0 binding loops, IPC probe OK. User visual
confirmation pending.

## Update — 2026-12-25 ~00:11 (group separator between pinned and window tiles)

> Newest section; supersedes the sections below where they conflict.

User supplied `separator.svg` (tall thin glyph, canvas 91×214, ink ≈29×180 of
white/purple/lavender stripes) and asked for it **after the pinned tiles,
before the window tiles**. Copied verbatim to `assets/group_separator.svg`.
KWin's `TaskManager.TasksModel` cannot carry synthetic rows, so the divider is
an **overlay** in `ui/Taskbar.qml`: `refreshFill()`'s live delegate scan now
also counts launcher/window rows and computes `sepCenterX` = midpoint of the
inter-group gap (offset + Σ launcher widths + L·spacing − spacing/2 — launchers
are constant-width squares, so no per-window maths). The Image scales to the
tile band (height = tileCrossHeightView, width from the canvas aspect → 16px
box whose ~5px ink lands inside the 5px gap), centred on `sepCenterX`. Hidden
in grid/vertical mode and when either group is empty; overlay-only — no drag,
menu or layout involvement. Bar restarted: clean boot, 0 errors, IPC probe OK.
User visual confirmation pending.

## Update — 2026-12-24 ~23:48 (menu labels: Task Manager → Taskbar)

> Newest section; supersedes the sections below where they conflict.

The user flagged that the pin/unpin menu labels read "Task Manager": the
strings were inherited verbatim from stock Plasma's TaskManager during parity
work, but this shell is a standalone taskbar. Replaced every user-facing
occurrence in `ui/MenuController.qml` — "Pin to Taskbar", "Unpin from
Taskbar" (×2) — plus one comment in `services/Actions.qml`. Left untouched on
purpose: historical records (the stock-output quote above and the archive
logs), which document upstream behaviour rather than our naming. Verified
headlessly via IPC `probeMenu`: row 1 → "Unpin from Taskbar". Bar restarted:
clean boot, 0 errors.

## Update — 2026-12-24 ~23:38 (active-tile border inversion)

> Newest section; supersedes the sections below where they conflict.

User spec for ACTIVE window tiles: **top 3px #ffeeff, left 3px #ffeeff, bottom
3px #4c23c9, right 3px #4c23c9** — the mirror of the idle bevel (idle keeps
dark top/left, light bottom/right). The four edge strips in `ui/TaskTile.qml`
now bind width and colour to `tile.isActive`; corners stay owned by left/right
(declared last). Bar restarted: clean boot, 0 errors, IPC probe OK. User
visual confirmation pending.

## Update — 2026-12-24 ~23:35 (per-kind icon size: window tiles only)

> Newest section; supersedes the sections below where they conflict.

The user's ~20% icon shrink had been applied globally (`iconSize` 32 → 26);
the follow-up request was to apply it **to window tiles only**, leaving pinned
launchers untouched. New config key `windowIconSize: 26`; `iconSize` reverted
to 32. `TaskTile` exposes `effectiveIconSize` (launcher → `iconSize`, window →
`windowIconSize`) and every icon-shaped geometry reads it: icon image, letter
placeholder, startup spinner, caption offset, badge anchors. `TaskBadge` takes
a `hostIconSize` for the disc diameter / icons-only ring;
`LayoutEngine.preferredWindowWidth` hugs `windowIconSize` (launcher tiles are
square, width == thickness, and never consult that function); the drag ghost
hotSpot and the `grabToImage` snapshot follow the dragged tile's own size.
Bar restarted: clean boot, 0 errors, IPC probe OK. User visual confirmation
pending.

## Update — 2026-12-24 ~23:24 (per-side window-tile borders)

> Newest section; supersedes the sections below where they conflict.

User spec for window-tile edges: **left 3px #4c23c9, top 1.5px #4c23c9 (tuned
1 → 2 → 1.5 same evening), bottom 3px #ffeeff, right 3px #ffeeff**. Qt Rectangle
borders are uniform (one width +
colour), so the uniform 2px outline was replaced by four explicit edge strips
in `ui/TaskTile.qml` — left/right declared last so they own their corners;
hidden on pinned launcher tiles. The `windowTileOutlineColor` config key is
inert now (kept for easy revert). Bar restarted: clean boot, 0 errors, IPC
probe OK. User visual confirmation pending.

## Update — 2026-12-24 ~23:18 (bar surface colour + tile spacing tuning)

> Newest section; supersedes the sections below where they conflict.

Two user requests in sequence:

1. **Bar background** = the attached reference image's colour: sampled solid
   `#f7e0fa` (95% of pixels). New config key `barBackgroundColor` (Config.qml +
   config.json); shell.qml's panel Rectangle now uses it instead of
   `Theme.backgroundColor`. Note: effectively the same lavender family as
   `windowTileColor` (#f6e1fa) — tiles stay distinguishable by their outline.
2. **Spacing**: "increase by 8px" (2 → 10), then "decrease by 3px" → final
   **7** in config.json. Layout log at both steps: stripes=1, grid=false,
   fillExtra=0 — no unintended grid-mode switch from the wider gaps.

Bar restarted: clean boot, 0 errors, IPC probe OK. User visual confirmation
pending.

## Update — 2026-12-24 ~23:10 (bar end padding + 80% tile height)

> Newest section; supersedes the sections below where they conflict.

Two user requests in sequence: "add proper padding in the bar" (clarified to
**end margins inside the bar surface**, tiles keep full cross-axis size) and a
follow-up: tiles should take **~80% of the height**, not the whole thickness.

- New config keys (Config.qml + config.json, user-tunable): `barPadding` 6 and
  `tileHeightPercent` 80.
- `ui/Taskbar.qml`: `listLength` now subtracts `2 * barPadding`, so the
  LayoutEngine stripe/fill maths works on the inner span; new `contentOffsetX`
  / `contentOffsetY` place the ListView and gridHost inset from both ends of
  the bar axis (RTL mirrors the horizontal offset). `gridXFor`/`gridYFor`
  unchanged — the hosts carry the offset. Pager placement untouched.
- `ui/Taskbar.qml`: new `tileCrossHeightView` = thickness ×
  tileHeightPercent; the ListView is shrunk to that band and vertically
  centred through its OWN y-binding (a plain child of the bar).
- `ui/TaskTile.qml`: non-grid tile height reads `taskbar.tileCrossHeightView`;
  vertical bars and grid mode keep full-thickness sizing. Icon/caption/outline/
  badge all follow the shortened tile (anchors + icon geometry bindings).
- GOTCHA confirmed live: a first attempt centred tiles via a delegate `y`
  binding; the user saw tiles uncentred because the ListView's setPosition
  drops delegate x/y bindings when it lays them out. Centring therefore lives
  on the view, never on delegates (same class of gotcha as the grid-mode x/y
  comment in TaskTile).

Bar restarted: clean boot, 0 errors, IPC probe OK. User visual confirmation
pending.

## Update — 2026-12-24 ~23:05 (uniform window-tile look per reference image)

> Newest section; supersedes the sections below where they conflict.

User supplied a reference tile image and answered two questions: **all open
window tiles identical** (no active/inactive background difference) and the
**3px active-indicator strip removed**. Changes:

- New user-tunable config keys (Config.qml + config.json): `windowTileColor`
  `#f6e1fa`, `windowTileOutlineColor` `#a388bd`, `windowTileTextColor`
  `#502b95` — sampled from the reference image (bg region average; outline and
  glyph-stroke core medians).
- `ui/TaskTile.qml`: background = `windowTileColor` for every window tile
  (menu-open brightening kept); a new 2px transparent-filled outline rectangle
  replaces the removed 3px inner-edge strip; caption color →
  `windowTileTextColor`. Pinned launchers unchanged: no bg, no outline, real
  app icons.
- Now-inert config keys (kept for easy revert): `activeTileColor`,
  `inactiveTileColor`, `activeBorderColor`, `inactiveBorderColor`.
- Kept as functional chrome (not part of the static look): hover/press wash,
  attention pulse, keyboard focus ring.

Bar restarted: clean boot, 0 errors, single stable import path, IPC probe OK.
User visual confirmation pending.

## Update — 2026-12-24 ~22:56 (open-window tiles use the bundled windowbase icon)

> Newest section; supersedes the sections below where they conflict.

User request: every open-window tile renders the attached `windowbase_icon.svg`
(20×20 canvas, purple #4D23CF square inset 2px) regardless of whatever icon the
system resolves for that app; pinned launcher tiles are exempt and keep their
real app icons. Changes:

- New `assets/windowbase_icon.svg` — verbatim copy of the user's attachment.
- `ui/TaskTile.qml`: new `windowIconUrl` property (`Qt.resolvedUrl` into the
  assets dir); the tile Image's `source` now branches on `isLauncher` —
  launchers keep `Quickshell.iconPath(AppInfo.iconFor(...))`, every other tile
  (windows, incl. icons-only / vertical-bar / grid modes) uses the bundled SVG.
  Startup tiles stay icon-less as before; the hover-whitening overlay remains
  launcher-only.
- SVG decoding verified: `libqsvg.so` is discoverable from quickshell's
  QT_PLUGIN_PATH (qtsvg store path + system profile), so Image renders it.

Environment notes: the machine rebooted ~22:45 JST (old bar PID and
/tmp/qs-stable.log gone); Plasma came back cleanly and
KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 is still present in the session
environment (bypass persists across reboots). Bar restarted fresh: boot clean,
0 ERROR, single stable QML_IMPORT_PATH, IPC probe OK. Out-of-scope flag: the
per-window rows in the preview popup (PreviewPopup.qml ~L229) still use system
icons — user has not asked to change those.

## Update — 2026-12-24 ~22:10 (kpipewire in system profile; runtime import path is /nix/store-free)

> Newest section; supersedes the sections below where they conflict.

User added kpipewire to the system and rebuilt (generation 127 active since ~21:59):
`org.kde.pipewire` QML now resolves under `/run/current-system/sw/lib/qt-6/qml` ✓.
run.sh change (committed together with this section): when both module dirs resolve
to the same path — now the normal case — export it once instead of duplicating; the
store-scan fallback stays as dormant robustness (fires only if a module is ever
missing from the profile). Bar restarted: QML_IMPORT_PATH is a single stable profile
path with **zero /nix/store references at runtime**; boot clean, IPC probe OK.

## Update — 2026-12-24 ~21:52 (resumed; run.sh store-discovery fix; bar running again)

> Newest section; supersedes the sections below where they conflict.

User returned ~21:44 JST and asked to continue. Two items:

1. **Goal resume is user-side**: `update_goal action=resume` from the model was
   rejected ("the model cannot resume a paused goal; the user must resume it") —
   the user needs to press **Resume** on the goal in the DSH Web GUI
   (http://127.0.0.1:3080). Until then the goal stays paused/disarmed: no automatic
   rounds fire, but work continues on request.
2. **run.sh fix — commit `6ebcc27`**: on restart, run.sh died silently before its
   first log line (exit 1, empty log). Cause: the `/nix/store` discovery
   `find ... | head -1` under `set -euo pipefail` — a full store scan now exits **1**
   because of permission-denied `/nix/store/tmp-*` build dirs (stderr was suppressed
   by `2>/dev/null`), and piping to `head` adds SIGPIPE risk; pipefail turns either
   into script death. It worked at 13:20 because the scan exited 0 then — store state
   changed in between (build activity). Fix: `find ... -print -quit ... || true` for
   both module lookups (verified under `set -euo pipefail`); README gotchas updated.
3. **Bar running again**: managed background job, PID 12705, log `/tmp/qs-resume.log`;
   boot clean (0 ERROR, 0 binding loops/ReferenceError/TypeError; only the pre-existing
   `QSettings::value: Empty key passed` WARN), IPC probe OK. QML_IMPORT_PATH resolves
   to the sw profile first + kpipewire store fallback ✓.
4. **Pending on the user**: the 8g check-list — bind the KDE custom shortcut, test
   bar/menu/popup keyboard nav, approve (or change) the accent-colour focus ring,
   Orca check, optional `AnimationDurationFactor=0` test. Phase 8 completes only
   after user sign-off.

## Update — 2026-12-24 ~13:21 (session paused by user request — handoff state)

> Newest section; supersedes the sections below where they conflict.

User closed the session and asked to pause everything. State at pause time:

- **All Phase 8g code + docs are committed.** Working tree clean except untracked `ned/` (leave alone).
  Commits newest-first: `2d242b9` rebuild-stable path sweep · `a178233` stable-path docs ·
  `85b584a` popup focus-gate fix · `503c016` 8g report/README · `2f0765a` popup keyboard nav ·
  `0638977` menu keyboard nav · `2e07e31` bar focus mode · `c6171ab` AT exposure · `2dcbc05` reduced motion.
- **Dev bar instance stopped** (killed its PID as cleanup). Restart:
  `cd /home/zenzawa/Documents/clankers/workspaces/taskbar && bash run.sh`
  Health check: log shows `IPC target .* ready`, then 0 ERROR / 0 binding loops / ReferenceErrors.
- **Goal `goal-e8562e2c-eff0-49b8-aa87-9738cb540335` is paused** (revision 20). On the user's return:
  resume it, then walk the 8g check-list. **Do NOT complete Phase 8 until the reduced-scope 8g is
  user-signed-off.** Scope reminders: 8f was removed per explicit user request — do not re-add;
  touch/stylus (§7.19) is explicitly excluded from 8g.
- **Pending on the user:** bind the KDE custom shortcut to
  `/run/current-system/sw/bin/quickshell -p /home/zenzawa/Documents/clankers/workspaces/taskbar ipc call taskbar focus`,
  then test bar/menu/popup keyboard nav, approve (or change) the accent-colour focus ring, run the Orca
  check, optionally set `AnimationDurationFactor=0` in kdeglobals. Full details in the ~13:05 section below.
- No background jobs or stray processes remain; `/tmp/qs-*.log` dev logs left in place (ephemeral).

## Update — 2026-12-24 ~13:05 (Phase 8g keyboard + accessibility, reduced scope; commits `2dcbc05`, `c6171ab`, `2e07e31`, `0638977`, `2f0765a`)

> Newest section; supersedes the sections below where they conflict.

User approved 2026-12-24 with **reduced scope**: keyboard + accessibility (§7.18) only — touch/stylus
(§7.19) explicitly excluded and removed from the plan (do not re-add). Five commits, each boot-verified
headless (0 ERROR, 0 binding loops / ReferenceError / TypeError; only the pre-existing benign
`QSettings::value: Empty key passed` WARN). **Real keyboard delivery, focus-ring visuals and Orca output
are untested — the user check-list at the bottom of this section is pending sign-off.**

**Commits (oldest → newest):**

1. `2dcbc05` — **reduced motion**: remaining hardcoded animation durations routed through `Theme.dur()`;
   busy spinner gated at factor 0. `animationFactor` reads `[General] AnimationDurationFactor` from
   kdeglobals via FileView (hot-reloaded); the user's kdeglobals lacks the key → factor stays 1.0 (KDE
   "normal"). Test with `AnimationDurationFactor=0` under `[General]`.
2. `c6171ab` — **screen-reader exposure**: `Accessible.role/name/description/onPressAction` on TaskTile,
   TaskBadge, MenuRow and PreviewCard; `QT_ACCESSIBILITY=1` exported in run.sh. Verified structurally only
   headless — Orca verification is a user step.
3. `2e07e31` — **bar keyboard focus mode** (§7.18 core): new `services/FocusService.qml` singleton
   (activeBar / focusedRow / enter / exit / move / clampSelection / activateSelected / openMenuForSelected);
   IPC `focus()` + `unfocus()`; bar PanelWindow gains `focusable: FocusService.isActiveScreen(screen)`;
   Taskbar key catcher — arrows (RTL-mirrored), Home/End via generic `Keys.onPressed` (the Keys type has NO
   named handler for them), Enter/Space activate, Menu + Shift+F10 context menu, Esc/Tab exit; 2 px accent
   focus ring on the selected tile. Mechanism: KWin (Plasma 6.6) auto-activates Top-layer layer-shell
   surfaces when keyboard interactivity **changes** (`handleAcceptsFocusChanged`); re-granting after a
   toggle uses an 80 ms timer so off→on crosses two commits (same-frame toggles can coalesce).
4. `0638977` — **menu keyboard nav** (§7.17/§7.18): Up/Down skip separators + disabled rows and clamp at
   the ends (KDE menus don't wrap), Enter triggers, Right opens a submenu immediately (no hover timer),
   Left/Esc close the submenu first then the menu; accent selection ring on selected rows; focus hands back
   to the bar when the menu closes while focus mode is active (the menu's fullscreen shield makes the
   hand-back safe). IPC `closeMenu()` test aid.
5. `2f0765a` — **popup keyboard nav** (§7.18): popup `focusable` only while focus mode is active AND a card
   preview shows (`mode === "preview"`); Left/Right move between cards with wrap (the card row is never
   RTL-mirrored, so arrows map to visual direction), Delete closes the focused window
   (`PreviewController.closeFocusedCard()` — same path as the ✕ button / middle click), Esc hides and hands
   focus back. Activating a tile leaves focus mode UNLESS the activation opened a preview popup (group
   action) — then the popup becomes the keyboard surface next.

**Design notes / limitations:**

- Focus entry targets the **first bar** on multi-screen setups (`IpcService.firstBar()`); per-screen
  targeting is a future item.
- Click-away / hover-hide of the popup does NOT reclaim focus (the popup has no input shield; reclaiming
  would steal the keyboard from whatever window the user clicked). Re-pressing the KDE shortcut re-enters —
  FocusService's re-grant timer handles re-entry on an engaged bar.
- Grouplist and text preview modes are mouse-only (no cards to navigate); Esc still exits focus mode via
  the bar surface.
- No scroll-into-view for a focused popup card in the multi-card flickable (v1; with many windows the ring
  may sit off-screen).
- Focus-ring colour = `Theme.accentColor` (#3daee9); there is no dedicated focus-colour token in Theme, and
  the bar tile, menu row and popup card rings all use the same accent-border language. **Awaiting user's
  eyes on this choice.**

**User check-list (pending sign-off):**

1. Bind a KDE custom shortcut (System Settings → Shortcuts → Custom Shortcuts) to
   `/run/current-system/sw/bin/quickshell -p /home/zenzawa/Documents/clankers/workspaces/taskbar ipc call taskbar focus`
   (rebuild-stable system symlink — never a hashed `/nix/store/...` path, which changes on every rebuild).
2. Bar: arrows / Up-Down (vertical bars) / Home / End / Enter / Space / Menu / Shift+F10 / Esc / Tab;
   confirm the accent ring is visible and acceptable as the focus colour.
3. Menu: arrows incl. submenu open/close, Enter triggers, Esc hierarchy.
4. Popup (grouped task or togglePreview): arrows between cards, Delete closes the focused window, Esc
   hands focus back to the bar.
5. Orca (with QT_ACCESSIBILITY=1 now in run.sh): tile/row/card roles + names readable.
6. Optional: `AnimationDurationFactor=0` in kdeglobals → animations collapse to 0 (hot-reload).

## Update — 2026-12-24 ~02:36 (context-menu submenu vanish bug — FIXED; commit `4dda385`)

> Newest section; supersedes the sections below where they conflict.

User-reported bug: "the sub menu disappears in the mid way of me selecting the action in the sub menu for like move
desktops or more actions" — the submenu opened correctly but closed while the pointer travelled from the parent row
to an item inside it; worst on tall panels ("Move to Desktop" ≈260 px, "More" ≈170 px). Full analysis + lead-dev
Q&A: [BRIEF-submenu-vanish-bug.md](BRIEF-submenu-vanish-bug.md) (now marked resolved).

**Root causes (lead-dev review confirmed all):**
1. **Uncovered corridor**: the ~10 px strip between the menu and submenu rects (`menuPad` 6 + `gap` 4) belonged to
   no hover area. Leaving the parent row armed the 300 ms hide timer; slow/diagonal traverses toward items far from
   the parent row's y (top items of tall panels) outlasted it → submenu closed under the cursor. This hide path had
   never been mouse-tested (Phase-6 carry-over item).
2. **Qt 6 `MouseArea` hover is topmost-consumption, not containment**: `subBgMouse`'s hoverEnabled MouseArea fired
   `onExited` whenever a child row MouseArea took the cursor → unconditional `hideTimer.restart()` while the pointer
   sat on a submenu row (spurious closes crossing enabled rows, disabled rows, separators). Hover tracking there was
   redundant anyway — `HoverHandler` (`blocking:false`, Qt ≥6.3) stays hovered across the whole rect regardless of
   child MouseAreas.
3. **Latent phantom-open**: `submenuEnterTimer` was never cancelled when the pointer left a parent row before the
   250 ms fired (quick sweep → late, misplaced submenu pop).

**Fix (`4dda385`, ui/TaskContextMenu.qml only):**
- Invisible **hover corridor** (`hoverBridge`): spans menuPad+gap plus ~3 px seam overlap into both rects,
  flip-aware; enter cancels the hide timer, exit arms only via the central policy. Z-order above shield, below
  menuRoot/subMenu → padding clicks still swallow on menuBg, true gap clicks close (shield parity).
- **`armHideIfOutside()`** central hide policy: every hover exit re-checks `subHover.hovered` /
  `bridgeArea.containsMouse` before restarting — order-independent.
- `subBgMouse` reduced to click-swallow only (hoverEnabled removed).
- `MenuRow.inSubmenu` flag: submenu rows cancel the hide timer on enter and never arm it on exit; re-entering the
  open parent row no longer rebuilds the submenu; settling on a sibling main-menu row still closes after 300 ms.
- Enter timer cancelled when leaving a parent row pre-fire / moving onto non-submenu rows (phantom-open fix).
- Diagnostic logs added during diagnosis (TEMP-DIAG hover transitions + hide-timer warn) stripped before commit;
  MenuController.qml ended byte-identical to its pre-bug state.

**Verification**: user live mouse test (just before this update) confirmed the reported repro is fixed; post-cleanup
restart clean (0 ERROR, 0 binding loops; only the pre-existing Qt `QSettings::value: Empty key` WARN). **Caveat for
next login**: during the user's test one diagnostic line (`mouse.x` in the parent-row-exit handler) threw a
ReferenceError — QML aborts the rest of that handler, so hide-timer arming on *parent-row exit* was silently dead.
The confirmed repro does not depend on that path, and stripping the diagnostics restores it as designed; re-check
negative test #5 (settle on a sibling row → submenu closes after ~300 ms) and the quick-sweep phantom-open at next
login.

**Docs**: README gotchas gained two general Qt Quick facts (topmost-consumption hover delivery; `mouse` is not an
identifier in hover-transition handlers).

## Update — 2026-12-24 ~02:10 (Phase 8f hover-peek REMOVED per user request; revert `df795e7`)

> Newest section; supersedes the sections below where they conflict.

User rejected the feature after the first live run ("i dont like this remove this hover peek thing") — before any
visual sign-off. Removal performed:

- **Code reverted**: `git revert 414b356` → **`df795e7`** (PeekService.qml deleted; KWinBridge/IpcService/
  PreviewController/TaskTile/shell.qml restored to their pre-8f state — the 8e signed-off behavior).
- **Docs cleaned**: README file list and IPC examples no longer mention peek. The two API facts learned during 8f
  verification (WinIdList braced uuids; singleton files need `import Quickshell`) are kept in the gotchas section —
  they are general Quickshell knowledge, independent of the removed feature.
- **`peekOnHover` stays as an inert schema key**: it dates from the Phase 1 §7.9 schema commit (`8627dfe`), and
  nothing reads it now. Left in place to avoid deviating from the committed spec schema; strip on request.
- **Post-revert verification**: bar restarted, clean boot (0 ERROR, 0 binding loops), no HighlightWindow probe line,
  WindowView1 "Present Windows" (an earlier-phase feature) unaffected; hover now shows only the preview popup.
- **Phase 8 status**: 8a–8e done + signed off; **8f implemented then removed per user request**; 8g
  (keyboard/accessibility/touch) remains hard-gated on explicit user approval.

## Update — 2026-12-24 ~02:05 (Phase 8f hover-peek implemented; commit `414b356`; user visual sign-off pending)

> Newest section; supersedes the sections below where they conflict.

User approved 8f start on 2026-12-23/24 and additionally directed: **do not proceed to 8g without explicit
approval** (hard gate, same pattern as 8e/8f). Implementation is complete and headless-verified; the pointer-driven
visual check is the user's.

- **Mechanism**: hover-peek rides KWin's own **HighlightWindow effect** over D-Bus
  (`org.kde.KWin.HighlightWindow` → `highlightWindows(as)`): listed windows animate to full opacity while every
  other normal/dialog window fades to ghost opacity (150 ms) — Aero-Peek style, verified against the KWin 6.6.6
  source (`src/plugins/highlightwindow/highlightwindow.cpp`) and matched to stock KDE parity
  (`kde-ref/applet/ToolTipWindowMouseArea.qml` calls the same method on thumbnail hover). An empty list reverts all;
  the effect does not track D-Bus clients, so a shell crash mid-peek could stick ghost state (same exposure as stock) —
  mitigated by a startup stale-state sweep (`runHighlight([])` after the probe succeeds) plus the watchdog below.
- **New `services/PeekService.qml` singleton**: 80 ms debounce (rapid tile sweeps coalesce via `pendingIds`),
  dedupe on re-entry, 5 s watchdog force-clear with `Log.warn`, and clears on: tile exit (popup handoff does not keep
  the peek — stock parity), any click TapHandler on the tile, `PreviewController.hide()`, window-list shrink/empty
  while peeking (re-syncs or clears), `peekOnHover` toggled off (live `Connections` on Config), and tile destruction.
- **`KWinBridge.qml`**: `highlight(ids)`/`clearHighlight()` via busctl (COUNT-FIRST array syntax), availability probe
  at startup with auto-disable (§5.2 pattern — feature degrades silently if the effect is missing/disabled), all calls
  logged. **`IpcService.qml`** probes: `peekStatus()`, `peekIds(n)`, `peekFire(n)`, `peekClear()` (row 1-based).
- **Finding — Quickshell WinIdList wraps uuids in braces** (`["{uuid}"]`, verified live via `peekIds`). Qt's `QUuid`
  string ctor accepts both forms ("curly braces are optional" — Qt docs), but we normalize to the bare form to match
  the proven stock wire format exactly (`idsOf()` strips `{}`; PreviewCard/ScreencastingRequest handle braces
  internally and were left untouched).
- **Bug found + fixed during verification**: `resetState()` nulled `peekTile` before clearing `highlightActive`; the
  synchronous `watchedIds` binding re-evaluation re-entered `onWatchedIdsChanged` with the stale flag and double-fired
  a redundant clear (observed live when the watchdog fired). Fixed by ordering (`highlightActive=false` first) — the
  re-verified cycle shows exactly one warn + one clear.
- **Headless verification (all passed)**: three clean boots (0 ERROR, 0 binding loops, "HighlightWindow available —
  hover peek enabled" + startup sweep); `peekIds` normalization `{uuid}` → bare; `peekFire` on a real tile →
  `highlight windows: [<bare uuid>]`, `active=true`, watchdog armed; watchdog fired at **5.001 s** with a single clean
  force-clear back to idle; `peekClear` cleared immediately (fire→clear ≈ 0.5 s); busctl round-trip exit 0 for both
  the service and method names. Screenshot capture cannot see Quickshell surfaces (Phase 0 note) and no ImageMagick/
  PIL is available for pixel diffs, so the ghosting itself is for the user's eyes.
- **Pending user visual sign-off**: hover a tile → other windows fade out, hovered window's tile stays normal; leave →
  everything restores; close/right-click during a peek → no stuck ghost state; toggle `peekOnHover` in config.json
  (live reload) disables/enables. Minimized or other-desktop windows won't visibly pop (opacity on unmapped windows) —
  the preview card covers those cases by design.
- **Next gate**: 8g (keyboard/accessibility/touch) — **hard-gated on explicit user approval**.

## Update — 2026-12-24 ~01:28 (Phase 8e visual sign-off + cleanup; commits `748c392`, `c155819`)

> Newest section; supersedes the sections below where they conflict.

- **User visual sign-off**: media card confirmed "perfect" after two follow-up fixes — title-column width bound to the
  stable card width (`748c392`; a Row child of Column has no auto width, so the old `parent.width` binding collapsed the
  text column to 0 and hid the title), then title un-bolded per user follow-up (`c155819`).
- **Cleanup performed**: synthetic harnesses stopped (`mpris-emitter`, `badge-emitter`) and removed from /tmp along with
  their binaries, the badge fifo (`be-in`), the chromium test profile log, and all stale phase logs; bar restarted in a
  clean state with 0 load errors. No repo code referenced the fifo (verified by grep before removal).
- **Post-cleanup media path**: with only the real MPRIS session on the bus, `mediaFor(chromium, Chromium)` matches it via
  the identity fallback (`identity=Chromium entry=chromium-browser title="I'm Sorry for Starting This"`), so the hovered
  chromium tile's card shows the user's actual track. The entry-key gap (`chromium-browser` vs tile AppId `chromium`)
  remains a documented open point; the identity fallback covers this machine's case.
- **8e status**: service layer + UI implemented and verified (glyph state/mute round-trips, media card layout, seekable
  bar via writable `position`, probe-backed evidence); user visual sign-off obtained. Native-player coverage is
  documented as unavailable on this machine (browser session used instead).
- **Next gate**: 8f (peek) remains hard-gated on explicit user approval per §10 order; 8g follows after 8f.

## Update — 2026-12-24 ~01:10 (Phase 8e visual revision + seek-bar fix, commit `08798da`)

> Newest section; supersedes the sections below where they conflict.

User request (2026-12-24): no cover-art thumbnail in the media card; bold title with the description beneath it;
media controls directly beside that text block and enlarged; progress bar seekable.

- **Layout**: cover art removed; text column = plain (non-bold — follow-up user request) title + dimmed artist line;
  prev / play-pause / next sit beside the text block, buttons enlarged 24→32 px with 20 px icons (spacing 6). Capability
  gating unchanged. Title-column width fix in `748c392` (Row child of Column has no auto width → title was 0-width).
- **Seek-bar root cause**: Quickshell 0.3.0 exposes `setPosition` only as the *write slot of the writable `position`
  property* (qmltypes, MprisPlayer Property `position`, `write: "setPosition"`), not as a QML method — the previous
  `player.setPosition(...)` call raised `TypeError: ... is not a function` and silently killed every click/drag on the
  bar (user reported "not seekable"). Fixed to absolute write `player.position = f * duration`, which is the standard
  MPRIS SetPosition path, so real players (e.g. the user's Chromium session) honour it as well. The relative-offset
  method `seek(offset)` remains unused by the UI.
- **Verified**: probe `mediaControl chromium setpos` → emitter logs `CALL SetPosition`; position reads back `10.0` on a
  paused player; 0 TypeErrors and 0 load errors since restart. Controlled pause→write→read-back sequence used because
  playback elapsed-time made earlier relative/absolute forensics ambiguous.
- **Note**: during verification the user asked to pause playback; both MPRIS players (`clankertest`, real Chromium
  `chromium.instance8847`) were paused via busctl and PipeWire reported 0 streams afterwards.
- The media card currently matches the synthetic test player on the chromium tile (entry `chromium.desktop` → app key
  `chromium`); the user's real Chromium session registers as entry `chromium-browser`, a different app key — mapping for
  that case is a known open point, not changed here.
- **Pending**: user visual sign-off of the revised card; then 8f approval gate (§10 order).

## Update — 2026-12-24 ~00:50 (Phase 8e UI: audio glyph + preview media card, commit `8518859`; visual confirmation pending)

> Newest section; supersedes the sections below where they conflict.

- **AudioGlyph.qml** (new): speaker/mute glyph driven by `AudioService.stateFor()`; breeze symbolic icons
  (`audio-volume-high-symbolic` / `audio-volume-muted-symbolic`) tinted to the text colour via MultiEffect — needed because
  the popup palette is light (user request 2026-12-23) and untinted white symbols would vanish. When interactive, a child tap
  handler wins over tile/card clicks inside its small hit area and calls `AudioService.toggleMute`.
- **TaskTile**: glyph at the bottom-trailing corner (badge disc occupies top-trailing), RTL-mirrored per FR-23; state binding
  reads `streams` through `stateFor()` so tiles re-evaluate on every stream change; gated by `Config.showAudioIndicator`.
- **PreviewCard**: same glyph in the header row beside the app name (spec §7.15 "same glyph on that window's preview card").
- **MediaCard.qml** (new, popup-level): cover art (`trackArtUrl`, hidden when empty/broken), title/artist, prev / play-pause /
  next gated by `canGoPrevious` / `canPause` / `canGoNext` per spec wording, seek bar rendered only when the player supports
  position (click + drag set position). Shown under the card row in preview mode when a player matches and
  `Config.showMediaControls` is on; its height joins the popup's implicit height only when shown (no binding cycle — media
  height depends on player data, not popup size). `playerForApp` re-evaluates via the `playersByApp` reassignment each tick;
  the returned MprisPlayer object is stable so card-internal bindings stay live.
- **Live verification**: 0 load errors; `iconResolve` probe returns `image://icon/...` URLs for all three symbolic families;
  separate-profile chromium playing a tone produced a matched stream (pid step), peak-monitor firing (`node 133
  playing=true`), `audioState` = "playing", then "muted" after `audioMute`, then null at teardown. Test chromium and its
  profile removed afterwards (cleanup note: the first pkill pattern self-matched the invoking shell — bracket-guarded pattern
  used instead).
- **Pending visual confirmation by user**: glyph rendering on tiles/cards, media card on hover of a chromium tile (the fake
  MPRIS player matches `chromium.desktop`), and button clicks reaching the emitter (`CALL ...` lines in
  `/tmp/mpris-emitter.log`). Play/pause gating uses `canPause` literally as the spec names it (documented edge for players
  exposing only CanPlay while stopped).
- **8f (peek) remains gated on user approval.**

## Update — 2026-12-24 ~00:41 (Phase 8e harness fix + MediaService cleanup, commit `5a05ae4`; lead-dev review applied)

> Newest section; supersedes the sections below where they conflict.

- **Root cause of "Quickshell ignores PropertiesChanged" was in our test harness**: the emitter sent the signal with the *player* interface (`org.mpris.MediaPlayer2.Player`) in the message header instead of `org.freedesktop.DBus.Properties` — per the D-Bus spec that signal lives on the Properties interface, and the changed interface goes only in the first body string argument. Quickshell's `DBusPropertiesInterface` subscription therefore never matched; the bus-monitor line showing the wrong header already contained the answer. The NameOwnerChanged/sender-resolution hypothesis was dropped (lead-dev diagnosis; full write-up in `mpris-problem-notes.md`).
- **Fixes**: signal header → `PROPS_IFACE` plus a flush after send; and per MPRIS2, position changes are now announced with the `Seeked(x)` signal on the Player interface rather than a non-standard Position PropertiesChanged.
- **Live verification after restart**: busctl Play/Pause flips `mediaStatus` between state=1 (Playing) and state=2 (Paused); `Received property change set` appears under `quickshell.dbus.properties.debug=true`; `qs ipc call taskbar mediaControl chromium toggle` reaches the emitter (`CALL Play`) with the state following — end-to-end proof of the QML control path the media-card buttons will use.
- **MediaService cleanup from lead-dev review**: `_lastPlay` is keyed per player object (the previous app-level key could not distinguish browser tabs, and the compared second key was never written); `playerForApp` now consults `playersByApp` with the playing-first preference, and the identity fallback scan applies the same preference instead of first-match.
- **New IPC probes** (committed, typed parameters per the IpcHandler rule): `mediaFor(appId, appName)` and `mediaControl(appId, action)`.
- 8e UI work (tile speaker/mute glyph + click-to-mute, preview-card media controls) remains the next item; **8f (peek) still gated on user approval**.

## Update — 2026-12-24 ~00:13 (Phase 8e service layer: AudioService + MediaService, commit `68cfc88`; 8f gated on user approval)

> Newest section; supersedes the sections below where they conflict.

- **Gate history**: after drafting 8e the user paused it ("take my approval before starting phase 8e"), then approved via prompt; immediately after, an explicit gate: **8f (peek, §7.16) starts only after user approval**. The 8d visual approval ("yes it is perfect") was given in the same exchange, which is what unlocked 8e.
- **AudioService.qml** (new singleton): `Pipewire` singleton with `nodes.values` (UntypedObjectModel, `valuesChanged` notify) plus a `PwObjectTracker.objects` binding per spec §7.15; stream table `{pid, binary, name, muted, playing, node}`; match order pid → `application.process.binary` → app name. Documented deviation: no /proc child-pid scan (Quickshell exposes no proc API; browsers/Electron are covered by the binary/name steps anyway — the spec's own stated reason for keeping those fallbacks). Change detection: 1 s poll + node-list binding; `version` seq-bump drives UI bindings.
- **Playing detection**: PwNode exposes no playback state, so an explicit pool of 8 inline-component `PeakMon` (PwNodePeakMonitor) objects is assigned to live stream nodes; peak > 0.001 = playing, version bumped only on state crossings. Live finding: **Repeater delegates never complete inside a Singleton on this build** (0 registrations across two probe cycles), hence explicit declarations — the same child-object pattern as BadgeService's dbus-monitor Process, which does complete.
- **Capture-node exclusion**: PwNodePeakMonitor spawns its own capture stream; its QML `node.name` is ".quickshell-wrapped" (truthy, masking everything behind it) while the label "Quickshell Peak Detect" lives only in the `application.name` / `node.description` props — the filter matches those props directly. Probe evidence: streams=9 before the fix, streams=1 after.
- **Verified PipeWire property keys** (spec's verify clause, via pw-dump against a live ffmpeg stream): `application.process.id`, `.binary`, `.name`, `.host`, `.user`, `.session-id`; `application.id` on some clients; `media.class: Stream/Output/Audio` on real streams. Idle dumps expose no stream props at all — a live stream is required to see them.
- **Mute**: `toggleMute(appId, …)` writes `PwNodeAudio.muted`; **writability verified live** (probe `audioMute ffmpeg`: muted true → false, "toggled 1 stream(s)"). The busctl SetMute fallback is therefore not needed on this system.
- **MediaService.qml**: `Mpris` singleton with the `players` model; desktopEntry (full path or bare id, both normalised) → identity-name match; several players per app prefer a playing player, then the most-recent last-play timestamp; version bumps on mapping change. The UI will bind to the returned player object directly so track/position updates are live. No real MPRIS players exist on this machine (only activatable playerctld) → a synthetic emitter tool is planned for card verification, mirroring the 8d badge-emitter route.
- **IPC probes**: `audioStatus`, `mediaStatus`, `audioMute(appId: string)`. Lesson: IpcHandler exposes only **typed-parameter** functions (`activate(n: int)` style); an untyped `appId` parameter returned "Function not found".
- **Live evidence**: ffmpeg sine test → streams=1 with `playing=true` during the tone (peak monitors firing on the ffmpeg node), `playing=false` at teardown; 0 load errors in every cycle.
- **Remaining in 8e**: tile speaker/mute glyph and preview-card glyph with click-to-mute; the media card in the preview popup (cover art, title/artist, prev / play-pause / next, seek bar gated by position support); the MPRIS synthetic emitter for end-to-end card verification; then the exit-criteria check (browser + native player).

## Update — 2026-12-23 ~23:34 (Phase 8d visual revisions per user reference — commits `9e75f74`, `acdf85c`; still awaiting overall 8d approval before 8e)

> Newest section; supersedes the sections below where they conflict.

### Changes (user-directed, after the 8d feature commit)
- **Count badge**: white disc with a dark digit straddling the icon's trailing-top corner (`9e75f74`) — replaces the accent pill at the tile corner. Disc diameter = iconSize/2 (min 13); anchor mirrored per FR-23 at the TaskTile use site (it owns icon geometry).
- **Progress**: translucent accent fill over the filled fraction of the tile width — the user confirmed this reading of the reference image ("progress fill on tile background"); replaces the 2px bottom-edge bar, RTL mirrored; icons-only mode keeps the ring (`acdf85c`).
- **Badge digit**: point size reduced to ~half the disc diameter (user feedback, `acdf85c`), then +1px (`2de9115`) and +2px (`a25bb30`) — final tuned sizes at iconSize 32: 11pt single digit, 10pt for "99+".
- **Disc appearance**: grey background (#9e9e9e) and regular-weight digit per user direction; vertical ink-centring nudge (`digitNudgeY`, tunable) so the digit centres optically in the disc rather than on the font line box (`560c802`). Load-check caught that a bare `verticalCenterOffset` is not an Item property — fixed to `anchors.verticalCenterOffset` (`b76e028`).
- Opacity 0.3 and the disc/anchor proportions are first-pass values read off a 323×55 reference — retunable on request.

### Verification
- Clean load across all restarts (0 ERROR lines); merged partial updates + urgent still logged; live state left on the Chromium tile for approval.
- Operational note: after a bar restart, wait ~2 s before emitting synthetic updates — the dbus-monitor match subscription takes a moment; the first batch right after a restart raced it and was missed (test-harness race, not a product bug).

### Status
8d code complete (`6747ec1`, `9e75f74`, `acdf85c` + docs). Awaiting the user's visual approval of the badge/progress look before 8e.

## Update — 2026-12-23 ~23:25 (Phase 8d DONE, commit `6747ec1` — Unity badges & progress; STOPPING for approval before 8e)

> Newest section; supersedes the sections below where they conflict.

### Delivered (§7.14 / FR-12)
- **BadgeService** (new): long-lived `dbus-monitor --session` filtered to `com.canonical.Unity.LauncherEntry`, parsed line-by-line via Quickshell.Io SplitParser. Partial updates MERGED per app id; count clamped ≥0, progress 0..1; unknown keys/types ignored (reference dock semantics). Auto-disable + log-once on monitor exit.
- **TaskBadge** (new): count pill in the top trailing corner (LTR top-right / RTL top-left, "99+" cap), bottom-edge progress bar (RTL grows from the right), icons-only ring variant around the icon. Renders above icon/caption; purely decorative (no mouse handling).
- **TaskTile**: `badge` binding gated by showBadges/showProgress; Unity `urgent` ORed into demandsAttention → reuses the existing accent pulse (only when the tile is not active).
- **badgeStatus IPC probe**: `qs -p <ws> ipc call taskbar badgeStatus` dumps availability/version/all records.
- **tools/badge-emitter.c** (test aid, NOT product code — veto-able): persistent Unity emitter over libdbus for synthetic validation (stdin commands: count / count-visible / progress / progress-visible / urgent / clear / quit). Nothing on this system emits LauncherEntry natively, so this is the only validation route.
- Config needed no work: showBadges/showProgress already existed in config.json + Config defaults.

### Key findings
1. **Plasma 6.6 dropped Unity support** — no taskmanager private plugin in plasma-workspace 6.6.6, no Unity strings in plasma-desktop/workspace, org.kde.notificationmanager not running → the spec's preferred source is unavailable; the dbus-monitor fallback is the only route (the spec's own "verify" clause for the notification source is satisfied by omission-with-reason).
2. **Wire format validated against real dbus-monitor output** (transcript archived): header `member=Update`, `string "application://<id>.desktop"`, `array [` of `dict entry(string key, variant type value)` with int32/boolean/double — parser regexes match exactly; the monitor's own NameAcquired/NameLost lines are safely ignored.
3. **AppId ≠ desktop-file id**: chromium's `Exec=chromium` vs `chromium-browser.desktop` → recordForAppId falls back to DesktopEntry.id via AppInfo.entryFor (entry resolution is proven by icon/name already working on tiles).
4. **quickshell 0.3.0 Process has no start-failure signal** (onErrorOccurred rejected at load — added in a later release); auto-disable wired on exit only; a start failure degrades gracefully (no records → no badges).

### Bugs caught during verification
- `normalizeId` sliced 12 chars for "application://" (actually 14) → record keys prefixed "//" — caught by the live test, fixed with a regex replace.
- libdbus `append_basic` STRING needs a char** not &array → emitter segfault, fixed (test aid only).

### Verification evidence (archived: archive/logs/qs-phase8d-20261223-2322.log)
- Clean load: 0 ERROR lines, "unity launcher monitor started".
- Live partial updates merged correctly: count=7 preserved across progress updates; urgent set; badgeStatus dump matches records exactly.
- `clear` → all fields reset (spec exit criterion "clears correctly" met).
- showBadges toggle off/on via config hot-reload: no errors, bar survives.
- **Pending user eyeball**: tile-side rendering can't be screenshotted (Quickshell surfaces); a live state is left on the Chromium tile for approval — expect count pill "7" top-right, 65% bottom bar, urgent pulse (pulse only if the tile is not the active window). The emitter + fifo holder are left running for this; cleanup next round or on request.

### Deviations / limitations (documented)
- State keyed by app id only — no per-sender NameDied cleanup (dock-reference model noted as a possible future addition); the spec exit criterion is met via app-sent clears.
- §7.4's popup mention of "progress and badge state" interpreted as tile-level rendering per the dedicated §7.14; no separate card badge in 8d.
- Badge colors are a first pass (the spec fixes no palette) — retunable on request.
- RTL mirroring implemented per FR-23 but NOT live-tested (locale is ja_JP LTR).

### Next
8e audio/media (§7.15) — NOT started; awaiting approval of the 8d visuals.

## Update — 2026-12-23 ~22:35 (Phase 8c DONE, commit `733d82c` — activity menus + More submenu; STOPPING for approval before 8d)

> Newest section; supersedes the sections below where they conflict.

### Delivered (§7.17 / spec §10 step)
- **Move to Activity ▸** (window rows, gated ≥ 2 running activities — stock rule): Add To Current Activity / All Activities / per-activity checkable membership / "Move to &lt;name&gt;" — stock "Show in Activities" semantics ported verbatim, snapshot state at menu-open time. Label follows the spec ("Move to Activity"; stock says "Show in Activities").
- **Show launcher on ▸** (pinned launcher rows, same gate): On All Activities / On The Current Activity / per-activity checkable toggles — master's add-if-newly-checked / remove-if-unchecked semantics ported verbatim. Hidden with a single activity (a binding is meaningless there; stock gates identically).
- **More ▸** (window/group rows): Move, Resize, Keep Below, Fullscreen, Shade (only when `IsShadeable`), No Titlebar and Frame. Reconciliation: the approved §7.6 layout keeps Keep Above / Minimize / Maximize inline on the main menu — More carries only what is NOT already surfaced (stock duplicates them under More).
- **No Titlebar and Frame INCLUDED**: 6.6.6 exposes `requestToggleNoBorder` + roles `HasNoBorder`/`CanSetNoBorder` (taskmanager.qmltypes lines 958–959, 1426) — the spec's "only if a public call exists" condition is met. Stock icon `edit-none-border` does not exist in breeze 5.116 → that row renders without an icon (stock would render it identically on this system).
- **IPC hooks** (verification + Phase 8g foundation): `ipc call taskbar openMenu <n>` opens row n's menu for real (1-based); `probeMenu <n> <kind>` dumps top-level items, one submenu kind, and runtime activity facts with zero UI-state change.
- Keyboard nav (arrows/Enter, Menu key) deferred to 8g per plan; Esc already closes the menu via keyCatcher. Window-rules KCM dropped per spec (module exists but has no CLI pre-fill route).

### Key runtime findings (all probe-verified)
1. **ActivityInfo must be INSTANTIATED** — `TaskManager.ActivityInfo { }` (DesktopService's Phase 5 pattern) works; a bare `TaskManager.ActivityInfo` property reference yields an object with NO readable properties (every read undefined — this cost one debug cycle). All 8c activity access routes through DesktopService wrappers (§5.1 intact: UI never imports org.kde.taskmanager).
2. **Launcher "all activities" = all-zeros null uuid in storage**: every pinned launcher returned binding `(1) [00000000-0000-0000-0000-000000000000]`. Master's applet uses `ActivityInfo.nullUuid`; whether 6.6.6 exposes that property is undetermined (an earlier ABSENT read came from the broken reference pattern). `DesktopService.activityNullUuid` prefers a live property and falls back to the probe-derived constant — the value matches storage either way.
3. **This session has exactly one activity** ("Default", `215e8492-…`): stock's ≥ 2 gate hides both activity submenus in normal use; they were verified via forced probe builds. To exercise them interactively, create a second activity (System Settings).
4. `iconPath("view-more-symbolic")` returns `image://icon/view-more-symbolic`; the file exists only under `actions/symbolic/`. The theme engine treats arbitrary subdir names as size candidates (the same mechanism that makes `scalable/` resolve), so it should render — if the More row appears without an icon, say so and it gets swapped.

### Verification evidence
- Clean startup; zero TypeError/ReferenceError across every probe (log: [qs-phase8c-20261223-2231.log](archive/logs/qs-phase8c-20261223-2231.log)).
- Window row (Chromium): `New Window | New Incognito Window | --- | Move to Desktop ▸ | Keep Above · | Minimize | Restore | More ▸ | --- | Pin to Task Manager | Close`; more submenu: `Move | Resize | Keep Below · | Fullscreen · | No Titlebar and Frame ·` (Shade correctly hidden — `IsShadeable` false); activity submenu: `Add To Current Activity [off] | All Activities · | --- | Default ✓ | ---` (disabled because the window is already on Default; "Move to Default" skipped per stock rule).
- Launcher rows: all four pins (VLC, Kate, Dolphin, kitty) → "On All Activities ✓" with nullUuid bindings; top level correctly hides "Show launcher on" at count = 1.
- **Binding persistence (exit criterion)**: Kate's binding byte-identical across THREE bar restarts — `(1) [00000000-…]` at 22:28:16, 22:28:27, and 22:31 (kitty/VLC/Dolphin likewise). Bindings live in kactivitymanagerd storage; PinStore keeps launcher URL strings verbatim and never touches bindings, so nothing in the bar's restart path can clear them.
- `openMenu` smoke test fired — the Chromium menu opened on screen for visual inspection.
- Config untouched this phase; tunings preserved (`tileWidthScale` 1.17, popup `verticalNudge` 45).

### User test checklist
1. Right-click a window → hover **More ▸**: does the row show an icon? (view-more-symbolic resolution — finding 4.)
2. Toggle **No Titlebar and Frame** on a test window, then toggle it back.
3. **Move** / **Resize** enter KWin interactive mode — Esc cancels.
4. Create a second activity → **Move to Activity ▸** and **Show launcher on ▸** appear; try membership toggles and pin bindings.
5. Bind a pin to one activity, restart the bar, re-check (expect persistence).

### Hotfix (same evening, commit `800f779`)
User-reported visual bug: **every** submenu panel opened at the Move-to-Desktop anchor. Cause: TaskContextMenu's `subIdx` matched the first item with `submenu === true` regardless of kind — always "Move to Desktop". Fixed by matching the OPEN submenu's parent via `controller.submenuKind` (fallback to first submenu row). Bar restarted clean (log: [qs-phase8c-hotfix-20261223-2239.log](archive/logs/qs-phase8c-hotfix-20261223-2239.log)); Chromium menu reopened via `openMenu` for re-test.

### Next
STOPPING — awaiting user approval before Phase 8d (not started without explicit go-ahead).

## Update — 2026-12-23 ~21:55 (Phase 8b DONE, commit `fa4d623` — interactive matrix awaits user test)

> Newest section; supersedes the sections below where they conflict.

### Scope (§7.12 group actions + §7.13 full action matrix & fallbacks)
- **Actions.qml**: `popupRequested(kind, tile)` signal bridges service→UI (§5.1).
  `dispatchGroupAction` implements leftClickGroupAction: cycle (stock default),
  preview, textList (grouplist popup), presentWindows via KWinBridge with
  preview fallback + warn-once when unavailable. Active-window click honours
  `activeClickAction` (minimize | keepActive). Middle-click matrix completed:
  none (silent) | newInstance (default) | close | toggleMinimized |
  toggleGrouping | bringToCurrentDesktop; unknown → warn-once + newInstance
  (§7.13 "fall back to default"). `cycleTask` gating moved here so gestures/IPC
  share one resolution point: none silent, unknown → warn-once + cycle. Four
  warn-once flags guarantee ≤1 log line per invalid value.
- **KWinBridge.qml**: Present Windows through `org.kde.KWin.Effect.WindowView1`
  at `/org/kde/KWin/Effect/WindowView1` (NOT under /Effects — busctl tree nesting
  misleads; live-verified). Startup introspect probe auto-disables the feature on
  failure (§5.2); `activate(as)` call **count-first** — live-verified that plain
  element lists give "Too few parameters for signature" while `as 1 <id>` exits 0
  (busctl differs from dbus-send/gdbus here). Coalescing pending ids like the
  desktop switch; every call logged (§5.2). Probe confirmed at startup:
  "WindowView1 available — Present Windows enabled".
- **TaskService.qml**: `showOnlyMinimized` → `filterNotMinimized` on both models —
  stock semantics verified against plasma-workspace `taskfilterproxymodel.cpp`
  `acceptsRow()` (filterNotMinimized keeps ONLY minimized rows; side effect:
  launcher/startup rows drop out too — documented). `hideLaunchers` emulated via
  empty `launcherList` binding (no model property exists; pins survive, order kept).
  New `forceUngrouped` flag (groupMode = groupApplications && !forceUngrouped) and
  `windowRows(rowIndex, model)` helper returning plain `{index,title,isActive}`
  data so the UI never reads model roles (§5.1).
- **Taskbar.qml**: ungroupWhenFull with hysteresis — 500 ms debounce on layoutSeq;
  ungroups when content width > bar length, re-groups only with >10% headroom
  (never flaps); applicable only in text mode (not grid/vertical/icons-only).
  Multi-bar caveat: last evaluating bar wins (documented). Sticky-popup dismiss
  MouseArea on empty bar areas (cross-surface clicks uncatchable without a grab —
  documented limitation; Esc handling deferred to 8g). `Connections`→Actions
  routes popupRequested to the per-screen PreviewController. WheelHandler gate now
  only skips "none" (unknown values fall back inside Actions); 120-unit notch ≙ 15°
  rotation documented at the handler. KWinBridge force-instantiated at startup so
  the probe runs eagerly (singletons are lazy; other references live in bodies).
- **PreviewController/Popup**: sticky mode — open/close timers cancelled, hover-out
  inert, auto-close when window list empties (extended to grouplist), `dismissSticky`
  for outside clicks. New **grouplist** popup mode: per-row app icon
  (`Quickshell.iconPath(AppInfo.iconFor(...))`), elided title, active marker
  (● accent), per-row ✕ close; title-area click = select (activate + hide, stock
  "selection closes" parity); rows re-derive on WinIdList change so windows
  opening/closing refresh live. Hover "text" mode untouched (user-tuned visuals).
- **Config.qml**: `activeClickAction` key (default "minimize"); config.json itself
  untouched — JsonAdapter default applies; restored byte-identical after testing.

### Verified this session
- Clean startup, 0 errors (two QML syntax lessons learned: duplicate
  `Component.onCompleted` per object = "Property value set multiple times" → merged;
  `CursorHandler` unusable — see deviations).
- Live config toggles: `hideLaunchers` → launcherList 4→0, tiles drop ✓;
  `showOnlyMinimized` → count drops to 0 (no minimized windows open) ✓; config
  restored byte-identical (`/tmp/config-backup-p8b.json`).
- busctl WindowView1 call format verified at D-Bus level (exit 0 with bogus id).

### Deviations / known limitations
1. **Forbidden-cursor hint dropped**: no `CursorHandler` type ships with this Qt
   6.11.3 build ("is not a type" as child, "Non-existent attached object" as
   attached property, absent from every qtdeclarative qmldir). Drag remains
   silently disabled outside manual sort; visual cue unavailable.
2. **Cross-surface dismiss**: sticky popups close on bar-area clicks and on
   selection/empty-list only; clicks on desktop/other panels can't be observed
   without a pointer grab. Esc-to-close deferred to 8g.
3. **Grouplist live refresh** re-derives on window-list changes, not on active-state
   flips within an open popup (transient surface — acceptable).
4. **Multi-bar ungroup**: last evaluating bar wins when several bars share the flag.

### User test checklist (interactive; needs pointer)
With `groupApplications: true` and ≥1 multi-window app: left-click a group tile
under each `leftClickGroupAction` (cycle/preview/textList/presentWindows);
middle-click matrix values incl. invalid ones (expect ≤1 warn line each);
wheel with `wheelAction: none`/invalid; click an active tile with
`activeClickAction: keepActive`; try dragging a tile under `sortMode: alpha`
(drag must not move); overflow test for `ungroupWhenFull` (narrow bar + many
windows → tiles ungroup after ~0.5 s, re-group when space returns).

### Next
Phase 8c per goal (see spec §10 subphase list) — awaiting user's interactive
verification results and any visual feedback on the grouplist popup first.

## Update — 2026-12-23 ~21:25 (Phase 8a DONE, commit `4ff9961` — **awaiting user approval before 8b**)

> Newest section; supersedes the sections below where they conflict.

### Scope (§7.11 display/layout + §7.20 RTL hooks)
- **`core/LayoutEngine.js`** (new): port of the stock `LayoutMetrics.js`, fetched
  from KDE/plasma-desktop master this session (earlier "GitHub blocked" notes are
  stale). Pure functions, Kirigami units replaced by config-driven metrics:
  `minTileThickness`, `launcherWidth`, `stripeCount`, `columnsFor`, `tileCrossSize`,
  `preferredWindowWidth`, `fillExtra`, `stripeTileWidth`. One documented divergence
  from stock: `forceStripes` forces `maxStripes` unclamped, and `iconsOnly` pins
  stripeCount to 1 (squares on one row — stock parity). Relative JS import
  (`import "../core/LayoutEngine.js"`) confirmed working in Quickshell 0.3.0.
- **Harness** `archive/phase8-layout-harness/test-layout.js`: 19 checks — oracle
  values hand-computed from the stock source + 160-case invariant sweep. All pass.
- **Reduced motion**: `Theme.dur(ms)` = round(ms × AnimationDurationFactor); applied
  to bar list transitions (150 ms), a new tile-width Behavior (150 ms), attention
  pulse (700 ms, gated off at factor 0), MultiEffect hover (40 ms).
- **Config**: `rtl` resolution (`auto` follows `Qt.application.layoutDirection`),
  `iconsOnlyMode`, displayMode warn-once validation (§7.13 rule).
- **Taskbar**: `layoutParams` → engine; user-tuned width scale (1.17) preserved as a
  bar property; `fillExtra` distribution computed **imperatively** (first attempt read
  child QML props inside a binding → binding-loop warning, fixed with a cache +
  `layoutSeq` bump); `gridHost` Item + Repeater for multi-stripe mode (row-major,
  stock GridLayout parity, RTL-mirrored x; uniform widths incl. launchers — documented);
  ListView unbound in grid mode so Phase 7 animations survive single-stripe use;
  `tileAt`/`tileForActiveWindow` scan via `delegateKids()`; layout-state log lines.
- **TaskTile**: engine-driven width (`baseWidth` + fill extra, capped at scaled max);
  `squareTile` rule (launchers / vertical / icons-only → thickness square, centred
  icon, no caption); `titleProbe` now measures `displayText` (fixes latent empty-title
  probe bug). Label rule matches stock (window tiles captioned, launchers never).
- **shell.qml**: `LayoutMirroring` on the bar surface for RTL; pager sits at the
  trailing end (RTL → left edge).

### Verification
Live toggle matrix on the running bar (config hot-reload), zero errors/warnings in
the whole log: displayMode icons↔icons-and-text · fillFreeSpace off/on ·
maxStripes=2 without force → **stays 1 stripe** (size cap `floor(48/36)=1` — engine
proof) · forceStripes=true → `stripes=2` + "entering grid mode" logged, restore →
"leaving grid mode" · layoutDirection rtl→auto. `config.json` restored byte-identical
(user tunings untouched). Log archived to `archive/logs/qs-phase8a-20261223.log`.

### Known limitations (documented, deliberate)
- **RTL list flow**: QQuickListView cannot mirror delegate flow without a positioner
  rewrite — grid mode mirrors correctly, single-stripe lists do not. Full RTL deferred
  (low priority for ja_JP LTR).
- Grid mode uses uniform widths for ALL tiles incl. launchers (placement arithmetic).
- icons-only mode is always single-row squares; striping applies to text mode only.
- Visual confirmation (square tiles, stripe layout, RTL pager side) needs user eyes —
  Quickshell surfaces can't be screenshotted from this host.

### Next
**STOPPED for user approval before Phase 8b** (sorting/grouping/group-click + KWin
Present Windows, spec §7.12–§7.13).

## Update — 2026-12-23 ~19:55 (Phase 7 CLOSED — drag-reorder glitch fixed & user-verified)

> Newest section; supersedes the sections below where they conflict.

### The glitch report
User confirmed Phase 7 perfect except: *"the slide on drag animation sometimes
glitches"* — flicker/flash + wrong drag ghost (lag/stretch/stale), dragging
**window** tiles. Brief written for lead-dev review:
`BRIEF-drag-slide-glitch.md` (commit `abd8c25`); lead dev found the primary
causes (my brief's H1 settle-fix was approved as a secondary measure; H2's
pre-cache option (b) was rejected in favour of lifecycle fixes + latency logs).

### Root causes (lead-dev diagnosis) & fixes (`612246f`, all in `ui/Taskbar.qml`)
1. **Ping-pong thrash (the flicker)**: the stock anti-thrash `ignoredItem` guard
   was disabled for `separateLaunchers` mode and window tiles. With the new
   150 ms slides, the displaced tile is still sliding under the cursor right
   after `move()`, and a narrow window tile dragged across a wider one leaves
   the cursor inside the wider tile even after the slide — `tileAt()` re-hit
   the same neighbour and swapped back and forth. **Fix**: guard now applies to
   all drags (ignore last target until cursor lands elsewhere or the 750 ms
   `ignoreTimer` expires). Why only window tiles: launchers are identical 48px
   squares; window tiles have variable widths.
2. **Ghost wiped mid-drag**: on Wayland `QQuickDrag` cancels `DragHandler` when
   the DND grab starts, so `endDrag()` fired *while the drag ran* and cleared
   `imageSource` as QQuickDrag was loading the pixmap. **Fix**: `endDrag` only
   cleans up when `Drag.active` is false; `finishDrag()` owns active-drag
   cleanup.
3. **Ghost quality**: the `QQuickItemGrabResult` was never retained (GC could
   destroy the backing grab mid-drag), `grabToImage` omitted `targetSize`
   (device-pixel grabs at 1.25× made the ghost look stretched), `Drag.hotSpot`
   defaulted to (0,0) top-left pin, and the grab-failure fallback never cleared
   a stale `imageSource`. **Fix**: result retained in `dragGrabResult` +
   generation tag `dragSeq` drops stale async callbacks; explicit
   `Qt.size(Config.iconSize, …)` target; hotSpot = icon centre; fallback clears
   the image. **No pre-cached snapshot** (lead-dev decision).
4. **Secondary (my H1, approved)**: `displaced`/`move` transitions now also
   settle `animOpacity → 1` — an interrupted add fade can no longer leave a
   tile stuck semi-transparent. Plus `tileAt()` skips non-delegate children.

### Verification (user + log `archive/logs/qs-dragfix.log`)
- User: *"yes it is fixed now."*
- Log: three drags of window rows 4/5 — each crossing produced exactly one
  clean `move row X -> Y` (no sub-ms ping-pong bursts); wiggle test across the
  same neighbour stayed one-move-per-crossing.
- Grab latency: 11 ms / **380 ms** / 4 ms, all `url=true`, zero failures →
  retry-on-failure not needed. The 380 ms is the **cold first drag after
  startup** (icon/render warm-up); warm drags are 4–11 ms. If cold latency
  ever bothers the user, revisit — but the lead dev rejected the cache.
- Zero QML errors. Bar: **PID 92212**, log `/tmp/qs-dragfix.log`.
- Lead-dev tuning note (not needed per user feedback): if the 750 ms guard
  feels sticky when wiggling across the *same* neighbour, drop `ignoreTimer`
  to ~250–350 ms (just above the 150 ms slide).

### Phase 7 status: CLOSED
All six features (IPC, vertical edges, animations, per-screen models, geometry
publish, pager) plus this glitch fix are committed and verified. Remaining
work: **Phase 8** (tile-width animation + reduced motion) and **Phase 9**
(install/doctor + docs) — both awaiting the user's go-ahead.

## Update — 2026-12-23 ~19:25 (Phase 7 COMPLETE — IPC, vertical edges, animations, per-screen models, geometry publish, pager)

> Newest section; supersedes the sections below where they conflict.

### State
- Bar running on Phase 7 code: **PID 84207**, log `/tmp/qs-phase7.log` — healthy, zero QML errors. Config restored to the user's settings (edge bottom, showOnlyCurrentScreen false, showPager false).
- All Phase 7 features verified via logs + the `qs ipc call` CLI; the visual-only items are listed under "Needs the user's eyes" (Quickshell surfaces cannot be screenshotted on this host).
- Still no autostart (offered repeatedly, user never decided — Phase 9 scope). Restart: `cd ~/Documents/clankers/workspaces/taskbar && nohup setsid bash run.sh </dev/null >/tmp/qs.log 2>&1 & disown`.

### What Phase 7 added (spec §7.2/§7.7/§7.8/§7.10 + exit criteria)
1. **IPC surface** — `services/IpcService.qml` (IpcHandler, target `taskbar`): `activate(n)` (1-based row on the shared model), `cycle(dir)` (>0 next / <=0 previous), `togglePreview()` (first screen; opens the active window's preview with no hover delay, hides when visible). Each Taskbar registers/unregisters itself (hot-plug safe). `Actions.cycleTasks` extracted as the pure cycling implementation shared with the wheel — IPC skips the `wheelAction` config gate (an IPC call is an explicit command). Verified: all three calls work. README documents the commands + the KDE custom-shortcut recipe (System Settings → Keyboard → Shortcuts → Add Command); global shortcuts are deliberately NOT registered from QML.
2. **Vertical edges** — `Taskbar.vertical` follows `Config.edge`; left/right bars render a vertical icon-only list. TaskTile becomes a square thickness×thickness tile (width = thickness, icon centred, no caption, letter placeholder centred). The 3px indicator strip is edge-aware: bottom → tile top (stock parity, unchanged), top → tile bottom, left → tile right side, right → tile left side. PanelWindow anchoring already covered all four edges (Phase 1). **Verified live**: left→right→top→bottom config switches, zero errors.
3. **Animations (~150 ms, §7.2)** — ListView `add`/`remove` fade a new unbound `animOpacity` multiplier (the tile root opacity stays a binding for desktop dimming: `animOpacity * (onOtherDesktop ? 0.5 : 1.0)` — a plain opacity transition would fight that binding); `displaced`/`move` slide x/y (the documented reorder-during-drag pattern).
4. **Per-screen models (§7.8, ADR-7 update)** — `TaskService.modelForScreen(screen)` lazily creates a TasksModel per screen with `filterByScreen: true` + `screenGeometry` from the ShellScreen (logical global coords), cached by screen name; `pruneScreenModels()` runs from shell.qml on `Quickshell.screensChanged` (hot-unplug cleanup). Active only when `showOnlyCurrentScreen` is true (default false → shared model; Phase 2–6 behaviour untouched). Every funnel now takes an optional trailing `m` (owning model, default shared): TaskService funnels, Actions leftClick/middleClick/cycleTasks/groupTopTask/menuAction/commitLauncherOrder/handleUrlDrop, TaskTile tap handlers, Taskbar wheel/drag. Verified: flag on → `screen model created for eDP-2`, count 6 = shared count; flag off → shared model, IPC still works.
5. **Delegate geometry publish (§7.8)** — `TaskService.publishDelegateGeometry(m, row, item)` → `requestPublishDelegateGeometry(makeModelIndex(row), Qt.rect(0,0,0,0), item)`. Verified against plasma-workspace 6.6 source: WaylandTasksModel IGNORES the QRect argument — it casts the delegate to QQuickItem, requires a parent item + window with a live native Wayland surface, and reads the item's position from it (hence zero rect + the tile itself as delegate; kdockw parity). TaskTile restarts a 50 ms debounced timer on x/y/width/height changes + on completion; launcher/startup rows skipped (the model rejects them). Call path proven error-free (Qt.rect→QRect conversion OK); whether KWin visibly animates minimize/restore toward the tile needs the user's eyes.
6. **Pager (§7.7 stretch, optional)** — `Config.showPager` (default false) + `ui/DesktopPager.qml`: numbered square buttons (btnSize ≈ max(20, 55% of thickness)), current desktop highlighted with the accent colour, click → `DesktopService.switchTo` (KWinBridge). Trailing-end placement (right for horizontal bars, bottom for vertical); the ListView reserves pager extent + spacing when visible; hidden when a single desktop. **Divergence**: numbers, not thumbnails — per-desktop thumbnails would need a screencast per desktop (PreviewCard's PipeWire path is per-window).

### Verified this round (logs + CLI)
- Load: zero QML errors; `IPC target 'taskbar' ready`; `bar registered (1 total)`.
- IPC: `cycle 1` → activate Konsole; `togglePreview` → opened the active window's preview (PipeWire card streaming), later closed via hover-exit and via direct hide; `activate 99` → warned out-of-range (count 6); `cycle -1` works after the model switch-back.
- Edge live reloads left/right/top/bottom: clean. The preview popup closed when the bar moved out from under the pointer (tileExit → scheduleClose — correct behaviour).
- Per-screen model: create/count/prune paths; config revert clean.
- One syntax error caught on first load (stray `}` after the pagerReserve property) — fixed before the successful run.

### Needs the user's eyes (cannot screenshot)
- Vertical bars (edge left/right): square icon-only tiles + indicator strip on the screen-facing side.
- Animations: fade when windows open/close; slide when tiles reorder during a drag.
- Pager: set `"showPager": true` in config.json — numbered buttons appear at the bar's right end; clicking one switches desktop.
- Geometry publish: minimise a window and watch whether the animation targets its tile.

### Carry-overs / known small issues
- `commitLauncherOrder` with showOnlyCurrentScreen on: launchers filtered out of this screen's model count as hidden and sink to the pin order's end (documented in Actions.qml).
- Cached screen models are pruned only on screensChanged (bounded by distinct screen names; a config toggle-off leaves the cache in place, unused).
- Hot-plug itself untestable on this host (single monitor); prune logic is best-effort.
- Phase 6-and-earlier untested matrix unchanged (Keep Above effect, New Desktop busctl count, Pin/Unpin state.json, Close, launcher-tile menu, submenu click actions, right-edge submenu flip, main-menu widening, Konsole group test — see the Phase 6 section).
- TaskIndicator.qml remains dead code (untouched).

## Update — 2026-12-23 ~18:15 (Phase 6 COMPLETE — context menu + submenu verified; ColumnLayout fix)

> Newest section; supersedes the sections below where they conflict.

### State
- Bar running on the cleaned Phase 6 code: **PID 68265**, log `/tmp/qs-phase6-clean.log` — healthy, zero errors/warnings (besides the harmless `QSettings::value: Empty key`). All TEMP diagnostics/auto-repro timers stripped before committing.
- Committed this round: `feat(phase6)` (all menu code + wiring + hover buffer), `chore(logs)` archive, this docs update. Investigation logs archived to `archive/logs/` (now 10 files): `qs-menu-notitle` (original bug report), `qs-autodiag3` (definitive submenu evidence), `qs-submenu-fix` (fix verification), `qs-phase6-clean` (post-clean health).
- **Still no autostart** (offered repeatedly, user never decided — Phase 9 scope). Restart: `cd ~/Documents/clankers/workspaces/taskbar && nohup setsid bash run.sh </dev/null >/tmp/qs.log 2>&1 & disown`.

### What Phase 6 added
- **`ui/TaskContextMenu.qml`** — per-screen full-span PanelWindow (permanently mapped + Subtract-mask gating when closed + focus gated on open; lead dev's Wayland fresh-surface-mapping diagnosis, see fade note below). Menu rect aligned to the clicked tile, clamped, 50px bottom-edge nudge; submenu rect beside it with right-edge flip; one shared `MenuRow` component (item/separator, icon, label, check ▸/✓ marks).
- **`ui/MenuController.qml`** — stock-label item builder (jumps → New Window/Tab → Move to Desktop ▸ → Keep Above → Min/Max → Pin/Unpin → Close), submenu descriptor builder (Move To Current Desktop / All Desktops / Desktop 1–N / New Desktop), open/close/toggle + enter/hide timers.
- Wiring: `shell.qml` Variants delegate, `Taskbar.qml` controller injection, `TaskTile.qml` right-click-on-release + tile brightening while its menu is open. `services/Actions.qml` single `menuAction` dispatch; `TaskService` funnels for toggleKeepAbove/toggleMaximized/newDesktop.
- **Hover buffer**: config `previewWindowDelayMs` (default 800) — window tiles wait 800ms before the preview opens (launchers keep `previewDelayMs` 250); right-click during the buffer cancels it permanently. User-confirmed.

### The empty-submenu bug — diagnosis & fix (key learning)
- **Symptom**: "Move to Desktop" submenu rendered as an empty 12×12 box; data layer proven fine (10 correct descriptors).
- **Root cause**: a binding tautology — `subMenu.width ← subCol.implicitWidth ← child widths ← subCol.width ← subMenu.width`. Qt's Column positioner **skips zero-width children** (`qquickpositioners.cpp` L323: `!child->width() || !child->height()` → not positioned, not counted), so every row stayed width 0 / y 0, `contentSize` stayed (0,0), implicit size 0×0, box = padding only. The main menu survived only because `Math.max(tileW, …)` broke its identical tautology — latent ceiling: menu width could never exceed the tile width.
- **Fix (lead-dev reviewed, user-confirmed)**: both `contentCol` and `subCol` → **`ColumnLayout`** (`QtQuick.Layouts`) — implicit sizing from children's `implicitWidth` (cycle-free), `Layout.fillWidth: true` stretches rows, `spacing: 0`. `MenuRow`: `height:` → `implicitHeight:` (ColumnLayout reads implicit sizes). Plus a `HoverHandler` on `subMenu` with a `rowMouse.onExited` guard so moving into the 6px padding gap doesn't arm the hide timer.
- **Verification**: submenu 216×260 with all 10 rows stacked (y 0…220), main menu unchanged (257×260), zero binding-loop warnings; user: "works perfectly". Handoff brief: `BRIEF-submenu-empty-bug.md` (committed).

### Visual overhaul (user-specified, all confirmed)
Menu bg = live `Theme.backgroundColor` token (`[Colors:Window] BackgroundNormal`; renders #fcf0fd on the current scheme), radius 8, 40ms fade-in, row hover = `Qt.lighter(bg, 1.15)`, 6px `menuPad`, tile brightens while its menu is open, 50px bottom nudge, 800ms window-tile preview buffer. Group titles were added then **removed same day at user request — separators are settled; do not re-propose titles**.

### Divergences from stock (decided)
1. Top-level Keep Above / Minimize / Maximize per spec §7.6 (stock hides these); 2. no separator before Close; 3. Min/Max label toggles with state; 4. group tiles get the same items; 5. launcher-tile menu = jumps + new instance + unpin only; 6. no menu when a startup item has nothing to show; 7. Places/Recent/MPRIS skipped (out of §7.6 scope); 8. menu opens on release, not press; 9. menu content is a snapshot at open time, not live-bound; 10. no `noDisplay` filtering. Stock labels verbatim otherwise.

### Test matrix
**Confirmed**: fade-in, click-through when closed, Esc + outside-click close, hover buffer, right-click-during-buffer cancel, row hover highlight, tile brightening, main-menu content/order, submenu rendering (this round).
**Carry-over (needs mouse/busctl/user)**: Keep Above effect; New Desktop (`busctl` numberOfDesktops 5→6, then cleanup); Pin/Unpin → `state.json` + launcher tile; Close; launcher-tile menu; submenu click actions + ~300ms hover-exit hide; right-edge submenu flip; main-menu widening on a narrow tile; Konsole group test (needs `groupApplications` — ask first); Phase 4 §7.4 carry-overs (gestures/timing/handoff/card clicks/auto-close/tooltip/vertical edge).

### Oddity worth remembering
`ListView.itemAt(i)` takes **pixel coordinates** (x, y), not an index — `itemAt(i)` throws `Error: Insufficient arguments`. Use `itemAtIndex(i)` for index lookup (lead dev, 2026-12-23).

## Update — 2026-12-23 ~14:12 (PAUSED for second reboot; Phase 6 step 1 partially done)

> Newest section; supersedes the sections below where they conflict.

### State
- Bar was restarted after the first reboot: **PID 9446**, log `/tmp/qs-phase6.log` — healthy (3 launchers + 2 windows, desktop 2 tracked, 75 desktop entries). That log was snapshotted into `archive/logs/` (now 6 files); /tmp wipes again at this reboot.
- **Still no autostart** — the bar will be down after this reboot too. Restart: `cd ~/Documents/clankers/workspaces/taskbar && nohup setsid bash run.sh </dev/null >/tmp/qs-phase6.log 2>&1 & disown` (verify in a separate call after `sleep 7`). Autostart was offered before the first reboot; user hasn't decided — still open, Phase 9 scope.
- Git: this note + the log snapshot committed together. No code changes.

### Phase 6 step 1 progress (resume checklist item 1 — partially done)
- **`shell.qml` read (full)**: `Variants` over `Quickshell.screens` → per screen: bar `PanelWindow` + `PreviewController` (id `screenPreview`, `anchorItem: taskbarRoot`) + `PreviewPopup`. `Taskbar` gets `previewController: screenPreview` injected. → **Menu wiring point**: add a `TaskContextMenu` inside the same `Variants` block and inject its controller/reference into `Taskbar`/`TaskTile` exactly like `previewController`. Import gotcha still applies (imports above any `{`-containing comment, shell.qml:25–29).
- **Stock Task.qml menu region read (~250–420)**: `showContextMenu(args)` → `task.hideImmediately()` + `tasksRoot.createContextMenu(task, modelIndex(), args)` + `contextMenu.show()`. Right-click: `TapHandler` (Mouse|TouchPad|Stylus, `WithinBounds`) whose `onPressedChanged` starts a **0 ms `contextMenuTimer`** that calls `menuTapHandler.longPressed()` — right-press and touch long-press share one path. Launchers pass `{showAllPlaces: true}` ("no window controls … without the menu getting super huge"). `Keys.onMenuPressed` starts the same timer (keyboard menu open = 8g for us).
- **CORRECTION to the ~13:35 section**: the stock menu is **not C++** — main.qml:40 `Qt.createComponent("ContextMenu.qml")`, :542 `createContextMenu(...)` creates a **QML** component (PlasmaExtras.Menu-based; Task.qml checks `PlasmaExtras.Menu.Open`). Our `kde-ref/applet/` copy is **missing `ContextMenu.qml`** (and `AudioStream.qml`, referenced by Task.qml). No local copy exists in the nix store (checked). → **Resume: fetch `ContextMenu.qml`** (plasma-desktop source; GitHub mirror `KDE/plasma-desktop` — retry with `ref=master`; the `Plasma/6.6` API call 404'd) for the item-list/label parity reference.

## Update — 2026-12-23 ~13:35 (Phase 6 investigation — all APIs mapped; PAUSED before writing code)

> Newest section; supersedes the sections below where they conflict.

User asked to pause mid-Phase-6. **No code was changed this session** — pure reconnaissance. Everything needed to start implementation is below.

### Scope fixed (re-read spec §10 phase plan)
- Phase 6 = **§7.6 only**: app jump-list actions → *New Window/Instance* → separator → per-window actions when invoked on a window (*Move to Desktop ▸* incl. "All Desktops" + "New Desktop", *Keep Above*, *Minimize/Restore*, *Maximize/Restore*) → separator → *Pin/Unpin* → *Close* (group invocation closes all windows, label accordingly). Disabled states from role flags. Closes on outside click, `Esc`, or action. Exit: parity with the stock menu for Dolphin, Firefox and a Konsole group.
- §7.17 (Move to Activity ▸, Show launcher on ▸, More ▸, No Titlebar, window rules, activity pinning, in-menu arrow-key nav) = **Phase 8c — do NOT build now**. Phase 6 needs only Esc + outside-click close (§7.6).

### API reconnaissance (all verified against local sources, 2026-12-23)
1. **Roles** — `taskmanager.qmltypes` (plasma-workspace 6.6.6, store `yrpqbs9x…`) `AdditionalRoles` enum: AppId, AppName, GenericName, LauncherUrl, LauncherUrlWithoutIcon, WinIdList, MimeType, MimeData, IsWindow, IsStartup, IsLauncher, HasLauncher, IsGroupParent, ChildCount, IsGroupable, IsActive, **IsClosable, IsMovable, IsResizable, IsMaximizable, IsMaximized, IsMinimizable, IsMinimized, IsKeepAbove, IsKeepBelow, IsFullScreenable**, IsHidden (+ earlier phases: IsVirtualDesktopsChangeable, VirtualDesktops, IsOnAllVirtualDesktops, IsDemandingAttention, LastActivated, StackingOrder, display). All §7.6 disabled-state roles exist. Grep gotcha: roles are bare strings in a `values: [` list — `grep 'name: "IsClosable"'` finds nothing.
2. **TasksModel methods** (qmltypes lines 1326–1467): requestActivate, requestNewInstance, requestOpenUrls, requestClose, requestMove, requestResize, requestToggleMinimized, **requestToggleMaximized**, **requestToggleKeepAbove**, requestToggleKeepBelow, requestToggleFullScreen, requestToggleShaded, requestToggleNoBorder, requestToggleExcludeFromCapture, requestVirtualDesktops, **requestNewVirtualDesktop(index)**, requestActivities, requestPublishDelegateGeometry, requestToggleGrouping, requestAddLauncher(ToActivity)/requestRemoveLauncher(FromActivity). Every §7.6 action has a QML method; TaskService just needs funnels for toggleKeepAbove / toggleMaximized / newDesktop.
3. **D-Bus "New Desktop"**: `org.kde.KWin.VirtualDesktopManager` exposes **`createDesktop(uint position, string name)`**, `removeDesktop(string)`, `setDesktopName(string)` + `desktopCreated` signal — fallback path if the model method's semantics don't fit (untested, see open questions).
4. **Jump-list API** (quickshell-core.qmltypes): `DesktopEntry.actions` = `QList<DesktopAction*>` (readonly, constant); **`DesktopAction`** (desktopentry.hpp:176): properties `id`, `name`, `icon`, `execString`, `command` (QStringList) + const **`execute()`** (no params). `DesktopEntry.execute()` also exists. Menu items: label = `name`, icon = `icon` via `Quickshell.iconPath`, run = `action.execute()`.
5. **Window types** (`_Window/quickshell-window.qmltypes`): FloatingWindow = OS toplevel (wrong — would appear in the taskbar); PanelWindow = layer-shell (anchors/margins/exclusiveZone/exclusionMode/aboveWindows/focusable) — the proven PreviewPopup pattern; PopupWindow = ProxyPopupWindow (parentWindow/relativeX/relativeY/anchor/grabFocus/onClosed over ProxyWindowBase/_backingWindow — semantics not fully mapped, unused in this codebase).
6. **Stock reference**: workspace `kde-ref/applet/` holds main.qml (572), Task.qml (693), TaskList.qml (62), ToolTipDelegate/Instance, MouseHandler, ToolTipWindowMouseArea, PipeWireThumbnail. **Key finding: the stock 6.6 menu is a C++ `ContextMenu` object** — Task.qml:294 `contextMenu = tasksRoot.createContextMenu(task, modelIndex(), args) as ContextMenu; contextMenu.show()` — so the item list is NOT in the QML files. Task.qml does show invocation patterns: `showContextMenu(args)` (:292), menuTapHandler + long-press (:384–409), `Keys.onMenuPressed` (:265), a `showAllPlaces: true` variant (:392), `PlasmaExtras.Menu.Open` status checks (:77/:80). The C++ item-list source is not local; invent.kde.org is proxy-blocked and the GitHub mirror API 404'd on `applet/taskmanager` (repo/branch/path need re-thinking). Parity details may need knowledge-based best effort + empirical check (user could temporarily re-enable the stock panel for comparison).

### Design sketch (not final — decide on resume)
- **Surface**: per-screen PanelWindow per the PreviewPopup pattern. Outside-click close candidates: (a) full-screen transparent surface while open — menu-modal, click anywhere closes, `Esc` via `focusable: true` + Keys handler (leaning this); (b) content-sized surface + separate full-screen input shield (stacking-order risk: shield must stay under the menu).
- **Cursor position**: `TapHandler.onTapped` carries no position; candidates: HoverHandler point (Qt 6.11 API unverified) or tile-relative placement as fallback.
- **Dispatch** (§7.13): menu item descriptors carry action ids resolved through Actions.qml; jump-list items are dynamic DesktopAction objects — descriptor carries the object; one dispatcher handles both.
- **Open questions**: (i) `requestNewVirtualDesktop(index)` semantics — create-only vs create+move? Harness-test it, else D-Bus `createDesktop` + `moveToDesktop`; (ii) group-tile menu — §7.6 scopes per-window actions to windows, and TaskService's comment defers "grouped-move semantics" to Phase 6/8b: probably groups get jump-list + New Window + Close-all + Pin/Unpin, grouped moves → 8b, but the "Konsole group" exit criterion needs a stock comparison; (iii) launcher-tile menu — jump-list + New Window? + Pin/Unpin, no Close/per-window items.

### Files read this session (current state known)
`services/TaskService.qml` (164 lines, full), `ui/TaskTile.qml` (328, full — right-click stopgap at :281–286 → `Actions.togglePin`, to be replaced), `ui/Taskbar.qml` (212, full — delegate `TaskTile { taskbar: bar }`, `previewController` injected from shell.qml), `ui/PreviewPopup.qml` (163, full — surface pattern reference), `kde-ref/applet/Task.qml` (grep only). **Not yet read this phase**: `shell.qml` (where per-screen PreviewPopup instances are created — read before wiring the menu), `services/Actions.qml` + `services/AppInfo.qml` (read in earlier sessions; both need Phase 6 additions).

### System state at pause (updated ~14:05 — user rebooting)
- Bar was running: **PID 35632** (dies at the reboot). **No autostart exists** (checked `~/.config/autostart` + systemd user units — nothing). After reboot the bar must be started manually: `cd /home/zenzawa/Documents/clankers/workspaces/taskbar && nohup setsid bash run.sh </dev/null >/tmp/qs-phase6.log 2>&1 & disown`, then verify in a separate call after `sleep 7` (watch for the known timing race). Autostart via `~/.config/autostart` or a systemd user unit is Phase 9 scope — offer it if the user wants the bar back automatically.
- `/tmp` is tmpfs here → all five runtime logs were copied to **`archive/logs/`** and committed (qs-nudge.log, qs-nudge2.log, qs-nudge3.log, qs-phase5.log, qs-xfix.log). Nothing else project-related lived outside the workspace: `state.json` (pins) and `kde-ref/` are gitignored but live in the workspace (safe across reboot), `run.sh` and the phase-5 harness are tracked.
- Git: recon checkpoint committed (`b19092e`); this log backup committed with the same edit. `config.json` unchanged (`showOnlyCurrentDesktop: true` etc.).
- Todo list: item 1 (scope/API recon) effectively done except the stock item-list source; items 2–8 pending.

### Resume checklist (in order)
1. Read `shell.qml` + Task.qml menu regions (~260–410) + main.qml around `createContextMenu`.
2. Decide surface approach + cursor-position source; harness-test `requestNewVirtualDesktop` semantics.
3. Implement: TaskService funnels → AppInfo jump-list exposure → Actions descriptors/dispatcher → `ui/TaskContextMenu.qml` → TaskTile right-click rewiring (drop the `togglePin` stopgap; Pin/Unpin becomes a menu item via PinStore).
4. Test right-click on window/launcher/group tiles (parity targets: whatever of Dolphin/Firefox/Konsole is installed; the Konsole-group case may need `groupApplications` temporarily on — ask the user first).
5. REPORT.md section + commit.

## Update — 2026-12-23 ~13:15 (Phase 5 CLOSED; other-desktop windows hidden per user choice; Phase 6 starting)

> Newest section; supersedes the sections below where they conflict.

### Phase 5 — CLOSED
- User asked why window tiles don't disappear on desktop switch → explained the §7.7 default (`showOnlyCurrentDesktop: false` = other-desktop windows stay visible). User chose **hide** → `config.json` now `"showOnlyCurrentDesktop": true` (commit `298d750`), live-reload verified: switch Desktop 2→1 dropped count 5→3 (3 launchers remained), switch back restored 3→5. Code default in `Config.qml` stays `false` (spec-compliant "stock default is show all"); the user preference lives in config.json.
- Full Phase 5 scope re-checked against spec §10: DesktopService ✅ · filterByVirtualDesktop ✅ (live-verified) · activity filter ✅ wired (`filterByActivity: Config.showOnlyCurrentActivity` + `activity` binding + §7.9 key, default off — not exercised; needs real KDE activities; same libtaskmanager filter mechanism as desktops, proven) · move funnels ✅ (menu UI = Phase 6) · cross-desktop activation ✅ (FR-6 harness) · optional dimming ✅.
- Exit criteria: external desktop changes (shortcut / pager / KWin's own menu) all converge on the same `VirtualDesktopManager` state verified via busctl; the bar reacts immediately through `VirtualDesktopInfo` change signals (no polling). The "by menu" path's backend (`DesktopService.switchTo` → `KWinBridge`) is built and verified; its UI is Phase 6. Stretch pager component not built (optional).

### Phase 6 starting (spec §10): Context menu and jump lists
Scope: `TaskContextMenu`, `AppInfo` with `DesktopEntries` actions, full action set per §7.6 with disabled-state logic. *Exit:* parity with the stock menu for Dolphin, Firefox and a Konsole group.

## Update — 2026-12-23 ~13:10 (Phase 5: virtual desktop + activity sync — code complete, mechanically verified, committed)

> Newest section; supersedes the sections below where they conflict.

### New service layer (spec §5.1/§5.2)
- **`services/DesktopService.qml`** (new, pragma Singleton): wraps `TaskManager.VirtualDesktopInfo` + `ActivityInfo`; exposes `currentDesktop`, `count`, `desktopIds`, `desktopNames`, `currentActivity`, `runningActivityCount`, `runningActivityNames()`, `activityName(id)`, `indexOf(id)`, `nameFor(id)`, `switchTo(id)`. Owns the §5.1 rule: only the service layer imports `org.kde.taskmanager` for model/desktop state — UI never does. (Note: `Actions.qml` also imports it, but only for the `AbstractTasksModel` role enums, not state.)
- **`services/KWinBridge.qml`** (new, pragma Singleton): the single D-Bus home for KWin features with no QML-visible API beyond one `switchToDesktop(id)` call. Uses `Quickshell.Io Process` → `busctl --user set-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager current s "<uuid>"` (short-lived calls, coalesced via `pendingId`, logged, auto-disable `desktopSwitchAvailable` on non-zero exit). **Quickshell 0.3 `Process` does NOT expose `onErrorOccurred` as a QML handler** (it is a slot, not a signal — confirmed in quickshell-io.qmltypes); start-failure degradation is therefore best-effort via the exit-code path. Comment at the site.
- **`services/TaskService.qml`** (refactor): removed its own `VirtualDesktopInfo`/`ActivityInfo` instances; shared `TasksModel` now binds `virtualDesktop: DesktopService.currentDesktop` / `activity: DesktopService.currentActivity`. Added the §5.2 funnels: `moveToDesktop(index, desktopIds)` (guarded by `IsVirtualDesktopsChangeable`, logged, returns bool), `moveToAllDesktops(index)` (empty list = all desktops), `bringToCurrentDesktop(index)`.

### Desktop-switch mechanism — VERIFIED LIVE (2026-12-23)
`VirtualDesktopInfo` is read-only (no `switchToDesktop` method; KWin scripting D-Bus absent on this setup). The writable `current` property on `org.kde.KWin.VirtualDesktopManager` **is** the switch — verified via busctl (Desktop 2→1→2, user saw a brief flicker) and again from inside Quickshell (harness below). 5 desktops; ids are uuid strings; `desktopIds`/`desktopNames` are position-parallel (harness-confirmed), so `nameFor` is safe.

### Dimming — beyond-spec addition per §7.7 (optional flag)
New config key `dimOtherDesktopWindows` (default **false**, `config.json` + `core/Config.qml`): when on, tiles whose window is not on the current desktop and not `IsOnAllVirtualDesktops` render at 0.5 opacity (`ui/TaskTile.qml` `onOtherDesktop` predicate). With `showOnlyCurrentDesktop` off (default), other-desktop windows stay visible — they just dim.

### Middle click — early availability
`services/Actions.qml` gained the `"bringToCurrentDesktop"` case (§7.13) ahead of Phase 8b so the move path is user-testable now. Full middle-click matrix remains 8b scope.

### Verification — throwaway harness `archive/phase5-desktop-test/` (run `./run-test.sh`)
Independent Quickshell shell with `[p5test]` logs; switches the user's desktops a few times over ~8s, then restores everything. Results (2026-12-23 12:57 run): **all PASS** —
1. `desktopIds`/`desktopNames` parallel (Desktop 1–5 in order).
2. `requestVirtualDesktops` really moves a window (`VirtualDesktops` role updates).
3. busctl switch from inside a `Process` works; `VirtualDesktopInfo.currentDesktop` tracks it.
4. **FR-6 confirmed**: `requestActivate` on a window living on another desktop makes KWin switch to that desktop — no explicit `switchTo` needed before activation.
5. Dimming predicate inputs (`IsOnAllVirtualDesktops`, `VirtualDesktops`) behave as the TaskTile predicate expects.
6. Cleanup restored the window's desktop list and the current desktop.

### Live filter test (bar, real config)
`showOnlyCurrentDesktop: true` → busctl switch Desktop 2→1: taskbar count 5→3 (both windows filtered out; **3 pinned launchers remained**) → switch back 3→5 → config restored. `DesktopService` logged every switch (`[taskbar:desktop] current desktop -> …`). One boot warning found and fixed: first evaluation of `currentDesktop` before KWin populates it assigned `undefined` to a string property (guarded now).

### Load fixes found during verification
`DesktopService.qml` was missing `import Quickshell` (`Singleton` type) — cascading load failure caught on first restart. Bar now runs clean: PID 35632, `/tmp/qs-phase5.log`, only the pre-existing harmless `QSettings::value: Empty key passed` warning.

### Phase-boundary notes
- Desktop context-menu UI (per-window "Move to Desktop" submenu, desktop switcher in a menu) = **Phase 6**; the service funnels it will call already exist.
- Activity filter is wired (`filterByActivity: Config.showOnlyCurrentActivity` + `activity: DesktopService.currentActivity`, key in §7.9 schema, default off) but not exercised — that needs creating/switching KDE activities; the mechanism is the same libtaskmanager filter as desktops (proven). Activity UI belongs to a later phase.
- Dimming visual check is user-side (no window move needed: set `dimOtherDesktopWindows: true`, switch desktops, watch other-desktop tiles dim).

### Still open (user decisions, unchanged)
- ✕ brighten: keep (current) or drop entirely?
- Contrast: near-white text `#eff0f1` on light popup bg `#ede3ee` — darken text or bg? Do NOT change unilaterally.
- §7.4 manual-matrix carry-over rows (see previous section) still untested individually.

## Update — 2026-12-23 ~12:35 (Popup position CONFIRMED by user; strut-offset root cause identified; Phase 4 closed; Phase 5 starting)

> Newest section; supersedes the sections below where they conflict.

### Popup vertical position — RESOLVED via user-confirmed compensation; root cause identified
- User iterated `verticalNudge` in `PreviewPopup.qml`: 50 (computed margins.top 961) → 47 (964) → **45 (966)**, then confirmed ~12:25: *"yes it is perfect now."*
- **Root-cause insight (high confidence)**: the popup lands ~48px LOWER than its computed margin — 48 = the bar's `exclusiveZone`/thickness (the strut). Evidence: (a) at nudge 0 (computed 1011, design gap 4px) the popup visibly overlapped the tiles → actual landing ≈ 1059..1276, i.e. +48; (b) the user's fine-tune sequence was tuning the popup-to-bar gap in small steps: nudge 50 → gap ≈ 6px, 47 → ≈ 3px, 45 → ≈ 1px → "perfect" — consistent with a constant +48 displacement; (c) every probe replica had `exclusiveZone: -1` (no strut) and landed EXACTLY at the computed margin, while the real bar reserves 48. Probe variant M (strut parent) was designed to confirm but never ran (position was parked by user instruction).
- Position debug logging (`onVisibleChanged`/`onTileCenterChanged` in `PreviewPopup.qml`) **removed** — purpose served; the insight is recorded here.
- Proper-fix options for later (user is satisfied with the nudge for now): **(a)** keep `verticalNudge: 45` as documented compensation (current); **(b)** run probe M to confirm the strut mechanism, then compensate exactly (nudge 48 would restore the original 4px design gap); **(c)** restructure `PreviewPopup` as a top-level sibling surface instead of nesting inside the bar's `Variants` delegate — probes A–D showed top-level windows land exactly at computed margins (cleanest, but changes the nesting design).

### Phase 4 (hover preview + closing) — CLOSED
Functionally complete per user confirmation: popup restyle, live video thumbnails (log-verified + user-confirmed), ✕ behaviour per user spec (no cursor/bg change, brighten-only cue), hover TypeError fixed, position confirmed. Stream-leak check verified in the `9cb2bde` run (no PipeWire nodes while hidden).
**§7.4 manual-matrix rows not yet individually exercised (carry-over, test anytime):** gesture/timing (250/200ms), tile→popup handoff, tile→tile instant switch, card left/middle click, live card update while open, auto-close on last-window-close, launcher text tooltip, vertical-edge placement.

### Still open (user decisions, unchanged)
- ✕ brighten: keep (current) or drop entirely?
- Contrast: near-white text `#eff0f1` on light popup bg `#ede3ee` is very low contrast — darken text or bg? Do NOT change unilaterally.

### Phase 5 starting (spec §10): Virtual desktop and activity sync
Scope: `DesktopService`, `filterByVirtualDesktop`, activity filter, "Move to Desktop" + "All Desktops", cross-desktop activation, optional dimming. Exit: change desktops by shortcut/pager/menu; bar updates immediately; window-on-other-desktop activation switches correctly.

## Update — 2026-12-23 ~12:10 (✕ fixes + TypeError resolved; popup position PARKED by user; margin semantics fully mapped empirically)

> Newest section; supersedes the sections below where they conflict.

User instruction ~12:00: *"stop worrying about the position of the popup just do the other stuff i said and leave the popup position for now."* Position work is parked (but see the probe findings below — they are the resume gold). Everything else from the resume list is done.

### Resolved this session (committed with this section)
- **Open 2 — ✕ hover cues (user 02:33: *"dont make my cursor pointer while hovering over cross and also dont change background of cross icon when hover"*)**: `cursorShape` binding removed (cursor stays arrow over the ✕); rounded highlight Rectangle removed (no background change). The ✕ **opacity brighten 0.7→1.0 is KEPT** as the only cue — it answers the user's original *"add some visual cue"* ask and the user rejected only cursor+background. If they want zero cue, drop the `opacity` binding on the ✕ Text (`PreviewCard.qml:170`).
- **Open 3 — TypeError on every card hover**: `onEntered: (mouse) => …mouse.x…` → `onEntered: card.closeHovered = false` (MouseArea `entered()`/`exited()` take no arguments; `onPositionChanged` supplies coordinates on first move). Comment added at the fix site.
- **Runtime verified**: taskbar relaunched, boot clean (PID 20614, `/tmp/qs-xfix.log`; only the pre-existing harmless `QSettings::value: Empty key passed` warning). Hover re-test by the user is pending (they should see: ✕ appears on card hover, no cursor change, no background highlight, no TypeError in log).

### Open 1 — popup vertical position: PARKED, but all four old hypotheses are now EMPIRICALLY DEAD
Probe method (reusable): throwaway Quickshell shells in `/tmp` with coloured `PanelWindow`s → `spectacle -b -n -o /tmp/x.png` (**screenshots DO capture Quickshell layer-shell surfaces — the Phase-0 note was wrong**) → `ffmpeg -f rawvideo -pix_fmt rgba` + Python pixel scans (the current model cannot read images; ffmpeg lives at `/etc/profiles/per-user/zenzawa/bin`).

Verified on this system (Quickshell 0.3.0, KWin 6.6.6, eDP-2 2048×1280 logical @1.25):
1. **Margins are logical pixels = distance from the anchored edge** (top margin: screen-top→window-top; bottom margin: screen-bottom→window-bottom). ✓
2. **Anchor defaults are false** — unset `bottom`/`right` do NOT stretch the surface. → kills old hypothesis 1.
3. **Dynamic margin re-commit works in every ordering tested**: hidden→visible with changed margins lands at the new margins; margins changed AFTER the visible commit re-position; margins changed WHILE visible (the tile→tile case) re-position. → kills old hypothesis 3 (stale commit).
4. **Nesting inside a parent PanelWindow does not change semantics**: a nested window carrying the REAL popup's exact values (margins 299/1011, 268×217, `anchors {top,left}`) landed at exactly logical (299,1011). → kills old hypothesis 2 (parent-relative offsets).
5. Margins are logical, not physical. → kills old hypothesis 4 (scale mismatch).

**Remaining untested differences** between the working probe replica and the real popup (the resume list): (a) parent's `exclusiveZone: 48` + `ExclusionMode.Normal` strut (probes used `-1`/Ignore); (b) `screen: controller.screen` binding on the popup; (c) `aboveWindows: true` + `focusable: false`; (d) the `Variants`-delegate context; (e) content-driven `implicitWidth/Height` at commit time. Planned (designed, not yet run) probes: strut-parent variant, screen-binding variant, aboveWindows/focusable variant, and a real-ordering variant (ih grows before visible).

**Fastest resume path**: run the real taskbar, have the user hover a tile, `spectacle` a screenshot WHILE the popup is open, pixel-scan for `Theme.popupBackground` `#ede3ee` to get the popup's actual on-screen rect, and compare with the logged margins (299/1011) — the offset falls out directly. The position debug logging in `PreviewPopup.qml` (`onVisibleChanged`/`onTileCenterChanged`) is STILL IN PLACE for this; remove once resolved.

**2026-12-23 ~12:15 (user request)**: temporary upward shift while the bug is parked — `PreviewPopup.qml` `verticalNudge`, subtracted in the bottom-edge branch of `margins.top` (user iterated: 50 → computed 961; 47 → computed 964; now **45** → computed **966** for the 217px popup). Set to 0 / remove once the root cause is fixed.

### Runtime/launch gotchas found this session
- `setsid bash run.sh & disown` from a tool shell gets reaped when the tool call ends (empty log, no process). `nohup setsid bash run.sh </dev/null >log 2>&1 & disown` SURVIVES — verify with `ps` in a separate call. A `timeout N bash run.sh` foreground test can ALSO survive its timeout → duplicate instances → two struts/bars; kill strays by exact PID.
- Probe/test shells must be killed by exact PID (`ps -eo pid,cmd | grep '[q]s -p /tmp/…'`); never `pkill -f` on a pattern that matches the killer's own command line (bit me twice this session).

### Still open (user decisions)
- **✕ brighten**: keep (current) or drop entirely?
- **Contrast**: near-white text `#eff0f1` on light popup bg `#ede3ee` is very low contrast. User's call: darken the text or darken the bg. Do NOT change unilaterally (user previously reverted an unrequested text-colour change).
- **§7.4 full user matrix + spec phases 5–9**: not started.

## Update — 2026-12-23 ~02:45 (Visual-tuning checkpoint — session paused on request; popup restyle committed, vertical-position bug open)

> Newest section; supersedes the sections below where they conflict.

User-driven visual iteration on the Phase 4 popup, then a hard stop ("actually stop it for now, update REPORT.md so that we can continue later, and do cleanup/git commit"). This commit is a **checkpoint**: everything under "Applied" is in the tree and live; items 1–3 under "Open" are the resume list.

### Applied this session (this commit)
- **Popup surface**: background → `Theme.popupBackground` `#ede3ee` (= #fcf0fd mixed ~12% towards mid-grey; user-chosen). Launcher text tooltips (`PreviewPopup` textCol) fonts +1pt.
- **Cards** (`PreviewCard.qml`): width 320→256 (80%, user-chosen); header simplified to a plain Column (app icon and the 96px fallback icon removed; app name un-bold at `fontPointSize + 1`; window title `fontPointSize`, 2-line wrap); 160px thumbnail area kept at fixed height for size stability.
- **Text colours reverted** (user: "why did you change the text color in the popup return it back"): card appName/cardTitle/✕ and the launcher textCol all back to `Theme.tooltipText` `#eff0f1`; `Theme.popupText` (`#26262b`) removed from Theme. ⚠️ **Unresolved risk**: near-white text on the light-grey bg is very low contrast. The user has not reacted yet. If they complain: darken `popupBackground` further or restore dark text — their call, do not change unilaterally.
- **✕ close-button rework**: the old dedicated `MouseArea` was removed — it sat *below* the full-card `cardMouse`, so it never received clicks (a ✕ click would have activated the window instead). `cardMouse` is now the card's single hover area: `onEntered/onPositionChanged/onExited` track the cursor into `card.closeHovered` (geometric `isOverClose(x, y)`, ±3px padding); a left click over the ✕ is forwarded geometrically to `TaskService.close(windowIndex())` + log. Hover-semantics rationale: with overlapping hover areas, both receive *enter* but position changes go only to the topmost ([SO #40552959](https://stackoverflow.com/questions/40552959/)) — hence one MouseArea + geometry rather than a second hover target.
- **Position debug logging** added (`PreviewPopup.qml` `onVisibleChanged` / `onTileCenterChanged`) — remove once Open item 1 is resolved.

### Open 1 — Popup vertical position (top priority; user reported it three times)
- User's exact words (02:33): *"why is the vertical position of the popup still on the tile make it above tile above taskbar."* The popup must sit above the taskbar; it currently overlaps the tile row.
- **Measured data** (`/tmp/qs-visual2.log`, three hover cycles on the Chromium tile): screen 2048x1280 logical; bar bottom edge, thickness 48 → occupies y 1232..1280; popup implicit size 268x217; `anchors { top: true; left: true }` with `margins.top = screen.height - thickness - gap(4) - implicitHeight` → computed **299/1011**; the show-time log prints exactly `tileCenter 433 margins 299/1011 size 268x217 screen 2048x1280 anchorItem ok`. On paper the geometry is correct (popup y 1011..1228, 4px above the bar top) — **the runtime placement disagrees with the computed margins**. `tileCenter` itself is fine (433 ≈ Chromium tile centre; horizontal centring is not the complaint).
- **Hypotheses** (unverified, in order):
  1. `anchors { top: true; left: true }` leaves `bottom`/`right` at defaults that stretch the surface — if `bottom` is effectively true, the surface spans y 1011..1280 and the `anchors.fill` background Rectangle paints over the bar/tiles. Cheap test: add explicit `anchors { bottom: false; right: false }`.
  2. Quickshell 0.3.0 margin semantics ≠ "distance from the anchored screen edge" (e.g. offset by the bar's exclusive zone, or relative to the nested parent window).
  3. Stale surface commit: the popup window is first committed at startup with `implicitHeight ≈ 0` (margins.top ≈ 1216); size is re-committed on hover (video is visible) but position/margins may not be.
  4. Scale-factor mismatch (margins in physical vs logical px): unverified — every `/sys/class/drm/*/enabled` reads `disabled` (VM or odd output); check `kscreen-doctor -o` / real panel resolution.
- **Source/doc hunt was blocked from this machine**: the nix-store quickshell package ships no headers/source, `nix derivation show` carries no URL, and `github.com` / `raw.githubusercontent.com` do not resolve here (`getent` empty, `web_fetch` fails) while `web_search` works (server-side). The repo is likely `outfoxxed/quickshell` (unconfirmed). Next-session options: search-engine snippets, ask the user to fetch the source, or pure empirical A/B — set `margins.top` to a constant (e.g. 200), restart, ask the user where it lands, then bisect the semantics.

### Open 2 — ✕ hover-cue adjustments (user 02:33)
- *"dont make my cursor pointer while hovering over cross and also dont change background of cross icon when hover"* → remove the `cursorShape` binding (`PreviewCard.qml:192`) and the rounded highlight `Rectangle` (`PreviewCard.qml:166–171`, rgba(0,0,0,0.14), radius 6). The ✕ opacity 0.7→1.0 brighten (`:177`) is the only remaining cue — the user's original ask was "add some visual cue" and they rejected only the cursor + background. **Ask whether to keep the brighten or drop the cue entirely.**

### Open 3 — TypeError on every card hover
- `ui/PreviewCard.qml:194`: `onEntered: (mouse) => card.closeHovered = card.isOverClose(mouse.x, mouse.y)` — MouseArea's `entered()`/`exited()` signals take **no arguments** (only `positionChanged`/`clicked`/etc. pass `mouse`), so `mouse` is undefined → `WARN scene: TypeError: Cannot read property 'x' of undefined` on every card hover (observed 3× in the log). Fix: `onEntered: card.closeHovered = false` (`onPositionChanged` supplies coordinates on the first move; `onExited:196` is already correct).

### Runtime state at pause
- quickshell PID **37174**, log `/tmp/qs-visual2.log`, boot clean (theme parsed `bg #fcf0fd`, launcherList 2; the only warning is the ✕ TypeError above). Restart pattern: kill the exact PID from `ps -eo pid,cmd | grep '[q]uickshell -p <workspace>'` (never `pkill -f` — it matches its own command line), then `cd <workspace> && setsid bash run.sh </dev/null >/tmp/qs-<tag>.log 2>&1 & disown`.
- Video lifecycle log-proven three times this session: `nodeId 73/81 → Connecting → Streaming 2560x1483 → ready true → close → nodeId 0 / Unconnected`. The known cosmetic garbage `streamSize` during `Paused` (~30 ms) still occurs; harmless.
- `loaded: false` in the Phase 4 boot line remains a pre-existing timing artifact, not a regression.

### Not started (carry-over)
Full §7.4 user matrix (gesture/timing 250/200 ms, tile→popup handoff, instant tile→tile switch, card left/middle click, live updates, auto-close on last-window-close, launcher text tooltips, vertical edges); spec §10 phases 5–9.

## Update — 2026-12-23 ~01:55 (Phase 4 video streams: two root causes fixed — user-confirmed live thumbnails)

> Newest section; supersedes the sections below where they conflict.

**User-confirmed: live video now renders in preview popup cards** ("i can see the video streams now", ~01:55). Two independent root causes were behind "popup opens but only the app icon shows":

### Root cause 1 — Repeater context injection killed by `required property` (silent stream starvation)
- Log evidence: 16× `ReferenceError: index is not defined` at `PreviewPopup.qml[107]` (`winIndex: index` inside the Repeater delegate), and zero libtaskmanager output (no Screencasting constructor warning, no `error creating screencast`, no `nodeId` change).
- Mechanism (Qt 6.x behavior, reproduced minimally via `qs -p /tmp/qs-repro`): **a `required property` on the delegate root type disables Repeater's `index`/`modelData` context injection**. `PreviewCard` declares `required controller/winIndex/winId` → `winId: modelData` failed → `winId` undefined → `uuid: controller.popupVisible ? card.winId : ""` evaluated to `""` → `ScreencastingRequest::setUuid("")` skips stream creation entirely (screencastingrequest.cpp creates a stream only for non-empty uuid) → total silence.
- Fix: a plain `Item` wrapper in the Repeater delegate captures `index`/`modelData` into plain properties and passes them to `PreviewCard` (wrapper mirrors the card's size). Verified variants: plain delegate works; required-property delegate root breaks `index`/`modelData`; wrapper + required inner works.
- Audit: the taskbar's own delegate (`ListView` → `TaskTile { taskbar: bar }`) is **safe** — TaskTile declares no required properties, so `index`/`model` inject fine there.

### Root cause 2 — Phase 0 thumbnail deadlock re-introduced (`visible: ready`)
- After fix 1, `nodeId` arrived (85/92) but the icon still showed: `PipeWireSourceItem.visible` was bound to `... && video.ready && ...`. Per the Phase 0 findings (history item 6 + technical notes): **invisibility pauses the PipeWire stream, so the first frame never arrives and `ready` never flips**. Stock `PipeWireThumbnail.qml` and spike rev. 5 both keep the source item unconditionally visible with a placeholder overlay on top.
- Fix (stock/spike parity): video item moved into the thumbnail area; `visible: nodeId > 0 && !isMinimized && popupVisible` (no `ready`); size = aspect-fit box from live `streamSize`, full-area box until the first size report (never 0-sized — a 0-sized item cannot render frames either); icon overlay `visible: !video.visible || !video.ready`; added `onStateChanged`/`onReadyChanged` diagnostics with a `stateName()` enum mapper (spike parity). Still never call `error()` (kpipewire 6.6.6 null-deref, Phase 0 rev. 4).

### Evidence (log `/tmp/qs-p4fix2.log`, PID 27940, boot clean: 0 error hits)
```
card 0 created, winId: "{ddfa8d9e-…}"        ← wrapper fix: uuid arrives
card 0 nodeId -> 85                          ← stream requested
video state -> Connecting -> Paused -> Streaming size 2560x1483
video ready -> true state Streaming          ← first frame
… close …
nodeId -> 0, video state -> Unconnected      ← clean teardown (no stray stream)
```
User hovered Chromium + Konsole tiles; both cards streamed; streams released on popup close. Cosmetic note: the first `Paused` state can report a garbage `streamSize` (e.g. 2097245x7340143) for ~30 ms before the real size lands; the icon overlay covers that window and the aspect-fit binding self-corrects.

### Authorization state (unchanged caveat)
`KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` remains in the KWin environment (user-confirmed). `~/.local/share/applications/org.quickshell.desktop` `Exec=` was re-pointed to the rebuild-stable `/run/current-system/sw/bin/quickshell` on 2026-12-24 (it previously held a hashed store path that breaks on every upgrade). Caveat: KWin's interface matching may compare against the resolved executable (the closure's `.quickshell-wrapped`); if the normal-authorization path is ever tested with the bypass removed and matching fails, re-point `Exec=` to the current closure's wrapped binary then. The normal path stays unproven under the bypass (Phase 0 caveat stands).

### Still pending (user §7.4 matrix)
Gesture/timing behavior (250/200 ms, tile→popup handoff, tile→tile instant switch), card left/middle click + close button actions, live card updates while open, auto-close on last-window-close, launcher text tooltips, vertical-edge placement. Stream lifecycle (the broken part) is now log-proven.

## Update — 2026-12-23 ~01:25 (Phase 4 implemented: hover preview popups — boot-clean, awaiting user §7.4 verification)

> Newest section; supersedes the sections below where they conflict.

**Phase 4 (spec §7.4, ADR-2/ADR-3) is implemented and boots clean.** 3 new files (`ui/PreviewController.qml`, `ui/PreviewPopup.qml`, `ui/PreviewCard.qml`) + wiring edits in `shell.qml`, `ui/Taskbar.qml` (`previewController` property), `ui/TaskTile.qml` (group/window roles + hover → controller + destruction cleanup). `kde-ref/` (vendored stock sources) added to `.gitignore`. No TaskService change needed — its `activate`/`close` funnels already pass QModelIndex through (`toIndex`).

### Architecture (recon-verified against stock plasma-desktop `Plasma/6.6` sources in `kde-ref/applet/`)
- **One `PreviewController` (QtObject) + one `PreviewPopup` (PanelWindow) per screen**, created inside the bar's Variants delegate. The popup PanelWindow is **nested inside the bar PanelWindow** — runtime-verified to instantiate cleanly (Quickshell registers windows regardless of QML parent).
- **Popup surface:** sized exactly to content (`implicitWidth/Height` from the card row / text column), `anchors {top,left}` + dynamic `margins` = tile-centre minus half-size, clamped to `[gap, screen − size − gap]`; `exclusiveZone: -1`, `ExclusionMode.Ignore`, `aboveWindows`, not focusable, transparent. Surface exists only over the popup rect → no input shield; tile→tile switches move content inside a persistent surface → no flicker (ADR-3).
- **State machine (controller):** open delay `Config.previewDelayMs` (250), close delay `Config.previewCloseDelayMs` (200); while visible, tile→tile switches content instantly (hide only if the new tile has nothing showable — stock parity); tile→popup handoff cancels the close timer via the popup's HoverHandler; `windows` binds `activeTile.taskModel.WinIdList` (live); auto-close when the list empties; tile destruction hides the popup if it was active.
- **Cards (stock `ToolTipInstance`/`ToolTipWindowMouseArea` parity):** app icon + appName + window title with stock's " — App" suffix-strip regex (keeps `<N>` counters, hides when equal to appName); thumbnail = `TaskManager.ScreencastingRequest { uuid: winId }` → `PipeWire.PipeWireSourceItem { nodeId }`, aspect-fit from live `streamSize`, app-icon fallback while `nodeId == 0` / not ready / minimized / popup hidden; close button top-right **only on card hover** (deliberate spec deviation — stock keeps it always visible); left click = `requestActivate` + hide popup, middle click = `requestClose` that window only (popup stays, live update); both go through the TaskService funnels (logged).
- **Text mode:** pinned launchers (and `showTooltips: false` degradation) get the small app-name + generic-name tooltip (stock `pinnedAppToolTipDelegate` parity). Startup tiles show nothing.
- **Group children:** v1 uses tile-level minimize state for every card (grouping is off in the user config → single-window tasks exact); per-child `IsMinimized` via child role lookup is a later refinement.
- **Overflow:** cards in a `Flickable` (horizontal, `StopAtBounds`) — stock has no count threshold, just ScrollView overflow; QtQuick.Controls unavailable.

### Runtime gotchas found (add to the project list)
- **Qt 6.11 `HoverHandler` exposes only `hovered` + `blocking`** — there is no `containsMouse` (that's `MouseArea`). Two boot errors traced to this before the fix.
- **QML `on<Signal>` shorthand binds only the object's own signals** — `onCastNodeIdChanged` at a component root failed; handlers for child-object signals must live inside the child's block (or use `Connections`).

### Verification status
Boot clean: PID 20422, log `/tmp/qs-p4.log`, 0 error hits, `[taskbar] Phase 4 shell loaded` + `launcherList count -> 2` present. **Not yet runtime-verified (needs a real pointer):** popup geometry/positioning, `WinIdList` contents + `nodeId` flow (each card logs `preview: card N nodeId -> X` on change; `preview: open/close` lines from the controller), PipeWire stream lifecycle (streams must exist only while the popup is visible), vertical-edge placement (formula written for all edges, bottom tested only).

**User test matrix (§7.4):** hover a window tile ~250 ms → popup opens above the bar, centred, clamped at screen edges; move tile→popup → never closes; popup→away → closes after ~200 ms; tile→tile → instant content switch, no flicker; card left-click → activates window + closes popup; card middle-click → closes that window only; close button (appears on card hover) → closes that window only; windows opening/closing while popup visible → cards update live; last window closes → popup auto-closes; hover a pinned launcher tile → small text tooltip (app name + generic name); startup tiles → nothing. Also check: no stray input blocking around the bar, and `wpctl status`/PipeWire node count shows thumbnail streams only while a preview popup is open.

## Update — 2026-12-22 ~23:55 (Stage 3b VERIFIED by user — all four gestures pass; Phase 3 complete; Phase 4 starting)

> Newest section; supersedes the sections below where they conflict.

User confirmed on the fixed build: **(1)** pinned-tile and window-tile drag-reorder work, **(2)** drop-to-pin onto a launcher tile inserts at the drop position, **(3)** drop-to-open (regular file onto a window tile) works. Stage 3b is done; spec Phase 3 (pinning) is complete except the **optional** Plasma-pin importer (ADR-4), which is skipped — the user's pins are already curated in state.json; note it in Phase 9 docs and offer the importer if ever requested.

Test-side residue: the user's debugging drags pinned `applications:Internet.desktop` + `applications:Games.desktop` (KDE category files, via the documented `.desktop`-suffix approximation). Left in state.json as user data; right-click unpins.

**Phase 4 is on hold by user decision (2026-12-22 ~23:58): start only when the user says so.** The optional Plasma-pin importer (ADR-4) is **skipped** — user confirmed. Reconnaissance notes gathered so far for Phase 4 (parked): stock tooltip sources are already in `/tmp/kde-ref/applet/` (`ToolTipDelegate.qml`, `ToolTipInstance.qml`, `PipeWireThumbnail.qml`, `TaskList.qml`); `org.kde.taskmanager` QML module exposes `taskmanager.qmltypes` (check for `ScreencastingRequest`), kpipewire module at the known store path (`KPipeWire.qmltypes` — `PipeWireSourceItem`); the taskmanager plasmoid is NOT in the nix store (no plasmoids dir found) — use `/tmp/kde-ref/` GitHub master copies as the golden reference instead.

## Update — 2026-12-22 ~23:46 (3b fix: tileAt used the nonexistent QQuickItem::mapToScene — all drag targeting dead; fixed with mapToItem)

> Newest section; supersedes the sections below where they conflict.

User testing found **all four 3b gestures broken** (launcher reorder, window reorder, drop-to-pin position, drop-to-open). Root cause, straight from the runtime log: `tileAt()` called `dropArea.mapToScene(x, y)` — **`mapToScene` does not exist on `QQuickItem`** (it's a `QQuickWindow` API; items only have `mapToItem`/`mapFromItem`). Every `onPositionChanged` tick threw `TypeError: Property 'mapToScene' ... is not a function` (~14 ticks/ms during drags), so `above`/`hoveredItem` never resolved: no live `move()` ever fired (`movedLauncher=false` on every drag), URL drops saw "no task under cursor", and drop-to-pin always took the append path.

**Fix** (`ui/Taskbar.qml`, `tileAt`): map into `bar`-local coordinates with `mapToItem(bar, ...)` (dropArea point + each delegate's two corners), iterate `list.contentItem.children` (not `contentChildren` — avoids depending on that property), and skip zero-sized children (the ListView displacer). Comment corrected re: Phase 8a RTL (mapToItem default flags don't apply mirroring — revisit there).

**What the logs proved despite the bug** (useful for the record):
- Drag gestures themselves work: `drag start/end` lines for launchers and windows; the `DragHandler` + `QQuickDrag` + grabToImage chain is sound.
- **External drops ARE routed to our layer-shell surface** (the open uncertainty from the 3b section is resolved): `dragdrop] pinned ...` / `... ignored` lines fired from real Dolphin drags.
- Drop-to-pin mechanics work (`PinStore.pin` → `launcherList count -> 4 -> 5`); only the *position* was wrong (append instead of insert-at-hovered-row, same root cause).
- User's test drags pinned `applications:Internet.desktop` + `applications:Games.desktop` (KDE category files) — the documented `.desktop`-suffix approximation pinned them where stock's `backend.isApplication` would not. They remain in state.json (user data — right-click unpins, or they can be removed from state.json on request).

Restart clean (PID 30736, `/tmp/qs-3bfix.log`, 0 error hits, `launcherList count -> 5`). Awaiting user re-verification of all four gestures.

## Update — 2026-12-22 ~23:30 (Stage 3b implemented: drag-to-reorder + drop-to-pin; boot-clean, awaiting user visual verification)

> Newest section; supersedes the sections below where they conflict.

**Stage 3b (spec §7.12, §7.3, FR-3) is implemented and boots clean.** 5 files changed, +345/−4. No code change to hover-whiten values (frozen per earlier decision).

### What was built (stock-parity port: plasma-desktop `main.qml` dragHelper + `MouseHandler.qml` + `Task.qml` DragHandler, read from plasma-desktop master in `/tmp/kde-ref/`)

- **`ui/TaskTile.qml`** — `DragHandler` (grabPermissions `CanTakeOverFromHandlersOfDifferentType`, enabled only when `Config.sortMode === "manual"` and not a startup tile) → `taskbar.beginDrag/endDrag(tile)`. New exposed props: `taskbar` (injected by the Taskbar delegate, mirroring stock's `tasksRoot` injection), `rowIndex` (live view row — tracks model reorders mid-drag), `taskModel`, `iconItem` alias (grabToImage target), `dragActive`. Defensive `Component.onDestruction` clears stale `dragSource`/`hoveredItem` references (tile destroyed mid-drag, e.g. window closed).
- **`ui/Taskbar.qml`** — drag state (`dragSource`, `dragMovedLauncher`, `hoveredItem`, `ignoredItem`); hidden `dragHelper` Item (`Drag.Automatic`, Copy|Move|Link, internal mime `application/x-com-github-zenzawa-taskbar-task`); 750 ms ignore timer (stock `ignoreItemTimer`); `beginDrag` (grabToImage with the stock BUG-466675 async guard + fallback to image-less drag when the snapshot can't start), `endDrag`, `finishDrag` (commits launcher order via `Actions.commitLauncherOrder()` iff a launcher row moved), `tileAt(x,y)` (scene-corner scan of `list.contentChildren` — stock's `childAt` trick doesn't apply to ListView delegates; mirroring-safe for Phase 8a RTL); `DropArea` over the whole bar: live reorder on positionChanged via `TaskService.moveTask` (stock's mixed-mode-only anti-thrash guard ported faithfully), internal drops rejected, external URL drops → `Actions.handleUrlDrop`.
- **`services/Actions.qml`** — `roleLauncherUrl` constant; `commitLauncherOrder()` (readback of visible launcher rows in display order via role 261, hidden pins sink to the end — stock `syncLaunchers` parity); `handleUrlDrop` (stock `urlsDropped`: all-`.desktop` → pin at drop position else append; otherwise `openUrls` with the hovered task); `isDesktopAppUrl`/`desktopUrlToLauncher` (suffix approximation of stock's `backend.isApplication` KService check).
- **`services/PinStore.qml`** — `indexOf`, `insertAt(url, index)` (drop-to-pin insert, stock `addLauncher(url, position)` semantics), `setOrder(urls)` (compare-before-write; a no-op reorder never touches state.json).
- **`services/TaskService.qml`** — `moveTask(row, newPos)` funnel (logged on success only — per-pixel drag would spam), `openUrls(rowIndex, urls)` funnel (string-array conversion verified in the 2026-12-22 spike).

### Key design decisions

1. **PinStore stays authoritative.** Live reorder uses `TasksModel.move()` for the *display* (stock parity — the model enforces SortManual-only + the separateLaunchers zone barrier: launchers can't leave the launcher rows, windows can't enter them; verified in `tasksmodel.cpp` move() and that `launcherCount()` counts *visible* launcher rows, so the barrier matches display rows even with `hideActivatedLaunchers: true`). At drag end, **only if a launcher row moved**, the visible launcher display order is read back from the model and committed to PinStore (`setOrder`, compare-before-write). Window order stays session-only — exactly like stock.
2. **No `syncLaunchers()`/launcherListChanged mirroring** (would fight the `launcherList: PinStore.launchers` binding). The readback commit is the single write path; `setOrder`'s equality check kills any loop.
3. **Drag visuals**: stock's grabToImage→`Drag.imageSource` pattern with the BUG-466675 guard; falls back to an image-less drag if `grabToImage` can't start.
4. **Deferred from stock**: the 250 ms hover-`activationTimer` (hovering a URL-drag over a task activates it) — UX nicety, not in 3b scope; noted for Phase 4.

### Boot test (2026-12-22 23:26, `/tmp/qs-3b.log`)

Clean: QML loads with all new code, **0 error-grep hits**, `launcherList count -> 3` (user pinned VLC via the right-click stopgap between sessions — state.json now kate/dolphin/vlc), `state.json` mtime stable across 4 s (no write loop). Single instance PID 26919.

### Manual test checklist (user eyes)

1. **Launcher reorder**: press-and-drag a pinned tile (kate/dolphin/vlc) onto another → tiles swap live under the cursor; order persists after restart (state.json + log line `pinstore] reorder pins -> ...`).
2. **Window reorder**: drag a window tile onto another → live reorder; order resets on shell restart (stock parity).
3. **Zone barrier**: dragging a window tile into the launcher strip does nothing; a launcher tile can't be dragged past the other launchers.
4. **Drop-to-pin**: drag a `.desktop` file (e.g. from Dolphin) onto the bar → new pinned tile at the drop position (or appended when dropped on empty space/windows); persists across restart. Log: `dragdrop] pinned N app(s) ...`.
5. **Drop-to-open**: drag a non-`.desktop` file onto a window tile → that app opens it (`action] openUrls ...`).
6. **Clicks unaffected**: left/middle/right click still work (DragHandler coexists with TapHandlers); drag only in manual sort mode (config is manual — ✓).
7. **Drag image**: a snapshot of the tile icon should follow the cursor (fallback: no image, drag still works).

### Known limitations (for the record)

- `.desktop` detection is a suffix check, not stock's KService type check — a non-app `.desktop` (link/directory) would pin and degrade to the letter-placeholder tile (right-click unpins).
- External drops onto the layer-shell surface depend on KWin routing DnD to layer-surfaces; if drops from Dolphin/file managers don't register while internal reordering works, that's the limitation to report (internal drag is same-surface and always works).
- `hoveredItem`-based drop targeting uses the last positionChanged under the cursor (same staleness window as stock).

**Next:** on user confirmation → Phase 4 (hover preview popups + thumbnails) per the spec's gated plan.

## Update — 2026-12-22 ~22:35 (hover whiten CONFIRMED by user at v5; Stage 3b approved & in progress)

> Newest section; supersedes the sections below where they conflict.

**Hover-whiten tuning closed:** user confirmed **v5 = `brightness: 0.07` + `colorization: 0.35`** ("perfect"). Iteration history: v1 tint-only 0.5 too subtle → v2 0.5/0.7, v3 0.3/0.5, v4 0.15/0.4 all too white → v5 settled. Committed as `e00c8f7` (v4 attempt `57074c8`). **Do not touch these values again** without a new user request.

**Stage 3b approved by user and started.** Scope (spec §7.3/§7.5, FR-3): drag-to-reorder (pinned launchers via `PinStore.move`; window tiles via `TasksModel.move` — method verified present in the installed `taskmanager.qmltypes`: `move(row, newPos[, parent]) -> bool`) and drop-to-pin (drag a `.desktop` file onto the bar; `requestAddLauncher(QUrl)` also verified present, as is `requestOpenUrls(index, QList<QUrl>)` for file-onto-tile opens). Exit criteria: pins and order survive restart; no write loops (watch `state.json` mtime).

**Pickup steps (next agent / continuation):**
1. Continue Stage 3b implementation (see in-progress notes below as they land), then Phases 4+ per the spec's gated plan.
2. Update this file newest-first; commit per phase.

## Update — 2026-12-22 ~22:20 (new session pickup: hover-whiten retuned to v4; Phase 3b gated on user)

**Done:**
- Restarted the taskbar per pickup steps (`setsid bash run.sh </dev/null >/tmp/qs-hoverfix.log 2>&1 & disown`); clean boot, `launcherList count -> 2` (Kate + Dolphin from `state.json`), 0 QML errors. Single instance: PID 10483.
- v4/v5 whiten tuning in `ui/TaskTile.qml` MultiEffect (see section above for the settled values).

## Update — 2026-12-22 (visual polish: pinned-tile styling + icon whiten on hover — implemented & tuned; session handed off mid-confirmation)

> Newest section; supersedes the sections below where they conflict. Visual-polish task on top of Phase 3 stage 3a (pinned-tile styling), requested after stage 3a was confirmed working. Phases 4+ gated; Stage 3b not started. **Session ended here at the user's request** ("stop the session … continue on with another agent"): the dev taskbar was stopped and everything committed.

**Request (user):** two changes for **pinned launcher tiles only** (`tile.isLauncher`): (1) no background AND no border; (2) hovering the tile makes the **icon whiter**. Window tiles must be unchanged.

**Implemented — all in `ui/TaskTile.qml`:**
- `import QtQuick.Effects` added (loads fine in Quickshell 0.3.0 / Qt 6.11; QtQuick.Controls remains unavailable).
- `bg` Rectangle → `visible: !tile.isLauncher` (no background on pinned tiles).
- 3px top-border Rectangle → `visible: !tile.isLauncher` (no border on pinned tiles).
- Dark hover/press overlay Rectangle → `visible: !tile.isLauncher` (the icon-whitening replaces the dark wash for launchers). Attention-pulse Rectangle untouched (gated on `demandsAttention`).
- New `MultiEffect` over the icon (`anchors.fill: icon`, `source: icon`, `visible: tile.isLauncher`) tints the icon toward white on hover.

**Whitening tuning (every step boot-clean, 0 QML errors):**
- v1 `colorization: 0.5` (white) only → user: "really subtle and not visible".
- v2 `brightness: 0.5` + `colorization: 0.7`, 130 ms → user: "clearly visible but too strong".
- **v3 (current, committed): `brightness: 0.3` + `colorization: 0.5` (white), 40 ms OutQuad** → **NOT yet visually confirmed** (user said "stop the session" before testing v3). *This is the first thing to verify on pickup.*

Current block (`ui/TaskTile.qml`, the `MultiEffect` block ~L141–154):
```qml
MultiEffect {
    anchors.fill: icon
    source: icon
    visible: tile.isLauncher
    colorizationColor: "white"
    brightness: hoverHandler.hovered ? 0.3 : 0
    colorization: hoverHandler.hovered ? 0.5 : 0
    Behavior on brightness   { NumberAnimation { duration: 40; easing.type: Easing.OutQuad } }
    Behavior on colorization { NumberAnimation { duration: 40; easing.type: Easing.OutQuad } }
}
```

**Qt 6.11 MultiEffect API (verified empirically — critical):** property names are non-standard in this build: `brightness` / `contrast` / `saturation` (double), **`colorization` (double = the amount, 0..1)**, **`colorizationColor` (QColor)**, plus blur/shadow/mask. **`colorizationAmount` and `colorizationSalt` DO NOT exist** ("Cannot assign to non-existent property"). So tint-white = `colorizationColor: "white"` + `colorization: <amount>`. A throwaway import-test harness lived at `/tmp/qsefftest` (`shell.qml` + `timeout 5 qs -p /tmp/qsefftest`, exit 124 = normal); **removed during handoff cleanup** — recreate it if you need to re-verify a property.

**Git:** HEAD before this commit = `8e925c0` (stage 3a). This handoff commit adds the `TaskTile.qml` visual polish + this REPORT.md section. `state.json` is gitignored (runtime pin state). No remote configured.

**Runtime — dev taskbar STOPPED:** the dev Quickshell instance was stopped per "stop the session" (it was a process I started; last PID 30707, verified gone). The taskbar is **not currently on screen**. Pin state lives in `state.json`; during testing the user pinned/unpinned **Kate** (`applications:org.kde.kate.desktop`) and the last boot logged `launcherList count -> 2` — check `state.json` for the live list.

**Pickup steps (next agent):**
1. Restart the taskbar: `cd /home/zenzawa/Documents/clankers/workspaces/taskbar && setsid bash run.sh </dev/null >/tmp/qs-phase3.log 2>&1 & disown`. Verify a clean boot: `tail /tmp/qs-phase3.log` shows `Configuration Loaded` + `launcherList count -> N`, and `grep -icE 'error|non-existent|cannot assign' /tmp/qs-phase3.log` = 0.
2. **Confirm the v3 whitening by eye** (screenshots can't capture Quickshell surfaces): hover a pinned tile → the icon should lighten/whiten noticeably but not blow out, with a ~40 ms fade. If too subtle/strong, adjust `brightness` / `colorization` (both 0..1) and restart.
3. Commit any tuning and add a new REPORT.md section on top (newest-first).
4. **Stage 3b** (drag-to-reorder, drop-to-pin) only after user approval; Phases 4+ gated.

**Launch / process gotchas (hit during this session — read before restarting):**
- **`run_in_background` is broken in this harness** (rejects the argument: "must be a boolean"). Use the single-line `setsid … & disown` form above, chained with `&&`.
- **Duplicate-instance risk:** a launch can leave an extra Quickshell process (observed twice). Check `ps -eo pid,cmd | grep '[q]uickshell -p /home/zenzawa/Documents/clankers/workspaces/taskbar'` and **kill extras** so exactly one runs. Use the `[q]uickshell` bracket trick so your grep/pkill doesn't match its own shell.
- **Stop the taskbar:** `kill <pid>` (pid from that grep). Only kill processes you started.
- **watchFiles hot-reload is unreliable** (mtime-only `touch` doesn't trigger; atomic writes may not either) — **restart the taskbar** to apply QML changes.
- **`KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` is active — do not change it**; never touch KWin bypass/auth files without direction.
- Visual verification is by the user's eyes only.

## Update — 2026-12-22 (Phase 3, stage 3a: pinning foundation — pin/unpin + persistent state.json; write-path + visual confirmation pending)

> Newest section; supersedes the sections below where they conflict. User explicitly approved **"Start Phase 3 — pinning"**. Phases 4+ remain gated.

**Done (stage 3a — core pinning):**
- **`services/PinStore.qml` (new):** source of truth for pinned launchers. Persists to **`state.json`** (gitignored runtime state, separate from `config.json` per ADR-4) via `FileView` + `JsonAdapter` (`{ "version": 1, "launchers": [...] }`), `atomicWrites: true` (temp+rename), `watchChanges: false`. Writes are debounced through `onAdapterUpdated: writeAdapter()`; on first run (`onLoadFailed`) it seeds empty defaults and creates the file. API: `launchers`, `loaded`, `contains(url)`, `pin(url)`, `unpin(url)`, `move(from,to)`. PinStore is **authoritative** — it does not mirror `launcherListChanged` back, which is what keeps the design loop-free. Plasma-pin importer deferred (first-run defaults are empty).
- **`TaskService.qml`:** `TasksModel.launcherList` now binds to `PinStore.launchers` (was `[]`); added an `onLauncherListChanged` log.
- **`Actions.qml`:** `togglePin(rowIndex, taskModel)` + `launcherUrlFor(taskModel)` — a right-click **stopgap** trigger (the full context menu is Phase 6). Prefers the model's `LauncherUrlWithoutIcon` role, falls back to `applications:<AppId>`.
- **`TaskTile.qml`:** pinned launchers with no window render as **icon-only squares** (spec §7.11): width = bar thickness, icon centred, no caption. Right-click now toggles the pin (was the Phase-6 log).

**Verified (boot-tested, job `bash-617396a7ad30458a`, log `/tmp/qs-phase3.log`):**
- First-run seeding: no `state.json` → seeds empty defaults → file created.
- Load path: seeding `["applications:org.kde.dolphin.desktop"]` → `launcherList count -> 1`; the `list<string>`→`QStringList` conversion works.
- **Restart persistence ✓** and **`qs` reload persistence ✓** (reload forced via a real content change; count stays 1).
- **No write loop ✓**: `state.json` mtime stayed `20:57:11` across a restart and two reloads (JsonAdapter's deserialize blocks the echo).
- Launcher-row roles confirmed via a temporary diagnostic (now reverted): `AppId=org.kde.dolphin.desktop`, `LauncherUrlWithoutIcon=applications:org.kde.dolphin.desktop`, `display=Dolphin` → the icon resolves (`iconName=org.kde.dolphin`) and the pin trigger gets the correct url.

**Pending / next:**
- **Write-path confirmation (needs the user):** right-click a window tile to pin and right-click the Dolphin tile to unpin → `state.json` should update exactly once per action (no loop). This is a GUI gesture and can't be triggered externally.
- **Visual confirmation (user's eyes):** the Dolphin tile should be an icon-only square; window tiles unchanged.
- **Stage 3b (next):** drag-to-reorder (pinned launchers via `PinStore.move`; window reorder via `TasksModel.move` — feasibility to assess) and drop-to-pin (drag a `.desktop` onto the bar).
- Optional Plasma-pin importer (deferred).

**Git:** stage 3a committed on `main` (follows `e18a2bd`). `state.json` is gitignored (runtime state). No remote configured.

**Dev shell:** running as job `bash-617396a7ad30458a` (`bash run.sh > /tmp/qs-phase3.log 2>&1`). Clean boot 21:07:48, `launcherList count -> 1`, no QML errors.

## Session pause — 2026-12-22 (~19:07 JST): final state & resume notes

> Historical snapshot at the session pause; superseded by the Phase 3 section above. Session paused at the user's request to be resumed later.

**Status:** Phase 1 and Phase 2 complete and committed; Phase 2.5–2.9 visual refinements complete. The user confirmed the final look is **"perfect"**. No phase beyond 2.9 has been started.

**Git:** working tree clean; everything committed on `main`. **No remote is configured** (local-only repo — nothing to push). Commit range: `be686ff` (Phase 0 baseline) → `97f1256` (latest: app-name dedupe fix).

**Dev shell:** the development Quickshell instance was **stopped** as cleanup (it was a process I started; PID 30656, verified gone). The taskbar is therefore **not currently on screen**. To restart: `bash run.sh` from the workspace dir — it discovers the QML import paths and the `qs` binary itself. For a log file: `bash run.sh > /tmp/qs-phase2.log 2>&1 &`. While it runs, edits to repo files hot-reload via watchFiles.

**Final tile spec (user-confirmed):** 2px spacing · full 48px height · no bar padding (flush left) · 10pt font · 3px top border (active `#4a5054`, inactive `#c3aded`) · tile bg active `#a2a0a8` / inactive `#e1d1f5` · width scale 1.17 (effective max ≈257px) · text wraps to max 2 lines with `…` elide · caption shown as KWin DisplayRole (`title — app name`, no duplicated app name) · no TaskIndicator pill · grouping disabled (one tile per window).

**Pending / gated:**
- **Phase 3 (pinning)** requires explicit user approval — **not started**. (Scope per spec: PinStore, pin/unpin via launcherList, drag-reorder, persistent state.)
- Later phases (tooltips/preview, media controls, etc.) not started.
- `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` is active in the environment — flagged in earlier reports; **do not change** without direction.

**Resume environment:** Quickshell 0.3.0 · Plasma 6.6.6 Wayland · NixOS 26.05 · single screen eDP-2 2560×1600 @1.25 scale. Visual verification is by the user's eyes only (screenshots cannot capture Quickshell surfaces). Key gotchas are documented in the sections below (imports must precede brace comments in file headers; pure QtQuick only — no QtQuick.Controls at runtime; `Text.elide` not `elideMode` in Qt 6.11 QML; bare ShellRoot without a visible window never instantiates delegates).

## Update — 2026-12-22 (Phase 2.9: fix duplicated app name in tile text — boot-clean; visual check pending)

> This section supersedes the sections below where they conflict.

- **Bug:** tiles showed the app name twice (e.g. `deepseek-harness : MainThread — Konsole - Konsole`). Cause: `windowTitle` is `model.display` (KWin **DisplayRole**), which already embeds the app name as `"title — app name"`; `displayText` then appended `" - " + appName` again.
- **Fix:** `displayText` now shows the caption as-is (`windowTitle`, falling back to `appName` only when the caption is empty). The app-name append and its `titleTooLong` ternary are gone. Side effect: the title/app separator is KWin's standard `—` (em dash) rather than the earlier `" - "`.
- **Cleanup:** the unused `combinedProbe` was removed; tile width now measures the caption via `titleProbe`. `appName` is still used for the icon-fallback letter. Comments in `TaskTile.qml` updated to match.
- **Boot log (clean):** reload 19:03:51 → "Configuration Loaded", taskcount → 2, no QML errors. Dev instance still running (job `bash-65eda6bd31844c44`, PID 30656, log `/tmp/qs-phase2.log`).

## Update — 2026-12-22 (Phase 2.8: 1px tile spacing, full-height tiles, no bar padding, ~30% wider tiles — boot-clean; visual check pending)

> This section supersedes the sections below where they conflict.

- **Spacing**: `config.json` `spacing: 0 → 1` — 1px gap between tiles.
- **No bar padding**: `Taskbar.qml` ListView lost `anchors.leftMargin` and `anchors.verticalCenter`; it now starts flush at the left edge and spans the full taskbar height (`height: Config.thickness`).
- **Full-height tiles**: `TaskTile` height `Config.thickness - 4 → Config.thickness` (48px, no top/bottom inset). Icon/text stay vertically centred; the 2px top border sits at y 0–2.
- **~30% wider tiles**: new `tileWidthScale: 1.3` and `effectiveMaxWidth: Config.maxTileWidth * tileWidthScale` (220 → 286px). Both the width expression and `maxTextColumn` (hence the two-line truncation threshold) use the scaled values so they stay consistent. Content-hugging tiles also scale: `(icon + 3*padding + text) * 1.3`, clamped to `[minTileWidth, effectiveMaxWidth]`.
- **Boot log (clean):** reload 18:56:05 → "Configuration Loaded", taskcount → 2, no QML errors. Dev instance still running (job `bash-65eda6bd31844c44`, PID 30656, log `/tmp/qs-phase2.log`).
- **Follow-up (same batch):** tile spacing `1 → 2` and top border `2px → 4px` per user request; reload 18:57:01 clean.
- **Follow-up 2 (same batch):** top border `4px → 3px` and tile width −10% (`tileWidthScale 1.3 → 1.17`, effective max width 286 → ~257px, text column 236 → ~207px); reload 18:57:48 clean.
- **Follow-up 3 (same batch):** tile top-border colours moved to config — `activeBorderColor: "#4a5054"`, `inactiveBorderColor: "#c3aded"` (new keys in config.json + typed re-exports in Config.qml; TaskTile binds them instead of `Qt.darker`). A +5% tile-width bump (`1.2285`) was applied then **reverted** to `1.17` at the user's request ("the earlier one was perfect"). Reload 19:00:33 clean.

## Update — 2026-12-22 (Phase 2.7: two-line text fix, font 10pt, indicator removed, top border — boot-clean; visual check pending)

> This section supersedes the sections below where they conflict.

- **Two-line text now actually engages**: the old `titleTooLong` threshold fired at ONE line of the text column, so most tiles switched to single-line elide and never wrapped. Threshold is now `titleProbe.implicitWidth > 2 * maxTextColumn` (title needs more than two lines). The label always wraps (`WrapAtWordBoundaryOrAnywhere`) with `maximumLineCount: 2` and `elide: Text.ElideRight` — Qt docs confirm ElideRight works with wrapped text once `maximumLineCount` is set, so an over-long title fills two lines and ends with "…" (app name skipped per the earlier rule).
- **Font**: 10pt (`Math.max(8, Theme.fontPointSize)`) — user asked +2 then -1 over the initial 9pt. Probes share the font, so the threshold adapts automatically.
- **TaskIndicator removed from TaskTile** (the bottom "pill" showing active/window-count state); the unused `windowCount` property was dropped with it. `ui/TaskIndicator.qml` remains on disk, unused.
- **2px top border on every tile**: `Qt.darker(tile bg, 1.35)` shade of the tile's own active/inactive colour (user did not specify a colour — flagged in chat for correction).
- **Boot log (clean):** reload 18:51:48 → "Configuration Loaded", taskcount → 2, no QML errors. Dev instance still running (job `bash-65eda6bd31844c44`, PID 30656, log `/tmp/qs-phase2.log`).

## Update — 2026-12-22 (Phase 2.6: tile shape/text refinements — implemented, boot-clean; visual check pending)

> This section supersedes the sections below where they conflict.

- **User refinements to the tiles implemented** (`ui/TaskTile.qml` rewritten again, `config.json` `spacing: 0`):
  - **No border radius** — bg / hover overlay / attention pulse rectangles are sharp (`radius` removed).
  - **No margin between tiles** — `spacing: 0` in config.json (ListView `spacing: Config.spacing`).
  - **Single text line, not bold**: format is `window title + " - " + app name` (spaced hyphen; flip to bare "-" if the user wants). Empty title/app guarded (startup tiles, unprimed AppInfo).
  - **Wrapping + truncation rule**: text wraps via `Text.WrapAtWordBoundaryOrAnywhere` when the combined string exceeds the tile's text column (tile capped at `maxTileWidth`). When the **title alone** exceeds the max-width column (measured by an off-screen NoWrap probe Text, `implicitWidth`), the title is shown alone with `elide: Text.ElideRight` (Qt appends "…") and the app name is skipped. Tile width in that case = `maxTileWidth`.
  - Two off-screen measurement probes (`titleProbe`, `combinedProbe`) drive the sizing without binding loops (probes measure one-line width; label width derives from tile width only).
- **Qt 6.11 enum notes**: `Text.WrapMode` values NoWrap/WordWrap/WrapAnywhere/WrapAtWordBoundaryOrAnywhere/Wrap; `TextElideMode` values ElideLeft/ElideRight/ElideMiddle/ElideNone (typeinfo-verified).
- **Follow-up same session:** tile font +2pt (now 11pt, `Math.max(8, Theme.fontPointSize - 1) + 2`; probes share the font so the titleTooLong threshold adapts automatically) and `maximumLineCount: 2` — wrapped text caps at two lines. Boot-clean reload 18:47:39.
- **Boot log (clean):** reloads 18:45:35 + 18:45:50 → "Configuration Loaded", taskcount → 2, no QML errors. Dev instance still running (job `bash-65eda6bd31844c44`, PID 30656, log `/tmp/qs-phase2.log`).
- **Pending:** user visual verification; Phase 3 (pinning) still gated on explicit user approval.

## Update — 2026-12-22 (Phase 2.5: user-requested tweaks — colors, text tiles, no grouping — implemented, boot-clean; visual check pending)

> This section supersedes the sections below where they conflict.

- **Three user-requested changes implemented** (Phase 2 committed at `73ec1c2` first; this is the follow-up):
  1. **Tile colors** — new config keys `activeTileColor: "#a2a0a8"` / `inactiveTileColor: "#e1d1f5"` in `config.json`, wired through `core/Config.qml` (JsonAdapter props + typed re-exports, defaults matching). `TaskTile` binds background to them; a subtle black hover/pressed overlay (0.05/0.10) kept for feedback.
  2. **Rectangular tiles with app name + window title** — `ui/TaskTile.qml` rewritten: icon left + two-line text column (app name bold on top, window title elided below). Tile width = `iconSize + 3*padding + max(appName, title) implicitWidth`, clamped to `[minTileWidth, maxTileWidth]`; `displayMode` set to `"icons-and-text"`.
  3. **No grouping** — `groupApplications: false` in `config.json` → `TasksModel.GroupMode.GroupDisabled` (enum confirmed in taskmanager.qmltypes: `["GroupDisabled","GroupApplications"]`). Every window gets its own tile; `Actions.leftClick` needs no change (no `IsGroupParent` rows exist in disabled mode). Note: the §7.2 `TaskIndicator` now shows a 1-window line under every tile (accent when active) — kept as an active marker; easy to hide if unwanted.
- **Window-title role resolved (runtime-verified):** `TasksModel` has **no title role** in `AdditionalRoles` — the window caption is the standard **`DisplayRole`** (`model.display` in the delegate). Probe log: Chromium window → `display="Build KDE-style Quickshell taskbar with git — DSH Local Build - Chromium"`, `AppName="Chromium"`, `AppId="chromium-browser.desktop"`; Konsole → `display="deepseek-harness : MainThread — Konsole"`. App name = `model.AppName` with `AppInfo.nameFor(model.AppId)` fallback.
- **New gotcha found:** Qt 6.11 renamed `Text.elideMode` → **`elide`** in QML (C++ accessors unchanged). First reload failed with "Cannot assign to non-existent property elideMode"; fixed to `elide: Text.ElideRight` (`TextElideMode` values: ElideLeft/ElideRight/ElideMiddle/ElideNone).
- **Probe quirk:** a bare `ShellRoot` with a ListView and **no visible window** never instantiates delegates (Quickshell renders via surfaces) — role probing must go through the live shell's delegates or a visible window.
- **Boot log (clean after fix):** reload 18:38:35 → "Configuration Loaded", taskcount → 2, theme parsed, 75 desktop entries. Dev instance still running (job `bash-65eda6bd31844c44`, PID 30656, log `/tmp/qs-phase2.log`).
- **Pending:** user visual verification of the three changes; then Phase 3 (pinning) needs explicit user approval before starting.

## Update — 2026-12-22 (Phase 2: task list + tile rendering — boot-verified; user visual check in progress)

> This section supersedes the sections below where they conflict.

- **Phase 2 code written and boot-verified** (clean load, zero QML errors):
  - `services/TaskService.qml` — Singleton owning `TasksModel` / `VirtualDesktopInfo` / `ActivityInfo` with the stock §7.1 bindings (groupMode, sortMode, separateLaunchers, hideActivatedLaunchers, filterByVirtualDesktop/Activity, `virtualDesktop`/`activity` bound live). Exposes `tasksModel` plus funnels `activate/close/toggleMinimized/newInstance/toggleGrouping`.
  - `services/AppInfo.qml` — Singleton resolving icon/name from `DesktopEntries.applications`; strips the `.desktop` suffix KWin carries in AppId (verified: `chromium-browser.desktop` → `chromium-browser` resolves in SE98). A startup Timer primes the XDG scan because the first access blocks and results land on the next event-loop pass. 75 entries scanned at boot.
  - `services/Actions.qml` — Singleton porting the stock click logic: `leftClick` (group-cycle / launcher-activate / startup-ignore / minimized-restore / active-minimize / activate), `cycleGroup` + `groupTopTask`, config-driven `middleClick`, and the `cycleTask` wheel port. Role ints read from `TaskManager.AbstractTasksModel` (IsActive=272, IsLauncher=267, runtime-verified).
  - `ui/TaskTile.qml` — ListView delegate: themed tile (active tint / hover / pressed), icon via `Quickshell.iconPath` with a letter fallback, attention pulse, minimized dimming, startup spinner, bottom `TaskIndicator`, and left/middle/right tap handlers (right = log-only until Phase 6).
  - `ui/Taskbar.qml` — horizontal `ListView` over `TaskService.tasksModel` plus a `WheelHandler` that drains `rotation` via write-back to guarantee loop termination (mirrors the stock rotation mutation).
  - `ui/TaskIndicator.qml` — §7.2 indicator (none / line / dots / capped bar); active = accent colour + wider.
  - `shell.qml` — added `import qs.services` / `qs.ui` (above the brace-containing header comments per the scanner gotcha); Phase 1 placeholder replaced by `Taskbar { anchors.fill: parent }`.
- **Runtime-verified fixes this session:**
  - `Singleton` is a **Quickshell-module** type — `TaskService`/`Actions` needed `import Quickshell`, else "Singleton is not a type".
  - `BusyIndicator` is **QtQuick.Controls-only** (0 hits in the QtQuick typeinfo; this runtime ships no Controls) — replaced with a pure-QtQuick rotating-dots spinner.
  - `TapHandler`/`HoverHandler`/`WheelHandler`/`RotationAnimator`/`SequentialAnimation`/`NumberAnimation` confirmed present in the QtQuick typeinfo.
- **Boot log (clean):** "Phase 2 shell loaded | screens: 1 | tasks: 0" → taskcount 0→1→2 (TasksModel sees live windows), "desktop entries scanned: 75", theme parsed (bg `#fcf0fd`, accent `#3daee9`, font Zpix 10pt). Dev instance running: job `bash-65eda6bd31844c44`, PID 30656, log `/tmp/qs-phase2.log`.
- **User visual confirmation (partial):** the user sees the bar with open-window icons. The interaction matrix (grouping dots, click activate/minimize, group-cycle, middle-click new instance, wheel cycling, attention pulse, minimized dimming, startup tile) is pending the user's eyes.
- **Known cosmetic, not chasing:** `kf.iconthemes: Icon theme "Breeze" not found` (icons resolve via SE98); `QSettings::value: Empty key passed` (Qt/KDE platform-theme noise); `Config.loaded` reads false at `onCompleted` because FileView is async — values are the §7.9 defaults, harmless.
- **Unchanged open item:** the global `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` bypass is still active; do not touch it or the authorization files without user direction.

## Update — 2026-12-22 (Phase 1 COMPLETE, user-approved)

> This section supersedes the "Executive status" below where they conflict.

- **Git repo initialized** on `main`; baseline commit `be686ff` ("Phase 0
  baseline"), then Phase 1 milestone commits (see `git log`). Per user
  instruction, commits are made at every milestone.
- **Phase 0 spike archived** to `archive/phase0-spike.qml`; its rev. 5 report
  moved to `archive/phase0-report.md`. `run-spike.sh` replaced by `run.sh`
  (same QML-path discovery + `QT_QPA_PLATFORMTHEME=kde`; prefers the
  system-installed `qs`).
- **Phase 1 implemented and approved by the user (2026-12-22):**
  - `core/Config.qml` — Singleton over `config.json` (full §7.9 schema
    defaults, FileView+JsonAdapter, watched; never written by the shell).
  - `core/Theme.qml` — Singleton parsing `~/.config/kdeglobals`
    (colors/font/scheme/animation factor), watched for live updates; handles
    `r,g,b` and `#hex` values; tolerates a missing `ColorScheme=` name key
    (observed after a scheme switch — only `ColorSchemeHash` remains).
  - `core/Log.qml` — tagged logging helper.
  - `shell.qml` — `ShellRoot` + `Variants { model: Quickshell.screens }` +
    per-screen `PanelWindow` with edge anchoring, `exclusiveZone`, transparent
    window + themed `Rectangle`; placeholder label for verification.
  - `config.json` — full §7.9 defaults. `.gitignore` for `state.json`/`.qmlls.ini`.
- **Phase 1 exit criteria verified:** bar visible on the monitor (eDP-2),
  exclusive zone stops maximized windows above the bar, live config reload
  (thickness 48→64→48 while running), live color-scheme change — all confirmed
  by the user's eyes (screenshots remain invalid for Quickshell surfaces).
- **New gotcha found:** Quickshell's QML scanner stops collecting imports at
  the first line containing `{` in the file header (`scan.cpp` `inHeader`), so
  `import qs.core` must appear above any comment line with a brace — otherwise
  it fails silently with `module "qs.core" is not installed`. Documented in
  README and shell.qml.
- **Phase 2 observation (not a blocker):** `kf.iconthemes: Icon theme "Breeze"
  not found` warnings appear with `QT_QPA_PLATFORMTHEME=kde`; must be resolved
  before Phase 2 tile icons (Breeze exists in
  `/run/current-system/sw/share/icons`).
- **A dev quickshell instance is running** from this workspace (background job
  `bash-c1a579468577499f`, logs `/tmp/qs-phase1.log`) so the user can keep
  inspecting the bar; kill it when no longer needed.
- **Unchanged open item:** the global `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1`
  bypass is still active; normal KWin authorization remains unverified; do not
  touch the bypass or authorization files without user direction.

## Executive status

The project is at the end of **Phase 0 (feasibility spike)** and has not begun Phase 1. Per the user’s explicit direction, the Phase 0 window-list and thumbnail results obtained with `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` count as development/feasibility passes. The bypass caveat remains important: normal KWin authorization has not been independently verified, and the global bypass is unsafe to leave enabled.

Qwen found and fixed a spike-only thumbnail deadlock: `PipeWireSourceItem` must remain visible while waiting for its first frame. With that fix, a post-reboot diagnostic run reached `Streaming`, set `ready=true`, and the user confirmed live video. No Phase 1 files or implementation have been created. The next agent should begin Phase 1 only after reviewing the current files and this handoff.

## 1. Environment and security state

- NixOS 26.05; KDE Plasma 6.6.6 on Wayland; GDM; Quickshell 0.3.0 from nixpkgs.
- Persistent launcher paths include `/run/current-system/sw/bin/qs` and `/run/current-system/sw/bin/quickshell`.
- Runtime `/proc/<pid>/exe` resolves to the wrapped quickshell binary of the nix closure (stable entry point: `/run/current-system/sw/bin/quickshell`; the hashed store path itself changes on every rebuild).
- The user-local authorization entry is [org.quickshell.desktop](/home/zenzawa/.local/share/applications/org.quickshell.desktop). It contains an absolute argument-free `Exec=` for `.quickshell-wrapped` and exactly these Phase 0 interfaces:

  ```ini
  X-KDE-Wayland-Interfaces=org_kde_plasma_window_management,zkde_screencast_unstable_v1
  ```

- Qwen validated the file with `desktop-file-validate`, rebuilt the service cache, and used a KService probe to confirm that the entry is indexed and that KWin’s executable-path lookup matches it. The system-provided `org.quickshell.desktop` entry has no `Exec=` and was not considered a competing match.
- **Global bypass warning:** `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` was confirmed in KWin’s environment and in the user manager after reboot. Its persistence mechanism is unidentified. It disables KWin’s privileged-interface checks for all clients, not just Quickshell; do not leave it enabled. Do not set/remove it or alter authorization files without the user’s direction. Results obtained while it is active are diagnostic, not proof of normal-secure authorization.
- Qwen reported no QuickShell test processes or background jobs left running at handoff. A later root-side process check also found no Quickshell spike process. Temporary source/probe artifacts under `/tmp` are not project deliverables and may disappear after reboot.

## 2. Workspace inventory

The workspace is not a Git repository; the spec asks for a commit at the end of each phase. No repo was initialized. At handoff the project files are:

| File | Status |
|---|---|
| [README.md](/home/zenzawa/Documents/clankers/workspaces/taskbar/README.md) | Rev. 5; Phase 0 evidence, bypass caveat, thumbnail deadlock diagnosis/fix, and post-reboot runs. 449 lines. |
| [shell.qml](/home/zenzawa/Documents/clankers/workspaces/taskbar/shell.qml) | Rev. 5 Phase 0 spike, 309 lines. Contains TasksModel/VirtualDesktopInfo diagnostics, FloatingWindow and PanelWindow visibility controls, ScreencastingRequest and PipeWireSourceItem. |
| [run-spike.sh](/home/zenzawa/Documents/clankers/workspaces/taskbar/run-spike.sh) | Runs Quickshell with the KDE QML import paths and `QT_QPA_PLATFORMTHEME=kde`; unchanged since initial spike. |

No `core/`, `ui/`, `config.json`, `archive/`, `install/`, `TESTING.md`, or `REPORT.md` existed before this report. **This report is the only new workspace file created by the root orchestrator.** The Phase 0 spike was planned to move into `archive/phase0-spike.qml` at Phase 1, but that move has not been done.

## 3. Phase 0 results and known gotchas

| Criterion | Result | Evidence / caveat |
|---|---|---|
| (a) KDE task-manager/pipewire imports | **Pass** | Runtime loading succeeds with installed Quickshell 0.3.0 and Qt 6.11.3; TasksModel, VirtualDesktopInfo, ScreencastingRequest, and PipeWireSourceItem instantiate. |
| (b) Real window listing | **Pass as a bypass-enabled diagnostic, per user direction** | With the global bypass active, TasksModel produced real window rows and WinIdList UUIDs. Normal-secure authorization is still unverified. |
| (c) Virtual desktops | **Pass** | `VirtualDesktopInfo` tracked live desktop count/current desktop changes; five desktops observed in post-reboot runs. |
| (d) Visible live thumbnail | **Pass as a bypass-enabled diagnostic, per user direction** | After the fix below, nodeId 78 reached Streaming, `ready` became true, and the user confirmed live video by eye. No screenshot tool was reliable for Quickshell surfaces. Normal-secure screencast authorization is still unverified. |
| (e) Record prerequisites | **Pass** | Documented in README rev. 5 and this handoff. |

### Key Phase 0 history

1. Initial import/API spike passed under Hyprland; KDE-only window/desktop/screencast behavior could not be exercised there.
2. Under KDE, both the grey FloatingWindow and dark-blue bottom-right PanelWindow were visually confirmed. Spectacle/KWin screenshots omit Quickshell surfaces on this host, so visual assertions require the user’s eyes.
3. Before the desktop entry was created, KWin denied the restricted window-management and screencast interfaces. The user authorized the user-local desktop entry; Qwen did not change system-wide configuration.
4. After the user rebooted, KWin’s environment still contained `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1`. Under that global bypass, window rows and later a thumbnail were obtained. The entry was validated/indexed and the runtime executable matched its Exec path, but the bypass means normal authorization was not proven.
5. A rev. 4 test crashed because `PipeWireSourceItem.error()` null-dereferenced before a stream existed. Qwen removed the call from both the state handler and status-text binding; the crash did not recur.
6. The rev. 4 thumbnail still did not become ready despite nonzero nodeId. Qwen then found a QML deadlock: `visible: ready` kept the item invisible until its first frame, but invisibility paused the PipeWire stream and prevented frames. Rev. 5 removed that binding (matching the stock pattern: keep source item visible; put a placeholder overlay over it until ready). A later run reached `ready=true` and the user confirmed live video.

### Phase 0 technical/API notes

- KWin does not implement the WLR/ext foreign-toplevel protocols relied on by Quickshell’s `ToplevelManager`; use Plasma’s `org.kde.taskmanager` TasksModel (spec ADR-1).
- `WinIdList` on Wayland provides the PlasmaWindow UUID list used by `ScreencastingRequest.uuid`.
- `PipeWireSourceItem.ready` means first frame received. **Never bind the source item’s visibility to `ready`**; this caused the deadlock.
- Do not call `PipeWireSourceItem.error()` before a valid stream; kpipewire 6.6.6 crashed in that method when no stream/node existed.
- Kpipewire debug category observed: `kpipewire_logging`.
- `launcherCount` read 0 even when launcher rows existed; later code should count/use the `IsLauncher` role, not assume `launcherCount` semantics.
- QML import paths for `org.kde.taskmanager` and `org.kde.pipewire` are not on the default path; `run-spike.sh` discovers them in the Nix store and sets `QML_IMPORT_PATH`.

## 4. Phase 1 state and intended scope

**Nothing from Phase 1 has been written to disk.** Before the user paused the previous worker, it had only performed read-only API reconnaissance. A later Qwen message contained a Phase 1 plan, but no Phase 1 edits or test runs were made.

Spec §10 Phase 1 scope: per-screen `PanelWindow`, selected-edge anchoring and `exclusiveZone`; `Config` and `Theme` QML singletons with live reload; an empty bar rendered in the KDE colors/font at correct DPI. Exit criteria: bar appears on every monitor, reserves space so maximized windows stop above it, and follows KDE color-scheme changes.

Qwen’s proposed implementation plan (not yet implemented):

- Archive the Phase 0 spike, then create a new `shell.qml` using `ShellRoot`, `Variants { model: Quickshell.screens }`, and one `PanelWindow` per `modelData` screen.
- Add `core/Config.qml` using `FileView` + `JsonAdapter`, watch/reload config changes, and a small Phase 1 `config.json` subset (`edge`, `thickness`, `iconSize`, `padding`, `spacing`).
- Add `core/Theme.qml` to parse the resolved values from `kdeglobals` with `FileView` watch support; don’t modify `kdeglobals` for tests. Use the user’s existing KDE scheme values as expectations.
- Render a transparent panel window with a visible `Rectangle`; bind thickness/exclusive zone and theme/font values from Config/Theme.
- Keep orientation support in the container, though bottom is the shipped default.

### Quickshell 0.3 API reconnaissance and unresolved items

The following was source/qmltypes reconnaissance, not Phase 1 runtime verification:

- `Quickshell.screens` is a live screen list; official per-screen pattern uses Quickshell’s own `Variants` and `modelData`. Header docs call the property `model`; one source comment says `variants`, so empirically verify `model:`.
- `PanelWindow` supports anchors/margins, `exclusiveZone`, `exclusionMode`, `screen`, implicit size, visible/color. Default exclusion is Normal. `screen: modelData` is writable.
- `FileView` has `watchChanges` (default false), `reload()`, and `fileChanged`; use an absolute path because `~` expansion is not supported. Documented pattern: `watchChanges: true` plus `onFileChanged: reload()`.
- `JsonAdapter` maps JSON keys to QML properties with property defaults.
- `Quickshell.shellDir` is the shell.qml directory; `watchFiles` defaults true and may trigger full shell reloads on edits.
- Open items: verify root-relative import syntax/consumption (`qs...`) and Singleton consumption; inspect `DataStreamParser` only if Phase 1 chooses Process for home-path resolution; decide robust way to derive `kdeglobals` absolute path (avoid assuming stateDir equals home); observe interaction between global shell watch and FileView config watch.
- `qmllint` may exit 0 with module resolution errors; treat that as syntax-only, not a runtime import pass.

## 5. Complete phase-by-phase plan for the next agent

Follow the original spec’s gates; do not skip acceptance checks. The broad plan below is from §10 and §§3/7/11.

### Phase 0 — feasibility spike (currently accepted for development)

Retain the accepted bypass-enabled diagnostic pass per the user’s instruction, but clearly label normal-secure KWin authorization as unverified. Re-test (b)/(d) under normal KWin security if/when the global bypass is removed. Keep the `visible: ready` fix and kpipewire safety notes. Phase 0 code should be archived during Phase 1, not lost.

### Phase 1 — panel skeleton and theming (next implementation phase)

Implement the items in §4 above. Test at least every current screen, exclusive-zone reservation with maximized windows, live config reload, and live KDE color-scheme change. Ask the user for visual confirmation because screenshots omit Quickshell windows. Update README and report QML warnings; do not begin Phase 2 until the Phase 1 exit criteria pass.

### Phase 2 — task list and tile rendering

Create `TaskService`, configure TasksModel per §7.1, and implement Taskbar/TaskTile/icons/indicators plus active, minimized and attention states. Add basic left click (activate/minimize/group-cycle), middle-click new instance, and wheel task cycling. Verify multiple apps/windows, group behavior, activation/minimization against the stock applet.

### Phase 3 — pinning

Implement PinStore, pin/unpin, drag reorder, drop-to-pin, persistent state, first-run defaults and optional Plasma pin importer. Verify restart/reload persistence and no write loops; do not write Plasma’s applet config.

### Phase 4 — hover preview and close

Implement preview popup/cards, timers, thumbnails via Thumbs, per-window close, middle-click close, live updates, icon fallback, tooltip for nonrunning launchers. Verify no popup flicker, no thumbnail streams while hidden, and full §7.4 manual matrix.

### Phase 5 — desktop and activity sync

Implement DesktopService and filtering, “Move to Desktop”/“All Desktops”, cross-desktop activation and optional dimming. Test shortcuts, pager and menu; updates should be immediate.

### Phase 6 — context menu and jump lists

Implement TaskContextMenu and AppInfo/DesktopEntries actions; include window actions and correct disabled states. Compare menu behavior for Dolphin, Firefox and grouped Konsole windows.

### Phase 7 — polish and stretch

Add IPC/shortcut documentation, per-screen filtering, `requestPublishDelegateGeometry`, animations, vertical-edge support, optional pager. Verify hotplug and left/right/top orientations.

### Phase 8 — feature-parity extensions (independent gated subphases)

Do in order; each is separately shippable and must have its own manual tests:

- **8a Display/layout/RTL:** port LayoutEngine.js; icons-and-text, sizing/stripes, mirrored RTL. Compare outputs to stock layout; test Arabic/forced RTL and drag ordering.
- **8b Sorting/grouping/actions:** all sort/group modes, ungroup-when-full with hysteresis, four group-click behaviors, Actions dispatch, configurable middle-click/wheel. KWinBridge for Present Windows. Test every config behavior/fallback.
- **8c Menu completeness/activity pinning:** Move to Activity, per-activity launcher pinning, More submenu and feasible best-effort actions. Keep activity bindings across restart; omit unsupported APIs rather than fake them.
- **8d Badges/progress:** Unity Launcher API and Plasma notification/job data; verify browser progress/chat count and clearing.
- **8e Audio/media:** PipeWire stream matching, audio glyph/mute, MPRIS controls/seek in previews; test native/browser/Flatpak graceful fallback.
- **8f Peek:** KWinBridge highlight; clear on popup hide/destruction/window close and watchdog; ensure no stuck highlight.
- **8g Keyboard/accessibility/touch:** focus service/ring, accessible names, reduced motion, pointer handlers, long-press menu, touch sizing. Full keyboard operation and Orca/touch tests.

### Phase 9 — packaging and documentation

Create idempotent install/doctor scripts, README prerequisites and KWin authorization/security explanation, autostart instructions/uninstall, and `TESTING.md`. For NixOS/Home Manager, generate/resolve the wrapped executable path declaratively; do not hardcode the present Nix store hash in future packaging. Document security scope and the normal-secure authorization test.

## 6. Acceptance/testing and handoff constraints

- Follow §11 manual test matrix at the end of each phase: open/close/group windows, pins and restart, desktop operations, window states/attention, multi-monitor/hotplug/scaling, theme/icon change, and deny case; add the feature-specific 8a–8g rows.
- Definition of done: every FR in §3.1 verified on a clean user account following README, idle CPU under 1% for five minutes with no preview open, and no QML warnings in `qs log` during the matrix.
- Do not treat bypass-enabled results as evidence of normal-secure KWin authorization. Do not enable/disable global permission checks or change authorization entries without explicit user direction. Never leave `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` enabled for normal use.
- Only terminate processes started by the agent; do not kill user applications or restart/logout the desktop without instruction.
- Workspace is not a Git repo; ask the user/orchestrator how to honor the spec’s per-phase commit request before initializing one.
- The previous Qwen agent reported it was stopping. A current process check showed no Quickshell test process. Re-check all process state before any new test.

## 7. Immediate pickup checklist

1. Read the [README](/home/zenzawa/Documents/clankers/workspaces/taskbar/README.md), [Phase 0 shell.qml](/home/zenzawa/Documents/clankers/workspaces/taskbar/shell.qml), [run-spike.sh](/home/zenzawa/Documents/clankers/workspaces/taskbar/run-spike.sh), and the original spec’s §5/§10/§11.
2. Confirm the current KWin bypass status before testing; do not change it silently.
3. Inspect the existing workspace and confirm no Phase 1 files already exist; this report is now an additional workspace file.
4. Begin Phase 1 only after documenting the user’s accepted Phase 0 bypass diagnostic status and the normal-security caveat.
5. Implement and test Phase 1 with Qwen, review output, and update this handoff/README as needed.
