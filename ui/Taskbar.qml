import QtQuick
import qs.core
import qs.services

// The task list: a horizontal strip of tiles plus wheel cycling (spec §7.3),
// plus drag-to-reorder and drop-to-pin (Phase 3b, spec §7.12). Drag/drop is
// a port of the stock taskmanager (plasma-desktop main.qml dragHelper +
// MouseHandler.qml): a per-tile DragHandler snapshots the icon and hands the
// gesture to a hidden QQuickDrag item; this DropArea tracks the tile under
// the cursor, reorders live via TasksModel::move (manual sort only, zone
// barrier enforced by the model), and on drop pins .desktop files or opens
// other URLs with the hovered task. Launcher order is committed back to
// PinStore at drag end (stock syncLaunchers parity); window order is
// session-only, exactly like stock.
Item {
    id: bar

    // Phase 4: the per-screen preview controller (shell.qml). Tiles reach it
    // through their `taskbar` reference; null until shell.qml wires it.
    property var previewController: null

    // Phase 6: the per-screen context-menu controller (shell.qml). Tiles
    // open it on right-click through their `taskbar` reference.
    property var menuController: null

    readonly property string internalMime: "application/x-com-github-zenzawa-taskbar-task"

    // --- drag state (stock main.qml / MouseHandler.qml parity) ---
    property Item dragSource: null         // tile currently being dragged
    property bool dragMovedLauncher: false // a launcher row moved during this drag
    property Item hoveredItem: null        // tile under the cursor (drop target)
    property Item ignoredItem: null        // anti-thrash guard (stock MouseHandler)

    ListView {
        id: list
        // No bar padding: tiles run flush from the left edge and take the
        // full height of the taskbar (user request 2026-12-22).
        anchors.left: parent.left
        width: parent.width
        height: Config.thickness
        orientation: Qt.Horizontal
        spacing: Config.spacing
        clip: true
        interactive: false          // no drag-scrolling (stock doesn't either)
        model: TaskService.tasksModel
        delegate: TaskTile { taskbar: bar }
    }

    WheelHandler {
        // magic number 15 for a common "one scroll" notch
        // (https://doc.qt.io/qt-6/qml-qtquick-wheelhandler.html#rotation-prop)
        onWheel: {
            if (Config.wheelAction !== "cycleTasks") return
            let increment = 0
            let r = rotation            // local copy: guarantees loop termination
            while (r >= 15) { r -= 15; increment++ }
            while (r <= -15) { r += 15; increment-- }
            rotation = r                // drain the accumulator (stock pattern)
            if (Config.wheelReverse) increment = -increment
            while (increment !== 0) {
                Actions.cycleTask(increment > 0)
                increment += increment < 0 ? 1 : -1
            }
        }
    }

    // Hidden item owning the QQuickDrag for internal tile drags (stock
    // main.qml dragHelper parity). Drag.Automatic + mimeData marks internal
    // drags so the drop handler can reject them.
    Item {
        id: dragHelper
        width: 0
        height: 0
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
        Drag.onDragFinished: (dropAction) => bar.finishDrag()
    }

    Timer {
        id: ignoreTimer
        interval: 750   // stock ignoreItemTimer
        repeat: false
        onTriggered: bar.ignoredItem = null
    }

    // --- drag lifecycle (stock Task.qml DragHandler + main.qml parity) ---

    function beginDrag(tile) {
        dragMovedLauncher = false
        const mime = {}
        mime[bar.internalMime] = "1"
        const start = (result) => {
            // BUG 466675: grabToImage is async — the gesture may be over by
            // the time the snapshot arrives.
            if (!tile.dragActive) return
            dragSource = tile
            dragHelper.Drag.mimeData = mime
            if (result && result.url) dragHelper.Drag.imageSource = result.url
            dragHelper.Drag.active = true
        }
        Log.log("drag", "drag start: " + (tile.isLauncher ? "launcher" : "window") +
                 " row " + tile.rowIndex)
        if (!tile.iconItem.grabToImage(start)) {
            // Snapshot unavailable (e.g. icon not rendered yet): drag without
            // an image.
            dragSource = tile
            dragHelper.Drag.mimeData = mime
            dragHelper.Drag.active = true
        }
    }

    function endDrag(tile) {
        // Gesture ended. If the async grab never completed, dragSource was
        // never set (the dragActive guard drops it) — nothing to do. If a
        // drag is running, QQuickDrag owns its lifecycle and onDragFinished
        // calls finishDrag(); only an orphaned dragSource (set but no active
        // drag) is cleared here.
        if (dragSource === tile && !dragHelper.Drag.active) {
            dragSource = null
            dragMovedLauncher = false
        }
        dragHelper.Drag.imageSource = ""
    }

    function finishDrag() {
        if (dragSource !== null) {
            Log.log("drag", "drag end (movedLauncher=" + dragMovedLauncher + ")")
            if (dragMovedLauncher) Actions.commitLauncherOrder()
        }
        dragSource = null
        dragMovedLauncher = false
        hoveredItem = null
        ignoredItem = null
        ignoreTimer.stop()
    }

    // The delegate under point (x, y) in dropArea coordinates, or null.
    // ListView delegates live under the contentItem (not direct children),
    // so stock's childAt trick doesn't apply. NOTE: QQuickItem has no
    // mapToScene (that's a QQuickWindow API) — map everything into `bar`-
    // local coordinates with mapToItem instead. Zero-sized children (the
    // ListView displacer) are skipped.
    function tileAt(x, y) {
        const kids = list.contentItem.children
        const pt = dropArea.mapToItem(bar, x, y)
        for (let i = 0; i < kids.length; ++i) {
            const it = kids[i]
            if (!it.width || !it.height) continue
            const a = it.mapToItem(bar, 0, 0)
            const b = it.mapToItem(bar, it.width, it.height)
            const x1 = Math.min(a.x, b.x), x2 = Math.max(a.x, b.x)
            const y1 = Math.min(a.y, b.y), y2 = Math.max(a.y, b.y)
            if (pt.x >= x1 && pt.x < x2 && pt.y >= y1 && pt.y < y2) return it
        }
        return null
    }

    DropArea {
        id: dropArea
        anchors.fill: parent

        onPositionChanged: event => {
            const above = bar.tileAt(event.x, event.y)

            if (!above) {
                bar.hoveredItem = null
                return
            }

            // Stock anti-thrash (mixed launcher/window mode only): after
            // moving a small launcher across a large window tile, the tile
            // naturally shifts under the cursor — don't retarget it for
            // 750ms. Separate-launcher mode (ours) needs no guard.
            if (!Config.separateLaunchers
                    && bar.dragSource && bar.dragSource.isLauncher
                    && !above.isLauncher
                    && above === bar.ignoredItem) {
                return
            } else {
                bar.ignoredItem = null
            }

            if (Config.sortMode === "manual" && bar.dragSource) {
                const insertAt = above.rowIndex
                if (bar.dragSource !== above && bar.dragSource.rowIndex !== insertAt) {
                    const ok = TaskService.moveTask(bar.dragSource.rowIndex, insertAt)
                    if (ok) {
                        if (bar.dragSource.isLauncher) bar.dragMovedLauncher = true
                        bar.ignoredItem = above
                        ignoreTimer.restart()
                    }
                }
            } else if (!bar.dragSource && bar.hoveredItem !== above) {
                bar.hoveredItem = above
            }
        }

        onExited: bar.hoveredItem = null

        onDropped: event => {
            // Reject internal tile drags: the reorder already happened live
            // via move(); stock MouseHandler parity.
            let internal = false
            for (let i = 0; i < event.formats.length; ++i)
                if (event.formats[i] === bar.internalMime) { internal = true; break }
            if (internal) {
                event.accepted = false
                return
            }
            if (event.hasUrls) {
                Actions.handleUrlDrop(event.urls, bar.hoveredItem)
                event.accepted = true
            }
        }
    }
}
