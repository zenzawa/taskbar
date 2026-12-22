import QtQuick
import Quickshell
import qs.core
import qs.services

// One task tile: a rectangle showing the app icon, the app name and the
// window title, plus window state (active / minimized / attention / startup).
// Grouping is disabled (Config.groupApplications=false), so every window is
// its own tile. ListView delegate — receives implicit `model` (task roles)
// and `index`. Role sources verified 2026-12-22: window caption = model.display
// (DisplayRole), app name = model.AppName, app id = model.AppId.
Item {
    id: tile

    // --- window state (role names on the delegate model) ---
    readonly property bool isActive: !!model.IsActive
    readonly property bool isMinimized: !!model.IsMinimized
    readonly property bool isStartup: !!model.IsStartup
    readonly property bool isLauncher: !!model.IsLauncher
    readonly property bool demandsAttention: !!model.IsDemandingAttention
    readonly property int windowCount: model.WinIdList ? model.WinIdList.length : 1

    // --- text content ---
    readonly property string appName: model.AppName || AppInfo.nameFor(model.AppId)
    readonly property string windowTitle: model.display || ""
    readonly property string iconName: AppInfo.iconFor(model.AppId)
    property bool iconFailed: false

    // --- sizing: rectangle wide enough for icon + both text lines ---
    readonly property real textNaturalWidth:
        Math.max(appNameText.implicitWidth, titleText.implicitWidth)
    readonly property real contentWidth:
        Config.iconSize + 3 * Config.padding + textNaturalWidth
    width: Math.round(Math.min(Config.maxTileWidth,
                               Math.max(Config.minTileWidth, contentWidth)))
    height: Config.thickness - 4

    // Background: active / inactive colours from config (spec FR: user-set).
    Rectangle {
        id: bg
        anchors.fill: parent
        radius: 6
        color: tile.isActive ? Config.activeTileColor : Config.inactiveTileColor
    }
    // Subtle hover / pressed feedback overlay.
    Rectangle {
        anchors.fill: parent
        radius: 6
        color: "black"
        opacity: leftTap.pressed ? 0.10 : (hoverHandler.hovered ? 0.05 : 0)
    }

    // Attention pulse (demanding attention, not yet active).
    Rectangle {
        visible: tile.demandsAttention && !tile.isActive
        anchors.fill: parent
        radius: 6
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

    // Text column: app name (top, bold) + window title (below, elided).
    Column {
        id: textCol
        anchors.verticalCenter: parent.verticalCenter
        x: Config.padding + Config.iconSize + Config.padding
        width: Math.max(0, tile.width - x - Config.padding)
        spacing: 1

        Text {
            id: appNameText
            width: parent.width
            text: tile.appName
            color: Theme.textColor
            font.family: Theme.fontFamily
            font.pointSize: Math.max(8, Theme.fontPointSize - 1)
            font.bold: true
            elide: Text.ElideRight   // Qt 6.11 renamed Text.elideMode -> elide
        }
        Text {
            id: titleText
            width: parent.width
            text: tile.windowTitle
            color: Theme.textColor
            opacity: 0.75
            font.family: Theme.fontFamily
            font.pointSize: Math.max(7, Theme.fontPointSize - 2)
            elide: Text.ElideRight
        }
    }

    TaskIndicator {
        windowCount: tile.windowCount
        active: tile.isActive
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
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