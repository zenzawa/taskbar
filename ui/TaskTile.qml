import QtQuick
import Quickshell
import qs.core
import qs.services

// One task tile: icon, indicator, and window state (active / minimized /
// attention / startup). ListView delegate — receives implicit `model`
// (task roles) and `index`.
Item {
    id: tile

    readonly property int tileSide: Config.iconSize + 2 * Config.padding
    width: tileSide
    height: Math.min(tileSide, Config.thickness - 4)

    // --- window state (role names on the delegate model) ---
    readonly property bool isGroupParent: !!model.IsGroupParent
    readonly property bool isActive: !!model.IsActive
    readonly property bool isMinimized: !!model.IsMinimized
    readonly property bool isStartup: !!model.IsStartup
    readonly property bool isLauncher: !!model.IsLauncher
    readonly property bool demandsAttention: !!model.IsDemandingAttention
    readonly property int windowCount: model.WinIdList ? model.WinIdList.length : 0

    readonly property string appName: model.AppName || AppInfo.nameFor(model.AppId)
    readonly property string iconName: AppInfo.iconFor(model.AppId)
    property bool iconFailed: false

    // Background: active tint, else hover/pressed.
    Rectangle {
        id: bg
        anchors.fill: parent
        radius: 6
        color: tile.isActive
            ? Qt.rgba(Theme.accentColor.r, Theme.accentColor.g, Theme.accentColor.b, 0.22)
            : (hoverHandler.hovered || leftTap.pressed) ? Theme.hoverColor : "transparent"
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

    Image {
        id: icon
        anchors.centerIn: parent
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
        anchors.centerIn: parent
        text: (tile.appName || "?").charAt(0).toUpperCase()
        color: Theme.textColor
        opacity: 0.85
        font.family: Theme.fontFamily
        font.pointSize: Math.round(Config.iconSize * 0.5)
        font.bold: true
    }

    // Startup (app launching, no window yet): rotating-dots spinner.
    // Pure QtQuick — BusyIndicator lives in QtQuick.Controls, which this
    // runtime does not ship (verified: 0 hits in QtQuick typeinfo).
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
