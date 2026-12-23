pragma Singleton

// IpcService — the shell's external control surface (spec §7.10, Phase 7).
// IpcHandler (Quickshell.Io) exposes the functions declared inside it to any
// local process:
//
//   qs -p <shellDir> ipc call taskbar activate 2
//   qs -p <shellDir> ipc call taskbar cycle 1        (next; <= 0 = previous)
//   qs -p <shellDir> ipc call taskbar togglePreview
//
// CLI arguments arrive as strings and are converted to the declared
// parameter types (verified against quickshell 0.3.0 io docs + qmltypes).
// With several quickshell instances running, -p (or -i <substr> / --pid)
// selects this instance.
//
// Intended use: KDE custom shortcuts (System Settings → Keyboard →
// Shortcuts → Add Command) bound to these calls — the spec deliberately
// does NOT register global shortcuts from QML; keyboard ownership stays
// with the desktop.
//
// Screen routing: activate/cycle work on the shared TasksModel (row = the
// view row of the first screen's list when showOnlyCurrentScreen is on);
// togglePreview acts on the first registered screen's preview controller.
// With one screen (the common case) all three are unambiguous.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.services

Singleton {
    id: root

    Component.onCompleted: Log.log("ipc", "IPC target 'taskbar' ready")

    // Live Taskbar instances in screen order. Taskbar registers itself in
    // Component.onCompleted / unregisters in Component.onDestruction;
    // shell.qml's Variants creates one per screen (hot-plug safe).
    property var bars: []

    function registerBar(bar) {
        const next = bars.concat([bar])
        bars = next
        Log.log("ipc", "bar registered (" + next.length + " total)")
    }

    function unregisterBar(bar) {
        const idx = bars.indexOf(bar)
        if (idx === -1) return
        const next = bars.slice()
        next.splice(idx, 1)
        bars = next
        Log.log("ipc", "bar unregistered (" + next.length + " left)")
    }

    function firstBar() {
        return bars.length > 0 ? bars[0] : null
    }

    // Delegate item whose rowIndex matches `row` (TaskTile exposes it). Used
    // by the menu IPC functions — row→tile mapping without coordinates.
    function findTileByRow(bar, row) {
        if (bar === null) return null
        const kids = bar.delegateKids()
        for (let i = 0; i < kids.length; ++i)
            if (kids[i] !== null && kids[i].rowIndex === row) return kids[i]
        return null
    }

    IpcHandler {
        target: "taskbar"

        // Activate the n-th task row (1-based, matching the Meta+N
        // convention). Launchers launch; windows activate/restore.
        function activate(n: int) {
            const m = TaskService.tasksModel
            if (n < 1 || n > m.count) {
                Log.warn("ipc", "activate(" + n + ") out of range (count "
                         + m.count + ")")
                return
            }
            Log.log("ipc", "activate(" + n + ")")
            TaskService.activate(n - 1)
        }

        // Cycle tasks: dir > 0 -> next, dir <= 0 -> previous. Shares the
        // wheel-cycle implementation but skips the wheelAction config gate
        // — an IPC call is an explicit command, not a wheel gesture.
        function cycle(dir: int) {
            Log.log("ipc", "cycle(" + (dir > 0 ? "next" : "prev") + ")")
            Actions.cycleTasks(dir > 0)
        }

        // Toggle the preview popup of the active window on the first
        // screen: opens immediately (no hover delay) when hidden, hides
        // when visible. open() re-checks previewability internally.
        function togglePreview() {
            const bar = root.firstBar()
            if (bar === null || bar.previewController === null) {
                Log.warn("ipc", "togglePreview: no bar/controller yet")
                return
            }
            const ctrl = bar.previewController
            if (ctrl.popupVisible) {
                ctrl.hide()
                return
            }
            const tile = bar.tileForActiveWindow()
            if (tile === null) {
                Log.warn("ipc", "togglePreview: no active window tile")
                return
            }
            Log.log("ipc", "togglePreview -> row " + tile.rowIndex)
            ctrl.open(tile)
        }

        // §7.17/8g: open the context menu of row n (1-based, matching the
        // activate convention) on the first bar. Foundation for the Menu-key /
        // Shift+F10 binding in Phase 8g, and a pointer-free way to exercise
        // menus live (the surface opens for real — visible on screen).
        function openMenu(n: int) {
            const bar = root.firstBar()
            if (bar === null || bar.menuController === null) {
                Log.warn("ipc", "openMenu: no bar/controller yet")
                return
            }
            const tile = root.findTileByRow(bar, n - 1)
            if (tile === null) {
                Log.warn("ipc", "openMenu(" + n + "): no tile at row " + (n - 1))
                return
            }
            Log.log("ipc", "openMenu -> row " + (n - 1) + " (" + tile.appName + ")")
            bar.menuController.openFor(tile)
        }

        // Diagnostic (Phase 8c verification): build the top-level item list and
        // one submenu kind for row n and log their contents plus the runtime
        // activity facts. No UI state is touched — the menu stays closed.
        //   qs -p <shellDir> ipc call taskbar probeMenu 2 activity
        function probeMenu(n: int, kind: string) {
            const bar = root.firstBar()
            if (bar === null || bar.menuController === null) {
                Log.warn("ipc", "probeMenu: no bar/controller yet")
                return
            }
            const tile = root.findTileByRow(bar, n - 1)
            if (tile === null) {
                Log.warn("ipc", "probeMenu(" + n + "): no tile at row " + (n - 1))
                return
            }
            const ctrl = bar.menuController
            const jumps = AppInfo.jumpActionsFor(tile.taskModel.AppId)
            const items = ctrl.buildItems(tile, jumps)
            Log.log("ipc-probe", "row " + (n - 1) + " (" + tile.appName + ") items: "
                     + ctrl.describeItems(items))
            if (kind !== "" && kind !== "none") {
                const sub = ctrl.buildSubmenu(tile, kind)
                Log.log("ipc-probe", "submenu '" + kind + "': " + ctrl.describeItems(sub))
            }
            // Runtime activity facts (Phase 8c verification): DesktopService
            // wraps the instantiated TaskManager.ActivityInfo (§5.1).
            const ids = DesktopService.runningActivityNames()
            let idStr = ""
            for (let i = 0; i < ids.length; ++i)
                idStr += (i > 0 ? ", " : "") + String(ids[i])
            Log.log("ipc-probe", "activity facts: count=" + DesktopService.runningActivityCount
                     + " current=" + DesktopService.currentActivity + " ids=[" + idStr + "]"
                     + " nullUuid=" + DesktopService.activityNullUuid)
            // §7.17 exit criterion evidence: raw launcher-activity binding list
            // for pinned launchers (persisted by kactivitymanagerd, independent
            // of this bar — re-probe after a restart to compare).
            if (tile.isLauncher) {
                const bound = TaskService.launcherActivities(tile.taskModel.LauncherUrlWithoutIcon)
                let bStr = ""
                for (let i = 0; i < bound.length; ++i)
                    bStr += (i > 0 ? ", " : "") + String(bound[i])
                Log.log("ipc-probe", "launcher bindings [" + tile.appName + "]: ("
                         + bound.length + ") [" + bStr + "]")
            }
            Log.log("ipc-probe", "iconPath(view-more-symbolic)='"
                     + Quickshell.iconPath("view-more-symbolic") + "'")
        }

        // Phase 8d debug probe (spec §7.14 verification aid; read-only, no
        // UI state change): dumps BadgeService availability, the update
        // version and every per-app record parsed so far.
        //   qs -p <shellDir> ipc call taskbar badgeStatus
        function badgeStatus() {
            const b = BadgeService
            Log.log("ipc-probe", "badgeStatus: available=" + b.available
                     + " version=" + b.version + " records=" + JSON.stringify(b.records))
        }

        // Phase 8e debug probes (spec §7.15 verification aid; read-only, no
        // UI state change): dumps AudioService's tracked stream table and
        // MediaService's player list.
        //   qs -p <shellDir> ipc call taskbar audioStatus
        //   qs -p <shellDir> ipc call taskbar mediaStatus
        function audioStatus() {
            const a = AudioService
            Log.log("ipc-probe", "audioStatus: streams=" + a.streamCount
                     + " version=" + a.version + " " + a.statusText())
        }

        function mediaStatus() {
            const m = MediaService
            Log.log("ipc-probe", "mediaStatus: players=" + m.playerCount
                     + " version=" + m.version + " " + m.statusText())
        }

        // Phase 8e verification aid: flip mute on every stream matching the
        // given app id (binary/name match; pid 0 disables pid step). Used to
        // verify PwNodeAudio.muted writability live. Read-only otherwise.
        //   qs -p <shellDir> ipc call taskbar audioMute <appId>
        function audioMute(appId: string) {
            AudioService.toggleMute(String(appId || ""), 0, "")
        }

        // Phase 8e verification aid: show which MPRIS player MediaService
        // matches for a task (desktopEntry first, then identity).
        //   qs -p <shellDir> ipc call taskbar mediaFor chromium Chromium
        function mediaFor(appId: string, appName: string) {
            const p = MediaService.playerForApp(String(appId || ""), String(appName || ""))
            Log.log("ipc-probe", "mediaFor(" + appId + "," + appName + "): "
                     + (p ? "matched identity=" + p.identity + " entry=" + p.desktopEntry
                             + " state=" + p.playbackState + " title=" + p.trackTitle
                          : "no match"))
        }

        // Phase 8e verification aid: invoke a control method on the matched
        // player exactly like the media-card buttons will.
        //   qs -p <shellDir> ipc call taskbar mediaControl chromium playPause
        function mediaControl(appId: string, action: string) {
            const p = MediaService.playerForApp(String(appId || ""), "")
            if (!p) { Log.log("ipc-probe", "mediaControl: no player for " + appId); return }
            const a = String(action || "")
            if (a === "play") p.play()
            else if (a === "pause") p.pause()
            else if (a === "toggle" || a === "playPause") p.togglePlaying()
            else if (a === "stop") p.stop()
            else if (a === "next") p.next()
            else if (a === "previous") p.previous()
            else if (a === "seek") p.seek(5.0)
            // Seek-bar path: writable position property (absolute seconds).
            // setPosition is NOT a method in Quickshell 0.3.0 — it is the write
            // slot of the `position` property (qmltypes line ~197); calling it
            // as a method raised TypeError and left the bar dead (fixed
            // 2026-12-24 after user reported the bar was not seekable).
            else if (a === "setpos") p.position = 10.0
            else { Log.log("ipc-probe", "mediaControl: unknown action " + a); return }
            Log.log("ipc-probe", "mediaControl(" + appId + "," + a + "): invoked on " + p.identity)
        }

        // Phase 8e verification aids: glyph state for an app (pid step skipped,
        // binary/name steps only), and icon resolution check for the symbolic
        // names AudioGlyph/MediaCard use.
        //   qs -p <shellDir> ipc call taskbar audioState chromium Chromium
        //   qs -p <shellDir> ipc call taskbar iconResolve audio-volume-high-symbolic
        function audioState(appId: string, appName: string) {
            Log.log("ipc-probe", "audioState(" + appId + "," + appName + "): "
                     + String(AudioService.stateFor(String(appId || ""), 0, String(appName || ""))))
        }

        function iconResolve(name: string) {
            Log.log("ipc-probe", "iconResolve(" + name + ") -> "
                     + Quickshell.iconPath(String(name || ""), "audio-x-generic"))
        }

        // Phase 8f debug probes (spec §7.16 verification aid): peek state,
        // the raw WinIdList format of a row, and manual fire/clear that
        // exercise the real PeekService -> KWinBridge path without a pointer.
        //   qs -p <shellDir> ipc call taskbar peekStatus
        //   qs -p <shellDir> ipc call taskbar peekIds 2
        //   qs -p <shellDir> ipc call taskbar peekFire 2
        //   qs -p <shellDir> ipc call taskbar peekClear
        function peekStatus() {
            const p = PeekService
            Log.log("ipc-probe", "peekStatus: available=" + KWinBridge.highlightAvailable
                     + " config=" + Config.peekOnHover
                     + " active=" + p.highlightActive
                     + " debounce=" + (p.debounceTimer.running ? "running" : "idle")
                     + " tile=" + (p.peekTile !== null ? p.peekTile.appName : "-")
                     + " ids=" + JSON.stringify(p.highlightedIds)
                     + " watchdog=" + (p.watchdogTimer.running ? "armed" : "off"))
        }

        function peekIds(n: int) {
            const bar = root.firstBar()
            if (bar === null) { Log.warn("ipc", "peekIds: no bar yet"); return }
            const tile = root.findTileByRow(bar, n - 1)
            if (tile === null) {
                Log.warn("ipc", "peekIds(" + n + "): no tile at row " + (n - 1))
                return
            }
            Log.log("ipc-probe", "peekIds(" + (n - 1) + ") raw=" + JSON.stringify(tile.winIds)
                     + " normalized=" + JSON.stringify(PeekService.idsOf(tile.winIds)))
        }

        function peekFire(n: int) {
            const bar = root.firstBar()
            if (bar === null) { Log.warn("ipc", "peekFire: no bar yet"); return }
            const tile = root.findTileByRow(bar, n - 1)
            if (tile === null) {
                Log.warn("ipc", "peekFire(" + n + "): no tile at row " + (n - 1))
                return
            }
            PeekService.requestPeek(tile)
            Log.log("ipc-probe", "peekFire -> row " + (n - 1) + " (" + tile.appName + ")")
        }

        function peekClear() {
            PeekService.cancelPeek(null)
            Log.log("ipc-probe", "peekClear invoked")
        }
    }
}
