import QtQuick
import Quickshell
import qs.core
import qs.services
import QtQuick.Effects
import "../core/LayoutEngine.js" as Layout

// One task tile: a sharp rectangle (no radius) showing the app icon plus the
// window caption. KWin's DisplayRole already embeds the app name ("title —
// app name"), so the caption is shown as-is — appending AppName separately
// would duplicate it. The text wraps inside the tile, two lines max; longer
// captions elide with "…". Grouping is disabled (Config.groupApplications=
// false), so every window is its own tile. ListView delegate — receives
// implicit `model` (task roles) and `index`. Role sources verified
// 2026-12-22: window caption = model.display (DisplayRole), app name =
// model.AppName, app id = model.AppId.
Item {
    id: tile

    // --- window state (role names on the delegate model) ---
    readonly property bool isActive: !!model.IsActive
    readonly property bool isMinimized: !!model.IsMinimized
    readonly property bool isStartup: !!model.IsStartup
    readonly property bool isLauncher: !!model.IsLauncher
    // Phase 8d (spec §7.14 / FR-12): Unity LauncherEntry record for this
    // tile's app (normalised desktop-id match). Null when the service is
    // unavailable or neither showBadges nor showProgress is enabled; every
    // applied D-Bus update bumps BadgeService.version, which this binding
    // reads through recordForAppId(), so tiles re-evaluate on change.
    readonly property var badge: (Config.showBadges || Config.showProgress)
        ? BadgeService.recordForAppId(model.AppId) : null
    // KWin attention ORs with Unity `urgent` (gated by showBadges) — the
    // existing pulse below renders the demands-attention style.
    readonly property bool demandsAttention: !!model.IsDemandingAttention
        || (Config.showBadges && badge !== null && badge.urgent === true)
    // Phase 4 (preview popup): group membership + live window ids.
    readonly property bool isGroupParent: !!model.IsGroupParent
    readonly property var winIds: model.WinIdList || []
    readonly property int windowCount: winIds.length
    readonly property string genericName: model.GenericName || ""

    // Phase 5 (spec §7.7): dimming predicate — true when this tile's window
    // is NOT on the current virtual desktop. Only meaningful with
    // showOnlyCurrentDesktop off (filtered-out windows are hidden anyway);
    // windows on ALL desktops and launcher tiles never dim.
    readonly property bool onOtherDesktop:
        !tile.isLauncher
        && Config.dimOtherDesktopWindows
        && !model.IsOnAllVirtualDesktops
        && model.VirtualDesktops
        && model.VirtualDesktops.indexOf(DesktopService.currentDesktop) === -1

    // Phase 7: vertical bars (left/right edges) render icon-only square
    // tiles — a 48px-wide bar has no room for captions (documented
    // divergence from stock, which widens the panel for text).
    readonly property bool vertical: taskbar !== null ? taskbar.vertical : false

    // Phase 7 (spec §7.2): entry/exit animation multiplier driven by the
    // ListView's add/remove transitions. The root opacity binding below
    // multiplies it with the desktop-dimming factor, so neither clobbers
    // the other (a plain opacity transition would fight this binding).
    property real animOpacity: 1

    // Dimming (spec §7.7): root opacity fades the whole tile (background,
    // border, icon, caption) together. 0.5 matches Plasma's de-emphasis of
    // off-desktop windows; retune freely.
    opacity: tile.animOpacity * (tile.onOtherDesktop ? 0.5 : 1.0)

    // --- text content ---
    readonly property string appName: model.AppName || AppInfo.nameFor(model.AppId)
    readonly property string windowTitle: model.display || ""
    readonly property string iconName: AppInfo.iconFor(model.AppId)
    // User request 2026-12-24: open-window tiles always render this bundled
    // icon (assets/windowbase_icon.svg), irrespective of whatever icon the
    // system resolves for their app. Pinned launchers are exempt and keep
    // their real app icons.
    readonly property url windowIconUrl: Qt.resolvedUrl("../assets/windowbase_icon.svg")
    property bool iconFailed: false

    // --- text layout ---
    // Font shared by the label and the measurement probes below.
    // 10pt per user request 2026-12-22 (+2 then -1 over the initial 9pt).
    readonly property string tileFontFamily: Theme.fontFamily
    readonly property int tileFontPointSize: Math.max(8, Theme.fontPointSize)

    // Phase 8a (spec §7.11): tile-width maths lives in core/LayoutEngine.js
    // (port of the stock LayoutMetrics). The user-tuned width scale (1.17,
    // 2026-12-22 rounds) comes from the bar so tiles and the fillFreeSpace
    // distribution always agree.
    readonly property real tileWidthScale: taskbar !== null ? taskbar.widthScale : 1.17
    readonly property real effectiveMaxWidth: Config.maxTileWidth * tileWidthScale

    // Square tiles carry no caption and keep width == thickness: pinned
    // launchers (stock label rule — launcher rows never show text), vertical
    // bars (Phase 7), and icons-only display mode (§7.11).
    readonly property bool squareTile: tile.isLauncher || tile.vertical || Config.iconsOnlyMode

    // Icon size per tile kind (user request 2026-12-24): pinned launcher tiles
    // keep the global Config.iconSize; every open-window tile uses the smaller
    // Config.windowIconSize. All icon-shaped geometry below — the icon image,
    // letter placeholder, startup spinner, caption offset and badge anchors —
    // reads this one property.
    // Vertical padding inside window tiles (user request 2026-12-25): window
    // icons keep tileVerticalPad px of clearance from the top/bottom bevel
    // inner edges — the start button's rule (content band = height −
    // 2×(bevel + pad), bevels assumed 3px each). In the default horizontal
    // band the window icon caps at 24px. Tile box, tile width and launcher
    // icons are unaffected; vertical/grid tiles have a taller band so the cap
    // never bites there. The start button has its own separate pad — untouched.
    readonly property int tileVerticalPad: 2
    readonly property int effectiveIconSize: tile.isLauncher
        ? Config.iconSize
        : Math.min(Config.windowIconSize, height - 2 * (3 + tileVerticalPad))

    // Blank lead-in inset on the first window tile so the group separator has
    // breathing room before it (user request 2026-12-25). PUSHED imperatively
    // by the bar's refreshFill scan — a binding here would feed baseWidth into
    // that very scan (binding loop, caught 2026-12-25). The tile background
    // matches the bar surface (#f6e1fa vs #f7e0fa), so the inset reads as empty
    // space; border strips and content start after it.
    property real leadInset: 0

    // Phase 8a multi-stripe mode (§7.11): delegates are positioned by the
    // bar's grid functions with uniform engine-computed widths.
    readonly property bool gridMode: taskbar !== null ? taskbar.gridMode : false

    // Content-preferred width WITHOUT the fillFreeSpace extra — reported to
    // the bar (notifyLayoutChanged) so the fill distribution can be computed
    // from base widths only (no binding loop: the extra is added at render).
    // Icon→caption gap extra (user request 2026-12-25: +30px on top of the
    // shared Config.padding, then −15px — history 30 → 15). Added to baseWidth
    // too, raw unscaled so the rendered gap is exactly that many pixels; the
    // sum stays clamped at the scaled max like the engine's own clamp. No
    // binding loop: everything read here is static config/model data, none of
    // it a refreshFill output.
    readonly property int iconCaptionGapExtra: 15
    readonly property real baseWidth:
        (tile.squareTile || tile.gridMode || tile.taskbar === null)
            ? Config.thickness
            : Math.min(tile.effectiveMaxWidth,
                        Layout.preferredWindowWidth(tile.taskbar.layoutParams,
                                                   titleProbe.implicitWidth)
                        + tile.iconCaptionGapExtra)

    // Rendered icon→caption gap extra: the bar's squeezed value while window
    // tiles are overflowing (user request 2026-12-25), full 15 otherwise. The
    // measurement above always uses the full gap so the squeeze state can
    // never feed itself through baseWidth.
    readonly property int renderGapExtra: tile.taskbar !== null
        ? tile.taskbar.captionGapExtra : tile.iconCaptionGapExtra

    // The window caption already carries the app name (KWin DisplayRole is
    // "title — app name"), so it is shown as-is; appending AppName again
    // would duplicate it. Falls back to AppName for empty captions.
    readonly property string displayText: windowTitle.length > 0 ? windowTitle : appName

    // --- sizing (Phase 8a, spec §7.11 via core/LayoutEngine.js) ---
    // Grid mode: uniform engine width per stripe column. Squares (launchers /
    // vertical / icons-only): width == thickness, icon centred, no caption.
    // Text tiles: content-preferred width + the bar's fillFreeSpace extra,
    // capped at the scaled max (long captions cap inside the engine and elide).
    width: tile.gridMode
         ? (tile.taskbar !== null ? tile.taskbar.stripeTileWidth : Config.thickness)
         : tile.squareTile
         // Launcher boxes shrink by the pushed negative lead-in so the
         // positioner stride equals iconSize + 2·pinnedTilePad: pinned icons
         // pack to their padding while window gaps keep `spacing` (user request
         // 2026-12-25). Launchers carry no bg/border, so only the stride moves.
         ? Config.thickness + tile.leadInset
         // Overflow ladder (user request 2026-12-25): extreme counts drop to
         // the engine's icon + first-character floor; squeezed counts cap the
         // content at the bar's even budget (lead-in stays outside the cap so
         // separator clearance is preserved); normal counts keep today's
         // content-hug + fill behaviour.
         : (tile.taskbar !== null && tile.taskbar.minimalTiles)
         ? Layout.minimalTileWidth(tile.taskbar.layoutParams) + tile.leadInset
         : Math.min(tile.effectiveMaxWidth,
                     tile.baseWidth + tile.leadInset
                     + (tile.taskbar !== null ? tile.taskbar.fillExtra : 0),
                     (tile.taskbar !== null && tile.taskbar.tileContentCap > 0)
                         ? tile.taskbar.tileContentCap + tile.leadInset
                         : tile.effectiveMaxWidth)
    // Tile cross-axis size comes from the bar: horizontal bars render tiles at
    // tileHeightPercent of the thickness inside a shrunk+centred ListView (user
    // request 2026-12-24 — centring lives on the view, never on the delegate,
    // because the ListView's setPosition drops delegate x/y bindings); vertical
    // bars and grid mode keep full-thickness sizing.
    height: tile.gridMode && tile.taskbar !== null ? tile.taskbar.tileCrossHeight
          : (tile.taskbar !== null ? tile.taskbar.tileCrossHeightView
                                   : Config.thickness)
    // Grid-mode placement. In ListView mode these evaluate to 0 and the view's
    // positioner takes over from there (its setPosition drops the binding).
    x: tile.gridMode && tile.taskbar !== null ? tile.taskbar.gridXFor(index) : 0
    y: tile.gridMode && tile.taskbar !== null ? tile.taskbar.gridYFor(index) : 0

    // Tile-width animation (spec §7.11, ~150 ms) — reduced-motion scaled via
    // Theme.dur (factor 0 = instant). Width only changes on content/config,
    // never during drag slides (those move x/y).
    Behavior on width {
        NumberAnimation { duration: Theme.dur(150); easing.type: Easing.OutQuad }
    }

    // True while this tile's context menu is open (the controller keeps the
    // originating tile until close()).
    readonly property bool menuOpenHere: taskbar !== null
        && taskbar.menuController !== null
        && taskbar.menuController.open
        && taskbar.menuController.tile === tile

    // Background: uniform window-tile colour from config (user request
    // 2026-12-24 — every open-window tile renders the same look regardless
    // of active state; the old active/inactive pair is inert now).
    // Sharp rectangle — no border radius. While this tile's context menu
    // is open the background is a brighter version of the tile colour
    // (user request 2026-12-23); it persists until the menu closes.
    Rectangle {
        id: bg
        anchors.fill: parent
        readonly property color baseColor: Config.windowTileColor
        color: tile.menuOpenHere ? Qt.lighter(baseColor, 1.15) : baseColor
        // Pinned launcher tiles render with no background (user request
        // 2026-12-22): icon only, straight on the desktop.
        visible: !tile.isLauncher
    }
    // Per-side window-tile borders (user request 2026-12-24; top tuned to
    // 1.5px same evening — fractional width antialiases at 1x scale). Idle:
    // left 3px #4c23c9, top 1.5px #4c23c9, bottom 3px #ffeeff, right 3px
    // #ffeeff. ACTIVE tiles invert to the opposite bevel (user request later
    // the same evening): top/left 3px #ffeeff, bottom/right 3px #4c23c9.
    // Qt Rectangle borders are uniform (one width + colour), so the edges are
    // drawn as explicit strips; left/right come last and own their corners.
    // Hidden on pinned launcher tiles. (The uniform-outline config key
    // windowTileOutlineColor is inert now, kept for easy revert.)
    Item {
        anchors.fill: parent
        visible: !tile.isLauncher
        Rectangle {   // top: idle 1.5px #4c23c9 / active 3px #ffeeff
            x: tile.leadInset; y: 0; width: parent.width - tile.leadInset
            height: tile.isActive ? 3 : 1.5
            color: tile.isActive ? "#ffeeff" : "#4c23c9"
        }
        Rectangle {   // bottom: idle 3px #ffeeff / active 3px #4c23c9
            x: tile.leadInset; y: parent.height - 3
            width: parent.width - tile.leadInset; height: 3
            color: tile.isActive ? "#4c23c9" : "#ffeeff"
        }
        Rectangle {   // left: idle 3px #4c23c9 / active 3px #ffeeff
            x: tile.leadInset; y: 0; width: 3; height: parent.height
            color: tile.isActive ? "#ffeeff" : "#4c23c9"
        }
        Rectangle {   // right: idle 3px #ffeeff / active 3px #4c23c9
            x: parent.width - 3; y: 0; width: 3; height: parent.height
            color: tile.isActive ? "#4c23c9" : "#ffeeff"
        }
    }
    // Subtle hover / pressed feedback overlay.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: leftTap.pressed ? 0.10 : (hoverHandler.hovered ? 0.05 : 0)
        // Pinned tiles use icon-whitening hover instead of a dark wash.
        visible: !tile.isLauncher
    }

    // Attention pulse (demanding attention, not yet active).
    Rectangle {
        visible: tile.demandsAttention && !tile.isActive
        anchors.fill: parent
        color: Theme.accentColor
        opacity: 0
        SequentialAnimation on opacity {
            // Reduced motion (spec §7.18): factor 0 disables the pulse.
            running: tile.demandsAttention && !tile.isActive && Theme.animationFactor > 0
            loops: Animation.Infinite
            NumberAnimation { to: 0.35; duration: Theme.dur(700); easing.type: Easing.InOutQuad }
            NumberAnimation { to: 0.05; duration: Theme.dur(700); easing.type: Easing.InOutQuad }
        }
    }

    // Icon (left, vertically centred).
    Image {
        id: icon
        // Launcher squares and vertical-bar tiles centre the icon; horizontal
        // window tiles keep it left-aligned.
        x: tile.squareTile
            ? Math.round((tile.width - tile.effectiveIconSize) / 2)
            : Config.padding + tile.leadInset
        anchors.verticalCenter: parent.verticalCenter
        width: tile.effectiveIconSize
        height: tile.effectiveIconSize
        sourceSize: Qt.size(tile.effectiveIconSize, tile.effectiveIconSize)
        // Pinned launchers keep the system-resolved app icon; every open
        // window tile uses the bundled windowbase icon (user request above).
        source: tile.isLauncher
            ? (tile.iconName ? Quickshell.iconPath(tile.iconName, "application-x-executable") : "")
            : tile.windowIconUrl
        cache: false
        visible: !tile.isStartup && !tile.iconFailed
        opacity: (tile.isMinimized && !tile.isLauncher) ? 0.55 : 1.0
        onStatusChanged: if (status === Image.Error) tile.iconFailed = true
    }

    // Pinned launcher tiles: the icon whitens on hover (user request
    // 2026-12-22). MultiEffect (QtQuick.Effects) draws a white-tinted copy of
    // the icon over it; colorization blends toward white and preserves alpha,
    // so only the icon lightens (no wash over the tile). Window tiles are
    // unaffected (MultiEffect hidden for them).
    MultiEffect {
        anchors.fill: icon
        source: icon
        visible: tile.isLauncher
        colorizationColor: "white"
        // Tuned 2026-12-22: v1 (colorization 0.5, brightness 0) too subtle;
        // v2 (0.5/0.7), v3 (0.3/0.5) and v4 (0.15/0.4) all read as too white —
        // brightness was the main culprit. v5: barely any brightness, mild tint.
        brightness: hoverHandler.hovered ? 0.07 : 0
        colorization: hoverHandler.hovered ? 0.35 : 0
        Behavior on brightness {
            NumberAnimation { duration: Theme.dur(40); easing.type: Easing.OutQuad }
        }
        Behavior on colorization {
            NumberAnimation { duration: Theme.dur(40); easing.type: Easing.OutQuad }
        }
    }

    // Letter placeholder when no icon resolves.
    Text {
        visible: !tile.isStartup && tile.iconFailed
        anchors.verticalCenter: parent.verticalCenter
        x: tile.squareTile
            ? Math.round((tile.width - tile.effectiveIconSize) / 2)
            : Config.padding + tile.leadInset
        width: tile.effectiveIconSize
        horizontalAlignment: Text.AlignHCenter
        text: (tile.appName || "?").charAt(0).toUpperCase()
        color: Theme.textColor
        opacity: 0.85
        font.family: Theme.fontFamily
        font.pointSize: Math.round(tile.effectiveIconSize * 0.5)
        font.bold: true
    }

    // Startup (app launching, no window yet): rotating-dots spinner.
    // Pure QtQuick — BusyIndicator lives in QtQuick.Controls, absent here.
    Item {
        id: busy
        visible: tile.isStartup
        anchors.centerIn: parent
        width: tile.effectiveIconSize
        height: tile.effectiveIconSize

        readonly property int dotCount: 8
        readonly property real dotSize: width * 0.16

        Repeater {
            model: busy.dotCount
            delegate: Rectangle {
                readonly property real angle: index * (2 * Math.PI / busy.dotCount)
                readonly property real ringRadius: busy.width / 2 - busy.dotSize
                x: busy.width / 2 - busy.dotSize / 2 + Math.cos(angle) * ringRadius
                y: busy.height / 2 - busy.dotSize / 2 + Math.sin(angle) * ringRadius
                width: busy.dotSize
                height: busy.dotSize
                radius: busy.dotSize / 2
                color: Theme.textColor
                opacity: (index + 1) / busy.dotCount
            }
        }

        RotationAnimator on rotation {
            from: 0
            to: 360
            duration: Theme.dur(1100)   // §7.18 reduced motion
            loops: Animation.Infinite
            // Factor 0 disables animation entirely (§7.18): keep the dot ring
            // static instead of looping a zero-duration animator forever.
            running: busy.visible && Theme.animationFactor > 0
        }
    }

    // The window caption (already contains the app name). ONE line only (user
    // request 2026-12-25 — was up to two wrapped lines): longer captions elide
    // with "…" at the tile edge. Tile widths are unaffected — they were always
    // measured with the NoWrap titleProbe below, never with this label.
    Text {
        id: label
        // Square tiles (launchers, vertical bars, icons-only mode §7.11) show
        // no caption; window tiles show model.display (stock parity).
        visible: !tile.squareTile
        anchors.verticalCenter: parent.verticalCenter
        x: Config.padding + tile.effectiveIconSize + Config.padding
           + tile.leadInset + tile.renderGapExtra
        width: Math.max(0, tile.width - x - Config.padding)
        // Overflow floor (user request 2026-12-25): at extreme counts the
        // caption collapses to its first character — no elision mark.
        text: (tile.taskbar !== null && tile.taskbar.minimalTiles
               && tile.displayText.length > 0)
            ? tile.displayText.charAt(0) : tile.displayText
        // Window captions use the reference violet (user request 2026-12-24);
        // only horizontal window tiles ever show this label.
        color: Config.windowTileTextColor
        font.family: tile.tileFontFamily
        // User request 2026-12-25: fixed 16px (was the system point size via
        // tileFontPointSize). titleProbe below mirrors this exact metric so
        // tile widths still match the rendered text.
        font.pixelSize: 16
        wrapMode: Text.NoWrap        // one line; elided at the tile edge
        // The first-character floor never elides (user request 2026-12-25);
        // squeezed/normal captions keep the right-edge "…".
        elide: (tile.taskbar !== null && tile.taskbar.minimalTiles)
            ? Text.ElideNone : Text.ElideRight
    }

    // Phase 8d (spec §7.14): badge chrome — count pill (top trailing corner)
    // + progress (bottom-edge bar, or ring around the icon in icons-only
    // mode). Declared after icon/caption so it renders on top; purely
    // decorative (no mouse handling).
    TaskBadge {
        anchors.fill: parent
        visible: tile.badge !== null
        count: tile.badge !== null ? tile.badge.count : 0
        countVisible: tile.badge !== null ? tile.badge.countVisible : false
        progress: tile.badge !== null ? tile.badge.progress : 0
        progressVisible: tile.badge !== null ? tile.badge.progressVisible : false
        // Disc/ring follow the owning tile's icon size (per-kind, above).
        hostIconSize: tile.effectiveIconSize
        // Disc anchor = icon's trailing-top corner straddle (reference image);
        // mirrored per FR-23 here, since this file owns the icon geometry.
        badgeCenterX: Config.rtl
            ? icon.x + Math.round(tile.effectiveIconSize * 0.15)
            : icon.x + tile.effectiveIconSize - Math.round(tile.effectiveIconSize * 0.15)
        badgeCenterY: icon.y + Math.round(tile.effectiveIconSize * 0.2)
        // §7.18: pressing the accessible badge activates the owning tile.
        onActivateRequested: tile.pressActivate()
    }

    // Phase 8e (spec §7.15, FR-13): speaker/mute glyph state for this tile's
    // app. stateFor() reads AudioService.streams inside the call, so the
    // binding re-evaluates on every stream change (same dependency pattern as
    // the badge record above). Gated by Config.showAudioIndicator; launcher
    // tiles have no streams to show.
    readonly property var audioState: (Config.showAudioIndicator && !tile.isLauncher)
        ? AudioService.stateFor(model.AppId, model.AppPid, tile.appName) : null

    // --- Accessibility (spec §7.18) ---
    // Name follows the spec formula: app name, window count and state
    // ("Firefox, 3 windows, playing audio, needs attention"). The window
    // caption and lifecycle state go into the description channel, which
    // screen readers announce after the name.
    readonly property string a11yName: {
        const parts = [tile.appName !== "" ? tile.appName : tile.displayText]
        if (tile.windowCount > 1) parts.push(tile.windowCount + " windows")
        if (tile.audioState === "playing") parts.push("playing audio")
        else if (tile.audioState === "muted") parts.push("audio muted")
        if (tile.demandsAttention) parts.push("needs attention")
        return parts.join(", ")
    }
    readonly property string a11yDescription: {
        const parts = []
        if (tile.isLauncher) parts.push("pinned launcher")
        else if (tile.isStartup) parts.push("starting")
        else {
            if (tile.windowTitle !== "" && tile.windowTitle !== tile.appName)
                parts.push(tile.windowTitle)
            if (tile.isActive) parts.push("active window")
            if (tile.isMinimized) parts.push("minimized")
        }
        return parts.join(", ")
    }

    // Press action = exactly the left-click path (§7.18: same effect as a
    // mouse click). Shared with leftTap so AT and pointer never diverge.
    function pressActivate() {
        Actions.leftClick(index, model,
                          tile.taskbar ? tile.taskbar.tasksModel : undefined, tile)
    }

    Accessible.role: Accessible.Button
    Accessible.name: tile.a11yName
    Accessible.description: tile.a11yDescription
    Accessible.onPressAction: tile.pressActivate()

    // Phase 8e glyph chrome (TaskBadge below occupies the top-trailing corner;
    // this sits bottom-trailing, mirrored per FR-23 for RTL). Child tap
    // handler wins over the tile's left-click inside the small hit area.
    AudioGlyph {
        visible: tile.audioState !== null && !tile.isStartup
        state: tile.audioState !== null ? tile.audioState : ""
        interactive: true
        appId: model.AppId || ""
        appPid: model.AppPid || 0
        appName: tile.appName
        y: tile.height - height - 2
        x: Config.rtl ? 2 : tile.width - width - 2
    }

    // Off-screen measurement probe (NoWrap → implicitWidth = one-line width).
    // Drives baseWidth (tile sizing) via the layout engine. Measures the
    // displayText so empty window titles fall back to the app name correctly.
    // It must not feed back into the label.
    Text {
        id: titleProbe
        x: -10000
        y: -10000
        text: tile.displayText
        font.family: tile.tileFontFamily
        // Mirrors the label's metric exactly (16px, user request 2026-12-25) —
        // if these diverge, tile widths stop matching the rendered text.
        font.pixelSize: 16
        wrapMode: Text.NoWrap
    }

    HoverHandler {
        id: hoverHandler
        // Phase 4: feed the per-screen preview controller (spec §7.4).
        // Qt 6.11 HoverHandler exposes `hovered` only (no containsMouse).
        onHoveredChanged: {
            const ctrl = tile.taskbar ? tile.taskbar.previewController : null
            if (ctrl === null) return
            if (hovered) ctrl.tileEnter(tile)
            else ctrl.tileExit(tile)
        }
    }

    TapHandler {
        id: leftTap
        acceptedButtons: Qt.LeftButton
        // Phase 8b: `tile` lets the group-action dispatch anchor preview /
        // textList popups (cycle + presentWindows need only the model).
        onTapped: tile.pressActivate()
    }
    TapHandler {
        acceptedButtons: Qt.MiddleButton
        onTapped: Actions.middleClick(index, model,
                                      tile.taskbar ? tile.taskbar.tasksModel : undefined)
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        // Phase 6 (spec §7.6): right-click opens the context menu (stock
        // Task.qml: right-button -> showContextMenu). The Phase 3 pin
        // stopgap is superseded by the menu's Pin/Unpin item.
        onTapped: {
            const bar = tile.taskbar
            if (bar === null || bar.menuController === null) return
            // Stock: hideImmediately() before showing the menu. This also
            // cancels any pending open from the hover buffer
            // (previewWindowDelayMs): hide() stops the open timer and clears
            // pendingTile, so the preview can never pop up afterwards while
            // the pointer stays on this tile (user request, 2026-12-23).
            if (bar.previewController !== null) bar.previewController.hide()
            bar.menuController.openFor(tile)
        }
    }

    // --- Drag & drop (Phase 3b; spec §7.12; stock Task.qml DragHandler) ---
    // `taskbar` is injected by Taskbar's delegate (stock Task.qml receives
    // tasksRoot the same way). rowIndex tracks the delegate's live view row
    // so move() targets stay correct while the list reorders mid-drag.
    property Item taskbar: null
    readonly property int rowIndex: index
    readonly property var taskModel: model
    property alias iconItem: icon
    readonly property bool dragActive: dragHandler.active

    // §7.12 cursor hint (forbidden cursor when drag is disabled): NOT
    // IMPLEMENTED — no CursorHandler type ships with this Qt 6.11.3 build
    // (verified: "is not a type" as child, "Non-existent attached object" as
    // attached property, absent from every qtdeclarative qmldir). The drag
    // gate itself still works silently; deviation documented in REPORT.md.

    DragHandler {
        id: dragHandler
        grabPermissions: PointerHandler.CanTakeOverFromHandlersOfDifferentType
        // Reorder only in manual sort mode (spec §7.12); startup tiles have
        // no window to reorder meaningfully.
        enabled: tile.taskbar !== null && Config.sortMode === "manual" && !tile.isStartup
        onActiveChanged: {
            if (active) {
                tile.taskbar.beginDrag(tile)
            } else {
                tile.taskbar.endDrag(tile)
            }
        }
    }

    // Defensive cleanup: a tile can be destroyed mid-drag (window closed,
    // model reset). Drop stale references so live-move/drop tracking can
    // never read a dead object.
    Component.onDestruction: {
        if (tile.taskbar) {
            if (tile.taskbar.dragSource === tile) {
                tile.taskbar.dragSource = null
                tile.taskbar.dragMovedLauncher = false
            }
            if (tile.taskbar.hoveredItem === tile) tile.taskbar.hoveredItem = null
            // Phase 4: never leave the popup pointing at a dead tile.
            const ctrl = tile.taskbar.previewController
            if (ctrl !== null && ctrl.activeTile === tile) ctrl.hide()
            // Phase 6: never leave the context menu pointing at a dead tile.
            const mc = tile.taskbar.menuController
            if (mc !== null && mc.open && mc.tile === tile) mc.close()
            // Overflow squeeze parity (user request 2026-12-25): re-notify the
            // bar so it rescans with the post-removal child list — the
            // count-changed rescan can observe stale ListView children, which
            // left cap/minimal stuck after a bulk close.
            tile.taskbar.notifyLayoutChanged()
        }
    }

    // --- Delegate geometry publication (Phase 7; spec §7.8) ---
    // Publishes this tile's position to KWin so minimize/restore animations
    // target it. WaylandTasksModel reads the delegate item's position on the
    // panel's live surface (the QRect argument is ignored — verified in
    // plasma-workspace 6.6 source). Debounced 50 ms (kdockw parity) because
    // layout settles after model changes; the model rejects launcher and
    // startup rows, so those are skipped here.
    Timer {
        id: geometryTimer
        interval: 50
        repeat: false
        onTriggered: {
            if (tile.taskbar === null || tile.isLauncher || tile.isStartup) return
            TaskService.publishDelegateGeometry(tile.taskbar.tasksModel,
                                                tile.rowIndex, tile)
        }
    }
    onXChanged: geometryTimer.restart()
    onYChanged: geometryTimer.restart()
    onWidthChanged: geometryTimer.restart()
    onHeightChanged: geometryTimer.restart()

    // Phase 8a: tell the bar this tile's content-preferred width changed (or
    // that a new delegate arrived) so the fillFreeSpace distribution updates.
    onBaseWidthChanged: {
        if (tile.taskbar !== null) tile.taskbar.notifyLayoutChanged()
    }
    Component.onCompleted: {
        geometryTimer.restart()
        if (tile.taskbar !== null) tile.taskbar.notifyLayoutChanged()
    }

    // §7.18 focus ring: 2px accent border while this tile is the keyboard-
    // selected row (theme focus colour = accentColor). Inset overlay via
    // anchors.fill + border — zero layout shift, any orientation.
    Rectangle {
        visible: FocusService.active && FocusService.focusedRow === tile.rowIndex
        anchors.fill: parent
        color: "transparent"
        border.width: 2
        border.color: Theme.accentColor
        z: 30
    }
}
