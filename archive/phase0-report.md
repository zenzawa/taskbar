# Quickshell KDE-Style Taskbar — Phase 0 (Feasibility Spike, rev. 5)

> **Archived 2026-12-22** (Phase 1 close-out). Historical Phase 0 evidence.
> File references below are outdated: the spike now lives at
> `archive/phase0-spike.qml` and the dev runner is `run.sh` (successor of
> `run-spike.sh`). Current status: see the project `README.md`.

Status: **Phase 0 spike — all gates (a)–(e) passed as bypass-enabled diagnostics
(rev. 5).** Criteria (a) and (c) are runtime-verified under **KDE Plasma 6.6.6
(Wayland)**. Criteria (b) and (d) are recorded as **PASS (bypass-enabled
diagnostic)** per the user's instruction of 2026-12-22: both ran while the global
`KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` debug bypass was active. **Normal KWin
authorisation remains unverified** — the bypass disables permission checks for every
client system-wide and must not be left enabled. The rev. 4 blocker for (d) —
`ready` never becoming true — is **root-caused and fixed** (rev. 5): the spike's
`visible: ready` binding deadlocked the kpipewire stream (hidden item → stream
PAUSED → KWin produces zero frames → `ready` never true → item never visible);
removing the binding (the stock applet pattern) made the 07:48 run stream live
video end-to-end, user-confirmed by eye. Phase 1 stays gated until (b)/(d) are
re-shown under normal KWin authorisation (bypass removed + reboot + re-test).

Rev. 5 (2026-12-22): (d) root cause (visibility/stream deadlock, source-verified
in kpipewire 6.6.6 + KWin 6.6.6), spike fix, and the passing 07:48 run — see
"Root cause of the rev. 4 (d) failure + Run 3" below.

Rev. 4 (2026-12-22): post-reboot diagnostic runs under the global KWin bypass, crash
root-cause + `error()` fix, and verification re-run — see "Post-reboot diagnostic
runs" below.

Rev. 2 (follow-up): `shell.qml` now selects a real window's uuid from the `WinIdList`
role, feeds it to `ScreencastingRequest`, and renders `PipeWireSourceItem` in a visible
test window with a clear status/fallback when no window or no stream is available.
All APIs used were verified against installed artifacts and Plasma/Quickshell sources
(see "API verification" below).

Spec: `Quickshell KDE-Style Taskbar Spec & Implementation Plan` v1.1 (§10 Phase 0, §2, §8).

## Files

- `shell.qml` — the spike: imports `org.kde.taskmanager` + `org.kde.pipewire`,
  instantiates `TasksModel` (seeded launcher list), `VirtualDesktopInfo`,
  `ScreencastingRequest`, `PipeWireSourceItem`; logs model count, desktop changes,
  and nodeId every 2 s. Scans the model for the first window task, takes
  `WinIdList[0]` as the screencast uuid, and shows a 360×220 test window
  (bottom-right) that renders the live source when `ready`, otherwise a status
  text (uuid / nodeId / ready / state, or a "pending KDE session" note
  when no window uuid exists). Rev. 4: the `error()` diagnostic was removed from
  both call sites — kpipewire 6.6.6 null-derefs it before a stream exists.
  Rev. 5: the `PipeWireSourceItem` is **always visible** (the `visible: ready`
  binding was removed — it deadlocked the stream; see Run 3 below); the status
  overlay switches on `!ready` instead; the 2 s timer logs
  `state/ready/nodeId/fd/streamSize/usingDmaBuf`; target-row selection logs
  `AppName/IsMinimized/IsActive`; `onStateChanged` diagnostics added.
- `run-spike.sh` — discovers the KDE QML dirs in `/nix/store`, sets
  `QML_IMPORT_PATH` and `QT_QPA_PLATFORMTHEME=kde`, runs quickshell ephemerally via
  `nix shell nixpkgs#quickshell -c qs -p <this dir>`. Makes **no** profile/system changes.

## Environment findings (verified 2026-12-21)

| Item | Finding |
| --- | --- |
| OS | NixOS 26.05 (system `nixos-system-senzawa-26.05.20261218.048a61b`) |
| Current session | **KDE Plasma 6.6.6 (Wayland)** for the rev. 3 spike tests — `XDG_CURRENT_DESKTOP=KDE`, `XDG_SESSION_DESKTOP=plasma`. The rev. 2 evidence below was collected under Hyprland 0.55.4 and is historical. |
| Plasma | plasma-workspace / plasma-desktop / kwin **6.6.6** in system closure |
| Quickshell | **not installed** in the system or user profile. nixpkgs (same revision) provides **quickshell 0.3.0**, builds from cache. Verified: `Quickshell 0.3.0 (revision tag-v0.3.0)` |
| Qt compatibility | libtaskmanagerplugin.so requires `Qt_6.11`; nixpkgs qtbase = **6.11.3** → quickshell and plasma-workspace link the same Qt. **Compatible.** |
| `org.kde.taskmanager` QML module | `/nix/store/*-plasma-workspace-6.6.6/lib/qt-6/qml/org/kde/taskmanager` (NOT on any default import path — `QML_IMPORT_PATH` required, handled by `run-spike.sh`) |
| `org.kde.pipewire` QML module | `/nix/store/*-kpipewire-6.6.6/lib/qt-6/qml/org/kde/pipewire` (`PipeWireSourceItem`, props `nodeId/state/ready/fd...`, method `error()`) |
| Stock applet reference | Spec's golden path `/usr/share/plasma/plasmoids/org.kde.plasma.taskmanager/` **does not exist on NixOS** (only `org.kde.plasma.icontasks` metadata.json is installed). Upstream source location on the `Plasma/6.6` branch of the plasma-desktop repo is **`applets/taskmanager/qml/`** (verified by shallow clone; the spec's `contents/ui/` path is the older layout). Sources were cloned to `/tmp/pd-src` (ephemeral) and used to verify the thumbnail pattern. |
| KWin authorisation reference | `/run/current-system/sw/share/applications/org.kde.plasmashell.desktop` has `X-KDE-Wayland-Interfaces=org_kde_plasma_window_management,org_kde_kwin_keystate,zkde_screencast_unstable_v1,org_kde_plasma_activation_feedback,kde_lockscreen_overlay_v1` — confirms the spec's §8 interface list. |
| Plasma session availability | The rev. 3 tests ran in a KDE Plasma 6.6.6 Wayland session, so session availability is no longer a blocker. *(Historical, rev. 2: `plasma.desktop` existed in the `plasma-workspace-6.6.6-sessions` store path but was not linked into `/run/current-system/sw/share/wayland-sessions`, and GDM only offered Hyprland.)* |

## API verification (static, from installed `taskmanager.qmltypes`)

Exports confirmed: `TasksModel`, `AbstractTasksModel`, `VirtualDesktopInfo`,
`ActivityInfo`, `ScreencastingRequest`, `Screencasting`, `RegionFilterMode`.

- `TasksModel` properties incl. `count, launcherCount, launcherList, groupMode,
  groupInline, sortMode, virtualDesktop, activity, filterByVirtualDesktop,
  filterByScreen, filterNotMinimized, separateLaunchers, hideActivatedLaunchers,
  screenGeometry, ...`; methods incl. `requestActivate, requestClose,
  requestNewInstance, requestToggleMinimized, requestVirtualDesktops,
  requestAddLauncher, requestRemoveLauncher, requestPublishDelegateGeometry,
  move, syncLaunchers, ...`; enums `GroupMode{GroupDisabled,GroupApplications}`,
  `SortMode{SortDisabled,SortManual,SortAlpha,SortVirtualDesktop,SortActivity,SortLastActivated,...}`.
- Roles (via `AbstractTasksModel.AdditionalRoles`): `AppId, AppName, GenericName,
  LauncherUrl, LauncherUrlWithoutIcon, WinIdList, IsWindow, IsStartup, IsLauncher,
  IsActive, IsClosable, IsMinimized, IsVirtualDesktopsChangeable, VirtualDesktops,
  IsOnAllVirtualDesktops, IsDemandingAttention, AppPid, StackingOrder, LastActivated, ...`
  — all role names the spec names exist.
- `VirtualDesktopInfo`: `currentDesktop, numberOfDesktops, desktopIds, desktopNames,
  desktopLayoutRows, navigationWrappingAround` + change signals.
- `ScreencastingRequest`: props `uuid` (rw), `outputName` (rw), `nodeId` (ro uint) + signals.

Additional verification for the thumbnail path (rev. 2):

- **`WinIdList` role value type (Wayland):** `waylandtasksmodel.cpp` (plasma-workspace
  Plasma/6.6) returns `QVariantList{window->uuid}` — a one-element list of QString.
  The enum's doc comment ("ids only useful within the same process") is stale;
  `screencastingrequest.h` documents `uuid` as `PlasmaWindow::uuid` with
  `@see TasksModel::WinIdList`, and KWin's screencast protocol uses the same uuid,
  so it is cross-process meaningful.
- **Stock applet pattern (Plasma/6.6 `applets/taskmanager/qml/`):** `Task.qml` binds
  `mainItem.windows = model.WinIdList`; `ToolTipInstance.qml` derives
  `winId = windows[index]`; `PipeWireThumbnail.qml` does
  `ScreencastingRequest { uuid: winId }` + `PipeWireSourceItem { nodeId: request.nodeId }`
  and exposes `ready` as "hasThumbnail". The spike replicates exactly this.
- **Quickshell 0.3.0 `PanelWindow`** (source `src/window/panelinterface.hpp`, tag v0.3.0):
  `anchors { left, right, top, bottom }`, `margins`, `exclusiveZone`, `exclusionMode`,
  `aboveWindows`; from `QsWindow`: `visible`, `color`, `implicitWidth/implicitHeight`
  (plain `width`/`height` are deprecated — warnings observed in the first rev. 2 run
  and fixed), `contentItem`. Children of a `PanelWindow` become its content.
- **`PipeWireSourceItem`** (installed `KPipeWire.qmltypes`): props `nodeId`, `state`,
  `ready`, `fd`, `streamSize`, …; method `error()` (not a property).

## [HISTORICAL] Spike run under the earlier Hyprland session — rev. 2 evidence

> **Historical — superseded.** This is the rev. 2 evidence collected under the earlier
> Hyprland session. The current KDE Plasma 6.6.6 results are in the "KDE Plasma
> session testing" section below; this block is kept for reference only.

`./run-spike.sh` (2026-12-21 17:53; rev. 2 re-run 18:02 — identical results plus the
test window, no deprecation/QML errors):

```
INFO: Launching config: ".../taskbar/shell.qml"
WARN org.kde.plasma.libtaskmanager: The PlasmaWindowManagement protocol hasn't
     activated in time. The client possibly got denied by kwin? Check kwin output.
DEBUG qml: [phase0] launcherList changed -> ["applications:org.kde.dolphin.desktop","applications:org.kde.konsole.desktop"]
DEBUG qml: [phase0] tasks.count changed -> 2
DEBUG qml: [phase0] row0 AppId:  | IsWindow: false | IsActive: false
DEBUG qml: [phase0] shell.qml loaded — import org.kde.taskmanager OK
DEBUG qml: [phase0] TasksModel: object | VirtualDesktopInfo: object | ScreencastingRequest: object | PipeWireSourceItem: object
WARN org.kde.plasma.libtaskmanager: Failed to determine whether virtual desktop
     navigation wrapping is enabled: "The name is not activatable"
DEBUG qml: [phase0] tasks 2 launchers 0 desktop undefined of 0   (repeats every 2 s)
```

Interpretation:

- **Import + instantiation work** with only `QML_IMPORT_PATH` set; no other env needed
  (`QT_QPA_PLATFORMTHEME=kde` caused no errors; a benign portal warning about
  `org.quickshell` app-ID registration appeared).
- The model pipeline works end-to-end locally: seeded launchers produced rows with
  readable roles. `preferred://browser` was dropped by libtaskmanager (no default
  browser resolvable in this session) — 3 seeded → 2 rows. No window tasks exist
  under Hyprland, so the uuid scan finds none and the test window shows the
  "pending KDE session" status text — the required graceful degradation (spec §3.2).
- The exact spec-predicted diagnostic appeared ("PlasmaWindowManagement protocol
  hasn't activated in time…") because Hyprland does not implement the KDE protocol.
  `VirtualDesktopInfo` likewise reports nothing ("The name is not activatable").
  Both are expected under Hyprland and say nothing about a KDE session.
- Note: `launcherCount` read 0 while `count` was 2 — semantics of `launcherCount`
  need re-checking in Phase 3 (possibly counts only *visible/active* launchers).

## Gate criteria (spec §10 Phase 0)

| # | Criterion | Status (KDE Plasma 6.6.6 Wayland, rev. 5) |
| --- | --- | --- |
| (a) | `org.kde.taskmanager` import succeeds | **PASS — runtime-verified** (quickshell 0.3.0 + Qt 6.11.3; Hyprland and KDE sessions) |
| (b) | `count` matches open windows after §8 authorisation | **PASS (bypass-enabled diagnostic)** — 2026-12-22: with the global `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` bypass active, the model delivered real window rows (count tracked 3→5 live; `WinIdList` uuids fed the screencast chain; no "denied"/"hasn't activated" warnings). Per user instruction this counts as a Phase 0 development/feasibility pass. **Caveat:** normal KWin authorisation is NOT verified — the bypass is global/unsafe and must be removed; the authorisation desktop file is in place, validated and sycoca-indexed; a live re-test under normal security is pending |
| (c) | Desktop changes reflected live | **PASS — runtime-verified** under KDE; `desktop <uuid> of 5` tracked live desktop switches (verified across three switches; session restored to index 2) |
| (d) | Thumbnail renders for a visible window | **PASS (bypass-enabled diagnostic)** — 2026-12-22 07:48 run (rev. 5 fix): `nodeId -> 78` delivered, kpipewire stream `unconnected → connecting → paused → streaming` in ~110 ms, `ready -> true` on the first DMA-BUF frame, `THUMBNAIL RENDERING` logged, live video **user-confirmed by eye** in the test window for the full 30 s. Root cause of the earlier failure (rev. 4 runs): the spike's `visible: ready` binding deadlocked the stream — see Run 3 below. **Caveat:** ran under the global bypass; normal KWin authorisation for `zkde_screencast_unstable_v1` is NOT verified — re-test after bypass removal + reboot |
| (e) | Record what each needed (env/packages/keys) in README | **PASS** — this file; see "KWin authorisation" + "User-side KDE test" below |

Rev. 2 note on (d): the chain uuid(`WinIdList[0]`) → `ScreencastingRequest.uuid` →
`nodeId` → `PipeWireSourceItem` in a visible 360×220 test window is implemented and
runs without error; under Hyprland it degrades to the status text as designed. The
remaining KDE-session check is purely observational (see step 4 below).

## KDE Plasma session testing (rev. 3, 2026-12-21 evening)

The spike was re-run under a **KDE Plasma 6.6.6 Wayland** session
(`XDG_CURRENT_DESKTOP=KDE`, `XDG_SESSION_DESKTOP=plasma`; output eDP-2, 2560×1600)
via `run-spike.sh` (quickshell 0.3.0 from the nix store, built against Qt 6.11.3).

### Window rendering — corrected finding

Both quickshell window types **render correctly under KWin** (confirmed by the user
by eye, not by screenshot):

- `FloatingWindow` (xdg-toplevel): the grey 420×260 "Phase 0 Thumbnail Test" window,
  centre screen (runs 6–8, 10, 11).
- `PanelWindow` (wlr-layer-shell): the dark-blue 360×200 bottom-right panel above the
  taskbar (runs 10, 11). KWin sends the layer-shell configure (`0→360×200`, within
  ~1 s of launch), quickshell acks it, and the surface is mapped and visible.

An earlier conclusion that "PanelWindow does not render under KWin" was **wrong**. It
rested on (i) screenshot pixel analysis, which is invalid here, and (ii) a "not
visible" report for a run that never actually launched quickshell (empty log, dead
job). Both window types are kept in `shell.qml` as live visibility controls.

### Harness limitation — screenshots omit quickshell surfaces

`spectacle -b -n -f` (KWin ScreenShot) captures waybar and konsole correctly but
**never includes quickshell windows**, in any run, even when the user confirms they
are on screen. (Root cause not identified; the animated wallpaper also makes
full-screen pixel diffs unreliable.) **Consequence:** visibility of quickshell
surfaces must be confirmed by a human observer, not by screenshots. This affects only
the verification harness, not the taskbar itself.

### KWin authorisation mechanism (from kwin Plasma/6.6 source)

KWin blacklists sensitive Wayland interfaces for unauthorised clients
(`src/wayland_server.cpp`, `interfacesBlackList`): `org_kde_plasma_window_management`,
`org_kde_kwin_fake_input`, `zkde_screencast_unstable_v1`,
`org_kde_plasma_activation_feedback`, `kde_lockscreen_overlay_v1`. For a blacklisted
interface KWin consults a desktop file that lists the interface in
`X-KDE-Wayland-Interfaces` (`src/wayland_server.cpp` `allowInterface` →
`src/utils/serviceutils.h`): if the client declares a security-context app-id it is
matched by that app-id; otherwise — the case for a native, unsandboxed client like
quickshell — its executable path (`/proc/<pid>/exe`) is matched against the **first
  token of the desktop file's `Exec=`**, canonicalised. `org.quickshell` originally
  had no such desktop file, so it was denied. **Update (rev. 4):** the user created
  `~/.local/share/applications/org.quickshell.desktop` (2026-12-21; validated;
  sycoca-indexed), and separately enabled the `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1`
  debug bypass globally (present in KWin's environment from the 2026-12-22 boot).
  The bypass **must be removed** — it disables KWin permission checks for every
  client system-wide. The 2026-12-22 runs used it, so they are diagnostic-only:
  normal-security authorisation via the desktop file is still unverified (live
  re-test after bypass removal + reboot is the pending gate check).

### Minor semantics confirmed

- `launcherCount` reads **0** even when the model holds launcher rows; count rows
  with the `IsLauncher` role instead (re-check in Phase 3).
- `PipeWireSourceItem.ready` = first frame received (kpipewire), not "stream opened".
  **Never bind item visibility to `ready`** — an invisible item keeps the
  kpipewire stream PAUSED, which stops KWin from producing frames, so `ready`
  can never become true (the rev. 4 failure; fixed in rev. 5). The stock
  applet keeps the source item visible and switches content on the `ready`
  (hasThumbnail) alias instead.

## Post-reboot diagnostic runs (rev. 4, 2026-12-22)

Two spike runs were made after the 2026-12-22 reboot. **The global
`KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` bypass was active for both**, so every result
is diagnostic-only with respect to authorisation.

### Bypass status (recorded — do not leave enabled)

- Present in KWin's process environment (evidence: `/tmp/kwin-environ.txt`, read
  06:31 from the kwin wrapper's `/proc/<pid>/environ`) and in
  `systemctl --user show-environment`.
- NOT found in any standard persistence location checked: `/etc` (recursive),
  `/etc/environment` (absent), `~/.config/environment.d/10-home-manager.conf`,
  `/etc/environment.d/`, `/etc/security/pam_env.conf`, systemd system/user
  configs, the system-manager environment, `user@1000.service` drop-ins. The exact
  mechanism the user used remains unidentified — remove it via that mechanism.
- It disables KWin permission checks **globally for every client**.

### Desktop-file authorisation prerequisite (recorded)

- `~/.local/share/applications/org.quickshell.desktop` unchanged since 2026-12-21
  (297 B, mode 600); `desktop-file-validate` exit 0; `Exec=` targets
  `/nix/store/40wwmljicv8avxm2hrbf8zaimjjw1i9s-quickshell-0.3.0/bin/.quickshell-wrapped`
  (store path present); both required interfaces listed.
- The spike process's `/proc/<pid>/exe` matched that `Exec=` path exactly during
  the runs (pid 10018 at 06:34).
- Sycoca indexing re-verified post-reboot: the cache stores strings in **UTF-16**
  (an ASCII grep is invalid — it finds nothing, even for dolphin); with
  `strings -el/-eb`, `org.quickshell.desktop` appears in **all four** current cache
  files, with counts comparable to `org.kde.dolphin.desktop`.
- The pre-reboot KService probe (KWin 6.6.6 Path A lookup) concluded the entry
  would authorise both interfaces under normal KWin; entry and mechanism are
  unchanged, so that conclusion stands — but a **live re-test under normal
  authorisation is still pending** (meaningless while the bypass is on).

### Run 1 — 06:34 JST (crashed)

- **(a) PASS** — `import org.kde.taskmanager OK`; all four types instantiated.
- **(b) diagnostic pass** — model tracked count 3→2→3; a real window row was found
  (row 2) and its `WinIdList` uuid fed the screencast chain. The "PlasmaWindowManagement
  hasn't activated in time" warning did **not** appear (consistent with it being a
  synchronous false positive; windows were delivered).
- **(c) PASS** — `VirtualDesktopInfo` live: `numberOfDesktops` changed 1→5.
- **(d) CRASH** — `thumb uuid -> {20516245-…} (row 2)` logged, `ScreencastingRequest`
  created, then quickshell **SIGSEGV'd** ~45 ms later, before any nodeId/ready line.
  Root cause (crash report `~/.cache/quickshell/crashes/4n74yzeqt/report.txt` +
  6.1 MB coredump): the status-text **binding** (shell.qml line 221,
  `pipewireSource.error()` inside the `text:` binding — the stack shows
  `QQmlBinding::doUpdate`, so line 221 was the actual crash site, not the line-192
  handler) called `PipeWireSourceItem::error()` → `PipeWireSourceStream::error()` →
  null-dereference in kpipewire 6.6.6 while no stream/node existed. The
  `onReadyChanged` handler (line 192) carried the same latent call.

### Fix (rev. 4) and Run 2 — 07:05 JST (verification re-run)

- **Fix:** both `error()` calls removed (status text now shows uuid/nodeId/ready/
  state only; the ready-log drops the error field). This is a spike-diagnostic bug,
  **not** an authorisation failure. Static check: `qmllint` (Qt 6.11.3) before/after
  — 0 errors both; diff = line shifts + removed error()-related warnings only.
- **Re-run result (30 s timeout, exit 124 = survived; no new crash artifacts):**
  - **(a)/(b)/(c) continue to pass diagnostically:** 5 tasks tracked live,
    `desktop 225d25a3-… of 5`, window rows with uuids; testWindow 420×260 visible,
    backingWindowVisible true, screen eDP-2.
  - **No crash.** The previous SIGSEGV site is gone.
  - **New progress:** `ScreencastingRequest nodeId -> 72` was delivered (uuid
    `{615aa07d-…}`, row 2 — the window set changed between scans, 3→5 tasks) — the
    screencast request was fulfilled under bypass, further than the crashed run got.
  - **(d) still NOT passed:** `ready` never became true within the ~18 s observation
    window — no `THUMBNAIL RENDERING` line, no frame received, so no thumbnail was
    observed; the status overlay kept showing (and re-evaluating) without crashing.
    Why nodeId 72 produced no frame is not yet diagnosed (candidates: target window
    not visible/on-screen at capture time, stream-setup latency, kpipewire issue).
    The user should also confirm by eye whether the test window showed live video or
    only the status text.
  - Benign pre-existing warning observed: `shell.qml:139` signal-handler parameter
    injection deprecation (`Parameter "nodeId" is not declared`) — left as-is
    (out of scope; the handler functions correctly).

### Root cause of the rev. 4 (d) failure + Run 3 — 07:48 JST (rev. 5, PASS)

**Root cause (source-verified, high confidence): the spike's own `visible: ready`
binding deadlocked the kpipewire stream.** Chain of evidence (kpipewire 6.6.6
source cloned at `/tmp/kpipewire-src`; KWin 6.6.6 from invent.kde.org):

1. `PipeWireSourceItem.ready` flips true **only on the first frame**:
   `processFrame()` → `updateTextureDmaBuf()`/`updateTextureImage()` →
   `setReady(true)` (`pipewiresourceitem.cpp`). Not on connect.
2. `itemChange(ItemVisibleHasChanged)` does
   `if (!isVisible()) setReady(false); d->m_stream->setActive(isVisible())`;
   `refresh()` also calls `setActive(isVisible())` at stream creation. With
   `visible: ready` and initial `ready == false`, the stream was created
   **inactive**.
3. KWin side (`src/plugins/screencast/screencaststream.cpp`, v6.6.6): a consumer
   stream in PAUSED state calls `m_source->pause()`, and `scheduleRecord()`
   drops frames unless the state is STREAMING — an inactive consumer gets
   **zero frames**.
4. Therefore: hidden item → stream PAUSED → KWin source paused → no frames →
   `ready` never true → item never becomes visible. Chicken-and-egg, entirely
   inside the spike QML. This also explains node 72's `info.state "suspended"`
   in the live pw-dump (its only consumer, plasmashell's `[init]` preview
   stream, was inactive).

**Rev. 4 hypotheses resolved by Run 3:** node/port contention with plasmashell's
consumer — **refuted** (KWin created a *fresh* node 78 for the same uuid; run 2
had 72). "Static/hidden target → no damage" — **refuted** (first frame arrived
~28 ms after streaming started; the target was active and unminimized
throughout: `IsActive: true`, `IsMinimized: false`).

**Fix (rev. 5, `shell.qml`):** removed `visible: ready` from
`PipeWireSourceItem` (always visible — the stock pattern); status overlay now
switches on `!ready`; added `onStateChanged` diagnostics + a `stateName()`
helper; the 2 s timer logs `state/ready/nodeId/fd/streamSize/usingDmaBuf`;
target selection logs `AppName/IsMinimized/IsActive`. `qmllint` (Qt 6.11.3):
exit 0, same warning classes as the rev. 4 baseline (import-resolution noise of
this lint environment), no new errors.

**Run 3 result (30 s, `timeout` exit 124 = survived; no crash artifacts; no
leftover processes):** run with
`QT_LOGGING_RULES="kpipewire6.debug=true;kpipewire_logging.debug=true;kpipewire.debug=true;kpipewire_vaapi_logging.debug=true"`
— the working kpipewire debug category is **`kpipewire_logging`**:

- **(a)/(b)/(c) continue to pass diagnostically:** 5 tasks tracked, live desktop
  tracking (`of 5`), testWindow 420×260 visible, screen eDP-2.
- Target: row 2 = **Chromium** (`{615aa07d-…}`, `IsMinimized: false`,
  `IsActive: true`) — an initial Konsole scan row was replaced before the
  request fired.
- `ScreencastingRequest nodeId -> 78` — **fresh node** (no contention with
  plasmashell's `plasma-screencast-72` consumer).
- kpipewire log: `state changed unconnected -> connecting` → `connecting ->
  paused` (transient, 28 ms) → `paused -> streaming`; streamSize negotiated
  2560×1543.
- **`ready -> true` ~28 ms after streaming started** → `THUMBNAIL RENDERING —
  criterion (d) candidate PASS`; DMA-BUF texture upload confirmed
  (`usingDmaBuf true`); stable `Streaming | ready true` for the remaining ~24 s.
- **User confirmed by eye: live window video rendered in the test window**
  (screenshots remain invalid for quickshell surfaces — see harness limitation
  above).
- Cosmetic note: during Connecting/Paused, `streamSize` reports garbage
  (3473457×6357089) — parameters are not negotiated yet. Phase 1 should guard
  any `streamSize`-derived layout on `ready`/Streaming state.

**Verdict: (d) PASSES as a bypass-enabled diagnostic.** The thumbnail pipeline
works end-to-end. Remaining gate work is authorisation verification under
normal KWin security (bypass removal + reboot + re-test), not the pipeline.

### Cleanup / artifacts

- All spike processes terminated by the runner timeout; no quickshell processes
  remained; the user closed the run-1 crash dialog (drkonqi).
- Artifacts: `/tmp/spike-phase0-postreboot.log` (run 1),
  `/tmp/spike-phase0-refix.log` (run 2), `/tmp/spike-phase0-diag.log` (run 3),
  `/tmp/kwin-environ.txt`, `/tmp/kpipewire-src/` (kpipewire 6.6.6 clone used
  for the root cause), `/tmp/pw-watch.sh` (pw-dump watcher helper, unused in
  the end),
  `~/.cache/quickshell/crashes/4n74yzeqt/` (+ coredump via `coredumpctl`).
- No config, bypass, desktop-file, or system changes were made by the agent.

## User-side KDE test (for criteria b–d)

> **Rev. 5 status:** step 1 is done and step 3's desktop file exists
> (`~/.local/share/applications/org.quickshell.desktop`, validated + sycoca-indexed).
> The 2026-12-22 runs used the user-enabled global
> `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` bypass, so (b)/(d) are recorded as
> bypass-enabled diagnostic passes only; the (d) thumbnail pipeline is now
> proven end-to-end (Run 3). **Remaining user-side steps:** (1) remove the
> bypass via whatever mechanism set it — it was NOT found in any standard env
> location checked (see "Post-reboot diagnostic runs" below) — and reboot;
> (2) re-run the spike (rev. 5 `shell.qml`) for the real (b)/(d) gate test
> under normal KWin authorisation. **Do not leave the bypass enabled.**

1. **Get a Plasma Wayland session — DONE (rev. 3).** The spike has already been run in
   a KDE Plasma 6.6.6 Wayland session, so no further session setup is needed.
   *(Historical: at rev. 2 the Plasma session file was installed but not exposed by
   GDM; that no longer applies.)*
2. **Install quickshell persistently** (recommended for authorisation, see below):
   add `quickshell` to `environment.systemPackages` or a user package in
   `configuration.nix`. (The ephemeral `nix shell` binary path changes on every
   update, which breaks the KWin authorisation match in step 3.)
3. **KWin authorisation (spec §8)**, NixOS-adapted — **NOT done; requires the user's
   explicit OK** (it edits a user config file and broadens permissions):
   - KWin authorises a blacklisted interface by matching the client's executable path
     (`/proc/<pid>/exe`) against the **first token of a desktop file's `Exec=`**,
     canonicalised (verified in kwin `wayland_server.cpp` / `serviceutils.h`).
   - Verified here: the running quickshell's `/proc/<pid>/exe` is
     `/nix/store/<hash>-quickshell-0.3.0/bin/.quickshell-wrapped` — the `qs` /
     `quickshell` launchers are small wrappers that exec it. So `Exec=` must target
     `.quickshell-wrapped`, **not** `bin/qs` or `bin/quickshell`; confirm with
     `readlink -f /proc/<pid>/exe` for the running spike's pid.
   - Create `~/.local/share/applications/org.quickshell.desktop` (name matches the
     client app-id; the match itself is on `Exec=`) with an **absolute, argument-free**
     `Exec=` set to that `.quickshell-wrapped` path and
     `X-KDE-Wayland-Interfaces=org_kde_plasma_window_management,zkde_screencast_unstable_v1,org_kde_plasma_activation_feedback`.
     `org_kde_plasma_window_management` unblocks **(b)**; `zkde_screencast_unstable_v1`
     unblocks **(d)**; `org_kde_plasma_activation_feedback` is for the taskbar's
     active-window state (Phase 1+, used by the stock KDE taskbar). The `keystate` /
     `lockscreen` entries in `org.kde.plasmashell.desktop` are plasmashell-specific
     and not needed here.
   - `kbuildsycoca6`, then fully restart quickshell. If still denied, log out/in once.
   - Security note: this authorises *every* quickshell process started from that
     binary to list windows and screencast them.
4. **Run the spike in the KDE session:**
   `QT_QPA_PLATFORMTHEME=kde QML_IMPORT_PATH=<plasma-workspace qml>:<kpipewire qml> qs -p <this dir>`
   (`run-spike.sh` does the path discovery; it works in any session).
   Pass looks like: `tasks <N>` where N = number of open windows, no
   "PlasmaWindowManagement … denied" warning, `desktop <i> of <n>` changing when
   switching desktops, and (for d) the bottom-right test window showing live video
   of a visible window, with log lines `thumb uuid -> <uuid>`,
   `ScreencastingRequest nodeId -> <nonzero>` and
   `THUMBNAIL RENDERING — criterion (d) candidate PASS`.

## Deviations / notes for later phases

- Workspace is **not a Git repository** (spec §0.5 asks for one commit per phase).
  Not initialised — awaiting orchestration direction.
- Golden-reference applet sources must be fetched from invent.kde.org (not installed
  as files on this NixOS system). On Plasma/6.6 they live at **`applets/taskmanager/qml/`**
  in the plasma-desktop repo (not `plasmoids/.../contents/ui/`); a shallow clone was
  used at `/tmp/pd-src` during rev. 2 verification.
- `launcherCount` semantics TBD (see evidence above).
- Quickshell 0.3.0 confirmed to support `qs -p <dir>` and named configs under
  `$XDG_CONFIG_HOME/quickshell/<name>/shell.qml` (spec §4 deployment path works).
