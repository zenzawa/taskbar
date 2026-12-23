import QtQuick
import Quickshell
import qs.core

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
    // popup sits above the bar on bottom edges. Set to 0 / remove once the
    // root cause is fixed.
    readonly property int verticalNudge: 47
    readonly property bool horizontal: Config.edge === "top" || Config.edge === "bottom"

    screen: controller.screen
    anchors { top: true; left: true }
    exclusiveZone: -1
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    focusable: false
    color: "transparent"
    visible: controller.popupVisible

    // --- content sizing ---
    implicitWidth: controller.mode === "text"
        ? Math.min(textCol.implicitWidth + 2 * contentPad, controller.screen.width - 2 * gap)
        : Math.min(row.implicitWidth + 2 * contentPad, controller.screen.width - 2 * gap)
    implicitHeight: controller.mode === "text"
        ? textCol.implicitHeight + 2 * contentPad
        : row.implicitHeight + 2 * contentPad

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

    // Position debug (2026-12-23): the user reports the popup is not
    // landing above the hovered tile. Log the computed geometry each time
    // the surface is shown / the centring changes, so the offset can be
    // measured against reality. Remove once resolved.
    onVisibleChanged: if (visible) Log.log("preview", "popup shown: tileCenter "
        + Math.round(tileCenter)
        + " margins " + Math.round(margins.left) + "/" + Math.round(margins.top)
        + " size " + implicitWidth + "x" + implicitHeight
        + " screen " + controller.screen.width + "x" + controller.screen.height
        + " anchorItem " + (controller.anchorItem === null ? "NULL" : "ok"))
    onTileCenterChanged: Log.log("preview", "popup tileCenter -> "
        + Math.round(tileCenter))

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
    }
}
