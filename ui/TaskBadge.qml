import QtQuick
import qs.core

// Phase 8d (spec §7.14): the badge chrome for one task tile — a count disc
// on the icon's trailing-top corner ("99+" cap) plus progress as a thin bar
// along the tile's bottom edge, or a ring around the icon in icons-only
// mode. Fills the tile (anchors.fill at the use site); children are purely
// decorative — no mouse handling.
//
// Badge look follows the user's reference image (2026-12-23): grey disc with
// a dark regular-weight digit straddling the icon corner. Progress = translucent accent fill
// over part of the tile background (user-confirmed same day), replacing the
// earlier 2px bottom bar; icons-only mode keeps the ring.
Item {
    id: root

    property int count: 0
    property bool countVisible: false
    property real progress: 0
    property bool progressVisible: false

    // §7.18: the badge is an accessible button in its own right (spec lists
    // badges among role/name/description/press-action exposures). Pressing
    // it activates the owning tile — same effect as clicking the tile.
    signal activateRequested()

    Accessible.role: Accessible.Button
    Accessible.name: {
        if (pill.visible) return root.count > 99 ? "99+" : String(root.count)
        if (progressBar.visible || ring.visible)
            return Math.round(root.progress * 100) + "%"
        return ""
    }
    Accessible.description: pill.visible ? "notification badge"
        : (progressBar.visible || ring.visible ? "progress" : "")
    // Keep the badge out of the AT tree entirely when nothing is showing.
    Accessible.ignored: !(pill.visible || progressBar.visible || ring.visible)
    Accessible.onPressAction: root.activateRequested()

    // Centre of the count disc; TaskTile owns the icon geometry and passes
    // the mirrored anchor in (FR-23 handled at the use site).
    property real badgeCenterX: parent.width - 10
    property real badgeCenterY: 8
    // Vertical ink compensation for the digit inside the disc (the font's
    // line box is not optically centred on glyph ink). Tunable; sign flips
    // with one edit if the digit reads low/high.
    property real digitNudgeY: 1

    // Icon size of the owning tile (pinned launchers keep Config.iconSize,
    // window tiles the smaller windowIconSize — user request 2026-12-24); the
    // count disc diameter and the icons-only progress ring follow it.
    property int hostIconSize: Config.iconSize

    // Progress — background fill: the filled fraction of the tile width tints
    // the tile in translucent accent (sweeps left→right; RTL mirrored).
    // Declared before the disc so the disc stays untinted. Hidden in
    // icons-only mode, where the ring below takes over.
    Rectangle {
        id: progressBar
        readonly property real p: Math.min(1, Math.max(0, root.progress))
        visible: root.progressVisible && Config.showProgress
                   && !Config.iconsOnlyMode && p > 0
        height: parent.height
        width: parent.width * p
        y: 0
        x: Config.rtl ? parent.width - width : 0
        color: Theme.accentColor
        opacity: 0.3
    }

    // Count disc — white, dark digit, straddling the icon's trailing-top
    // corner like the reference (LTR top-right / RTL top-left via anchor).
    Rectangle {
        id: pill
        visible: root.countVisible && Config.showBadges && root.count > 0
        readonly property real d: Math.max(13, Math.round(root.hostIconSize / 2))
        width: d
        height: d
        radius: d / 2
        color: "#9e9e9e"   // grey disc per reference (user-directed)
        x: root.badgeCenterX - d / 2
        y: root.badgeCenterY - d / 2
        Text {
            id: pillText
            anchors.centerIn: parent
            anchors.verticalCenterOffset: root.digitNudgeY
            text: root.count > 99 ? "99+" : String(root.count)
            color: "#1b1b1d"
            font.family: Theme.fontFamily
            font.bold: false
            // Digit size inside the disc (user-tuned 2026-12-23, +2px pass):
            // ~half the disc diameter, minus another point for "99+".
            font.pointSize: root.count > 99 ? Math.max(6, pill.d - 6)
                                            : Math.max(7, pill.d - 5)
        }
    }

    // Progress ring — icons-only mode: arc around the centred icon from
    // 12 o'clock clockwise (spec §7.14 "ring around the icon").
    Canvas {
        id: ring
        property real p: Math.min(1, Math.max(0, root.progress))
        visible: root.progressVisible && Config.showProgress && Config.iconsOnlyMode && root.p > 0
        readonly property real margin: 3
        width: root.hostIconSize + margin * 2
        height: root.hostIconSize + margin * 2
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
