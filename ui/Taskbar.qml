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
//
// Phase 7: orientation follows Config.edge (left/right bars render a
// vertical icon-only list, spec exit criterion), entry/exit/reorder
// animations (~150 ms, §7.2), the model comes from TaskService.modelForScreen
// (per-screen filtering when showOnlyCurrentScreen is on, §7.8), the bar
// registers with IpcService (§7.10), and the optional desktop pager (§7.7)
// sits at the trailing end.
Item {
    id: bar

    // Phase 7: the screen this bar belongs to (injected by shell.qml);
    // feeds TaskService.modelForScreen for per-screen filtering.
    property var screen: null

    // Phase 4: the per-screen preview controller (shell.qml). Tiles reach it
    // through their `taskbar` reference; null until shell.qml wires it.
    property var previewController: null

    // Phase 6: the per-screen context-menu controller (shell.qml). Tiles
    // open it on right-click through their `taskbar` reference.
    property var menuController: null

    // Phase 7: orientation follows the configured edge. Tiles and the pager
    // read this; PanelWindow anchoring in shell.qml already covers all four.
    readonly property bool vertical: Config.edge === "left" || Config.edge === "right"

    // The model this bar's list displays (shared, or per-screen when
    // Config.showOnlyCurrentScreen). Tiles/Actions/drag plumbing use this so
    // QModelIndex values stay model-consistent.
    readonly property alias tasksModel: list.model

    readonly property string internalMime: "application/x-com-github-zenzawa-taskbar-task"

    // --- drag state (stock main.qml / MouseHandler.qml parity) ---
    property Item dragSource: null         // tile currently being dragged
    property bool dragMovedLauncher: false // a launcher row moved during this drag
    property Item hoveredItem: null        // tile under the cursor (drop target)
    property Item ignoredItem: null        // anti-thrash guard (stock MouseHandler)
    property var dragGrabResult: null      // keep QQuickItemGrabResult alive for the drag
    property int dragSeq: 0                // drops stale async grab callbacks

    ListView {
        id: list
        // No bar padding: tiles run flush from the leading edge and take the
        // full cross-axis size of the taskbar (user request 2026-12-22).
        // Phase 7: orientation follows the edge; the pager (when visible)
        // reserves the trailing end.
        anchors.left: parent.left
        anchors.top: parent.top
        width: bar.vertical ? Config.thickness
                            : Math.max(0, parent.width - bar.pagerReserve)
        height: bar.vertical ? Math.max(0, parent.height - bar.pagerReserve)
                             : Config.thickness
        orientation: bar.vertical ? Qt.Vertical : Qt.Horizontal
        spacing: Config.spacing
        clip: true
        interactive: false          // no drag-scrolling (stock doesn't either)
        model: TaskService.modelForScreen(bar.screen)
        delegate: TaskTile { taskbar: bar }

        // Entry/exit + reorder animations (spec §7.2, ~150 ms). The tiles'
        // root opacity is a binding (desktop dimming), so the fade runs on
        // the unbound `animOpacity` multiplier instead; x/y slides are the
        // documented displaced/move pattern.
        add: Transition {
            NumberAnimation {
                properties: "animOpacity"; from: 0; to: 1
                duration: 150; easing.type: Easing.OutQuad
            }
        }
        remove: Transition {
            NumberAnimation {
                properties: "animOpacity"; to: 0
                duration: 150; easing.type: Easing.InQuad
            }
        }
        // displaced/move also settle animOpacity back to 1: an interrupted
        // add fade (window opened/closed mid-reorder) would otherwise leave
        // the tile stuck semi-transparent — Qt never completes an animation
        // another transition interrupted.
        displaced: Transition {
            ParallelAnimation {
                NumberAnimation { properties: "x"; duration: 150; easing.type: Easing.OutQuad }
                NumberAnimation { properties: "y"; duration: 150; easing.type: Easing.OutQuad }
                NumberAnimation { properties: "animOpacity"; to: 1; duration: 150; easing.type: Easing.OutQuad }
            }
        }
        move: Transition {
            ParallelAnimation {
                NumberAnimation { properties: "x"; duration: 150; easing.type: Easing.OutQuad }
                NumberAnimation { properties: "y"; duration: 150; easing.type: Easing.OutQuad }
                NumberAnimation { properties: "animOpacity"; to: 1; duration: 150; easing.type: Easing.OutQuad }
            }
        }
    }

    // Desktop pager (Phase 7, spec §7.7 stretch): numbered buttons, current
    // desktop highlighted; click switches via DesktopService. Plain x/y
    // bindings because anchors cannot switch: trailing end for horizontal
    // bars, bottom end for vertical ones.
    DesktopPager {
        id: pager
        visible: Config.showPager && DesktopService.count > 1
        x: bar.vertical ? Math.round((parent.width - width) / 2)
                        : parent.width - width
        y: bar.vertical ? parent.height - height
                        : Math.round((parent.height - height) / 2)
    }

    // Space the pager reserves at the trailing end (0 when hidden).
    readonly property real pagerReserve: pager.visible
        ? (bar.vertical ? pager.height + Config.spacing : pager.width + Config.spacing)
        : 0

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
                Actions.cycleTask(increment > 0, bar.tasksModel)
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
        // Centre the ghost on the cursor (icon centre); the default hotSpot
        // (0, 0) pinned the ghost's top-left corner to the pointer.
        Drag.hotSpot: Qt.point(Config.iconSize / 2, Config.iconSize / 2)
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
        const seq = ++dragSeq
        const mime = {}
        mime[bar.internalMime] = "1"
        const t0 = Date.now()
        const start = (result) => {
            // BUG 466675: grabToImage is async — the gesture may be over or
            // superseded by a new drag before the snapshot arrives.
            if (seq !== dragSeq || !tile.dragActive) return
            Log.log("drag", "grab done in " + (Date.now() - t0) +
                     "ms url=" + !!(result && result.url))
            dragGrabResult = result || null
            dragSource = tile
            dragHelper.Drag.mimeData = mime
            dragHelper.Drag.imageSource = (result && result.url) ? result.url : ""
            dragHelper.Drag.active = true
        }
        Log.log("drag", "drag start: " + (tile.isLauncher ? "launcher" : "window") +
                 " row " + tile.rowIndex)
        // targetSize pins the snapshot to the icon's logical size — without
        // it the grab renders at device pixels (40px @1.25) and QQuickDrag
        // scales the ghost up, so it looked stretched.
        if (!tile.iconItem.grabToImage(start, Qt.size(Config.iconSize, Config.iconSize))) {
            Log.log("drag", "grabToImage returned false")
            // Snapshot unavailable (e.g. icon not rendered yet): drag without
            // an image. Clear any stale ghost first.
            dragGrabResult = null
            dragSource = tile
            dragHelper.Drag.mimeData = mime
            dragHelper.Drag.imageSource = ""
            dragHelper.Drag.active = true
        }
    }

    function endDrag(tile) {
        // On Wayland, QQuickDrag cancels DragHandler once the DND grab starts
        // (DragHandler.active flips false while the drag is running), so this
        // fires mid-drag. Never wipe imageSource or dragGrabResult while
        // Drag.active is true — QQuickDrag is still loading the ghost pixmap;
        // finishDrag() owns cleanup for active drags.
        if (!dragHelper.Drag.active) {
            if (dragSource === tile) {
                dragSource = null
                dragMovedLauncher = false
            }
            dragHelper.Drag.imageSource = ""
            dragGrabResult = null
        }
    }

    function finishDrag() {
        if (dragSource !== null) {
            Log.log("drag", "drag end (movedLauncher=" + dragMovedLauncher + ")")
            if (dragMovedLauncher) Actions.commitLauncherOrder(bar.tasksModel)
        }
        dragSource = null
        dragMovedLauncher = false
        hoveredItem = null
        ignoredItem = null
        ignoreTimer.stop()
        dragHelper.Drag.imageSource = ""
        dragGrabResult = null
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
            if (it.rowIndex === undefined) continue   // non-delegate child hygiene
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

            // Anti-thrash guard for all drags: during the 150ms move/displaced
            // slides (and when dragging a narrow window tile across a wider
            // one), the displaced tile remains under the cursor after move()
            // — retargeting it mid-slide ping-pongs the swap back and forth
            // (the flicker reported 2026-12-23). Ignore it until the cursor
            // moves onto a different tile or ignoreTimer expires.
            if (bar.dragSource && above === bar.ignoredItem) {
                return
            } else if (above !== bar.ignoredItem) {
                bar.ignoredItem = null
            }

            if (Config.sortMode === "manual" && bar.dragSource) {
                const insertAt = above.rowIndex
                if (bar.dragSource !== above && bar.dragSource.rowIndex !== insertAt) {
                    const ok = TaskService.moveTask(bar.dragSource.rowIndex, insertAt, bar.tasksModel)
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

    // --- IPC registration (Phase 7, spec §7.10) ---
    // The bar registers with IpcService so external processes (KDE custom
    // shortcuts) can drive it; hot-plug safe because Variants creates one
    // bar per screen and each registers/unregisters itself.
    Component.onCompleted: IpcService.registerBar(bar)
    Component.onDestruction: IpcService.unregisterBar(bar)

    // The tile showing the globally active window (IpcService.togglePreview).
    // Scans live delegates; non-tile children (the ListView displacer etc.)
    // lack the property and skip.
    function tileForActiveWindow() {
        const kids = list.contentItem.children
        for (let i = 0; i < kids.length; ++i) {
            const it = kids[i]
            if (it.isActive === true) return it
        }
        return null
    }
}
