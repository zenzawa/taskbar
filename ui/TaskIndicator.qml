import QtQuick
import qs.core

// §7.2 task indicator: how many windows sit on this task.
// 0 -> nothing; 1 -> short line; 2-3 -> that many dots; 4+ -> one capped bar.
// Active task: accent colour and slightly larger. Anchored to the bar edge
// (bottom for a bottom-anchored taskbar).
Item {
    id: root

    property int windowCount: 0
    property bool active: false

    visible: windowCount > 0

    readonly property int segW: active ? 7 : 6
    readonly property int segH: active ? 5 : 4

    width: windowCount >= 4 ? (active ? 18 : 16)
         : windowCount === 1 ? (active ? 9 : 8)
         : windowCount * segW + (windowCount - 1) * 2
    height: segH

    // 2-3 dots, centred.
    Repeater {
        model: (root.windowCount >= 2 && root.windowCount <= 3) ? root.windowCount : 0
        delegate: Rectangle {
            width: root.segW
            height: root.segH
            radius: height / 2
            color: root.active ? Theme.accentColor : Theme.textColor
            opacity: root.active ? 1.0 : 0.65
            x: root.width / 2 - (root.windowCount * root.segW + (root.windowCount - 1) * 2) / 2
               + index * (root.segW + 2)
            y: 0
        }
    }

    // 1 -> short line, 4+ -> capped bar; centred.
    Rectangle {
        visible: root.windowCount === 1 || root.windowCount >= 4
        width: root.windowCount === 1 ? (root.active ? 9 : 8) : (root.active ? 18 : 16)
        height: root.segH
        radius: root.windowCount === 1 ? height / 2 : 1
        color: root.active ? Theme.accentColor : Theme.textColor
        opacity: root.active ? 1.0 : 0.65
        anchors.centerIn: parent
    }
}
