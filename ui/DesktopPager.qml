import QtQuick
import qs.core
import qs.services

// Virtual-desktop pager (Phase 7; spec §7.7 stretch "optional pager"): a
// compact run of numbered buttons at the bar's trailing end. The current
// desktop is highlighted with the accent colour; clicking a button switches
// via DesktopService.switchTo (KWinBridge D-Bus path, verified Phase 5).
//
// Divergence from a stock pager: numbered buttons, not desktop thumbnails.
// Thumbnails would need a screencast per desktop (PreviewCard's PipeWire
// path is per-window); numbers are the honest minimal pager. Hidden
// entirely when there is only one desktop (Taskbar gates visibility).
Row {
    id: pager
    spacing: 2

    // Buttons scale with the bar thickness but stay tappable.
    readonly property int btnSize: Math.max(20, Math.round(Config.thickness * 0.55))

    Repeater {
        model: DesktopService.count

        delegate: Rectangle {
            readonly property var ids: DesktopService.desktopIds
            readonly property string deskId:
                (ids !== undefined && ids !== null && index < ids.length)
                    ? String(ids[index]) : ""
            readonly property bool isCurrent:
                deskId.length > 0 && deskId === DesktopService.currentDesktop

            width: pager.btnSize
            height: pager.btnSize
            radius: 4
            color: isCurrent ? Theme.accentColor
                 : mouseArea.containsMouse ? Qt.lighter(Theme.backgroundColor, 1.25)
                 : Qt.darker(Theme.backgroundColor, 1.15)
            border.color: Qt.rgba(Theme.textColor.r, Theme.textColor.g,
                                  Theme.textColor.b, 0.25)
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: index + 1
                color: parent.isCurrent ? Theme.backgroundColor : Theme.textColor
                font.family: Theme.fontFamily
                font.pointSize: Math.max(8, Math.round(pager.btnSize * 0.4))
                font.bold: parent.isCurrent
            }

            MouseArea {
                id: mouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: DesktopService.switchTo(deskId)
            }
        }
    }
}