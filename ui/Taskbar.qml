import QtQuick
import qs.core
import qs.services
import "../core/LayoutEngine.js" as Layout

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
    // Config.showOnlyCurrentScreen). Owned here rather than aliased to the
    // view so grid mode (Phase 8a) can hand it to the Repeater while the
    // ListView sits unbound — delegates are never double-created. Tiles /
    // Actions / drag plumbing keep using this so QModelIndex values stay
    // model-consistent.
    readonly property var tasksModel: TaskService.modelForScreen(bar.screen)

    // --- Phase 8a layout wiring (spec §7.11, core/LayoutEngine.js) ---

    // User-tuned width scale (+30% then -10%, 2026-12-22 tuning rounds;
    // 1.3 * 0.9 = 1.17). Lives here so tiles and the fill distribution agree.
    readonly property real widthScale: 1.17

    readonly property var layoutParams: ({
        vertical: bar.vertical,
        iconsOnly: Config.iconsOnlyMode || bar.vertical,
        count: bar.tasksModel ? bar.tasksModel.count : 0,
        length: bar.listLength,
        thickness: Config.thickness,
        minTileWidth: Config.minTileWidth,
        maxTileWidth: Config.maxTileWidth,
        maxStripes: Config.maxStripes,
        forceStripes: Config.forceStripes,
        fillFreeSpace: Config.fillFreeSpace,
        iconSize: Config.iconSize,
        windowIconSize: Config.windowIconSize,
        padding: Config.padding,
        spacing: Config.spacing,
        widthScale: bar.widthScale,
        // Mirrors TaskTile's fixed label font.pixelSize (the titleProbe uses
        // the same metric); LayoutEngine.minimalTileWidth needs it to size the
        // icon + first-character floor tile.
        captionPixelSize: 16,
    })

    // Available list length along the bar axis (the pager reserves its space
    // at the trailing end when visible). End-margin padding insets both ends
    // of the row (user request 2026-12-24), so it comes off the usable
    // length too — LayoutEngine's stripe/fill maths works on the inner span.
    readonly property real listLength: Math.max(0,
        (bar.vertical ? parent.height : parent.width)
        - bar.pagerReserve - 2 * Config.barPadding - bar.startReserve
        - bar.clockReserve)

    // Leading-edge offset of the tile row: symmetric end padding on horizontal
    // bars, mirrored under RTL (§7.20); vertical bars inset from the top. The
    // start button reserves its width + one spacing at the leading edge
    // (startReserve), so the row begins after it; in RTL the button sits at the
    // right edge and the row keeps the left padding (+ pager reserve).
    readonly property real contentOffsetX: bar.vertical ? 0 : (Config.rtl
        ? Config.barPadding + bar.pagerReserve
        : Config.barPadding + bar.startReserve)
    readonly property real contentOffsetY: bar.vertical ? Config.barPadding : 0

    // --- start button geometry (user request 2026-12-25) ---
    // A window-tile-styled button pinned to the bar's leading edge, ahead of
    // the pinned launchers. Visual only for now — no click behaviour, no drag/
    // menu involvement (it is not a delegate, so every delegate scan skips it).
    // Horizontal bars only; startReserve keeps the ListView / grid / fill maths
    // starting after it. Glyph: assets/start_button.png — transparent-background
    // pixel-art cutout, trimmed to its ink box (98×74; user-supplied 2026-12-25);
    // caption "START" beside it in the window-tile caption style (same font/colour
    // and padding rhythm as TaskTile's label).
    readonly property real startIconAspect: 98 / 74
    // Vertical padding (px) between the glyph/caption and the tile's top/bottom
    // bevel strips (3px each, drawn in startButtonBox below), user request
    // 2026-12-25. Content band = tileCrossHeightView − 2×(bevel + pad) = 24 at
    // defaults; the glyph sizes to that band so it keeps exactly this clearance
    // instead of leaving only 1px against the bevel (windowIconSize no longer
    // drives the start-button icon).
    readonly property int startVerticalPad: 2
    readonly property real startContentHeight:
        bar.tileCrossHeightView - 2 * (3 + startVerticalPad)
    readonly property int startIconWidth: Math.round(startContentHeight * startIconAspect)
    // Gap between glyph and caption. History 2026-12-25: shared padding → 20 →
    // 40 (+20 request) → 30 (−10 request).
    readonly property int startGlyphCaptionGap: 30
    // Right-side padding on top of Config.padding (user request 2026-12-25:
    // +30px, then reduced to +20px). Margins are asymmetric: left =
    // Config.padding, right = Config.padding + startRightPadExtra. Glyph/
    // caption x positions are unaffected — the extra width lands after the
    // caption.
    readonly property int startRightPadExtra: 20
    readonly property real startButtonWidth:
        2 * Config.padding + startRightPadExtra + startIconWidth
        + startGlyphCaptionGap + startLabel.implicitWidth
    // Separator glyph ink width at band scale (same formula as the overlay and
    // refreshFill's inkW).
    readonly property real sepGlyphWidth: bar.tileCrossHeightView * 29.12 / 180
    // Head separator (user request 2026-12-25): same glyph/clearance as the
    // group separator, between the start button and the pinned launchers.
    // Visible only when there are pinned tiles to separate from. Its gap region
    // keeps separatorGap clear of the button's right edge AND of the first
    // launcher icon glyph — whose left edge sits pinnedTilePad − spacing/2
    // inside its delegate box — so region = 2·gap + inkW − (pad − spacing/2).
    readonly property bool startSeparatorVisible: Config.showStartButton && !bar.gridMode
        && !bar.vertical && bar.launcherRowCount > 0
    readonly property real startSepRegionWidth: 2 * Config.separatorGap + sepGlyphWidth
        - Config.pinnedTilePad + Config.spacing / 2
    readonly property real startReserve: (!Config.showStartButton || bar.vertical) ? 0
        : bar.startButtonWidth + (bar.startSeparatorVisible
            ? bar.startSepRegionWidth : Config.spacing)

    // Trailing-corner clock reserve (user request 2026-12-25): keeps the tile
    // row clear of the clock tile, mirroring startReserve at the leading end.
    // Horizontal bars only; forward reference to clockBox is fine (lazy
    // bindings, same pattern as startButtonWidth → startLabel).
    readonly property real clockReserve: bar.vertical ? 0
        : clockBox.width + Config.spacing

    // Start-menu open state (user request 2026-12-25): toggled by the button's
    // click handler below; the shell-level StartMenu surface reads it and
    // reports item clicks / dismissals back (shell.qml).
    property bool startMenuOpen: false

    // Tile cross-axis size: horizontal bars render tiles at tileHeightPercent
    // of the thickness (user request 2026-12-24); vertical bars keep full
    // thickness. The ListView is shrunk and centred to this band so the
    // centring lives on the view — a delegate y-binding would be dropped by
    // the view's setPosition.
    readonly property real tileCrossHeightView: bar.vertical ? Config.thickness
        : Math.round(Config.thickness * Config.tileHeightPercent / 100)

    readonly property int stripeCount: Layout.stripeCount(bar.layoutParams)
    // Multi-stripe mode positions delegates manually in gridHost (row-major,
    // stock GridLayout parity); single-stripe keeps the ListView with its
    // Phase 7 add/remove/move animations. Vertical bars stay a single column
    // of squares (LayoutEngine enforces stripeCount == 1 there).
    readonly property bool gridMode: bar.stripeCount > 1 && !bar.vertical
    readonly property real tileCrossHeight: Layout.tileCrossSize(bar.layoutParams)
    readonly property real stripeTileWidth: Layout.stripeTileWidth(bar.layoutParams)

    // fillFreeSpace extra width per tile (spec §7.11: the list stretches to
    // fill the bar). The delegate scan is IMPERATIVE (refreshFill) and its
    // result cached in baseTotalCache — reading child QML properties from
    // inside a binding registers them as dependencies and caused a binding
    // loop on fillExtra (caught 2026-12-23). The binding itself only reads
    // the cache + layoutParams; layoutSeq (bumped by refreshFill) re-triggers
    // it when any base width changes or a delegate appears/disappears.
    property int layoutSeq: 0
    property real baseTotalCache: 0
    // Group-separator geometry (user request 2026-12-25): live delegate-scan
    // results used to place the divider between pinned launchers and window
    // tiles; refreshed by refreshFill alongside baseTotalCache.
    property int launcherRowCount: 0
    property int windowRowCount: 0
    property real sepCenterX: 0
    // Gate shared by the separator overlay and the first window tile's lead-in
    // inset (ui/TaskTile.qml reads this).
    readonly property bool separatorVisible: !bar.gridMode && !bar.vertical
        && bar.launcherRowCount > 0 && bar.windowRowCount > 0
    // --- overflow squeeze (user request 2026-12-25) ---
    // When the row's desired width (baseTotalCache + spacing gaps) exceeds
    // listLength, window tiles shrink instead of being clipped offscreen.
    // Ladder: tight icon→caption gap + an even per-tile content cap that
    // shrinks as the count grows; at extreme counts the floor is icon +
    // first character (minimalTiles), no elision. Computed from the
    // UNSQUEEZED measurement widths (baseWidth always uses the full gap and
    // only static config/model data), so the state can never feed itself —
    // no flapping, no binding loop. Per-bar, so multi-bar setups each fit
    // their own listLength.
    property real tileContentCap: 0        // >0 while squeezed: content cap per window tile
    property bool minimalTiles: false      // icon + first-character floor active
    property string lastSqueezeState: ""   // diagnostics: log squeeze changes only
    readonly property int squeezeGapExtra: 3   // icon→caption gap extra while squeezed
    // Rendered icon→caption gap extra (TaskTile's label x reads this); the
    // measurement constant TaskTile.iconCaptionGapExtra stays 15.
    readonly property int captionGapExtra: (bar.tileContentCap > 0 || bar.minimalTiles)
        ? bar.squeezeGapExtra : 15
    readonly property real fillExtra: {
        bar.layoutSeq   // dependency marker
        return Layout.fillExtra(bar.layoutParams, bar.baseTotalCache)
    }
    function refreshFill() {
        let total = 0
        let launchers = 0
        let windows = 0
        let winBase = 0   // Σ window-tile content widths (measurement, no lead-ins)
        const kids = bar.delegateKids()
        for (let i = 0; i < kids.length; ++i) {
            const it = kids[i]
            if (it.rowIndex !== undefined && it.baseWidth !== undefined) {
                if (it.isLauncher) launchers++
                else { windows++; winBase += it.baseWidth }
            }
        }
        if (bar.launcherRowCount !== launchers) bar.launcherRowCount = launchers
        if (bar.windowRowCount !== windows) bar.windowRowCount = windows
        // Pinned block geometry (user request 2026-12-25): every launcher slot
        // is iconSize + 2·pinnedTilePad wide in stride, so the L-th icon glyph's
        // right edge sits at offset + L·stride − tailGap and the first window
        // delegate starts exactly at offset + L·stride.
        const inkW = bar.tileCrossHeightView * 29.12 / 180   // separator glyph width
        const stride = Config.iconSize + 2 * Config.pinnedTilePad
        const boxWidth = stride - Config.spacing             // delegate box width
        const tailGap = (stride + Config.spacing - Config.iconSize) / 2
        // Separator centre: `separatorGap` clear of the last icon glyph and of
        // the first window tile's left border (symmetric around the glyph).
        bar.sepCenterX = bar.contentOffsetX + launchers * stride - tailGap
                         + Config.separatorGap + inkW / 2
        // Lead-in inset pushed imperatively: a binding on the tile side would
        // feed baseWidth into this very scan (binding loop, caught 2026-12-25).
        // Guarded writes so unchanged values don't re-trigger dependents.
        // Launcher boxes take boxWidth−thickness (negative → slots pack to the
        // pinned stride); the first window tile takes the boundary region so the
        // glyph keeps separatorGap clearance on both sides.
        // Launcher packing is independent of the separator (user report
        // 2026-12-25): with showOnlyCurrentDesktop on, an empty desktop hides
        // the separator (no window tiles to divide) — the old gate left the
        // launchers unpacked there, widening their stride to thickness+spacing.
        for (let i = 0; i < kids.length; ++i) {
            const it = kids[i]
            if (it.rowIndex === undefined || it.baseWidth === undefined) continue
            let inset = 0
            if (!bar.gridMode && !bar.vertical && bar.launcherRowCount > 0) {
                if (it.isLauncher) inset = boxWidth - Config.thickness
                else if (bar.separatorVisible && it.rowIndex === bar.launcherRowCount)
                    inset = 2 * Config.separatorGap + inkW - tailGap
            }
            if (it.leadInset !== inset) it.leadInset = inset
            total += it.baseWidth + it.leadInset
        }
        bar.baseTotalCache = total
        bar.evaluateSqueeze(kids.length, winBase)
        bar.layoutSeq++
        FocusService.clampSelection()   // §7.18: keep the keyboard selection valid
    }
    // Overflow ladder state (see tileContentCap above). nKids/winBase come
    // from the refreshFill scan; windowRowCount was just refreshed there too.
    function evaluateSqueeze(nKids, winBase) {
        let cap = 0, min = false, why = "n/a", budget = 0, fixed = 0, gaps = 0
        // Floor trigger: a squeezed tile must fit one caption glyph plus the
        // ellipsis, else Qt collapses to a bare "…" — jump straight to the
        // icon + first-character floor instead (user request 2026-12-25).
        // Glyph estimates mirror LayoutEngine.minimalTileWidth; chrome mirrors
        // TaskTile's label-x formula (pads + effective icon band + squeezed
        // gap; tileVerticalPad 2 duplicated from the tile, see its comment).
        const effIcon = Math.min(Config.windowIconSize,
                                 bar.tileCrossHeightView - 2 * (3 + 2))
        const floorTrigger = 2 * Config.padding + effIcon + bar.squeezeGapExtra
            + Math.ceil(0.62 * 16) + 2 + 16
        // Text-mode horizontal bars only — same applicability as §7.12 ungroup.
        const applicable = !bar.vertical && !bar.gridMode && !Config.iconsOnlyMode
            && nKids > 0 && bar.windowRowCount > 0
        if (applicable) {
            const desired = bar.baseTotalCache + Config.spacing * Math.max(0, nKids - 1)
            if (desired <= bar.listLength) {
                why = "fits"   // today's behaviour: content-hug widths + fill
            } else {
                fixed = bar.baseTotalCache - winBase   // launchers + all lead-ins
                gaps = Config.spacing * Math.max(0, nKids - 1)
                const availWin = Math.floor(bar.listLength - fixed - gaps)
                budget = Math.floor(availWin / bar.windowRowCount)
                if (budget >= floorTrigger) {
                    // Squeezed: every window tile's content capped at the even
                    // budget; captions elide harder, short titles keep their
                    // natural width.
                    cap = budget; why = "squeeze"
                } else {
                    // Extreme count: icon + first character for every tile.
                    min = true; why = "minimal"
                }
            }
        }
        if (bar.tileContentCap !== cap) bar.tileContentCap = cap
        if (bar.minimalTiles !== min) bar.minimalTiles = min
        const state = why + " cap=" + Math.round(cap) + " min=" + min
        if (state !== bar.lastSqueezeState) {
            bar.lastSqueezeState = state
            Log.log("layout", "squeeze: " + state + " listLength="
                + Math.round(bar.listLength) + " nWin=" + bar.windowRowCount
                + " budget=" + budget + " floorTrigger="
                + Math.round(floorTrigger))
        }
    }
    function notifyLayoutChanged() { bar.refreshFill() }

    // Model growth/shrink: rescan so the fill distribution stays correct
    // (delegate-arrival notifications alone miss bulk removals).
    Connections {
        target: bar.tasksModel
        function onCountChanged() { bar.refreshFill() }
    }

    // --- §7.18 keyboard focus mode (Phase 8g) ---
    // Hidden catcher holding Qt active focus while this bar owns the
    // keyboard (same mechanism as TaskContextMenu's keyCatcher, proven
    // since Phase 6). The focus binding releases active focus automatically
    // when focus mode leaves this bar.
    Item {
        id: focusKeys
        anchors.fill: parent
        focus: FocusService.activeBar === bar

        // Horizontal bars navigate with Left/Right; RTL mirrors the key→
        // direction mapping (§7.20): Right moves toward the visual right
        // edge, which is an earlier row when tiles flow right-to-left.
        Keys.onLeftPressed:  if (!bar.vertical) FocusService.move(Config.rtl ? +1 : -1)
        Keys.onRightPressed: if (!bar.vertical) FocusService.move(Config.rtl ? -1 : +1)
        // Vertical bars navigate with Up/Down; §7.20 changes only text and
        // badges on vertical bars, so this mapping does not flip under RTL.
        Keys.onUpPressed:    if (bar.vertical) FocusService.move(-1)
        Keys.onDownPressed:  if (bar.vertical) FocusService.move(+1)
        Keys.onReturnPressed: FocusService.activateSelected()
        Keys.onEnterPressed:  FocusService.activateSelected()   // numpad Enter
        Keys.onSpacePressed:  FocusService.activateSelected()
        Keys.onMenuPressed:    FocusService.openMenuForSelected()
        // Keys has no named handlers for Home/End or the function keys, so
        // those go through the generic onPressed. Named handlers run first
        // and accept their keys automatically; this one must accept
        // explicitly. Shift+F10 is KDE's context-menu convention (§7.18).
        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
                FocusService.openMenuForSelected()
                event.accepted = true
            } else if (event.key === Qt.Key_Home) {
                FocusService.moveHome()
                event.accepted = true
            } else if (event.key === Qt.Key_End) {
                FocusService.moveEnd()
                event.accepted = true
            }
        }
        // Spec §7.18: Esc or Tab leaves focus mode.
        Keys.onEscapePressed: FocusService.exit("Esc")
        Keys.onTabPressed:    FocusService.exit("Tab")
    }

    Connections {
        target: FocusService
        function onActiveBarChanged() {
            if (FocusService.activeBar === bar)
                Qt.callLater(() => focusKeys.forceActiveFocus())
        }
    }

    // Layout-state diagnostics (Phase 8a): stripe/grid transitions are not
    // screenshot-able on this host, so the computed geometry is logged.
    onStripeCountChanged: Log.log("layout", "stripes=" + bar.stripeCount
        + " grid=" + bar.gridMode
        + " tileW=" + Math.round(bar.stripeTileWidth)
        + " crossH=" + Math.round(bar.tileCrossHeight)
        + " fillExtra=" + Math.round(bar.fillExtra))
    onGridModeChanged: Log.log("layout", (bar.gridMode ? "entering" : "leaving")
        + " grid mode (count=" + (bar.tasksModel ? bar.tasksModel.count : 0) + ")")

    // Grid-mode placement (row-major like stock GridLayout: a stripe fills
    // left-to-right, then the next row starts). Mirrored under RTL (§7.20).
    function gridXFor(index) {
        const cols = Layout.columnsFor(bar.layoutParams)
        const w = bar.stripeTileWidth
        const col = index % cols
        return Config.rtl ? (bar.listLength - w - col * (w + Config.spacing))
                          : col * (w + Config.spacing)
    }
    function gridYFor(index) {
        const cols = Layout.columnsFor(bar.layoutParams)
        return Math.floor(index / cols) * bar.tileCrossHeight
    }

    // The container whose children are the live delegates — either the
    // ListView's contentItem or the grid host. tileAt / fillExtra /
    // tileForActiveWindow all scan this.
    function delegateKids() {
        return bar.gridMode ? gridHost.children : list.contentItem.children
    }

    // §7.12 group-click popups: Actions resolves leftClickGroupAction and
    // asks for a sticky preview/textList popup on this bar's controller.
    Connections {
        target: Actions
        function onPopupRequested(kind, tile) {
            if (tile === null || tile === undefined || bar.previewController === null) return
            bar.previewController.stickyOpen(tile, kind)
        }
    }

    // §7.12 sticky popups close on a click outside them. This catches clicks
    // on empty bar areas; clicks on OTHER surfaces (desktop, other panels)
    // cannot be observed without a pointer grab — documented limitation.
    // Declared before the ListView so tiles keep event priority above it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onClicked: {
            if (bar.previewController !== null) bar.previewController.dismissSticky()
        }
    }

    // --- §7.12 ungroupWhenFull with hysteresis ---
    // Text-mode overflow check: when the grouped tiles' content widths no
    // longer fit the available length, grouping switches off after a 500 ms
    // debounce; it switches back only with >10% headroom again, so it never
    // flaps. Multi-bar caveat: the last evaluating bar wins (documented in
    // TaskService.forceUngrouped).
    property Timer ungroupTimer: Timer {
        interval: 500
        repeat: false
        onTriggered: bar.evaluateUngroup()
    }
    onLayoutSeqChanged: ungroupTimer.restart()
    // (initial evaluation rides the shell's single Component.onCompleted below)

    function evaluateUngroup() {
        const applicable = Config.groupApplications && Config.ungroupWhenFull
            && !bar.gridMode && !bar.vertical && !Config.iconsOnlyMode
        if (!applicable) {
            if (TaskService.forceUngrouped) TaskService.forceUngrouped = false
            return
        }
        const kids = bar.delegateKids()
        const required = bar.baseTotalCache
            + Config.spacing * Math.max(0, kids.length - 1)
        if (required > bar.listLength && !TaskService.forceUngrouped) {
            TaskService.forceUngrouped = true
        } else if (TaskService.forceUngrouped && required < bar.listLength * 0.9) {
            TaskService.forceUngrouped = false
        }
    }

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
        // End-margin padding insets the row from both ends of the bar axis
        // (user request 2026-12-24); tiles keep the full cross-axis thickness.
        // Phase 7: orientation follows the edge; the pager (when visible)
        // reserves the trailing end. Phase 8a: unbound in grid mode so its
        // delegates are never created alongside the Repeater's.
        visible: !bar.gridMode
        x: bar.contentOffsetX
        // Horizontal bars: the strip is centred on the cross axis after the
        // height shrink (user request 2026-12-24); vertical bars inset from
        // the leading edge by the end padding.
        y: bar.vertical ? bar.contentOffsetY
                        : Math.round((parent.height - height) / 2)
        width: bar.vertical ? Config.thickness : bar.listLength
        height: bar.vertical ? bar.listLength : bar.tileCrossHeightView
        orientation: bar.vertical ? Qt.Vertical : Qt.Horizontal
        spacing: Config.spacing
        clip: true
        interactive: false          // no drag-scrolling (stock doesn't either)
        model: bar.gridMode ? null : bar.tasksModel
        delegate: TaskTile { taskbar: bar }

        // Entry/exit + reorder animations (spec §7.2, ~150 ms; Phase 8a: every
        // duration goes through Theme.dur — reduced motion scales it, 0 = off).
        // The tiles' root opacity is a binding (desktop dimming), so the fade
        // runs on the unbound `animOpacity` multiplier instead; x/y slides are
        // the documented displaced/move pattern.
        add: Transition {
            NumberAnimation {
                properties: "animOpacity"; from: 0; to: 1
                duration: Theme.dur(150); easing.type: Easing.OutQuad
            }
        }
        remove: Transition {
            NumberAnimation {
                properties: "animOpacity"; to: 0
                duration: Theme.dur(150); easing.type: Easing.InQuad
            }
        }
        // displaced/move also settle animOpacity back to 1: an interrupted
        // add fade (window opened/closed mid-reorder) would otherwise leave
        // the tile stuck semi-transparent — Qt never completes an animation
        // another transition interrupted.
        displaced: Transition {
            ParallelAnimation {
                NumberAnimation { properties: "x"; duration: Theme.dur(150); easing.type: Easing.OutQuad }
                NumberAnimation { properties: "y"; duration: Theme.dur(150); easing.type: Easing.OutQuad }
                NumberAnimation { properties: "animOpacity"; to: 1; duration: Theme.dur(150); easing.type: Easing.OutQuad }
            }
        }
        move: Transition {
            ParallelAnimation {
                NumberAnimation { properties: "x"; duration: Theme.dur(150); easing.type: Easing.OutQuad }
                NumberAnimation { properties: "y"; duration: Theme.dur(150); easing.type: Easing.OutQuad }
                NumberAnimation { properties: "animOpacity"; to: 1; duration: Theme.dur(150); easing.type: Easing.OutQuad }
            }
        }
    }

    // Group separator between pinned launchers and window tiles (user request
    // 2026-12-25). The KWin TasksModel cannot carry synthetic rows, so the
    // divider is an overlay placed at the group boundary instead; the asset is
    // a tall thin glyph whose ink lands inside the inter-group gap when scaled
    // to the tile band. Overlay-only: no drag, menu or layout involvement.
    // Hidden in grid/vertical mode and when either group is empty.
    // Cropping wrapper: this Qt build's Image has no sourceRect/sourceClip, so
    // the full canvas is scaled (ink is 180 units tall → scale = band/180) and
    // offset inside a clipped box so only the glyph's ink shows. Result: the
    // divider spans exactly the tile band height — same vertical extent as a
    // window tile incl. its border strips (user request 2026-12-25).
    Item {
        id: groupSeparatorBox
        visible: bar.separatorVisible
        width: bar.tileCrossHeightView * 29.12 / 180   // ink bbox width at scale
        height: bar.tileCrossHeightView                // ink bbox height = band
        x: bar.sepCenterX - width / 2
        y: Math.round((parent.height - height) / 2)
        clip: true
        Image {
            x: -bar.tileCrossHeightView * 26.88 / 180   // ink bbox origin, scaled
            y: -bar.tileCrossHeightView * 18 / 180
            width: bar.tileCrossHeightView * 91 / 180   // full canvas, scaled
            height: bar.tileCrossHeightView * 214 / 180
            source: Qt.resolvedUrl("../assets/group_separator.svg")
            cache: false
        }
    }

    // Start button tile (user request 2026-12-25): renders like a window tile —
    // same band height, background and idle border bevel — carrying the bundled
    // pixel-art glyph. Fixed at the leading edge (LTR: left, RTL: right), ahead
    // of the pinned launchers; startReserve keeps the tile row clear of it.
    Item {
        id: startButtonBox
        visible: Config.showStartButton && !bar.vertical
        width: bar.startButtonWidth
        height: bar.tileCrossHeightView              // same band as window tiles
        x: Config.rtl ? parent.width - width - Config.barPadding
                      : Config.barPadding
        y: Math.round((parent.height - height) / 2)  // centred like the ListView
        Rectangle {                                   // tile background
            anchors.fill: parent
            color: Config.windowTileColor
        }
        // Bevel inverted to the ACTIVE window-tile style (user request
        // 2026-12-25): top/left 3px #ffeeff, bottom/right 3px #4c23c9. While
        // the start menu is open it flips to the pressed look (user request
        // 2026-12-25): top/left 3px #4c23c9, bottom/right 3px #ffeeff.
        Item {
            anchors.fill: parent
            Rectangle {   // top: light when idle, dark when menu open
                y: 0; width: parent.width; height: 3
                color: bar.startMenuOpen ? "#4c23c9" : "#ffeeff"
            }
            Rectangle {   // bottom: dark when idle, light when menu open
                y: parent.height - 3; width: parent.width; height: 3
                color: bar.startMenuOpen ? "#ffeeff" : "#4c23c9"
            }
            Rectangle {   // left: light when idle, dark when menu open (drawn
                          // last, owns the corners — same order as before)
                x: 0; y: 0; width: 3; height: parent.height
                color: bar.startMenuOpen ? "#4c23c9" : "#ffeeff"
            }
            Rectangle {   // right: dark when idle, light when menu open
                x: parent.width - 3; y: 0; width: 3; height: parent.height
                color: bar.startMenuOpen ? "#ffeeff" : "#4c23c9"
            }
        }
        // Hover feedback (user request 2026-12-25): the same subtle dark wash
        // window tiles use on hover (TaskTile parity, 0.05). It covers the
        // bevel like the tile wash does; glyph and caption render above it.
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: startHover.containsMouse ? 0.05 : 0
        }
        Image {                                       // glyph, left-aligned like window tiles
            anchors.verticalCenter: parent.verticalCenter
            x: Config.padding
            width: bar.startIconWidth
            height: bar.startContentHeight            // fills the padded band exactly
            fillMode: Image.PreserveAspectFit
            source: Qt.resolvedUrl("../assets/start_button.png")
        }
        Text {                                        // caption (user-tuned size/colour)
            id: startLabel
            anchors.verticalCenter: parent.verticalCenter
            x: Config.padding + bar.startIconWidth + bar.startGlyphCaptionGap
            text: "START"
            // User request 2026-12-25: near-black caption at a fixed pixel size
            // (32 → 24 → 20 the same evening) — larger than the window-tile captions.
            color: "#040005"
            font.family: Theme.fontFamily
            font.pixelSize: 20
        }
        // Hover + click (user request 2026-12-25): was a hover-only tracker with
        // acceptedButtons: NoButton (clicks passed through to the bar-level
        // handlers); the button now consumes left clicks and toggles the
        // StartMenu surface (shell.qml). Must stay the topmost child to receive
        // hover.
        MouseArea {
            id: startHover
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            onClicked: bar.startMenuOpen = !bar.startMenuOpen
        }
    }

    // Head separator between the start button and the pinned launchers (user
    // request 2026-12-25): same glyph, band height and clearance as the group
    // separator. Its gap region is folded into startReserve, so the tile row
    // starts exactly one separatorGap past the glyph. Overlay-only: no drag,
    // menu or layout involvement beyond the reserve.
    Item {
        id: startSeparatorBox
        visible: bar.startSeparatorVisible
        width: bar.sepGlyphWidth
        height: bar.tileCrossHeightView                // ink bbox height = band
        x: Config.rtl
            ? parent.width - Config.barPadding - bar.startButtonWidth
              - Config.separatorGap - bar.sepGlyphWidth
            : Config.barPadding + bar.startButtonWidth + Config.separatorGap
        y: Math.round((parent.height - height) / 2)
        clip: true
        Image {
            x: -bar.tileCrossHeightView * 26.88 / 180   // ink bbox origin, scaled
            y: -bar.tileCrossHeightView * 18 / 180
            width: bar.tileCrossHeightView * 91 / 180   // full canvas, scaled
            height: bar.tileCrossHeightView * 214 / 180
            source: Qt.resolvedUrl("../assets/group_separator.svg")
            cache: false
        }
    }

    // Clock tile (user request 2026-12-25): window-tile-styled time readout
    // pinned to the trailing corner (right edge on LTR bars, mirrored under
    // RTL like every other trailing element). Same band height, background
    // and 3px bevel rhythm as window tiles; the bevel is the pressed style —
    // top/left 3px #4c23c9, bottom/right 3px #ffeeff (the same look the start
    // button wears while its menu is open). Verticals are drawn last so they
    // own the corners, matching the start button's convention. Text updates
    // every second via a Timer; hh:mm keeps the tile width stable. Visual-only:
    // no click behaviour requested. Since 21:22 the tile also carries a
    // 20×20 pixel-art watch icon left of the time, chosen by hour of day
    // (user request): 06:00–16:00 noon sun, 16:00–20:00 evening sunset,
    // 20:00–06:00 night moon.
    // Watch icon size: fills the band with clockVerticalPad of clearance on
    // each side between the icon and the 3px bevel strips (same formula as the
    // start button's content height). History 2026-12-25: source-native 20 →
    // band-fitted with 2px vertical padding (user request: reduce vertical
    // padding to 2px top/bottom, which also enlarges the image).
    readonly property int clockVerticalPad: 2
    readonly property real clockIconSize:
        bar.tileCrossHeightView - 2 * (3 + clockVerticalPad)
    // Gap between the watch icon and the time text. History 2026-12-25:
    // shared Config.padding → 20 (user request).
    readonly property int clockIconTextGap: 20
    // Extra left padding on top of Config.padding (user request 2026-12-25):
    // pushes the watch icon 15px away from the tile's left bevel.
    readonly property int clockLeftPadExtra: 15
    // Extra right padding on top of Config.padding (user request 2026-12-25):
    // trailing space after the time text; content positions unchanged.
    readonly property int clockRightPadExtra: 8
    readonly property url clockNoonUrl: Qt.resolvedUrl("../assets/icon_watch_noon.png")
    readonly property url clockEveningUrl: Qt.resolvedUrl("../assets/icon_watch_evening.png")
    readonly property url clockNightUrl: Qt.resolvedUrl("../assets/icon_watch_night.png")
    Item {
        id: clockBox
        visible: !bar.vertical
        width: Config.padding + clockLeftPadExtra + clockIconSize
            + clockIconTextGap + clockLabel.implicitWidth + Config.padding
            + clockRightPadExtra
        height: bar.tileCrossHeightView              // same band as window tiles
        x: Config.rtl ? Config.barPadding
                      : parent.width - width - Config.barPadding
        y: Math.round((parent.height - height) / 2)  // centred like the ListView
        Rectangle {                                   // tile background
            anchors.fill: parent
            color: Config.windowTileColor
        }
        Item {
            anchors.fill: parent
            Rectangle {   // top: 3px #4c23c9
                y: 0; width: parent.width; height: 3
                color: "#4c23c9"
            }
            Rectangle {   // bottom: 3px #ffeeff
                y: parent.height - 3; width: parent.width; height: 3
                color: "#ffeeff"
            }
            Rectangle {   // left: 3px #4c23c9 (drawn last, owns the corners)
                x: 0; y: 0; width: 3; height: parent.height
                color: "#4c23c9"
            }
            Rectangle {   // right: 3px #ffeeff
                x: parent.width - 3; y: 0; width: 3; height: parent.height
                color: "#ffeeff"
            }
        }
        Image {                                       // watch icon, left of time
            id: clockIcon
            anchors.verticalCenter: parent.verticalCenter
            x: Config.padding + clockLeftPadExtra
            width: clockIconSize
            height: clockIconSize
            fillMode: Image.PreserveAspectFit
            source: clockBox.iconUrlFor(clockBox.istHour(new Date()))
        }
        Text {
            id: clockLabel
            anchors.verticalCenter: parent.verticalCenter
            x: Config.padding + clockLeftPadExtra + clockIconSize
                + clockIconTextGap
            text: clockBox.istText(new Date())
            color: Config.windowTileTextColor
            font.family: Theme.fontFamily
            font.pixelSize: 24                        // was 20; +4 user request
        }
        // IST wall clock (fixed UTC+5:30), independent of the system zone
        // (user request 2026-12-26): shift the epoch so hour/minute reads
        // give IST values even while the system runs in JST.
        function istHour(now) {
            return Math.floor((now.getTime() + 5.5 * 3600000) / 3600000) % 24
        }
        function istText(now) {
            var istMs = now.getTime() + 5.5 * 3600000
            var h = Math.floor(istMs / 3600000) % 24
            var m = Math.floor(istMs / 60000) % 60
            return (h < 10 ? "0" : "") + h + " " + (m < 10 ? "0" : "") + m
        }
        // Hour → icon mapping (user spec): [6,16) noon, [16,20) evening,
        // otherwise night. refreshWatch() feeds both the label and the icon
        // from one clock read so they can never disagree.
        function iconUrlFor(hour) {
            return hour >= 6 && hour < 16 ? clockNoonUrl
                 : hour >= 16 && hour < 20 ? clockEveningUrl
                 : clockNightUrl
        }
        function refreshWatch() {
            var now = new Date()
            clockLabel.text = istText(now)
            clockIcon.source = iconUrlFor(istHour(now))
        }
        Component.onCompleted: refreshWatch()
        Timer {
            interval: 1000; running: true; repeat: true
            onTriggered: clockBox.refreshWatch()
        }
    }

    // Phase 8a multi-stripe container (spec §7.11): delegates placed manually
    // via LayoutEngine (row-major, stock GridLayout parity). Only active when
    // stripeCount > 1; the ListView stays unbound meanwhile.
    Item {
        id: gridHost
        visible: bar.gridMode
        x: bar.contentOffsetX
        y: bar.contentOffsetY
        width: bar.listLength
        height: Config.thickness
        clip: true

        Repeater {
            model: bar.gridMode ? bar.tasksModel : null
            delegate: TaskTile { taskbar: bar }
        }
    }

    // Desktop pager (Phase 7, spec §7.7 stretch): numbered buttons, current
    // desktop highlighted; click switches via DesktopService. Plain x/y
    // bindings because anchors cannot switch: trailing end for horizontal
    // bars, bottom end for vertical ones.
    DesktopPager {
        id: pager
        visible: Config.showPager && DesktopService.count > 1
        // Trailing end (Phase 8a §7.20: mirrored under RTL — trailing becomes
        // the left edge on horizontal bars).
        x: bar.vertical ? Math.round((parent.width - width) / 2)
                        : (Config.rtl ? 0 : parent.width - width)
        y: bar.vertical ? parent.height - height
                        : Math.round((parent.height - height) / 2)
    }

    // Space the pager reserves at the trailing end (0 when hidden).
    readonly property real pagerReserve: pager.visible
        ? (bar.vertical ? pager.height + Config.spacing : pager.width + Config.spacing)
        : 0

    WheelHandler {
        // §7.13: one step per ~15° of rotation. Quickshell reports wheel
        // deltas as degrees, and one standard mouse notch (120 delta units in
        // toolkit terms) is 15°, so a smooth-scroll swipe steps once per
        // notch instead of skipping ten tasks; the remainder is drained
        // (https://doc.qt.io/qt-6/qml-qtquick-wheelhandler.html#rotation-prop).
        // "none" is silent here; unknown wheelAction values warn once and
        // fall back inside Actions.cycleTask (§7.13).
        onWheel: {
            if (Config.wheelAction === "none") return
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
            // Ghost centres on the dragged tile's own icon size (window tiles
            // render smaller icons — user request 2026-12-24).
            dragHelper.Drag.hotSpot = Qt.point(tile.effectiveIconSize / 2,
                                               tile.effectiveIconSize / 2)
            dragHelper.Drag.mimeData = mime
            dragHelper.Drag.imageSource = (result && result.url) ? result.url : ""
            dragHelper.Drag.active = true
        }
        Log.log("drag", "drag start: " + (tile.isLauncher ? "launcher" : "window") +
                 " row " + tile.rowIndex)
        // targetSize pins the snapshot to the icon's logical size — without
        // it the grab renders at device pixels (40px @1.25) and QQuickDrag
        // scales the ghost up, so it looked stretched.
        if (!tile.iconItem.grabToImage(start,
                Qt.size(tile.effectiveIconSize, tile.effectiveIconSize))) {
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
        const kids = bar.delegateKids()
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
    Component.onCompleted: {
        IpcService.registerBar(bar)
        ungroupTimer.restart()   // §7.12 initial ungroupWhenFull evaluation
        // §7.12: read a KWinBridge property so the singleton instantiates at
        // startup and its WindowView1 probe runs now, not on first group
        // click (all other references live in function bodies = lazy).
        const kwinProbe = KWinBridge.presentWindowsAvailable
    }
    Component.onDestruction: IpcService.unregisterBar(bar)

    // The tile showing the globally active window (IpcService.togglePreview).
    // Scans live delegates; non-tile children (the ListView displacer etc.)
    // lack the property and skip.
    function tileForActiveWindow() {
        const kids = bar.delegateKids()
        for (let i = 0; i < kids.length; ++i) {
            const it = kids[i]
            if (it.isActive === true) return it
        }
        return null
    }
}
