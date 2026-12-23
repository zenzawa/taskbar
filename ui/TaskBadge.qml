import QtQuick
import qs.core

// Phase 8d (spec §7.14): the badge chrome for one task tile — a count pill
// at the top trailing corner ("99+" cap, RTL-mirrored per FR-23) plus
// progress as a thin bar along the tile's bottom edge, or a ring around the
// icon in icons-only mode. Fills the tile (anchors.fill at the use site);
// children are purely decorative — no mouse handling.
//
// Colours: Theme.accentColor (Breeze active) for pill/progress/ring and
// near-white pill text — the spec fixes no palette, so this is a first pass
// consistent with the attention pulse; retunable later if desired.
Item {
    id: root

    property int count: 0
    property bool countVisible: false
    property real progress: 0
    property bool progressVisible: false

    // Count pill — top trailing corner (LTR: top-right, RTL: top-left).
    Rectangle {
        id: pill
        visible: root.countVisible && Config.showBadges && root.count > 0
        height: 14
        width: pillText.implicitWidth + 8
        radius: height / 2
        color: Theme.accentColor
        x: Config.rtl ? 2 : parent.width - width - 2
        y: 2
        Text {
            id: pillText
            anchors.centerIn: parent
            text: root.count > 99 ? "99+" : String(root.count)
            color: Theme.tooltipText
            font.family: Theme.fontFamily
            font.pointSize: Math.max(7, Theme.fontPointSize - 2)
            font.bold: true
        }
    }

    // Progress bar — bottom edge; fills left-to-right (LTR) / right-to-left
    // (RTL). Hidden in icons-only mode, where the ring below takes over.
    Rectangle {
        visible: root.progressVisible && Config.showProgress && !Config.iconsOnlyMode
                   && Math.min(1, Math.max(0, root.progress)) > 0
        height: 2
        width: parent.width * Math.min(1, Math.max(0, root.progress))
        y: parent.height - height
        x: Config.rtl ? parent.width - width : 0
        color: Theme.accentColor
    }

    // Progress ring — icons-only mode: arc around the centred icon from
    // 12 o'clock clockwise (spec §7.14 "ring around the icon").
    Canvas {
        id: ring
        property real p: Math.min(1, Math.max(0, root.progress))
        visible: root.progressVisible && Config.showProgress && Config.iconsOnlyMode && root.p > 0
        readonly property real margin: 3
        width: Config.iconSize + margin * 2
        height: Config.iconSize + margin * 2
        x: (parent.width - width) / 2
        y: (parent.height - height) / 2
        onPChanged: ring.requestPaint()
        onWidthChanged: ring.requestPaint()
        onHeightChanged: ring.requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const p = Math.min(1, Math.max(0, root.progress))
            if (p <= 0) return
            ctx.strokeStyle = Theme.accentColor.toString()
            ctx.lineWidth = 2
            const c = width / 2
            const r = Math.max(1, c - ctx.lineWidth)
            ctx.beginPath()
            ctx.arc(c, c, r, -Math.PI / 2, -Math.PI / 2 + p * 2 * Math.PI)
            ctx.stroke()
        }
    }
}