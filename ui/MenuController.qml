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

    // --- submenu state ---
    // Kinds: "desktop" (Move to Desktop), "activity" (Move to Activity, §7.17),
    // "launcherActivity" (Show launcher on, §7.17), "more" (More, §7.17).
    property bool submenuOpen: false
    property var submenuItems: []
    property string submenuKind: ""
    property string pendingSubmenuKind: ""

    // §7.17/§7.18 keyboard selection (Phase 8g): indices into items /
    // submenuItems, -1 = nothing selected yet. Navigation skips separators
    // and disabled rows and clamps at the ends (KDE menus do not wrap).
    property int selIdx: -1
    property int subSelIdx: -1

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
        ctrl.submenuKind = ""
        ctrl.pendingSubmenuKind = ""
        ctrl.selIdx = firstSelectable(built)
        ctrl.subSelIdx = -1
        ctrl.open = true
        Log.log("menu", "open row " + t.rowIndex + " (" + t.appName + ", " +
                 built.length + " item(s), " + ctrl.jumpActions.length +
                 " jump-list)")
    }

    function close() {
        if (!ctrl.open) return
        Log.log("menu", "close")
        ctrl.open = false
        ctrl.selIdx = -1
        ctrl.subSelIdx = -1
        ctrl.submenuOpen = false
        ctrl.submenuEnterTimer.stop()
        ctrl.submenuHideTimer.stop()
        ctrl.items = []
        ctrl.submenuItems = []
        ctrl.jumpActions = []
        ctrl.tile = null
    }

    // --- submenus ---
    // Click on a submenu parent row toggles its submenu; hover queues it via
    // the enter timer (TaskContextMenu MenuRow). `kind` selects the builder.
    function toggleSubmenu(kind) {
        if (ctrl.submenuOpen && ctrl.submenuKind === kind) {
            ctrl.submenuOpen = false
            ctrl.subSelIdx = -1
        } else {
            ctrl.pendingSubmenuKind = kind
            ctrl.openSubmenu()
        }
    }

    function queueSubmenu(kind) {
        ctrl.pendingSubmenuKind = kind
        ctrl.submenuEnterTimer.restart()
    }

    function openSubmenu() {
        if (ctrl.tile === null) return
        ctrl.submenuEnterTimer.stop()
        ctrl.submenuHideTimer.stop()
        const kind = ctrl.pendingSubmenuKind !== "" ? ctrl.pendingSubmenuKind : "desktop"
        ctrl.submenuItems = buildSubmenu(ctrl.tile, kind)
        ctrl.submenuKind = kind
        ctrl.submenuOpen = true
        Log.log("menu", "submenu '" + kind + "' built: " + describeItems(ctrl.submenuItems))
        ctrl.subSelIdx = firstSelectable(ctrl.submenuItems)
    }

    // --- keyboard navigation (§7.17/§7.18, Phase 8g) ---
    // First selectable (non-separator, enabled) index of a descriptor list,
    // or -1 when the list has none.
    function firstSelectable(list) {
        for (let i = 0; i < list.length; ++i) {
            const d = list[i]
            if (d.kind !== "sep" && d.enabled) return i
        }
        return -1
    }

    // Scan from `current + delta` toward the list end, skipping separators
    // and disabled rows; -1 when the end is reached (menus do not wrap).
    function scanSelectable(list, current, delta) {
        let i = current + delta
        while (i >= 0 && i < list.length) {
            const d = list[i]
            if (d.kind !== "sep" && d.enabled) return i
            i += delta
        }
        return -1
    }

    function moveMain(delta) {
        if (!ctrl.open) return
        const next = scanSelectable(ctrl.items, ctrl.selIdx, delta)
        if (next >= 0) ctrl.selIdx = next
    }

    function moveSub(delta) {
        if (!ctrl.submenuOpen) return
        const next = scanSelectable(ctrl.submenuItems, ctrl.subSelIdx, delta)
        if (next >= 0) ctrl.subSelIdx = next
    }

    // Trigger the selected row exactly like its click (MenuRow.triggerRow).
    function triggerSelected() {
        if (!ctrl.open) return
        const list = ctrl.submenuOpen ? ctrl.submenuItems : ctrl.items
        const idx = ctrl.submenuOpen ? ctrl.subSelIdx : ctrl.selIdx
        const d = (idx >= 0 && idx < list.length) ? list[idx] : null
        if (d === null || d.kind === "sep" || !d.enabled) return
        if (d.submenu) {
            ctrl.toggleSubmenu(d.submenuKind || "desktop")
            return
        }
        Actions.menuAction(d.actionId, d.payload, ctrl.tile)
        ctrl.close()
    }

    // Open the selected row's submenu immediately (keyboard Right — no hover
    // timer). No-op unless the row is an enabled submenu parent.
    function openSubmenuForSelected() {
        if (!ctrl.open || ctrl.submenuOpen) return
        const d = ctrl.selIdx >= 0 ? ctrl.items[ctrl.selIdx] : null
        if (d === null || !d.submenu || !d.enabled) return
        ctrl.pendingSubmenuKind = d.submenuKind || "desktop"
        ctrl.openSubmenu()
    }

    // Close only the open submenu (keyboard Left, or Esc with a submenu open);
    // the main-list selection stays on the parent row.
    function closeSubmenu() {
        if (!ctrl.submenuOpen) return
        Log.log("menu", "submenu closed (keyboard)")
        ctrl.submenuOpen = false
        ctrl.subSelIdx = -1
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
        // §7.17 activity gates (stock visibility rules). Activity state lives
        // in DesktopService (service layer, §5.1; it instantiates
        // TaskManager.ActivityInfo — see its header note).
        const numActivities = DesktopService.runningActivityCount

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
                                 { submenu: true, submenuKind: "desktop" }))
            // §7.17 Move to Activity ▸ (stock label "Show in Activities"; the
            // spec name wins, divergence documented in REPORT.md). Stock gate:
            // more than one running activity, windows/groups only.
            if (numActivities > 1)
                secB.push(mkItem("Move to Activity", "activities", "",
                                 { submenu: true, submenuKind: "activity" }))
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
            // §7.17 More ▸ (stock parity for windows/groups). Keep Above /
            // Maximize / Minimize stay inline per the approved §7.6 layout —
            // More carries only what is NOT already surfaced (divergence from
            // stock's duplicated entries documented in REPORT.md). Icon is
            // the stock name; resolution is probe-logged (symbolic-only in
            // breeze 5.116 — swapped if iconPath returns empty).
            secB.push(mkItem("More", "view-more-symbolic", "",
                             { submenu: true, submenuKind: "more" }))
        }

        // Section C: Pin/Unpin (mutually exclusive, stock parity; launchers
        // only get Unpin; startups neither). URL via the §7.5 role chain.
        const secC = []
        if (!isStartup) {
            const url = Actions.launcherUrlFor(m)
            if (url !== "") {
                if (isLauncher) {
                    secC.push(mkItem("Unpin from Task Manager", "window-unpin",
                                     "unpin"))
                    // §7.17 Show launcher on ▸ for pinned launchers (all our
                    // launcher rows are pins). Stock gates the activity variant
                    // at >= 2 running activities; with one activity a binding
                    // is meaningless, so the item stays hidden.
                    if (numActivities > 1)
                        secC.push(mkItem("Show launcher on", "activities", "",
                                         { submenu: true, submenuKind: "launcherActivity" }))
                } else if (PinStore.contains(url)) {
                    secC.push(mkItem("Unpin from Task Manager", "window-unpin",
                                     "unpin"))
                } else {
                    secC.push(mkItem("Pin to Task Manager", "window-pin", "pin"))
                }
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

    // Submenu dispatch (§7.17 kinds). The desktop builder is the Phase 6
    // Move-to-Desktop submenu (stock virtualDesktops; §7.7:
    // requestVirtualDesktops(idx, [id]); All Desktops = empty list).
    function buildSubmenu(t, kind) {
        if (kind === "activity") return buildActivitySubmenu(t)
        if (kind === "launcherActivity") return buildLauncherActivitySubmenu(t)
        if (kind === "more") return buildMoreSubmenu(t)
        return buildDesktopSubmenu(t)
    }

    function buildDesktopSubmenu(t) {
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

    // §7.17 Move to Activity ▸ — stock "Show in Activities" semantics ported
    // verbatim (ContextMenu.qml master lines ~395-480) with snapshot state:
    //   1. Add To Current Activity (joins current to the existing set)
    //   2. All Activities (empty list = all; unchecking restricts to current)
    //   3. per running activity: checkable add/remove membership
    //   4. "Move to <name>" — replace the set with one activity (skipped when
    //      that activity is already the only one)
    function buildActivitySubmenu(t) {
        const m = t.taskModel
        const acts = toArray(m.Activities)
        const cur = String(DesktopService.currentActivity)
        const items = []
        items.push(mkItem("Add To Current Activity", "", "setActivities",
                          { enabled: acts.length > 0 && acts.indexOf(cur) < 0,
                            payload: { activities: acts.concat([cur]) } }))
        items.push(mkItem("All Activities", "", "setActivities",
                          { checkable: true, checked: acts.length === 0,
                            payload: { activities: acts.length === 0 ? [cur] : [] } }))
        items.push({ kind: "sep" })
        const running = toArray(DesktopService.runningActivityNames())
        for (let i = 0; i < running.length; ++i) {
            const id = String(running[i])
            const has = acts.indexOf(id) >= 0
            let next
            if (has) {
                next = acts.slice()
                next.splice(next.indexOf(id), 1)
            } else {
                next = acts.concat([id])
            }
            items.push(mkItem(String(DesktopService.activityName(id)),
                              String(DesktopService.activityIcon(id)),
                              "setActivities",
                              { checkable: true, checked: has,
                                payload: { activities: next } }))
        }
        items.push({ kind: "sep" })
        for (let i = 0; i < running.length; ++i) {
            const id = String(running[i])
            if (acts.length === 1 && acts[0] === id) continue
            items.push(mkItem("Move to " + String(DesktopService.activityName(id)),
                              String(DesktopService.activityIcon(id)), "setActivities",
                              { payload: { activities: [id] } }))
        }
        return items
    }

    // §7.17 Show launcher on ▸ (pinned launchers). Master semantics ported
    // exactly: every row (including "On All Activities", whose id is the
    // null-uuid marker) is a plain checkable toggle — newly checked ADDS the
    // binding, unchecked REMOVES it. 6.6.6 storage uses the all-zeros uuid for
    // "all activities" (probe-verified); DesktopService.activityNullUuid
    // resolves it (property if present, probe-derived constant otherwise).
    function buildLauncherActivitySubmenu(t) {
        const m = t.taskModel
        const url = m.LauncherUrlWithoutIcon
        const bound = toArray(TaskService.launcherActivities(url))
        const nullUuid = DesktopService.activityNullUuid
        const hasNull = bound.indexOf(nullUuid) >= 0
        const items = []
        items.push(mkItem("On All Activities", "", "launcherActivityToggle",
                          { checkable: true, checked: hasNull,
                            payload: { url: url, activityId: nullUuid,
                                      checked: hasNull } }))
        if (DesktopService.runningActivityCount > 1) {
            const cur = String(DesktopService.currentActivity)
            items.push(mkItem("On The Current Activity", String(DesktopService.activityIcon(cur)),
                              "launcherActivityToggle",
                              { checkable: true, checked: bound.indexOf(cur) >= 0,
                                payload: { url: url, activityId: cur,
                                          checked: bound.indexOf(cur) >= 0 } }))
            items.push({ kind: "sep" })
            const running = toArray(DesktopService.runningActivityNames())
            for (let i = 0; i < running.length; ++i) {
                const id = String(running[i])
                const has = bound.indexOf(id) >= 0
                items.push(mkItem(String(DesktopService.activityName(id)),
                                  String(DesktopService.activityIcon(id)),
                                  "launcherActivityToggle",
                                  { checkable: true, checked: has,
                                    payload: { url: url, activityId: id, checked: has } }))
            }
        }
        return items
    }

    // §7.17 More ▸ — stock More-menu parity for the items NOT already inline
    // (§7.6 keeps Keep Above / Minimize / Maximize on the main menu). Move and
    // Resize are interactive KWin operations (Esc exits); Shade appears only
    // when the shadeable role is true (KWin 6 may not support shading);
    // No Titlebar and Frame uses requestToggleNoBorder (public in 6.6.6 —
    // included per spec). Stock icon "edit-none-border" does not exist in
    // breeze 5.116 → that row renders without an icon (probe logs it).
    function buildMoreSubmenu(t) {
        const m = t.taskModel
        const items = []
        items.push(mkItem("Move", "transform-move", "moveWindow",
                          { enabled: !!m.IsMovable }))
        items.push(mkItem("Resize", "transform-scale", "resizeWindow",
                          { enabled: !!m.IsResizable }))
        items.push(mkItem("Keep Below", "window-keep-below", "toggleKeepBelow",
                          { checkable: true, checked: !!m.IsKeepBelow }))
        items.push(mkItem("Fullscreen", "view-fullscreen", "toggleFullScreen",
                          { checkable: true, checked: !!m.IsFullScreen }))
        if (m.IsShadeable)
            items.push(mkItem("Shade", "window-shade", "toggleShaded",
                              { checkable: true, checked: !!m.IsShaded }))
        if (m.CanSetNoBorder)
            items.push(mkItem("No Titlebar and Frame", "", "toggleNoBorder",
                              { checkable: true, checked: !!m.HasNoBorder }))
        return items
    }

    // QML list roles / QStringList results normalised to plain JS string
    // arrays so indexOf/slice/concat work regardless of the container type.
    function toArray(x) {
        if (x === null || x === undefined) return []
        const out = []
        for (let i = 0; i < x.length; ++i) out.push(String(x[i]))
        return out
    }

    // Human-readable item list for log lines (menu + IPC probes).
    function describeItems(items) {
        const parts = []
        for (let i = 0; i < items.length; ++i) {
            const it = items[i]
            if (it.kind === "sep") { parts.push("---"); continue }
            let s = it.text
            if (it.submenu) s += " ▸[" + (it.submenuKind || "?") + "]"
            if (it.checkable) s += it.checked ? " ✓" : " ·"
            if (!it.enabled) s += " [off]"
            parts.push(s)
        }
        return parts.join(" | ")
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
