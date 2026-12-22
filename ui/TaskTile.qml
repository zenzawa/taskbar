import QtQuick
import Quickshell
import qs.core
import qs.services

// One task tile: a sharp rectangle (no radius, no gap between tiles) showing
// the app icon plus one text line formatted "window title - app name".
// The text wraps inside the tile; when the window title alone exceeds the
// available text column the title is truncated with an ellipsis and the app
// name is dropped entirely. Grouping is disabled (Config.groupApplications=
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
    readonly property bool demandsAttention: !!model.IsDemandingAttention

    // --- text content ---
    readonly property string appName: model.AppName || AppInfo.nameFor(model.AppId)
    readonly property string windowTitle: model.display || ""
    readonly property string iconName: AppInfo.iconFor(model.AppId)
    property bool iconFailed: false

    // --- text layout ---
    // Font shared by the label and the measurement probes below.
    // 10pt per user request 2026-12-22 (+2 then -1 over the initial 9pt).
    readonly property string tileFontFamily: Theme.fontFamily
    readonly property int tileFontPointSize: Math.max(8, Theme.fontPointSize)

    // Tile width scale: +30% then -10% per user requests 2026-12-22 (1.3 *
    // 0.9 = 1.17). The scale feeds both the tile width and the truncation
    // threshold so they stay consistent.
    readonly property real tileWidthScale: 1.17
    readonly property real effectiveMaxWidth: Config.maxTileWidth * tileWidthScale

    // Text column available when the tile is at its (scaled) maximum width.
    readonly property real maxTextColumn:
        effectiveMaxWidth - Config.iconSize - 3 * Config.padding

    // True when the window title alone needs MORE than two lines at max width:
    // then the title is shown alone (elided with "…" across two lines) and the
    // app name is skipped. Titles that fit in two lines wrap normally.
    readonly property bool titleTooLong:
        titleProbe.implicitWidth > 2 * maxTextColumn

    // "Title - AppName"; guards empty title/app (startup tiles, unprimed AppInfo).
    readonly property string displayText: titleTooLong ? windowTitle
        : (windowTitle.length > 0 && appName.length > 0)
            ? windowTitle + " - " + appName
            : (windowTitle.length > 0 ? windowTitle : appName)

    // --- sizing: rectangle wide enough for icon + one text line ---
    // When the title is too long the tile sits at max width and the title
    // elides; otherwise the tile hugs the combined text, clamped to the config.
    width: Math.round(titleTooLong
        ? effectiveMaxWidth
        : Math.min(effectiveMaxWidth,
              Math.max(Config.minTileWidth,
                       (Config.iconSize + 3 * Config.padding
                        + combinedProbe.implicitWidth) * tileWidthScale)))
    // Full taskbar height — no top/bottom inset (user request 2026-12-22).
    height: Config.thickness

    // Background: active / inactive colours from config (user-set).
    // Sharp rectangle — no border radius.
    Rectangle {
        id: bg
        anchors.fill: parent
        color: tile.isActive ? Config.activeTileColor : Config.inactiveTileColor
    }
    // Top border (2px → 4px → 3px per user requests 2026-12-22): a darker
    // shade of the tile's own background so it reads on both tile colours.
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 3
        color: Qt.darker(tile.isActive ? Config.activeTileColor
                                       : Config.inactiveTileColor, 1.35)
    }
    // Subtle hover / pressed feedback overlay.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: leftTap.pressed ? 0.10 : (hoverHandler.hovered ? 0.05 : 0)
    }

    // Attention pulse (demanding attention, not yet active).
    Rectangle {
        visible: tile.demandsAttention && !tile.isActive
        anchors.fill: parent
        color: Theme.accentColor
        opacity: 0
        SequentialAnimation on opacity {
            running: tile.demandsAttention && !tile.isActive
            loops: Animation.Infinite
            NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutQuad }
            NumberAnimation { to: 0.05; duration: 700; easing.type: Easing.InOutQuad }
        }
    }

    // Icon (left, vertically centred).
    Image {
        id: icon
        x: Config.padding
        anchors.verticalCenter: parent.verticalCenter
        width: Config.iconSize
        height: Config.iconSize
        sourceSize: Qt.size(Config.iconSize, Config.iconSize)
        source: tile.iconName ? Quickshell.iconPath(tile.iconName, "application-x-executable") : ""
        cache: false
        visible: !tile.isStartup && !tile.iconFailed
        opacity: (tile.isMinimized && !tile.isLauncher) ? 0.55 : 1.0
        onStatusChanged: if (status === Image.Error) tile.iconFailed = true
    }

    // Letter placeholder when no icon resolves.
    Text {
        visible: !tile.isStartup && tile.iconFailed
        anchors.verticalCenter: parent.verticalCenter
        x: Config.padding
        width: Config.iconSize
        horizontalAlignment: Text.AlignHCenter
        text: (tile.appName || "?").charAt(0).toUpperCase()
        color: Theme.textColor
        opacity: 0.85
        font.family: Theme.fontFamily
        font.pointSize: Math.round(Config.iconSize * 0.5)
        font.bold: true
    }

    // Startup (app launching, no window yet): rotating-dots spinner.
    // Pure QtQuick — BusyIndicator lives in QtQuick.Controls, absent here.
    Item {
        id: busy
        visible: tile.isStartup
        anchors.centerIn: parent
        width: Config.iconSize
        height: Config.iconSize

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
            duration: 1100
            loops: Animation.Infinite
            running: busy.visible
        }
    }

    // The text: "window title - app name".
    // Wraps inside the tile, two lines maximum; when the title alone exceeds
    // two lines of space it is shown alone and elided with "…" (ElideRight
    // works with wrapped text once maximumLineCount is set — Qt docs).
    Text {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        x: Config.padding + Config.iconSize + Config.padding
        width: Math.max(0, tile.width - x - Config.padding)
        text: tile.displayText
        color: Theme.textColor
        font.family: tile.tileFontFamily
        font.pointSize: tile.tileFontPointSize
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        elide: Text.ElideRight
        maximumLineCount: 2          // two lines max per user request
    }

    // Off-screen measurement probes (NoWrap → implicitWidth = one-line width).
    // titleProbe drives the titleTooLong decision; combinedProbe drives the
    // tile width when the title fits. Neither may feed back into the label.
    Text {
        id: titleProbe
        x: -10000
        y: -10000
        text: tile.windowTitle
        font.family: tile.tileFontFamily
        font.pointSize: tile.tileFontPointSize
        wrapMode: Text.NoWrap
    }
    Text {
        id: combinedProbe
        x: -10000
        y: -10000
        text: tile.displayText
        font.family: tile.tileFontFamily
        font.pointSize: tile.tileFontPointSize
        wrapMode: Text.NoWrap
    }

    HoverHandler { id: hoverHandler }

    TapHandler {
        id: leftTap
        acceptedButtons: Qt.LeftButton
        onTapped: Actions.leftClick(index, model)
    }
    TapHandler {
        acceptedButtons: Qt.MiddleButton
        onTapped: Actions.middleClick(index, model)
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: Log.log("tile", "right-click -> context menu (Phase 6)")
    }
}