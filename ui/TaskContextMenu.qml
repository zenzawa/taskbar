import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.core
import qs.services

// The context-menu surface (spec §7.6, Phase 6). One full-screen layer-shell
// PanelWindow per screen, created in shell.qml's Variants delegate next to
// PreviewPopup:
//   - the surface is PERMANENTLY MAPPED (visible: true) so the 40ms fade-in
//     runs on a live surface — the same regime as the tile hover whitening
//     (TaskTile.qml) and the preview popup's close-button fade — instead of
//     being eaten by Wayland mapping of a freshly created surface (a fresh
//     full-screen surface needs ~24-60ms to display its first frame; lead
//     dev diagnosis 2026-12-23);
//   - pointer input is gated with mask: closed = an empty (Subtract) input
//     region so every click passes through; open = null mask, the full
//     surface takes input and every click outside the menu rect is an
//     "outside click" (spec: the menu closes on outside click, Esc, or
//     action);
//   - keyboard focus is gated with focusable: controller.open so Esc works
//     while open without stealing focus from apps when closed;
//   - the menu rect and its submenu are drawn inside this one surface, so
//     there is no second-surface stacking order to manage;
//   - exclusiveZone -1 / ExclusionMode.Ignore: never reserves space.
// Placement mirrors stock (ContextMenu.qml openRelative with
// *PosedLeftAlignedPopup): the menu sits beside/above the bar, aligned to
// the clicked tile's leading edge and clamped to the screen. On the bottom
// edge it is nudged 50px up (user request 2026-12-23; same root cause as the
// preview popup's empirical 45px nudge — REPORT.md Open 1). Appearance is a
// 40ms opacity fade-in, matching the tile hover animation's duration/easing
// (TaskTile.qml).
PanelWindow {
    id: menuWin

    required property var controller

    readonly property int gap: 4
    readonly property int rowPad: 8
    readonly property int itemH: 28
    readonly property int sepH: 12
    // Padding between the menu rect edges and the action rows (user request
    // 2026-12-23), so hover highlights and separators never touch the border.
    readonly property int menuPad: 6
    readonly property int iconSize: 16
    // Upward shift on the bottom edge so the menu clears the bar (user:
    // "translate it up by around 50px"). User request 2026-12-26: translate
    // the menus down → 0, matching the start menu (natural gap above the
    // bar). Tunable: >0 lifts, <0 drops.
    readonly property int verticalNudge: 0
    readonly property int menuRadius: 8
    readonly property bool horizontal: Config.edge === "top" || Config.edge === "bottom"
    // Row hover colour: a brighter version of the menu background (user
    // request 2026-12-23 — replaces the grey KDE DecorationHover wash).
    readonly property color rowHoverColor: Qt.lighter(Theme.backgroundColor, 1.15)

    screen: controller.screen
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    exclusionMode: ExclusionMode.Ignore
    aboveWindows: true
    // Only take keyboard focus while open so Esc works without stealing
    // focus from apps when closed.
    focusable: controller.open
    color: "transparent"
    // Permanently mapped so the 40ms fade runs on a live surface (same
    // regime as TaskTile hover and PreviewCard close button) instead of
    // getting eaten by Wayland surface mapping / 1.25x fractional-scale
    // negotiation (lead dev diagnosis 2026-12-23).
    visible: true

    // Closed: subtract the full surface rect so clicks pass straight
    // through. Open: null mask = full surface receives input (outside
    // clicks close).
    mask: controller.open ? null : emptyMask

    Region {
        id: emptyMask
        intersection: Intersection.Subtract
        x: 0
        y: 0
        width: controller.screen.width
        height: controller.screen.height
    }

    // Central hide policy for the submenu (fix for the "submenu disappears
    // mid-selection" report, 2026-12-24; lead-dev review same day): every
    // hover exit re-checks whether the pointer is still inside ANY keep-open
    // region — the submenu rect (subHover, blocking:false → hovered across
    // the whole rect regardless of child MouseAreas) or the hover corridor
    // (bridgeArea). Sibling hover-area event order is not guaranteed, so a
    // bare restart() on one area's exit could leave the timer running while
    // another area's enter is still pending — the mutual checks make every
    // exit path safe.
    function armHideIfOutside() {
        if (!subHover.hovered && !bridgeArea.containsMouse)
            controller.submenuHideTimer.restart()
    }

    // Full-screen input shield: clicks that miss the menu close it (§7.6).
    MouseArea {
        id: shield
        anchors.fill: parent
        enabled: controller.open
        onClicked: controller.close()
    }

    // Hover corridor between the menu rect and the submenu rect. The strip
    // (menuPad + gap wide) used to belong to no hover area at all: leaving the
    // parent row armed the 300 ms hide timer, and a slow or diagonal traverse
    // — aiming at an item far from the parent row's y, e.g. "Move To Current
    // Desktop" or "Move" — could outlast it, closing the submenu under the
    // cursor mid-selection. This invisible area spans that corridor plus a few
    // px of seam overlap into both rects; entering cancels the hide timer,
    // exiting arms it only when nothing else keeps the submenu open. Z-order:
    // above the shield, below menuRoot/subMenu — clicks on the menu's own
    // padding still hit menuBg (swallow), and only true gap clicks land here
    // (outside-click close, shield parity). Flip-aware: mirrored to the
    // submenu's right side when the submenu opens left of the menu.
    Item {
        id: hoverBridge
        visible: controller.submenuOpen && menuWin.subIdx >= 0
        readonly property bool flipped: subMenu.x < menuRoot.x
        x: flipped ? subMenu.x + subMenu.width - 4
                   : menuRoot.x + menuRoot.width - menuWin.menuPad - 1
        width: menuWin.menuPad + menuWin.gap + 5
        y: Math.min(menuRoot.y, subMenu.y) - 2
        height: Math.max(menuRoot.y + menuRoot.height, subMenu.y + subMenu.height) - y + 2
        MouseArea {
            id: bridgeArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: controller.close()   // true-gap click = outside click
            onEntered: controller.submenuHideTimer.stop()
            onExited: armHideIfOutside()
        }
    }

    // Keyboard (§7.6/§7.17/§7.18): Esc closes — submenu first when one is
    // open; Up/Down move within the main list or the open submenu; Enter
    // triggers the selected row; Right opens its submenu; Left backs out of
    // a submenu. The surface is focusable; this catcher takes focus so key
    // events reach the handler.
    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (controller.submenuOpen) controller.closeSubmenu()
            else controller.close()
        }
        Keys.onUpPressed:     moveSelection(-1)
        Keys.onDownPressed:   moveSelection(+1)
        Keys.onReturnPressed: controller.triggerSelected()
        Keys.onEnterPressed:  controller.triggerSelected()
        Keys.onRightPressed:  controller.openSubmenuForSelected()
        Keys.onLeftPressed:   controller.closeSubmenu()
    }

    function moveSelection(delta) {
        if (controller.submenuOpen) controller.moveSub(delta)
        else controller.moveMain(delta)
    }

    // --- menu rect geometry (aligned to the tile, clamped to screen) ---
    readonly property real tileW: controller.tile !== null ? controller.tile.width : 0
    readonly property real tileX: controller.tileSceneX(controller.tile)
    readonly property real tileY: controller.tileSceneY(controller.tile)

    Item {
        id: menuRoot
        width: Math.max(menuWin.tileW,
                        contentCol.implicitWidth + 2 * menuWin.menuPad)
        height: contentCol.implicitHeight + 2 * menuWin.menuPad
        // Hidden (and inert) while closed; stays visible only while
        // opaque/fading (openFade below drives opacity).
        visible: opacity > 0
        opacity: 0
        x: menuWin.horizontal
            ? Math.max(menuWin.gap,
                Math.min(controller.screen.width - menuWin.gap - width, menuWin.tileX))
            : (Config.edge === "left"
                ? Config.thickness + menuWin.gap
                : controller.screen.width - Config.thickness - menuWin.gap - width)
        y: menuWin.horizontal
            ? (Config.edge === "bottom"
                ? Math.max(menuWin.gap,
                    controller.screen.height - Config.thickness - menuWin.gap
                    - height - menuWin.verticalNudge)
                : Config.thickness + menuWin.gap)
            : Math.max(menuWin.gap,
                Math.min(controller.screen.height - menuWin.gap - height, menuWin.tileY))

        Rectangle {
            id: menuBg
            anchors.fill: parent
            radius: menuWin.menuRadius
            // Bar background colour (user request 2026-12-23): the live
            // [Colors:Window] BackgroundNormal token, so the menu follows
            // colour-scheme changes like the bar does (FR-9).
            color: Theme.backgroundColor
            border.color: Qt.rgba(Theme.textColor.r, Theme.textColor.g,
                                  Theme.textColor.b, 0.3)
            border.width: 1
            // Swallow background clicks: inside-menu non-item clicks are not
            // "outside clicks" (stock menus swallow them too).
            MouseArea {
                anchors.fill: parent
                onClicked: { /* swallow */ }
            }
        }

        // ColumnLayout (not Column): Column's implicit size is derived from
        // children's *width*, which closed a binding tautology here
        // (menuRoot.width <- implicitWidth <- child widths <- contentCol.width
        // <- menuRoot.width) and made Qt's positioner skip zero-width rows
        // (qquickpositioners.cpp). ColumnLayout sizes from children's
        // implicitWidth and stretches rows via Layout.fillWidth — lead dev
        // review 2026-12-23. spacing: 0 matches Column's default.
        ColumnLayout {
            id: contentCol
            x: menuWin.menuPad
            y: menuWin.menuPad
            width: menuRoot.width - 2 * menuWin.menuPad
            spacing: 0
            Repeater {
                model: controller.items
                delegate: MenuRow { d: modelData; selected: controller.selIdx === index; Layout.fillWidth: true }
            }
        }
    }

    // Explicit 40ms fade-in, armed when open flips true. A one-shot
    // animation rather than a symmetric Behavior: close() clears the
    // items immediately, so a Behavior would flicker empty on close (or
    // need a guard vulnerable to binding-order races). The surface is
    // permanently mapped, so these 40ms are actually displayed.
    NumberAnimation {
        id: openFade
        target: menuRoot
        property: "opacity"
        from: 0
        to: 1
        duration: Theme.dur(40)   // §7.18 reduced motion: scaled by AnimationDurationFactor
        easing.type: Easing.OutQuad
    }

    Connections {
        target: controller
        function onOpenChanged() {
            if (controller.open) {
                keyCatcher.forceActiveFocus()
                openFade.restart()
            } else {
                openFade.stop()
                menuRoot.opacity = 0
                // §7.18: when the menu was opened from the bar's keyboard
                // focus mode, hand keyboard focus back to the bar on close
                // (FocusService.enter re-grants via the focusable change).
                if (FocusService.active) FocusService.enter(FocusService.activeBar)
            }
        }
    }

    // --- submenu rect (any kind; same surface, beside the menu) ---
    // Anchor: the OPEN submenu's parent row centre, right of the menu rect
    // (flipped left near the right screen edge). Row heights are uniform, so
    // the anchor is computed from the descriptor list without item references.
    // The parent must be matched by submenuKind — anchoring every submenu to
    // the first submenu row put More/Activity panels where Move-to-Desktop's
    // used to be (user report 2026-12-23, Phase 8c).
    readonly property int subIdx: {
        const kind = controller.submenuKind
        if (kind !== "") {
            for (let i = 0; i < controller.items.length; ++i) {
                const it = controller.items[i]
                if (it.submenu && it.submenuKind === kind) return i
            }
        }
        for (let i = 0; i < controller.items.length; ++i)
            if (controller.items[i].submenu) return i
        return -1
    }
    readonly property real subAnchorY: {
        let y = menuRoot.y + menuWin.menuPad
        for (let i = 0; i < subIdx; ++i) {
            const k = controller.items[i].kind
            y += k === "sep" ? menuWin.sepH : menuWin.itemH
        }
        return y + menuWin.itemH / 2
    }

    Item {
        id: subMenu
        visible: controller.submenuOpen
        width: subCol.implicitWidth + 2 * menuWin.menuPad
        height: subCol.implicitHeight + 2 * menuWin.menuPad
        // Fades in with the same 40ms curve when the submenu opens.
        opacity: controller.submenuOpen ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: Theme.dur(40); easing.type: Easing.OutQuad }
        }
        x: {
            const rightEdge = menuRoot.x + menuRoot.width + menuWin.gap
            if (rightEdge + width <= controller.screen.width - menuWin.gap)
                return rightEdge
            // Flip left of the menu rect.
            return Math.max(menuWin.gap, menuRoot.x - width - menuWin.gap)
        }
        y: Math.max(menuWin.gap,
            Math.min(controller.screen.height - menuWin.gap - height,
                     menuWin.subAnchorY - height / 2))

        Rectangle {
            id: subBg
            anchors.fill: parent
            radius: menuWin.menuRadius
            color: Theme.backgroundColor
            border.color: Qt.rgba(Theme.textColor.r, Theme.textColor.g,
                                  Theme.textColor.b, 0.3)
            border.width: 1
            // Background swallow ONLY (lead dev review 2026-12-24). Hover
            // tracking lives in subHover: Qt 6 MouseArea hover is
            // topmost-consumption, so a child rowMouse taking the cursor
            // fires this area's onExited — which used to restart the hide
            // timer while the pointer sat on a submenu row (spurious exits on
            // enabled-row crossings, disabled rows and separators). With
            // hoverEnabled removed, clicks are still swallowed here.
            MouseArea {
                anchors.fill: parent
                onClicked: { /* swallow */ }
            }
        }

        // ColumnLayout for the same reason as contentCol above: the old
        // Column width chain (subMenu.width <- subCol.implicitWidth <-
        // child widths <- subCol.width) was a tautology that left every row
        // at width 0, so the positioner skipped them all and the submenu
        // collapsed to the 12x12 padding stub (lead dev diagnosis
        // 2026-12-23, BRIEF-submenu-empty-bug.md).
        ColumnLayout {
            id: subCol
            x: menuWin.menuPad
            y: menuWin.menuPad
            width: subMenu.width - 2 * menuWin.menuPad
            spacing: 0
            Repeater {
                model: controller.submenuItems
                delegate: MenuRow { d: modelData; inSubmenu: true; selected: controller.subSelIdx === index; Layout.fillWidth: true }
            }
        }

        // Hover tracking for the whole submenu rect: row MouseAreas sit above
        // subBg's MouseArea, so leaving a row into the padding gap used to
        // miss subBg's onExited and could hide the submenu under the cursor
        // (lead dev note 2026-12-23). HoverHandler tracks the full rect
        // regardless of the child MouseAreas.
        HoverHandler {
            id: subHover
            onHoveredChanged: {
                if (hovered) controller.submenuHideTimer.stop()
                else if (controller.submenuOpen) armHideIfOutside()
            }
        }
    }

    // --- one menu row (item or separator), shared by menu + submenu ---
    component MenuRow: Item {
        property var d
        // True for submenu rows (lead dev review 2026-12-24): submenu rows
        // only cancel the hide timer on enter and never arm it on exit —
        // subHover + hoverBridge cover leaving the submenu as a whole.
        property bool inSubmenu: false
        // §7.18 keyboard selection (Phase 8g): set by the Repeater delegate
        // from the controller's selIdx / subSelIdx (delegates expose index).
        property bool selected: false
        // Defensive default: an undefined modelData renders as a separator
        // (invisible) instead of throwing.
        readonly property var dd: d !== undefined ? d : { kind: "sep" }
        readonly property bool isSep: dd.kind === "sep"
        readonly property bool rowEnabled: !isSep && dd.enabled
        readonly property string markText: isSep ? ""
            : (dd.submenu ? "\u25B8" : (dd.checkable && dd.checked ? "\u2713" : ""))
        readonly property real labelX: menuWin.rowPad
            + (isSep || dd.icon === "" ? 0 : menuWin.iconSize + 8)

        // §7.18: the press action is the row click path (shared with
        // rowMouse so AT and pointer never diverge). The enabled guard
        // mirrors what MouseArea's `enabled` blocks for mouse clicks.
        function triggerRow() {
            if (!rowEnabled) return
            const d = dd
            if (d.submenu) {
                // §7.17: each submenu parent carries its kind ("desktop",
                // "activity", "launcherActivity", "more").
                controller.toggleSubmenu(d.submenuKind || "desktop")
                return
            }
            Actions.menuAction(d.actionId, d.payload, controller.tile)
            controller.close()
        }

        Accessible.ignored: isSep
        Accessible.role: Accessible.MenuItem
        Accessible.name: isSep ? "" : dd.text
        Accessible.checkable: !isSep && !!dd.checkable
        Accessible.checked: !isSep && !!dd.checked
        // QML accessibility has no "enabled" state channel; convey disabled
        // rows through the description instead.
        Accessible.description: isSep ? ""
            : (!rowEnabled ? "currently unavailable"
               : (dd.submenu ? "opens submenu" : ""))
        Accessible.onPressAction: triggerRow()

        implicitWidth: isSep ? 0
            : (labelX + label.implicitWidth
               + (markText !== "" ? mark.implicitWidth + 12 : 0)
               + menuWin.rowPad)
        // implicitHeight (not height): ColumnLayout sizes children from
        // implicitHeight / Layout.preferredHeight and ignores direct height
        // assignments (lead dev review 2026-12-23).
        implicitHeight: isSep ? menuWin.sepH : menuWin.itemH

        // Hover highlight: brighter version of the menu background (user
        // request 2026-12-23). The row MouseArea never sets cursorShape —
        // the cursor stays an arrow (user request).
        // NOTE: MouseArea exposes containsMouse, not HoverHandler's `hovered`.
        Rectangle {
            visible: !parent.isSep && rowMouse.containsMouse && parent.rowEnabled
            anchors.fill: parent
            radius: menuWin.menuRadius
            color: menuWin.rowHoverColor
        }

        // §7.18 selection ring: same accent-border language as the bar focus
        // ring, so keyboard selection reads consistently across surfaces.
        Rectangle {
            visible: parent.selected && !parent.isSep
            anchors.fill: parent
            radius: menuWin.menuRadius
            color: "transparent"
            border.width: 2
            border.color: Theme.accentColor
        }

        // Separator line.
        Rectangle {
            visible: parent.isSep
            x: menuWin.rowPad
            width: parent.width - 2 * menuWin.rowPad
            height: 1
            anchors.verticalCenter: parent.verticalCenter
            // Text-colour-derived so category groups stay visible on any
            // scheme (light or dark).
            color: Qt.rgba(Theme.textColor.r, Theme.textColor.g,
                           Theme.textColor.b, 0.3)
        }

        Image {
            visible: !parent.isSep && parent.dd.icon !== ""
            x: menuWin.rowPad
            y: (parent.height - menuWin.iconSize) / 2
            width: menuWin.iconSize
            height: menuWin.iconSize
            sourceSize: Qt.size(menuWin.iconSize, menuWin.iconSize)
            source: visible ? Quickshell.iconPath(parent.dd.icon) : ""
        }

        Text {
            id: label
            visible: !parent.isSep
            x: parent.labelX
            anchors.verticalCenter: parent.verticalCenter
            // Separator items carry no text field; guard against undefined.
            text: parent.isSep ? "" : parent.dd.text
            // Bar label colour (same token as TaskTile labels); disabled =
            // faded text colour, scheme-adaptive.
            color: parent.rowEnabled ? Theme.textColor
                                     : Qt.rgba(Theme.textColor.r, Theme.textColor.g,
                                               Theme.textColor.b, 0.45)
            font.family: Theme.fontFamily
            font.pointSize: Theme.fontPointSize
        }

        Text {
            id: mark
            visible: parent.markText !== ""
            anchors.right: parent.right
            anchors.rightMargin: menuWin.rowPad
            anchors.verticalCenter: parent.verticalCenter
            text: parent.markText
            color: parent.markText === "\u25B8" ? Theme.textColor : Theme.accentColor
            font.family: Theme.fontFamily
            font.pointSize: Theme.fontPointSize
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: parent.rowEnabled
            hoverEnabled: true
            onClicked: parent.triggerRow()
            onEntered: {
                if (parent.inSubmenu) {
                    controller.submenuHideTimer.stop()
                    return
                }
                if (parent.dd.submenu) {
                    const kind = parent.dd.submenuKind || "desktop"
                    controller.submenuHideTimer.stop()
                    // Re-entering the already-open parent row must not
                    // rebuild the submenu (lead dev review 2026-12-24).
                    if (!controller.submenuOpen || controller.submenuKind !== kind)
                        controller.queueSubmenu(kind)
                } else if (!controller.submenuOpen) {
                    // Moving onto a non-submenu item cancels any queued
                    // submenu open (stock hover-queue parity). Without this,
                    // a quick sweep past a parent row pops the submenu late,
                    // far from where the pointer ended up.
                    // NOTE: while a submenu IS open, deliberately do NOT stop
                    // submenuHideTimer here — settling on a sibling main-menu
                    // row must close the submenu after 300 ms (negative test
                    // #5); fast diagonal cuts into hoverBridge/subHover still
                    // cancel it via those areas' enters.
                    controller.submenuEnterTimer.stop()
                }
            }
            onExited: {
                if (!parent.inSubmenu && parent.dd.submenu) {
                    // Queue cancelled when the pointer leaves before the
                    // 250 ms enter timer fires (phantom-open fix).
                    if (!controller.submenuOpen)
                        controller.submenuEnterTimer.stop()
                    armHideIfOutside()
                }
            }
        }
    }
}
