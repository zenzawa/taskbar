import QtQuick
import Quickshell
import org.kde.pipewire as PipeWire
import org.kde.taskmanager as TaskManager
import qs.core
import qs.services

// One preview card per window of the active tile (spec §7.4, ADR-2).
// Stock parity with plasma-desktop ToolTipInstance.qml /
// ToolTipWindowMouseArea.qml (Plasma/6.6, vendored in kde-ref/applet):
//   - title: KWin DisplayRole is "title — app name"; strip the suffix,
//     keep the "<n>" group counter, hide when equal to the app name.
//   - thumbnail: ScreencastingRequest (uuid = raw winId variant) ->
//     PipeWireSourceItem; app icon while nodeId is 0, the window is
//     minimized, or no stream is ready. Note: spec §5.1's "only
//     TaskService imports org.kde.taskmanager" covers the task-list
//     model; ADR-2 explicitly sanctions ScreencastingRequest here.
//   - left click activates and closes the popup; middle click closes
//     only that window (popup stays, content updates live).
Item {
    id: card

    required property var controller
    required property int winIndex
    required property var winId

    readonly property var tile: controller.activeTile
    // Group children are not individually queried yet (v1): the tile-level
    // minimize state applies to every card. Grouping is off in the user
    // config, so single-window tasks are exact.
    readonly property bool isMinimized: tile !== null ? tile.isMinimized : false

    readonly property int cardPadding: 8
    readonly property int headerHeight: 48
    readonly property int thumbAreaHeight: 160

    width: 320
    height: cardCol.implicitHeight

    // --- title handling (stock ToolTipInstance.title parity) ---
    readonly property string rawTitle: tile !== null ? tile.windowTitle : ""
    readonly property string cardTitle: {
        if (rawTitle === "") return ""
        if (!rawTitle.match(/\s+(—|-|–)/)) return rawTitle
        let text = (rawTitle.match(/.*(?=\s+(—|-|–))/) || [""])[0]
        text += (rawTitle.match(/<\d+>/) || [""]).pop()
        return text === "" ? "—" : text
    }

    // --- thumbnail pipeline ---
    TaskManager.ScreencastingRequest {
        id: cast
        // Pass the winId raw (stock parity: QString conversion of the
        // QVariant is exact). Empty uuid while the popup is hidden so no
        // stream is ever requested (spec exit criterion).
        uuid: controller.popupVisible ? card.winId : ""
        onNodeIdChanged: Log.log("preview", "card " + card.winIndex
                                 + " nodeId -> " + cast.nodeId)
    }

    PipeWire.PipeWireSourceItem {
        id: video
        nodeId: cast.nodeId
        anchors.centerIn: parent
        visible: cast.nodeId > 0 && video.ready && !card.isMinimized
                 && controller.popupVisible
        // Aspect-fit inside the thumbnail area from the live stream size;
        // width/height 0 until the stream reports a size (icon shows).
        readonly property real maxW: card.width - 2 * card.cardPadding
        readonly property real maxH: card.thumbAreaHeight
        width: video.streamSize.width > 0
            ? Math.round(video.streamSize.width
                * Math.min(maxW / video.streamSize.width, maxH / video.streamSize.height))
            : 0
        height: video.streamSize.height > 0
            ? Math.round(video.streamSize.height
                * Math.min(maxW / video.streamSize.width, maxH / video.streamSize.height))
            : 0
    }

    // --- content ---
    Column {
        id: cardCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 4

        // Header: app icon + app name + window title
        Row {
            spacing: 8
            Image {
                width: 24
                height: 24
                anchors.verticalCenter: parent.verticalCenter
                sourceSize.width: 48
                sourceSize.height: 48
                source: card.tile !== null
                    ? Quickshell.iconPath(card.tile.iconName, "application-x-executable")
                    : ""
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
            Column {
                width: card.width - 24 - 8 - 2 * card.cardPadding - 28  // - close button zone
                spacing: 0
                Text {
                    width: parent.width
                    text: card.tile !== null ? card.tile.appName : ""
                    color: Theme.tooltipText
                    font.family: Theme.fontFamily
                    font.pointSize: Theme.fontPointSize
                    font.bold: true
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    visible: card.cardTitle !== "" && card.cardTitle !== card.tile.appName
                    text: card.cardTitle
                    color: Theme.tooltipText
                    opacity: 0.75
                    font.family: Theme.fontFamily
                    font.pointSize: Theme.fontPointSize - 1
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
            }
        }

        // Thumbnail area: video, or app icon fallback centred
        Item {
            width: card.width
            height: card.thumbAreaHeight
            Image {
                anchors.centerIn: parent
                visible: !video.visible
                width: 96
                height: 96
                sourceSize.width: 192
                sourceSize.height: 192
                source: card.tile !== null
                    ? Quickshell.iconPath(card.tile.iconName, "application-x-executable")
                    : ""
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
        }
    }

    // Close button: top-right, only on card hover (spec §7.4; stock keeps
    // it always visible — deliberate deviation).
    Item {
        id: closeButton
        width: 24
        height: 24
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: card.cardPadding
        anchors.topMargin: card.cardPadding
        visible: cardMouse.containsMouse
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 100 } }
        Text {
            anchors.centerIn: parent
            text: "✕"
            color: Theme.tooltipText
            opacity: 0.7
            font.pixelSize: 13
        }
        MouseArea {
            anchors.fill: parent
            onClicked: {
                TaskService.close(card.windowIndex())
                Log.log("preview", "close button: window " + card.winIndex)
            }
        }
    }

    // Interactions (stock ToolTipWindowMouseArea parity)
    MouseArea {
        id: cardMouse
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        hoverEnabled: true
        onClicked: (mouse) => {
            if (mouse.button === Qt.LeftButton) {
                TaskService.activate(card.windowIndex())
                controller.hide()
                Log.log("preview", "activate window " + card.winIndex)
            } else if (mouse.button === Qt.MiddleButton) {
                TaskService.close(card.windowIndex())
                Log.log("preview", "middle-click close window " + card.winIndex)
            }
        }
    }

    function windowIndex() {
        // Group parent: child index; plain task: the row itself
        // (stock single tooltip uses makeModelIndex(row, -1)).
        return card.tile.isGroupParent
            ? TaskService.tasksModel.makeModelIndex(card.tile.rowIndex, card.winIndex)
            : TaskService.tasksModel.makeModelIndex(card.tile.rowIndex)
    }
}