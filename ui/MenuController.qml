import QtQuick
import qs.core
import qs.services

// Per-screen context-menu state machine (spec §7.6, Phase 6). One instance
// per screen, created in shell.qml's Variants delegate (same pattern as
// PreviewController). Tiles report right-clicks through Taskbar.menuController;
// TaskContextMenu owns the surface and renders the snapshots built here.
//
// Stock parity notes (plasma-desktop ContextMenu.qml, Plasma/6.6, vendored in
// kde-ref/applet):
//   - Item order follows spec §7.6 (jump-list -> Open New Window -> sep ->
//     window actions -> sep -> Pin/Unpin -> Close). Stock actually keeps
//     Keep Above/Minimize/Maximize under "More" (Phase 8c) and puts a
//     separator before Close; divergences are noted in REPORT.md.
//   - Visibility/enabled rules mirror the stock role conditions verbatim
//     (CanLaunchNewInstance, IsVirtualDesktopsChangeable, IsClosable, ...).
//   - Jump-list items are the .desktop entry's Actions (stock:
//     KService::serviceByDesktopPath -> service->actions()); stock's
//     systemsettings special case is deliberately not ported.
//   - Item state is a snapshot taken at open time (stock rebinds live via
//     tasksModel.data(); menus are short-lived — revisit if it matters).
QtObject {
    id: ctrl

    // --- injected by shell.qml ---
    required property var screen        // Quickshell screen info (output)
    property Item anchorItem: null      // taskbar root item (tile coord mapping)

    // --- state ---
    property bool open: false
    property Item tile: null            // the tile the menu was opened from
    property var items: []              // top-level item descriptors
    property var jumpActions: []        // DesktopAction list of the open tile

    // --- submenu state (Move to Desktop) ---
    property bool submenuOpen: false
    property var submenuItems: []

    property Timer submenuEnterTimer: Timer {
        interval: 250
        repeat: false
        onTriggered: ctrl.openSubmenu()
    }
    property Timer submenuHideTimer: Timer {
        interval: 300
        repeat: false
        onTriggered: ctrl.submenuOpen = false
    }

    function openFor(t) {
        if (t === null || t === undefined) return
        ctrl.jumpActions = AppInfo.jumpActionsFor(t.taskModel.AppId)
        const built = buildItems(t, ctrl.jumpActions)
        if (built.length === 0) {
            Log.log("menu", "no menu items for row " + t.rowIndex +
                     " (" + t.appName + ") — not opening")
            return
        }
        ctrl.items = built
        ctrl.tile = t
        ctrl.submenuOpen = false
        ctrl.submenuItems = []
        ctrl.open = true
        Log.log("menu", "open row " + t.rowIndex + " (" + t.appName + ", " +
                 built.length + " item(s), " + ctrl.jumpActions.length +
                 " jump-list)")
    }

    function close() {
        if (!ctrl.open) return
        Log.log("menu", "close")
        ctrl.open = false
        ctrl.submenuOpen = false
        ctrl.submenuEnterTimer.stop()
        ctrl.submenuHideTimer.stop()
        ctrl.items = []
        ctrl.submenuItems = []
        ctrl.jumpActions = []
        ctrl.tile = null
    }

    // --- submenu (Move to Desktop) ---
    function toggleSubmenu() {
        if (ctrl.submenuOpen) ctrl.submenuOpen = false
        else ctrl.openSubmenu()
    }

    function openSubmenu() {
        if (ctrl.tile === null) return
        ctrl.submenuEnterTimer.stop()
        ctrl.submenuHideTimer.stop()
        ctrl.submenuItems = buildSubmenu(ctrl.tile)
        ctrl.submenuOpen = true
        Log.log("menu", "submenu built: " + ctrl.submenuItems.length + " item(s)")
    }

    // --- geometry helpers ---
    // Tile position in anchor-item scene coords. A full-span edge-anchored
    // panel's scene coords equal screen coords along the panel axis (same
    // derivation as PreviewController.tileCenter).
    function tileSceneX(t) {
        if (t === null || t === undefined || ctrl.anchorItem === null) return 0
        const p = t.mapToItem(null, 0, 0)
        const o = ctrl.anchorItem.mapToItem(null, 0, 0)
        return p.x - o.x
    }
    function tileSceneY(t) {
        if (t === null || t === undefined || ctrl.anchorItem === null) return 0
        const p = t.mapToItem(null, 0, 0)
        const o = ctrl.anchorItem.mapToItem(null, 0, 0)
        return p.y - o.y
    }

    // --- item builders ---
    // Item descriptor: { kind: "sep" } | { kind: "item", text, icon, enabled,
    // checkable, checked, actionId, payload, submenu }.
    function buildItems(t, jumps) {
        const m = t.taskModel
        const isLauncher = !!m.IsLauncher
        const isStartup = !!m.IsStartup
        const isGroup = !!m.IsGroupParent

        // Section A: jump-list actions, then Open New Window.
        const secA = []
        for (let i = 0; i < jumps.length; ++i) {
            const a = jumps[i]
            secA.push(mkItem(a.name, a.icon, "desktopAction", { payload: a }))
        }
        if (m.CanLaunchNewInstance)
            secA.push(mkItem("Open New Window", "window-new", "newInstance"))

        // Section B: per-window actions (windows and groups; never
        // launchers/startups — stock visibility: !IsLauncher && !IsStartup).
        const secB = []
        if (!isLauncher && !isStartup) {
            if (DesktopService.count > 1 && m.IsVirtualDesktopsChangeable)
                secB.push(mkItem("Move to Desktop", "virtual-desktops", "",
                                 { submenu: true }))
            // Icons: Breeze names verified against breeze-icons 5.116 on
            // disk (user request 2026-12-23: an icon next to every action).
            secB.push(mkItem("Keep Above", "window-keep-above", "toggleKeepAbove",
                             { checkable: true, checked: !!m.IsKeepAbove }))
            // §7.6 labels toggle with state (stock uses static labels plus
            // checkmarks under "More"; Phase 8c may reconcile).
            secB.push(mkItem(m.IsMinimized ? "Restore" : "Minimize",
                             m.IsMinimized ? "window-restore" : "window-minimize",
                             "toggleMinimize", { enabled: !!m.IsMinimizable }))
            secB.push(mkItem(m.IsMaximized ? "Restore" : "Maximize",
                             m.IsMaximized ? "window-restore" : "window-maximize",
                             "toggleMaximize", { enabled: !!m.IsMaximizable }))
        }

        // Section C: Pin/Unpin (mutually exclusive, stock parity; launchers
        // only get Unpin; startups neither). URL via the §7.5 role chain.
        const secC = []
        if (!isStartup) {
            const url = Actions.launcherUrlFor(m)
            if (url !== "") {
                if (isLauncher || PinStore.contains(url))
                    secC.push(mkItem("Unpin from Task Manager", "window-unpin",
                                     "unpin"))
                else
                    secC.push(mkItem("Pin to Task Manager", "window-pin", "pin"))
            }
        }

        // Section D: Close (a group closes all of its windows; stock labels
        // that "Close All").
        const secD = []
        if (!isLauncher && !isStartup)
            secD.push(mkItem(isGroup ? "Close All" : "Close", "window-close",
                             "close", { enabled: !!m.IsClosable }))

        // §7.6: separators between sections, none before Close. (Group
        // titles were added and removed the same day at the user's request;
        // separators are the settled grouping.)
        const out = []
        const addAll = (arr) => {
            for (let i = 0; i < arr.length; ++i) out.push(arr[i])
        }
        const sep = () => {
            if (out.length > 0 && out[out.length - 1].kind !== "sep")
                out.push({ kind: "sep" })
        }
        addAll(secA)
        if (secB.length > 0) { sep(); addAll(secB) }
        if (secC.length > 0) { sep(); addAll(secC) }
        addAll(secD)
        while (out.length > 0 && out[out.length - 1].kind === "sep") out.pop()
        return out
    }

    // Move-to-Desktop submenu (stock ContextMenu.qml virtualDesktops submenu;
    // §7.7: requestVirtualDesktops(idx, [id]); All Desktops = empty list).
    function buildSubmenu(t) {
        const m = t.taskModel
        const vds = m.VirtualDesktops ? m.VirtualDesktops : []
        const cur = DesktopService.currentDesktop
        const items = []
        // Stock: enabled when the window is not already on the current desktop.
        items.push(mkItem("Move To Current Desktop", "go-home", "bringToCurrent",
                          { enabled: vds.indexOf(cur) === -1 }))
        items.push(mkItem("All Desktops", "virtual-desktops", "moveToAllDesktops",
                          { checkable: true, checked: !!m.IsOnAllVirtualDesktops }))
        items.push({ kind: "sep" })
        const ids = DesktopService.desktopIds
        const names = DesktopService.desktopNames
        for (let i = 0; i < ids.length; ++i) {
            items.push(mkItem(String(names[i]), "virtual-desktops", "moveToDesktop",
                              { payload: i, checkable: true,
                                checked: vds.indexOf(String(ids[i])) !== -1 }))
        }
        items.push({ kind: "sep" })
        items.push(mkItem("New Desktop", "list-add", "newDesktop"))
        return items
    }

    function mkItem(text, icon, actionId, extra) {
        const d = {
            kind: "item",
            text: text,
            icon: icon || "",
            enabled: true,
            checkable: false,
            checked: false,
            actionId: actionId || "",
            payload: null,
            submenu: false
        }
        if (extra) {
            for (const k in extra) d[k] = extra[k]
        }
        return d
    }
}
