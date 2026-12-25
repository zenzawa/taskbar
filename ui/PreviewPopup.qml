import QtQuick
import Quickshell
import qs.core
import qs.services

// The hover-preview surface (spec §7.4, ADR-2/ADR-3). Its own layer-shell
// PanelWindow per screen, sized exactly to the popup content and positioned
// with dynamic margins:
//   - exclusiveZone -1 / ExclusionMode.Ignore: never reserves space;
//   - the surface exists only over the popup rect, so pointer input passes
//     through everywhere else (no invisible input shield);
//   - tile->tile switches move content inside a persistent surface, so
//     there is no close/open flicker (ADR-3).
// Horizontal bars place the popup above (or below, for edge "top") the bar,
// centred on the hovered tile and clamped to the screen; vertical edges
// place it beside the bar with the same clamping on the other axis.
PanelWindow {
    id: popupWin

    required property var controller

    readonly property int gap: 4
    readonly property int contentPad: 6
    // Temporary empirical offset (user request 2026-12-23 ~12:15, vertical
    // position bug parked — see REPORT.md Open 1): extra logical px the
    // popup sits above the bar on bottom edges. User request 2026-12-26:
    // set to 0 — all three popup surfaces now sit at their natural gap above
    // the bar. Tunable: >0 lifts, <0 drops.
    readonly property int verticalNudge: 0
    readonly property bool horizontal: Config.edge === "top" || Config.edge === "bottom"

    screen: controller.screen
    anchors { top: true; left: true }
    exclusiveZone: -1
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    // §7.18: on-demand keyboard interactivity — the popup takes the keyboard
    // only while the bar is in focus mode AND a card preview is showing, so
    // it never steals typing otherwise. KWin auto-activates Top-layer
    // surfaces (aboveWindows above) when this flips true.
    focusable: FocusService.active && controller.popupVisible && controller.mode === "preview"
    color: "transparent"
    visible: controller.popupVisible

    // --- content sizing ---
    // Text and grouplist modes size to whichever column is wider (the hidden
    // one still reports implicit metrics).
    implicitWidth: controller.mode === "preview"
        ? Math.min(row.implicitWidth + 2 * contentPad, controller.screen.width - 2 * gap)
        : Math.min(Math.max(textCol.implicitWidth, listCol.implicitWidth) + 2 * contentPad,
                   controller.screen.width - 2 * gap)
    // Preview mode stacks the media card (spec §7.15, FR-14) under the card
    // row when a player matches; its height joins the popup only when shown.
    implicitHeight: controller.mode === "preview"
        ? row.implicitHeight + 2 * contentPad
            + (mediaHost.shown ? mediaHost.height + contentPad : 0)
        : Math.max(textCol.implicitHeight, listCol.implicitHeight) + 2 * contentPad

    // --- position (centred on tile, clamped to screen) ---
    readonly property real tileCenter: controller.tileCenter(controller.activeTile, horizontal)

    margins {
        left: horizontal
            ? Math.max(gap, Math.min(controller.screen.width - popupWin.implicitWidth - gap,
                                     tileCenter - popupWin.implicitWidth / 2))
            : (Config.edge === "left"
                ? Config.thickness + gap
                : controller.screen.width - popupWin.implicitWidth - Config.thickness - gap)
        top: horizontal
            ? (Config.edge === "bottom"
                ? controller.screen.height - Config.thickness - gap - popupWin.implicitHeight - verticalNudge
                : Config.thickness + gap)
            : Math.max(gap, Math.min(controller.screen.height - popupWin.implicitHeight - gap,
                                     tileCenter - popupWin.implicitHeight / 2))
    }

    // --- surface content ---
    Item {
        id: surface
        anchors.fill: parent

        // Hover tracking for the close-delay handoff (spec: tile->popup
        // must never close; popup->away starts the close timer).
        HoverHandler {
            id: surfaceHover
            onHoveredChanged: {
                if (hovered) controller.popupEnter()
                else controller.popupExit()
            }
        }

        Rectangle {
            id: bg
            anchors.fill: parent
            radius: 4
            // Light greyish palette per user request 2026-12-23 (was the
            // dark KDE tooltip scheme).
            color: Theme.popupBackground
            border.color: Qt.rgba(0, 0, 0, 0.35)
            border.width: 1
        }

        // Preview mode: row of cards, horizontally scrollable when the row
        // is wider than the screen (stock: no count threshold, ScrollView
        // overflow; QtQuick.Controls is unavailable, so Flickable).
        Flickable {
            id: flick
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: contentPad
            width: popupWin.implicitWidth - 2 * contentPad
            height: popupWin.implicitHeight - 2 * contentPad
                - (mediaHost.shown ? mediaHost.height + contentPad : 0)
            contentWidth: row.implicitWidth
            contentHeight: row.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            visible: controller.mode === "preview"

            Row {
                id: row
                spacing: 4
                Repeater {
                    model: controller.mode === "preview" ? controller.windows : []
                    // Qt 6.x gotcha: a `required property` on the delegate
                    // root type disables Repeater's `index`/`modelData`
                    // context injection (the bindings then fail with
                    // "ReferenceError: index is not defined"). PreviewCard
                    // has required controller/winIndex/winId, so a plain
                    // wrapper captures the context properties and passes
                    // them through. (Taskbar's TaskTile delegate is safe:
                    // it declares no required properties.)
                    delegate: Item {
                        readonly property int cardIndex: index
                        readonly property var cardData: modelData
                        width: cardItem.width
                        height: cardItem.height
                        PreviewCard {
                            id: cardItem
                            controller: popupWin.controller
                            winIndex: cardIndex
                            winId: cardData
                        }
                    }
                }
            }
        }

        // Phase 8e (spec §7.15, FR-14): media card for the hovered tile's app.
        // playerForApp reads playersByApp (reassigned every recompute tick) and
        // Mpris.players.values in its fallback scan, so the binding stays live;
        // the returned MprisPlayer object is stable, keeping card-internal
        // bindings (title/position) live between re-evaluations.
        MediaCard {
            id: mediaHost
            anchors.top: flick.bottom
            anchors.topMargin: contentPad
            anchors.left: parent.left
            anchors.leftMargin: contentPad
            width: popupWin.implicitWidth - 2 * contentPad
            player: (controller.mode === "preview" && controller.activeTile !== null)
                ? MediaService.playerForApp(controller.activeTile.taskModel.AppId,
                                            controller.activeTile.appName)
                : null
        }

        // Text mode (pinned launchers, or showTooltips=false): app name +
        // generic name only (stock ToolTipDelegate pinnedAppToolTipDelegate).
        Column {
            id: textCol
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: contentPad
            spacing: 2
            visible: controller.mode === "text"

            Text {
                text: controller.activeTile !== null ? controller.activeTile.appName : ""
                color: Theme.tooltipText
                font.family: Theme.fontFamily
                font.pointSize: Theme.fontPointSize + 1
                font.bold: true
            }
            Text {
                visible: controller.activeTile !== null && controller.activeTile.genericName !== ""
                text: controller.activeTile !== null ? controller.activeTile.genericName : ""
                color: Theme.tooltipText
                opacity: 0.75
                font.family: Theme.fontFamily
                font.pointSize: Theme.fontPointSize
            }
        }

        // Group-list mode (§7.12 textList, and the presentWindows fallback):
        // one row per window — icon, title, active marker, close button.
        // Title-area click = selection: activate + close the popup (§7.12
        // "keep open until … a selection"); the ✕ removes just that window
        // (the list auto-closes when it empties). Rows re-derive whenever the
        // tile's WinIdList changes, so windows opening/closing refresh live.
        Column {
            id: listCol
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: contentPad
            spacing: 2
            visible: controller.mode === "grouplist"

            Repeater {
                model: {
                    controller.windows   // dependency marker: refresh on window changes
                    return (controller.mode === "grouplist" && controller.activeTile !== null
                            && controller.activeTile.taskbar !== null)
                        ? TaskService.windowRows(controller.activeTile.rowIndex,
                                                 controller.activeTile.taskbar.tasksModel)
                        : []
                }
                delegate: Row {
                    id: listRow
                    spacing: 6
                    height: 22
                    property var rowData: modelData

                    Image {
                        width: 16
                        height: 16
                        anchors.verticalCenter: parent.verticalCenter
                        sourceSize.width: 16
                        sourceSize.height: 16
                        cache: false
                        source: controller.activeTile !== null
                            ? Quickshell.iconPath(AppInfo.iconFor(controller.activeTile.taskModel.AppId),
                                                 "application-x-executable")
                            : ""
                    }

                    // Title + active marker; the whole area selects the window.
                    Item {
                        height: parent.height
                        width: titleText.width
                            + (markerText.visible ? markerText.width + 4 : 0)

                        Text {
                            id: titleText
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.title
                            color: Theme.tooltipText
                            font.family: Theme.fontFamily
                            font.pointSize: Theme.fontPointSize
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 320)
                        }
                        Text {
                            id: markerText
                            anchors.verticalCenter: parent.verticalCenter
                            visible: modelData.isActive
                            text: "●"
                            color: Theme.accentColor
                            font.family: Theme.fontFamily
                            font.pointSize: Theme.fontPointSize - 2
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                TaskService.activate(listRow.rowData.index,
                                    controller.activeTile.taskbar.tasksModel)
                                controller.hide()   // selection closes the popup
                            }
                        }
                    }

                    // Per-row close button (removes just this window).
                    Item {
                        width: 18
                        height: parent.height
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            color: Theme.tooltipText
                            opacity: 0.6
                            font.family: Theme.fontFamily
                            font.pointSize: Theme.fontPointSize
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: TaskService.close(listRow.rowData.index,
                                controller.activeTile.taskbar.tasksModel)
                        }
                    }
                }
            }
        }
    }

    // --- §7.18 keyboard surface (Phase 8g) ---
    // Active only while the bar is in focus mode and a card preview shows
    // (see focusable above). Arrows move between cards, Delete closes the
    // focused window, Esc hands the keyboard back to the bar. Same catcher
    // mechanism as the menu and bar surfaces.
    Item {
        id: popupKeys
        anchors.fill: parent
        // Same condition as the surface's focusable binding — when the mode
        // is not "preview" the surface holds no keyboard, so the catcher must
        // not claim active focus inside it.
        focus: FocusService.active && controller.popupVisible && controller.mode === "preview"

        // The card row is never RTL-mirrored (window order, not tile order),
        // so Left/Right map to the visual direction directly.
        Keys.onLeftPressed:   controller.moveCard(-1)
        Keys.onRightPressed:  controller.moveCard(+1)
        Keys.onDeletePressed: controller.closeFocusedCard()
        Keys.onEscapePressed: {
            controller.hide()
            // Hand the keyboard back to the bar when it was in focus mode
            // (FocusService.enter re-grants via the focusable change). The
            // popup has no input shield, so other hide paths (click-away)
            // deliberately do NOT reclaim focus — pressing the KDE shortcut
            // again re-enters via FocusService's re-grant path.
            if (FocusService.active) FocusService.enter(FocusService.activeBar)
        }
    }

    Connections {
        target: controller
        function onPopupVisibleChanged() {
            if (controller.popupVisible && popupKeys.focus)
                Qt.callLater(() => popupKeys.forceActiveFocus())
        }
    }
}
