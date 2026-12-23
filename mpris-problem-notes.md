# MPRIS PropertiesChanged not received by Quickshell's Mpris service — problem notes for lead dev

Date: 2026-12-24 ~00:35 JST. Workspace: `/home/zenzawa/Documents/clankers/workspaces/taskbar`.
Status at time of writing: **investigation paused; no further actions taken.** Bar and emitter are still running (see "Runtime state").

## RESOLVED 2026-12-24 ~00:40 (lead-dev diagnosis, fix committed `5a05ae4`)

Root cause was in my test harness, not Quickshell: `emit_props()` built the signal with
`dbus_message_new_signal(OBJ_PATH, iface, "PropertiesChanged")`, putting the *player* interface
(`org.mpris.MediaPlayer2.Player`) in the message **header**. Per the D-Bus spec the header interface must be
`org.freedesktop.DBus.Properties`; the changed interface goes only in the first body string argument. Quickshell's
`DBusPropertiesInterface` subscription therefore never matched and `onPropertiesChanged` never fired — which is also why
the bus monitor showed `Interface=org.mpris.MediaPlayer2.Player Member=PropertiesChanged` (evidence item 5 above already
contained the answer). The NameOwnerChanged/sender-resolution theory was wrong.

Fixes applied: header interface → `PROPS_IFACE`; flush after send; position changes now announced with the spec's
`Seeked(x)` signal on the Player interface instead of a non-standard Position PropertiesChanged. Verified live:
Play/Pause via busctl flip `mediaStatus` between state=1 (Playing) and state=2 (Paused), and
`ipc call taskbar mediaControl chromium toggle` reaches the emitter (`CALL Play`) with the state following — i.e. the
QML control path the media-card buttons will use is verified end-to-end. Same commit also fixes the two MediaService
issues from lead-dev review (per-player `_lastPlay` keys; `playerForApp` using `playersByApp` with playing-first
preference). Sections below kept as the original investigation record.

---

## 1. What feature I am implementing (context)

Phase 8e of the KDE-style taskbar (spec §7.15 / §10 step 8e — audio & media):

- **Audio side (done, committed `68cfc88`, live-verified):** `services/AudioService.qml` tracks PipeWire stream nodes
  (`Pipewire.nodes.values` + `PwObjectTracker`), builds a `{pid, binary, name, muted, playing}` table, matches tasks by
  pid → binary → app name, detects "actively playing" via a pool of 8 `PwNodePeakMonitor` peak monitors (peak > 0.001),
  and toggles mute by writing `PwNodeAudio.muted` (writability verified live). Capture-stream exclusion filter matches
  the `application.name` / `node.description` props because Quickshell's own peak-capture stream shows QML `node.name`
  as ".quickshell-wrapped". Verified with an ffmpeg sine test (`playing=true` during tone, `false` at teardown).
- **Media side (service committed, UI not built):** `services/MediaService.qml` wraps the `Mpris` singleton's `players`
  model and matches a player to a task by `desktopEntry` (normalized) then by identity name, preferring a playing player,
  then most-recently-playing. The planned UI (next work item in 8e) is: speaker/mute glyph on tiles + preview card with
  click-to-mute, and a **media card** in the preview popup (cover art `trackArtUrl`, title/artist, prev / play-pause /
  next gated by `canGoPrevious` / `canPause` / `canGoNext`, seek bar only when position is supported), respecting
  `Config.showMediaControls`.
- **Verification problem:** this machine has **no real MPRIS players** (only activatable playerctld), so I built a
  synthetic emitter, `tools/mpris-emitter.c`, that registers `org.mpris.MediaPlayer2.clankertest` on
  `/org/mpris/MediaPlayer2` with both MPRIS interfaces plus `org.freedesktop.DBus.Properties` (Get/GetAll), logs every
  received control method as `CALL <member>` on stdout, and emits `PropertiesChanged` when state changes. `DesktopEntry`
  is `chromium.desktop` so it matches the taskbar's chromium tile; identity is "Clanker Test Player".

The blocker below concerns **live property updates** from that emitter (and by extension how the media card will reflect
playback state and track changes).

## 2. The exact problem, with evidence

**Symptom:** Quickshell discovers the fake player and reads its properties correctly at discovery time (GetAll), but
never reacts to `PropertiesChanged` signals afterwards. Playback state therefore stays frozen at whatever GetAll saw.

Evidence timeline (all timestamps 2026-12-24 JST; bar log `/tmp/qs-8e.log`, emitter log `/tmp/mpris-emitter.log`):

1. `00:22:30` probe: `mediaStatus: players=1 version=1 Clanker Test Player entry=chromium.desktop state=2 title=Clanker Test Track`
   → discovery + introspection + metadata demarshalling **work**. (`state=2` = Paused per the qmltypes enum
   `["Stopped","Playing","Paused"]`.)
2. `00:22:32` probe: `mediaFor(chromium,Chromium): matched identity=Clanker Test Player entry=chromium.desktop ...`
   → desktopEntry matching **works**.
3. Emitter-side state changes are real: after `busctl --user call ... org.mpris.MediaPlayer2.Player Play`,
   `busctl --user get-property ... PlaybackStatus` returns `s "Playing"`.
4. Quickshell side never updates: the same probe at `00:31:29` still reports `state=2` while the emitter is Playing.
5. The signal **is on the bus**: `busctl --user monitor` shows
   `Sender=:1.1058  Path=/org/mpris/MediaPlayer2  Interface=org.mpris.MediaPlayer2.Player  Member=PropertiesChanged`
   with body `MESSAGE "sa{sv}as"` (interface-name string, changed dict, empty invalidated array) — the spec-correct shape.
6. Quickshell's handler is never invoked: with `QT_LOGGING_RULES="quickshell.dbus.properties.debug=true;..."` the bar log
   contains many lines from category `quickshell.dbus.properties` (e.g. `Updated property ...:PlaybackStatus to ...Paused`,
   proving the category is live and the subscription code runs), but `grep -c "Received property change set"` = **0** —
   i.e. `DBusPropertyGroup::onPropertiesChanged` never fires for our signal.

**Source-level facts (from the Quickshell mirror, read this session):**

- [player.cpp](https://github.com/quickshell-mirror/quickshell/blob/master/src/services/mpris/player.cpp):
  `MprisPlayer` creates `DBusMprisPlayerApp`/`DBusMprisPlayer` with `address` = the service string the watcher passed,
  path `/org/mpris/MediaPlayer2`, session bus; `playerProperties.setInterface(this->player)` +
  `updateAllViaGetAll()` at construction. `bIsPlaying` is bound from `bPlaybackState`; `play()/pause()/togglePlaying()`
  gate on `canPlay`/`canPause` and call the D-Bus methods.
- [properties.cpp](https://github.com/quickshell-mirror/quickshell/blob/master/src/dbus/properties.cpp):
  `DBusPropertyGroup::setInterface` connects `DBusPropertiesInterface::PropertiesChanged` → `onPropertiesChanged`, which
  filters `interfaceName != this->interface->interface()` and then updates tracked properties. So the subscription exists;
  our signal simply never reaches it.
- [watcher.cpp](https://github.com/quickshell-mirror/quickshell/blob/master/src/services/mpris/watcher.cpp):
  players are keyed by the **well-known** service name (`org.mpris.MediaPlayer2.*` from NameOwnerChanged / initial
  registered-name list), and that well-known name is passed to `MprisPlayer` as the D-Bus *service* address.

**Leading hypothesis (UNTESTED — paused here):** QtDBus delivers signals to an interface object by matching the message
sender against the interface's service string; for a well-known service this requires resolving sender-unique →
well-known via QtDBus's NameOwnerChanged owner map. Our emitter's name was registered **before** the Quickshell process
connected, so that map may never contain the entry and every signal from it is dropped at dispatch. Consequence if true:
Quickshell's Mpris live updates would also miss players that start before the shell (worth knowing either way).

**Planned test (not run):** kill and restart the emitter *after* the bar is up, so the NameOwnerChanged registration
event happens while Quickshell is connected; then re-run step 3/4. If state then updates live, the theory is confirmed
and the harness fix is "start emitter after shell".

**Secondary hypothesis (less likely):** a wire-level quirk in our raw-libdbus `PropertiesChanged` message that the bus
tolerates but QtDBus rejects silently. Shape matches the spec and busctl parses it, so this is disfavored, but not
excluded.

**Harness artifact to be aware of:** twice inside compound background commands, `busctl --user call ...` failed with
`Invalid interface name: org.mpris/MediaPlayer2.Player` (rc=1). The identical command run standalone succeeds
(rc=0, emitter logs `CALL Pause`). Treat those two occurrences as a shell/harness artifact, not as evidence about the bus.

**Enum reminder for reading logs:** `MprisPlaybackState` values are `["Stopped","Playing","Paused"]`, so `state=0/1/2`
means Stopped/Playing/Paused. A log showing `state=2` while the emitter is Playing is the bug, not a mapping difference.

## 3. Why it matters for 8e / what I can still verify without it

- The media card's play/pause icon, track title liveness and position behaviour all bind to `MprisPlayer` properties;
  with frozen properties the card would show stale state **in my synthetic-player testing only** (if the hypothesis is
  right, real players started after the shell are unaffected).
- The **control path** (QML → D-Bus method calls) does **not** depend on signal delivery: I added an IPC probe
  `mediaControl(appId, action)` (play/pause/toggle/stop/next/previous/seek) that invokes the same `MprisPlayer` methods
  the card buttons will use; the emitter logs `CALL <member>`, giving end-to-end verification of button wiring without
  PropertiesChanged.
- Discovery, GetAll property reads, and desktopEntry/identity matching are already verified (steps 1–2 above).

## 4. Questions for the lead dev

1. Is the NameOwnerChanged/sender-resolution theory consistent with known Quickshell 0.3.0 behaviour? Do Mpris live
   updates work for players that were already running when the shell starts?
2. Should the test emitter re-acquire its bus name after shell start (planned test), or is there a reference emitter /
   known-good wire example I should diff against instead?
3. For 8e exit verification, is live playback-state push required, or are discovery + GetAll + control-method round-trip
   sufficient now, with live push re-verified later against a real player?
4. If unresolved, may I document the gap in REPORT.md as a harness limitation (with the evidence above) and proceed to
   the 8e UI work?

## 5. Relevant files

Workspace (`/home/zenzawa/Documents/clankers/workspaces/taskbar`):

- `services/MediaService.qml` — the lookup/matching logic under test (committed `68cfc88`).
- `services/AudioService.qml` — sibling audio service, verified (committed `68cfc88`).
- `services/IpcService.qml` — IPC probes: `badgeStatus`, `audioStatus`, `mediaStatus`, `audioMute(appId: string)`
  (all committed) **plus uncommitted working-tree additions** `mediaFor(appId, appName)` and `mediaControl(appId, action)`.
- `tools/mpris-emitter.c` — synthetic MPRIS player (test aid, not product code); build command in its header comment.
- `tools/badge-emitter.c` — the dbus boilerplate pattern this emitter mirrors.
- `REPORT.md` — phase log; top section documents the 8e service layer checkpoint (committed `a00bb85`). **Not yet updated**
  with the probes or this problem.
- `ui/TaskTile.qml`, `ui/PreviewCard.qml`, `ui/PreviewPopup.qml` — where the glyph and media card will be wired (untouched so far).
- `core/Config.qml` — `showAudioIndicator` (~line 98/160) and `showMediaControls` (~line 94/156), already present.

System / external:

- Quickshell 0.3.0 Mpris qmltypes (enum values, property notifies):
  `/nix/store/40wwmljicv8avxm2hrbf8zaimjjw1i9s-quickshell-0.3.0/lib/qt-6/qml/Quickshell/Services/Mpris/quickshell-service-mpris.qmltypes`
- dbus 1.16.2 dev/lib nix store paths used to build the emitter (in `tools/mpris-emitter.c` header).
- Quickshell mirror sources read this session: `src/services/mpris/player.cpp`, `src/dbus/properties.cpp`,
  `src/services/mpris/watcher.cpp` (github.com/quickshell-mirror/quickshell, master); related forgejo commit
  d1a172751d "service/mpris: hack around more non-compliant players".
- Live logs: `/tmp/qs-8e.log` (bar, started 00:28 with `QT_LOGGING_RULES="quickshell.dbus.properties.debug=true;quickshell.service.mp.player.debug=true;quickshell.service.mp.watcher.debug=true"`),
  `/tmp/mpris-emitter.log`, `/tmp/busmon.log`, `/tmp/full-mon.log` (bus monitors).

## 6. Runtime / repo state at pause time

- Bar: running, started 00:28 with the debug logging rules above; 0 load errors; does **not** yet include the uncommitted
  `mediaFor`/`mediaControl` probe edits (needs a restart to pick them up).
- Emitter: running since 00:22 as primary owner of `org.mpris.MediaPlayer2.clankertest`.
- Badge emitter/fifo from 8d: still running (`pgrep -x badge-emitter`).
- Git: `68cfc88` (feat services) + `a00bb85` (docs) committed; working tree has only the two uncommitted probe edits in
  `services/IpcService.qml`; untracked `ned/` left alone as instructed.
- No commits, restarts, or further investigation performed after this request arrived.