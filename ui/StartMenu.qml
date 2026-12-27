import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.core

// Start-menu surface (user request 2026-12-25): opens when the start button is
// clicked. Same skeleton as TaskContextMenu — one full-screen layer-shell
// PanelWindow per screen, permanently mapped, pointer input gated by mask
// (closed = a Subtract region so clicks pass straight through; open = the whole
// surface takes input, so any click — including on the start button itself —
// dismisses), keyboard focus only while open (Esc via a keyCatcher). The menu
// rect is drawn inside this one surface at computed coordinates.
//
// Visual: the user's pixel-art reference — the background is
// assets/start_menu.png (flat lavender canvas with the left gradient strip,
// stretched to the menu rect); six edge-to-edge rows (no padding, no
// separators), each with a permanent 3px raised-pixel bevel (light top/left,
// dark bottom/right); the hovered row inverts to the deep-violet highlight with
// white text. Palette sampled from the reference image (lossy webp —
// exact to roughly ±3 per channel). Clicking a tile fires its action via
// trigger() (user request 2026-12-25) and closes the menu through
// itemClicked(label).
PanelWindow {
    id: menuWin

    required property bool open
    signal itemClicked(string label)
    signal dismissed()

    readonly property int gap: 4
    // Upward shift on the bottom edge so the menu clears the bar (same root
    // cause as the preview popup's nudge and the context menu's, REPORT.md
    // Open 1). User request 2026-12-26: translate the menus down by 45px →
    // back to 0 (natural gap above the bar). Tunable: >0 lifts, <0 drops.
    readonly property int verticalNudge: 0

    // Geometry — proportioned to the reference (near-square menu, chunky rows).
    readonly property int menuWidth: 264
    readonly property int rowHeight: 44
    // Separators removed 2026-12-25 (user request) — tiles are delimited by
    // their bevel borders now. Kept at 0 for easy revert: set back to 2 and
    // re-add the separator Rectangle in the row delegate.
    readonly property int separatorHeight: 0
    // Padding (user requests 2026-12-25): tiles ran edge-to-edge, then right
    // padding came and went. History: vertical frame 6 → 0; right pad
    // 4 → 0 → 2 → 4 → 0 — final state per user: no padding, tiles edge-to-
    // edge, and the (now 3px) border overlays the tiles' right edge. Rows still
    // start exactly at the strip's right edge.
    readonly property int edgePad: 0       // background frame above/below rows
    readonly property int stripRight: stripZoneWidth   // rows touch the strip
    readonly property int rightPad: 0      // tiles edge-to-edge (user request)
    readonly property int itemFontPixelSize: 20   // matches the START caption
    // Action tiles (user request 2026-12-25), listed top-to-bottom; the user
    // specified them bottom-to-top as Shut Down, Restart, Log Out, Sleep, Lock,
    // Apps. Each click fires trigger(label) then closes the menu via
    // itemClicked — see shell.qml.
    readonly property var items: ["Apps", "Lock", "Sleep", "Log Out",
                                  "Restart", "Shut Down"]

    // Fires a tile's action (user request 2026-12-25), all detached so the menu
    // never waits: Apps opens rofi in application-launcher mode (drun); Lock and
    // Sleep go through KDE's session-bus services KWin implements
    // (org.freedesktop.ScreenSaver.Lock) and powerd exposes
    // (org.freedesktop.PowerManagement.Suspend); Log Out / Restart / Shut Down
    // use org.kde.Shutdown's logout / logoutAndReboot / logoutAndShutdown, the
    // same verbs the Plasma shutdown dialog uses. Verified present on this
    // system by busctl introspection before wiring.
    function trigger(label) {
        switch (label) {
        case "Apps":
            Quickshell.execDetached(["rofi", "-show", "drun"]);
            break;
        case "Lock":
            Quickshell.execDetached(["qdbus", "org.freedesktop.ScreenSaver",
                "/org/freedesktop/ScreenSaver", "org.freedesktop.ScreenSaver.Lock"]);
            break;
        case "Sleep":
            Quickshell.execDetached(["qdbus", "org.freedesktop.PowerManagement",
                "/org/freedesktop/PowerManagement", "org.freedesktop.PowerManagement.Suspend"]);
            break;
        case "Log Out":
            Quickshell.execDetached(["qdbus", "org.kde.Shutdown", "/Shutdown",
                "org.kde.Shutdown.logout"]);
            break;
        case "Restart":
            Quickshell.execDetached(["qdbus", "org.kde.Shutdown", "/Shutdown",
                "org.kde.Shutdown.logoutAndReboot"]);
            break;
        case "Shut Down":
            Quickshell.execDetached(["qdbus", "org.kde.Shutdown", "/Shutdown",
                "org.kde.Shutdown.logoutAndShutdown"]);
            break;
        }
    }
    readonly property int menuHeight: edgePad * 2 + items.length * rowHeight
        + (items.length - 1) * separatorHeight

    // Sidebar label (user request 2026-12-25): vertical pixel-font text on the
    // gradient strip, like the reference's "Needy Streamer Overload" banner.
    // stripZoneWidth = the asset's strip columns (x 0..15 of 216) scaled to the
    // menu width. sideLabelRotation: -90 reads bottom-to-top; flip to 90 if it
    // should read top-to-bottom.
    readonly property int stripZoneWidth: Math.round(menuWidth * 16 / 216)
    readonly property int sideLabelRotation: -90
    readonly property color sideLabelColor: "#fdf2ff"   // sampled near-white
    // 16 fits with margin per Zpix metrics parsed from the TTF (advance 14000/
    // 1200 em → 23-char run = 187px ≤ menuHeight 286; line height 1.0×px = 16px
    // ≤ stripZoneWidth 20) and matches the START caption size.
    readonly property int sideLabelFontPixelSize: 16
    // Bottom gap for the sidebar label (user request 2026-12-25: text starts at
    // the bottom, not centred; history flush → 5 → 8).
    readonly property int sideLabelBottomPad: 8

    // Palette sampled from the reference image.
    readonly property color rowTextColor: "#4d29a8"
    readonly property color highlightColor: "#4e23cd"
    readonly property color highlightBorderColor: "#180732"
    // Unused since separators were removed 2026-12-25; kept for revert.
    readonly property color separatorColor: "#8062c7"

    // Tile bevel (user request 2026-12-25): permanent raised-pixel border on
    // every row — light top/left, dark bottom/right, 3px each side.
    readonly property int tileBevelWidth: 3
    readonly property color tileBevelLightColor: "#ffeeff"
    readonly property color tileBevelDarkColor: "#4c23c9"
    // Menu-level right border (user request 2026-12-25): a continuous 2px line
    // along the menu's right edge, drawn over the tiles' right bevels so the
    // frame reads as one clean line instead of per-tile segments.
    readonly property int menuRightBorderWidth: 3   // user request 2026-12-25
    readonly property color menuRightBorderColor: "#4c23c9"

    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    // Only take keyboard focus while open so Esc works without stealing focus
    // from apps when closed (TaskContextMenu parity).
    focusable: open
    // Exclusive keyboard capture while open (user request 2026-12-27, evdev
    // spec deliverable D): every keystroke lands here — Esc closes, a
    // printable character seeds rofi — so nothing behind the menu can
    // intercept typing. Released (None) when closed. API verified in
    // quickshell 0.3.0 qmltypes: WlrKeyboardFocus None/Exclusive/OnDemand.
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"
    // Permanently mapped so opening doesn't wait on Wayland surface mapping
    // (TaskContextMenu diagnosis, 2026-12-23); input is gated by the mask.
    visible: true

    // Closed: subtract the full surface rect so clicks pass straight through.
    // Open: null mask = the full surface receives input (outside-click dismiss).
    mask: open ? null : emptyMask

    Region {
        id: emptyMask
        intersection: Intersection.Subtract
        x: 0
        y: 0
        width: screen.width
        height: screen.height
    }

    // Keyboard: Esc closes (keyCatcher takes focus so key events reach it,
    // TaskContextMenu parity). Type-to-launch (user request 2026-12-27, evdev
    // spec): any printable character with no Ctrl/Alt/Meta modifier closes the
    // menu and seeds rofi's drun filter with that char — later typing lands in
    // rofi since the menu is gone. Esc carries empty event.text, so the two
    // handlers never fight; accepted=true stops passthrough for typed chars.
    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: menuWin.dismissed()
        Keys.onPressed: (event) => {
            if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                return;                     // Meta+Tab &c: leave to the desktop
            const t = event.text;
            if (!t || t.length !== 1 || t < " ")
                return;                     // Enter/Tab/arrows/control chars
            // Seed the search with the typed char: the menu consumed this key
            // press, so rofi never sees it otherwise.
            Quickshell.execDetached(["rofi", "-show", "drun", "-filter", t]);
            menuWin.dismissed();
            event.accepted = true;
        }
    }

    // Full-screen input shield: clicks that miss the menu close it. While open
    // this also covers the bar, so clicking the start button again dismisses —
    // the toggle works through the shield.
    MouseArea {
        id: shield
        anchors.fill: parent
        enabled: open
        onClicked: menuWin.dismissed()
    }

    // Menu rect position: aligned to the start button's leading edge, above
    // (bottom edge) / below (top edge) the bar, clamped like TaskContextMenu.
    // The bar is centered inside a full-span surface on horizontal edges
    // (user request 2026-12-25): shift the alignment reference from the
    // screen edge to the bar's edge via Config.barContentX. Vertical bars
    // keep the full-span surface, so no shift there.
    readonly property bool horizontalBar: Config.edge === "top" || Config.edge === "bottom"
    readonly property real menuX: Config.rtl
        ? Math.max(gap, screen.width - (horizontalBar ? Config.barContentX(screen.width) : 0)
                       - gap - menuWidth - Config.barPadding)
        : (horizontalBar ? Config.barContentX(screen.width) : 0) + Config.barPadding
    readonly property real menuY: Config.edge === "bottom"
        ? Math.max(gap, screen.height - Config.thickness - gap - menuHeight
                   - verticalNudge)
        : Config.edge === "top"
            ? Config.thickness + gap
            : edgePad

    Item {
        id: menuRoot
        visible: menuWin.open
        x: menuWin.menuX
        y: menuWin.menuY
        width: menuWin.menuWidth
        height: menuWin.menuHeight

        // Background art stretched to the menu rect (flat canvas + left strip).
        Image {
            anchors.fill: parent
            source: Qt.resolvedUrl("../assets/start_menu.png")
            fillMode: Image.Stretch
        }

        Column {
            x: menuWin.stripRight
            y: menuWin.edgePad
            width: parent.width - menuWin.stripRight - menuWin.rightPad

            Repeater {
                model: menuWin.items
                delegate: Item {
                    width: parent.width
                    height: menuWin.rowHeight

                    Item {
                        id: band
                        anchors.top: parent.top
                        width: parent.width
                        height: menuWin.rowHeight

                        Rectangle {   // hover highlight (inverted row fill; the
                            // permanent bevel below owns the border now — the
                            // old 2px dark border would sit under it)
                            anchors.fill: parent
                            visible: rowHover.containsMouse
                            color: menuWin.highlightColor
                        }
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            color: rowHover.containsMouse ? "white"
                                                           : menuWin.rowTextColor
                            font.family: Theme.fontFamily
                            font.pixelSize: menuWin.itemFontPixelSize
                        }
                        // Permanent bevel, drawn over the hover fill so it stays
                        // visible on hover. Horizontals declared last so each
                        // side's colour owns its two corners (top edge fully
                        // light, bottom edge fully dark).
                        Rectangle {   // left edge (light)
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: menuWin.tileBevelWidth
                            color: menuWin.tileBevelLightColor
                        }
                        Rectangle {   // right edge (dark)
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            x: parent.width - menuWin.tileBevelWidth
                            width: menuWin.tileBevelWidth
                            color: menuWin.tileBevelDarkColor
                        }
                        Rectangle {   // top edge (light)
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: menuWin.tileBevelWidth
                            color: menuWin.tileBevelLightColor
                        }
                        Rectangle {   // bottom edge (dark)
                            anchors.left: parent.left
                            anchors.right: parent.right
                            y: parent.height - menuWin.tileBevelWidth
                            height: menuWin.tileBevelWidth
                            color: menuWin.tileBevelDarkColor
                        }
                        MouseArea {
                            id: rowHover
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                menuWin.trigger(modelData)
                                menuWin.itemClicked(modelData)
                            }
                        }
                    }
                }
            }
        }

        // Continuous border on the menu's right edge (over the tile bevels).
        Rectangle {
            x: parent.width - menuWin.menuRightBorderWidth
            y: 0
            width: menuWin.menuRightBorderWidth
            height: parent.height
            color: menuWin.menuRightBorderColor
        }

        // Vertical sidebar label, centred on the strip column (the rotated Text
        // keeps its unrotated box centred, so it stays on the strip).
        Item {
            id: sideLabelHost
            x: 0
            y: 0
            width: menuWin.stripZoneWidth
            height: parent.height
            Text {
                rotation: menuWin.sideLabelRotation
                text: "NEEDY STREAMER OVERLOAD"
                color: menuWin.sideLabelColor
                font.family: Theme.fontFamily
                font.pixelSize: menuWin.sideLabelFontPixelSize
                // Bottom-anchored rotated run: with rotation -90 the first glyph
                // lands at the run's bottom end, so centre the unrotated box on
                // the strip's middle column and push it down until the rotated
                // run's bottom end reaches the menu's bottom edge. If the
                // rotation is ever flipped to +90, anchor from the top instead.
                // Nudged 2px left of the strip's centre column (user request
                // 2026-12-25).
                x: menuWin.stripZoneWidth / 2 - implicitWidth / 2 - 2
                y: parent.height - menuWin.sideLabelBottomPad
                    - implicitWidth / 2 - implicitHeight / 2
            }
        }
    }
}
