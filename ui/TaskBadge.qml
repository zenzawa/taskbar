import QtQuick
import qs.core

// Phase 8d (spec §7.14): the badge chrome for one task tile — a count disc
// on the icon's trailing-top corner ("99+" cap) plus progress as a thin bar
// along the tile's bottom edge, or a ring around the icon in icons-only
// mode. Fills the tile (anchors.fill at the use site); children are purely
// decorative — no mouse handling.
//
// Badge look follows the user's reference image (2026-12-23): white disc with
// a dark digit straddling the icon corner. Progress/ring keep Theme.accentColor
// until the reference's progress meaning is confirmed; retunable either way.
Item {
    id: root

    property int count: 0
    property bool countVisible: false
    property real progress: 0
    property bool progressVisible: false

    // Centre of the count disc; TaskTile owns the icon geometry and passes
    // the mirrored anchor in (FR-23 handled at the use site).
    property real badgeCenterX: parent.width - 10
    property real badgeCenterY: 8

    // Count disc — white, dark digit, straddling the icon's trailing-top
    // corner like the reference (LTR top-right / RTL top-left via anchor).
    Rectangle {
        id: pill
        visible: root.countVisible && Config.showBadges && root.count > 0
        readonly property real d: Math.max(13, Math.round(Config.iconSize / 2))
        width: d
        height: d
        radius: d / 2
        color: "#ffffff"
        x: root.badgeCenterX - d / 2
        y: root.badgeCenterY - d / 2
        Text {
            id: pillText
            anchors.centerIn: parent
            text: root.count > 99 ? "99+" : String(root.count)
            color: "#1b1b1d"
            font.family: Theme.fontFamily
            font.bold: true
            font.pointSize: root.count > 99 ? Math.max(6, pill.d - 6)
                                            : Math.max(7, pill.d - 4)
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
