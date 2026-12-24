pragma Singleton

// FocusService — keyboard focus ownership for the taskbar (spec §7.18,
// Phase 8g).
//
// Focus model: the bar surface takes keyboard focus ON DEMAND only —
// PanelWindow.focusable (Quickshell maps it to layer-shell keyboard
// interactivity "on demand", wlr_layershell.cpp setFocusable) is flipped
// true only while focus mode is engaged, so the bar never steals typing.
// shell.qml binds each panel's `focusable` to isActiveScreen().
//
// Compositor side: KWin auto-activates a layer surface when its keyboard
// interactivity turns on, but ONLY for Top/Overlay layers
// (layershellv1window.cpp handleAcceptsFocusChanged). Quickshell panels
// default to WlrLayer.Top (aboveWindows unset), so the focusable toggle
// itself grants compositor focus — the same mechanism the context menu has
// relied on since Phase 6 (its Esc key works through it).
//
// Qt side: each bar holds a hidden key catcher (Taskbar focusKeys) that
// takes active focus when this bar engages and releases it automatically
// when the focus binding flips false.
//
// Entry: IPC `focus()` (bound by the user to a KDE custom shortcut) targets
// the first registered bar. Exit: Esc or Tab (spec §7.18), or the bar being
// destroyed (screen unplug). Navigation state lives here; Taskbar forwards
// keys, TaskTile reads focusedRow for its focus ring.

import QtQuick
import Quickshell
import qs.core

Singleton {
    id: root

    property var activeBar: null       // the Taskbar holding keyboard focus
    property int focusedRow: -1        // selected task row (view-row order)

    // Re-grant helper for enter() on an already-engaged bar: drop then
    // restore activeBar with a real gap so KWin observes the change.
    property var pendingBar: null
    property Timer regrantTimer: Timer {
        interval: 80
        repeat: false
        onTriggered: {
            const b = root.pendingBar
            root.pendingBar = null
            if (b !== null && b !== undefined) root._activate(b)
        }
    }

    readonly property bool active: activeBar !== null

    function isActiveScreen(screen) {
        return activeBar !== null && activeBar.screen === screen
    }

    // --- entry / exit ---

    function enter(bar) {
        if (bar === null || bar === undefined) return
        if (activeBar === bar) {
            // Re-entry on an already-engaged bar: KWin activates only when
            // the interactivity property CHANGES (handleAcceptsFocusChanged),
            // so drop focus mode and restore it after a short gap to re-grant
            // focus after a silent loss (e.g. the user clicked into another
            // window while focused). The gap matters: a same-frame off→on
            // could coalesce into one commit KWin never sees as a change.
            activeBar = null
            focusedRow = -1
            pendingBar = bar
            regrantTimer.restart()
            return
        }
        _activate(bar)
    }

    function _activate(bar) {
        activeBar = bar
        const n = bar.tasksModel ? bar.tasksModel.count : 0
        focusedRow = n > 0 ? 0 : -1
        Log.log("focus", "focus mode ON (tasks=" + n + ", row " + focusedRow + ")")
    }

    function exit(reason) {
        if (activeBar === null) return
        Log.log("focus", "focus mode OFF (" + String(reason || "") + ")")
        activeBar = null
        focusedRow = -1
    }

    function onBarGone(bar) {
        if (activeBar === bar) exit("bar gone")
    }

    // --- traversal (model order; the bar maps keys onto these) ---

    function rowCount() {
        return activeBar !== null && activeBar.tasksModel
            ? activeBar.tasksModel.count : 0
    }

    function tileForRow(row) {
        if (activeBar === null) return null
        const kids = activeBar.delegateKids()
        for (let i = 0; i < kids.length; ++i) {
            const it = kids[i]
            if (it !== null && it.rowIndex === row) return it
        }
        return null
    }

    function move(delta) {
        const n = rowCount()
        if (n === 0) return
        let row = focusedRow + delta
        if (row < 0) row = n - 1          // wrap, like wheel cycling (§7.13)
        if (row >= n) row = 0
        focusedRow = row
    }

    function moveHome() {
        const n = rowCount()
        focusedRow = n > 0 ? 0 : -1
    }

    function moveEnd() {
        const n = rowCount()
        focusedRow = n > 0 ? n - 1 : -1
    }

    // Keep the selection valid when windows close or the model reshapes.
    // Called from Taskbar.refreshFill (count/layout changes). No-op while
    // focus mode is off.
    function clampSelection() {
        if (!active) return
        const n = rowCount()
        if (n === 0) { focusedRow = -1; return }
        if (focusedRow < 0) focusedRow = 0
        if (focusedRow >= n) focusedRow = n - 1
    }

    // Activate the selected tile — the same path as click and AT press
    // (TaskTile.pressActivate → Actions.leftClick).
    function activateSelected() {
        const tile = tileForRow(focusedRow)
        if (tile === null) return
        Log.log("focus", "activate row " + focusedRow + " (" + tile.appName + ")")
        tile.pressActivate()
        // §7.18: activating a window hands the keyboard to it, so leave
        // focus mode — unless the activation opened a preview popup (group
        // action), which becomes the keyboard surface next (arrows/Delete).
        if (activeBar !== null && activeBar.previewController !== null
            && !activeBar.previewController.popupVisible)
            exit("activated")
    }

    // Open the context menu for the selected tile (§7.18: Menu / Shift+F10;
    // §7.17: arrow/Enter/Esc then work inside the menu itself).
    function openMenuForSelected() {
        const tile = tileForRow(focusedRow)
        if (tile === null || activeBar === null || activeBar.menuController === null) return
        Log.log("focus", "menu for row " + focusedRow + " (" + tile.appName + ")")
        activeBar.menuController.openFor(tile)
    }
}
