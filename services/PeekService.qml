pragma Singleton

// PeekService — hover-peek orchestration (Phase 8f; spec §7.16).
//
// Behaviour (stock parity: plasma-desktop ToolTipWindowMouseArea.qml calls
// org.kde.KWin.HighlightWindow.highlightWindows on thumbnail hover): when the
// pointer SETTLES on a window tile for debounceMs, that tile's windows are
// highlighted through KWin's HighlightWindow effect — they animate to full
// opacity while every other window ghosts out (150 ms fade; KWin source:
// src/plugins/highlightwindow/highlightwindow.cpp). Leaving the tile, hiding
// the popup, closing a highlighted window, turning Config.peekOnHover off, or
// the watchdog all clear it — no highlight can get stuck.
//
// Design notes:
//   - Single global owner across screens: KWin's highlight set is global, so
//     with multiple screens the most recent hover request wins (documented
//     limitation; single-pointer use makes collisions near-impossible).
//   - debounceMs (80): sweeping across tiles never fires a peek — every enter
//     restarts the timer, every exit cancels the pending fire. Only a settled
//     hover highlights.
//   - watchdogMs (5000): spec §7.16's stuck-highlight safety net. If the
//     highlight outlives 5 s (missed hover-exit, destroyed tile, ...) it is
//     force-cleared. A hover sustained longer than 5 s loses the peek until
//     the pointer re-enters — safety beats persistence.
//   - The effect does not track D-Bus clients: a shell crash mid-peek would
//     leave windows ghosted (same exposure as stock KDE). KWinBridge's
//     startup probe clears stale state on every bar start.
//   - Minimized / other-desktop windows do not visibly pop: KWin only
//     animates opacity, and unmapped windows stay hidden. The preview card
//     covers those cases.
import QtQuick
import Quickshell
import qs.core
import qs.services

Singleton {
    id: root

    readonly property int debounceMs: 80
    readonly property int watchdogMs: 5000

    // --- state ---
    property Item peekTile: null         // tile the peek belongs to (null = none)
    property var highlightedIds: []      // window uuid strings currently sent
    property bool highlightActive: false // our belief that KWin is ghosting

    // Live watch of the peeked tile's window ids — same dependency chain as
    // PreviewController.windows (model role -> TaskTile.winIds -> here), so
    // windows opening/closing mid-peek re-sync the set. KWin drops deleted
    // windows from its own set, but the remaining ghost state needs our empty
    // call to revert; a shrunk set is re-highlighted with the survivors.
    property var watchedIds: root.peekTile !== null ? root.peekTile.winIds : []

    onWatchedIdsChanged: {
        if (!root.highlightActive) return
        const ids = root.idsOf(root.watchedIds)
        if (ids.length === 0) {
            Log.log("peek", "window list emptied while peeking — clearing highlight")
            root.resetState()
            KWinBridge.clearHighlight()
        } else {
            root.highlightedIds = ids
            if (KWinBridge.highlight(ids)) root.watchdogTimer.restart()
        }
    }

    property Timer debounceTimer: Timer {
        interval: root.debounceMs
        repeat: false
        onTriggered: root.firePending()
    }
    property Timer watchdogTimer: Timer {
        interval: root.watchdogMs
        repeat: false
        onTriggered: root.onWatchdog()
    }

    // Config watches config.json live (FR-10): turning peek off mid-hover
    // clears any active highlight immediately.
    Connections {
        target: Config
        function onPeekOnHoverChanged() {
            if (!Config.peekOnHover) root.cancelPeek(null)
        }
    }

    // WinIdList entries are window uuid strings. Quickshell wraps them in
    // braces ("{uuid}" — verified live 2026-12-24 via the peekIds probe);
    // stock KDE sends the bare form and KWin's effect parses both (Qt docs:
    // QUuid string ctor, "curly braces are optional"), but we normalize to
    // the bare form to match the proven stock wire format exactly. String()
    // also covers a numeric fallback.
    function idsOf(raw) {
        const out = []
        if (raw === null || raw === undefined) return out
        for (let i = 0; i < raw.length; ++i) {
            let s = String(raw[i])
            if (s.startsWith("{") && s.endsWith("}")) s = s.slice(1, -1)
            out.push(s)
        }
        return out
    }

    // Called from PreviewController.tileEnter (and the peekFire IPC probe).
    // Launcher/startup tiles have no windows and are silently skipped.
    function requestPeek(tile) {
        if (tile === null || !Config.peekOnHover) return
        if (!KWinBridge.highlightAvailable) return  // auto-disabled: silent skip
        if (root.peekTile === tile
            && (root.debounceTimer.running || root.highlightActive)) return
        const ids = root.idsOf(tile.winIds)
        if (ids.length === 0) return                // nothing to peek at
        root.peekTile = tile
        root.debounceTimer.restart()
    }

    function firePending() {
        const tile = root.peekTile
        if (tile === null) return
        // Re-read ids: windows may have opened/closed during the debounce.
        const ids = root.idsOf(tile.winIds)
        if (ids.length === 0) {
            root.resetState()
            return
        }
        if (!KWinBridge.highlight(ids)) return      // unavailable: give up quietly
        root.highlightedIds = ids
        root.highlightActive = true
        root.watchdogTimer.restart()
        Log.log("peek", "highlight " + ids.length + " window(s) — " + tile.appName)
    }

    function onWatchdog() {
        if (!root.highlightActive) return
        Log.warn("peek", "watchdog: highlight older than " + root.watchdogMs +
                 " ms — force-clearing (no stuck highlight)")
        root.resetState()
        KWinBridge.clearHighlight()
    }

    // Cancel the peek. With `tile`: only cancel when it matches the peeked
    // tile (a stale exit event for another tile must not kill an active
    // peek). Without: cancel unconditionally (popup hide, config off, IPC).
    function cancelPeek(tile) {
        if (tile !== null && tile !== undefined
            && root.peekTile !== tile) return
        const wasActive = root.highlightActive
        root.resetState()
        if (wasActive) KWinBridge.clearHighlight()
    }

    function resetState() {
        root.debounceTimer.stop()
        root.watchdogTimer.stop()
        // Order matters: highlightActive must be false BEFORE peekTile is
        // nulled — nulling peekTile re-evaluates watchedIds synchronously,
        // and onWatchedIdsChanged must see the cleared flag (otherwise it
        // re-enters resetState and double-fires a redundant clear; observed
        // live 2026-12-24 when the watchdog fired).
        root.highlightActive = false
        root.highlightedIds = []
        root.peekTile = null
    }
}
