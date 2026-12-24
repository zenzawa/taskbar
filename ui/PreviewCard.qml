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
//     PipeWireSourceItem. (The app-icon fallback was removed per user
//     request 2026-12-23.) Note: spec §5.1's "only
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
    // Phase 8e (spec §7.15): audio glyph state for the card's app, same
    // source as TaskTile's; re-evaluates via AudioService.streams reads.
    readonly property var audioState: (Config.showAudioIndicator && card.tile !== null)
        ? AudioService.stateFor(card.tile.taskModel.AppId, card.tile.taskModel.AppPid,
                                card.tile.appName) : null
    // Group children are not individually queried yet (v1): the tile-level
    // minimize state applies to every card. Grouping is off in the user
    // config, so single-window tasks are exact.
    readonly property bool isMinimized: tile !== null ? tile.isMinimized : false

    readonly property int cardPadding: 8
    readonly property int headerHeight: 48
    readonly property int thumbAreaHeight: 160

    // 80% of the previous 320 px width (user request 2026-12-23); the
    // popup window resizes itself to the row.
    width: 256
    height: cardCol.implicitHeight

    // Regression sentinel: the winId must arrive non-empty (a failed
    // Repeater context injection would silently starve the screencast).
    Component.onCompleted: Log.log("preview", "card " + card.winIndex
                             + " created, winId: " + JSON.stringify(card.winId))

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

    // --- content ---
    Column {
        id: cardCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 4

        // Header: app name + window title, with the Phase 8e audio glyph
        // (spec §7.15: same glyph on that window's preview card, click to
        // mute). The app icon was removed and the title un-bolded per user
        // request 2026-12-23; fonts are +1pt.
        Row {
            width: card.width - 2 * card.cardPadding - 28  // - close button zone
            spacing: 6

            AudioGlyph {
                id: headerGlyph
                anchors.verticalCenter: parent.verticalCenter
                visible: card.audioState !== null
                state: card.audioState !== null ? card.audioState : ""
                interactive: true
                appId: card.tile !== null ? String(card.tile.taskModel.AppId || "") : ""
                appPid: card.tile !== null ? (card.tile.taskModel.AppPid || 0) : 0
                appName: card.tile !== null ? card.tile.appName : ""
            }

            Column {
                width: headerGlyph.visible ? parent.width - headerGlyph.width - 6 : parent.width
                spacing: 0
                Text {
                    width: parent.width
                    text: card.tile !== null ? card.tile.appName : ""
                    color: Theme.tooltipText
                    font.family: Theme.fontFamily
                    font.pointSize: Theme.fontPointSize + 1
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    visible: card.cardTitle !== "" && card.cardTitle !== card.tile.appName
                    text: card.cardTitle
                    color: Theme.tooltipText
                    opacity: 0.75
                    font.family: Theme.fontFamily
                    font.pointSize: Theme.fontPointSize
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
            }
        }

        // Thumbnail area — stock PipeWireThumbnail pattern: the source item
        // is present and visible from node assignment on. NEVER bind the
        // source item's visibility to `ready`: invisibility pauses the
        // PipeWire stream, so the first frame never arrives (Phase 0
        // deadlock, REPORT.md §3 / archive/phase0-spike.qml rev. 5). The
        // fixed height keeps the popup size stable while the first frame
        // arrives. (The app-icon fallback overlay was removed per user
        // request 2026-12-23 — the area is simply empty until the stream
        // is up.)
        Item {
            id: thumbArea
            width: card.width
            height: card.thumbAreaHeight

            PipeWire.PipeWireSourceItem {
                id: video
                anchors.centerIn: parent
                nodeId: cast.nodeId
                // Visible from node assignment (popup open, not minimized) —
                // deliberately no `ready` in this binding, see above.
                visible: cast.nodeId > 0 && !card.isMinimized
                         && controller.popupVisible
                // Aspect-fit inside the area from the live stream size; full
                // area box until the first size report (never 0-sized — a
                // 0-sized item cannot render frames either).
                readonly property real maxW: card.width - 2 * card.cardPadding
                readonly property real maxH: card.thumbAreaHeight
                width: video.streamSize.width > 0
                    ? Math.round(video.streamSize.width
                        * Math.min(maxW / video.streamSize.width, maxH / video.streamSize.height))
                    : maxW
                height: video.streamSize.height > 0
                    ? Math.round(video.streamSize.height
                        * Math.min(maxW / video.streamSize.width, maxH / video.streamSize.height))
                    : maxW
                onStateChanged: Log.log("preview", "card " + card.winIndex
                                  + " video state -> " + stateName(video.state)
                                  + " size " + video.streamSize.width
                                  + "x" + video.streamSize.height)
                onReadyChanged: Log.log("preview", "card " + card.winIndex
                                 + " video ready -> " + video.ready
                                 + " state " + stateName(video.state))
            }

        }
    }

    // Close button: top-right, only on card hover (spec §7.4; stock keeps
    // it always visible — deliberate deviation). Hover cue (user request
    // 2026-12-23): rounded highlight + brighter ✕ + pointing-hand cursor,
    // driven by card.closeHovered, which cardMouse tracks geometrically
    // (Qt delivers hover position changes only to the topmost hover-enabled
    // area — SO #40552959 — so a separate MouseArea here would not help).
    Item {
        id: closeButton
        width: 28
        height: 28
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: card.cardPadding
        anchors.topMargin: card.cardPadding
        visible: cardMouse.containsMouse
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(50) } }  // §7.18 reduced motion
        Text {
            anchors.centerIn: parent
            text: "✕"
            color: Theme.tooltipText
            opacity: card.closeHovered ? 1.0 : 0.7
            Behavior on opacity { NumberAnimation { duration: Theme.dur(60) } }  // §7.18 reduced motion
            font.pixelSize: 18
        }
    }

    // Interactions (stock ToolTipWindowMouseArea parity). cardMouse is the
    // card's single hover area: it tracks the cursor position to drive the
    // ✕ hover cue, and forwards ✕ clicks geometrically (the old separate
    // close-button MouseArea sat below this one and never received clicks).
    MouseArea {
        id: cardMouse
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        hoverEnabled: true

        // entered()/exited() carry NO mouse argument (reading .x off it is a
        // TypeError); the first onPositionChanged supplies coordinates.
        onEntered: card.closeHovered = false
        onPositionChanged: (mouse) => card.closeHovered = card.isOverClose(mouse.x, mouse.y)
        onExited: card.closeHovered = false

        onClicked: (mouse) => {
            if (mouse.button === Qt.LeftButton && card.closeHovered) {
                TaskService.close(card.windowIndex())
                Log.log("preview", "close button: window " + card.winIndex)
                return
            }
            if (mouse.button === Qt.LeftButton) {
                card.activateAndClose()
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

    function stateName(s) {
        // PipeWire.PipeWireSourceItem.StreamState scoped enum
        // { Error, Unconnected, Connecting, Paused, Streaming }.
        var names = ["Error", "Unconnected", "Connecting", "Paused", "Streaming"]
        return (typeof s === "number" && s >= 0 && s < names.length) ? names[s] : String(s)
    }

    // ✕ hover state (user request 2026-12-23): set by cardMouse from the
    // cursor position; drives the close-button highlight and cursor shape.
    property bool closeHovered: false

    function isOverClose(x, y) {
        return closeButton.visible
            && x >= closeButton.x - 3
            && x <= closeButton.x + closeButton.width + 3
            && y >= closeButton.y - 3
            && y <= closeButton.y + closeButton.height + 3
    }

    // --- Accessibility (spec §7.18) ---
    // Pressing the card = the left-click path (activate the window and
    // close the popup). Middle-click close has no AT analogue; the popup's
    // Delete key (§7.18) covers closing via keyboard/AT.
    function activateAndClose() {
        TaskService.activate(card.windowIndex())
        controller.hide()
        Log.log("preview", "activate window " + card.winIndex)
    }

    // §7.18 focus ring on the keyboard-selected card (same accent-border
    // language as the bar/menu selection rings). The cards have no own
    // background, so the border draws over the popup background.
    Rectangle {
        visible: controller.focusedIdx === card.winIndex && FocusService.active
        anchors.fill: parent
        color: "transparent"
        border.width: 2
        border.color: Theme.accentColor
        radius: 6
        z: 40
    }

    Accessible.role: Accessible.Button
    Accessible.name: card.cardTitle !== "" ? card.cardTitle
                   : (card.tile !== null ? card.tile.appName : "")
    Accessible.description: {
        const parts = []
        if (card.tile !== null) {
            if (card.cardTitle !== "" && card.cardTitle !== card.tile.appName)
                parts.push("window of " + card.tile.appName)
            if (card.tile.isMinimized) parts.push("minimized")
        }
        return parts.join(", ")
    }
    Accessible.onPressAction: card.activateAndClose()
}
