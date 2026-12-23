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
    }
}