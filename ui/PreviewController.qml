import QtQuick
import qs.core
import qs.services

// Per-screen hover-preview state machine (spec §7.4, ADR-2). One instance
// per screen, created in shell.qml's Variants delegate. Tiles report hover
// enter/leave through Taskbar.previewController; PreviewPopup reads the
// state and owns the surface geometry.
//
// Stock parity notes (plasma-desktop Task.qml / ToolTipDelegate.qml,
// Plasma/6.6, vendored in kde-ref/applet):
//   - stock uses PlasmaCore.ToolTipArea per task (interactive: IsWindow)
//     with the platform tooltip delay; we reproduce the behaviour with
//     explicit timers (open Config.previewDelayMs, close
//     Config.previewCloseDelayMs) because Quickshell has no tooltip type.
//   - divergence (user request, 2026-12-23): window-task tiles wait
//     Config.previewWindowDelayMs before the popup appears, giving time
//     to right-click without the card stealing the moment; a right-click
//     cancels the pending open entirely (TaskTile hides immediately).
//     Launcher text tooltips keep the snappy delay.
//   - moving tile->popup must never close; tile->tile switches content
//     without close/open flicker (the popup surface stays visible).
QtObject {
    id: ctrl

    // --- injected by shell.qml ---
    required property var screen        // Quickshell screen info (output)
    property Item anchorItem: null      // taskbar root item (tile coord mapping)

    // --- state ---
    property Item activeTile: null      // tile currently shown (null when hidden)
    property bool popupVisible: false

    // §7.18 keyboard card selection (Phase 8g): index into windows while the
    // popup is the keyboard surface; -1 = none. Arrows move, Delete closes.
    property int focusedIdx: -1
    // §7.12 group-click popups: "preview" (cards), "grouplist" (window list),
    // "text" (hover tooltip fallback), "none".
    property string mode: "none"
    // Sticky (§7.12): opened by a group click, stays open past hover-out until
    // an outside click (bar MouseArea -> dismissSticky), a selection (card/row
    // click activates + hides), or the window list empties. Hover close-delay
    // timers are inert while sticky.
    property bool sticky: false

    // Live window ids of the active tile (WinIdList role, stock Task.qml
    // binds the same). Re-evaluates on role changes, so cards update live
    // as windows open/close and the popup can auto-close when empty.
    property var windows: activeTile !== null ? activeTile.taskModel.WinIdList : []

    onWindowsChanged: {
        // Spec §7.4: "closes itself when empty" (also for sticky group
        // popups — an emptied list has nothing left to show).
        if (ctrl.popupVisible
            && (ctrl.mode === "preview" || ctrl.mode === "grouplist")
            && ctrl.windows.length === 0) {
            Log.log("preview", "auto-close: no windows left")
            ctrl.hide()
        }
    }

    // --- hover bookkeeping ---
    property bool tileHovered: false
    property bool popupHovered: false
    property Item pendingTile: null     // tile waiting out the open delay

    property Timer openTimer: Timer {
        interval: Config.previewDelayMs
        repeat: false
        onTriggered: {
            if (ctrl.pendingTile !== null && ctrl.tileHovered) ctrl.open(ctrl.pendingTile)
        }
    }
    property Timer closeTimer: Timer {
        interval: Config.previewCloseDelayMs
        repeat: false
        onTriggered: ctrl.hide()
    }

    // A tile is previewable when it is a window task with at least one
    // window, or a pinned launcher (small text tooltip, spec §7.4).
    // Startup tiles show nothing (stock: ToolTipArea is not interactive
    // for non-window tasks without a media player).
    function canShow(tile) {
        if (tile === null) return false
        if (tile.isLauncher) return true
        return !tile.isStartup && tile.windowCount > 0
    }

    function previewMode(tile) {
        // showTooltips=false degrades window previews to the text form
        // (stock: mainItem picks the pinned-app delegate).
        if (tile.isLauncher || !Config.showTooltips) return "text"
        return tile.windowCount > 0 ? "preview" : "text"
    }

    function tileEnter(tile) {
        ctrl.tileHovered = true
        ctrl.pendingTile = tile
        ctrl.closeTimer.stop()
        if (ctrl.popupVisible) {
            if (ctrl.activeTile === tile) return
            // Already visible: switch content immediately (no flicker), or
            // hide when the new tile has nothing to show (stock parity).
            if (ctrl.canShow(tile)) {
                ctrl.activeTile = tile
                ctrl.mode = ctrl.previewMode(tile)
            } else {
                ctrl.hide()
            }
        } else {
            // Per-tile open delay: window tasks get the user-requested buffer
            // (previewWindowDelayMs); launchers (text tooltip only) stay
            // snappy. A right-click
            // during the buffer calls hide(), which stops this timer and
            // clears pendingTile, so the popup can never appear afterwards
            // while the pointer stays on the tile.
            ctrl.openTimer.interval = tile.isLauncher
                ? Config.previewDelayMs
                : Config.previewWindowDelayMs
            ctrl.openTimer.restart()
        }
    }

    function tileExit(tile) {
        if (ctrl.pendingTile === tile) ctrl.pendingTile = null
        ctrl.tileHovered = false
        // tile->popup handoff: the popup's hover handler cancels this timer
        // as soon as the pointer arrives (spec: never close on that move).
        // Sticky group popups ignore hover-out entirely (§7.12).
        if (!ctrl.popupHovered && !ctrl.sticky) ctrl.scheduleClose()
    }

    function popupEnter() {
        ctrl.popupHovered = true
        ctrl.closeTimer.stop()
    }

    function popupExit() {
        ctrl.popupHovered = false
        if (!ctrl.tileHovered && !ctrl.sticky) ctrl.scheduleClose()
    }

    function scheduleClose() {
        if (ctrl.popupVisible) ctrl.closeTimer.restart()
    }

    function open(tile) {
        if (!ctrl.canShow(tile)) return
        ctrl.activeTile = tile
        ctrl.mode = ctrl.previewMode(tile)
        ctrl.popupVisible = true
        ctrl.focusedIdx = ctrl.windows.length > 0 ? 0 : -1
        Log.log("preview", "open " + ctrl.mode + " row " + tile.rowIndex +
                 " (" + tile.appName + ", " + ctrl.windows.length + " window(s))")
    }

    // §7.12 sticky group-click popup (Actions.popupRequested). `kind`:
    // "preview" (cards) or "grouplist" (window list). Hover timers are
    // cancelled; the popup lives until dismissSticky / selection / empty list.
    function stickyOpen(tile, kind) {
        if (!ctrl.canShow(tile)) return
        ctrl.openTimer.stop()
        ctrl.closeTimer.stop()
        ctrl.activeTile = tile
        ctrl.mode = (kind === "grouplist") ? "grouplist" : "preview"
        ctrl.sticky = true
        ctrl.popupVisible = true
        ctrl.focusedIdx = ctrl.windows.length > 0 ? 0 : -1
        Log.log("preview", "sticky open (" + ctrl.mode + ") row " + tile.rowIndex +
                 " (" + tile.appName + ", " + ctrl.windows.length + " window(s))")
    }

    // Outside-click dismissal from the bar's background MouseArea.
    function dismissSticky() {
        if (ctrl.sticky) ctrl.hide()
    }

    function hide() {
        ctrl.openTimer.stop()
        ctrl.closeTimer.stop()
        if (ctrl.popupVisible) Log.log("preview", "close")
        ctrl.popupVisible = false
        ctrl.mode = "none"
        ctrl.sticky = false
        ctrl.activeTile = null
        ctrl.pendingTile = null
        ctrl.focusedIdx = -1
    }

    // §7.18 keyboard navigation (Phase 8g): move the card selection with
    // wrap-around (parity with bar focus traversal).
    function moveCard(delta) {
        const n = ctrl.windows.length
        if (n === 0) return
        let i = ctrl.focusedIdx + delta
        if (i < 0) i = n - 1
        if (i >= n) i = 0
        ctrl.focusedIdx = i
    }

    // Close the focused card's window (Delete key) — the same path as the
    // card's ✕ button / middle click (PreviewCard.windowIndex parity: group
    // parent -> child model index, plain task -> the row itself).
    function closeFocusedCard() {
        if (ctrl.activeTile === null) return
        const idx = ctrl.focusedIdx
        if (idx < 0 || idx >= ctrl.windows.length) return
        const mi = ctrl.activeTile.isGroupParent
            ? TaskService.tasksModel.makeModelIndex(ctrl.activeTile.rowIndex, idx)
            : TaskService.tasksModel.makeModelIndex(ctrl.activeTile.rowIndex)
        TaskService.close(mi)
        Log.log("preview", "keyboard close window " + idx)
    }
    // Tile centre along the bar axis, in screen coordinates. The panel is a
    // full-span edge-anchored surface, so scene coords equal screen coords
    // along that axis. Do NOT subtract the anchor item's origin: since the
    // visible bar may be narrower than the surface and centered inside it
    // (user request 2026-12-25), taskbarRoot's own offset is part of the
    // tile's screen position that the popup margins need.
    function tileCenter(tile, horizontal) {
        if (tile === null || ctrl.anchorItem === null) return 0
        const p = tile.mapToItem(null, tile.width / 2, tile.height / 2)
        return horizontal ? p.x : p.y
    }
}
