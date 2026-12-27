pragma Singleton

// TaskService — the shell's logged, auditable path to KWin (spec §5.1).
// Owns the shared TasksModel plus, when Config.showOnlyCurrentScreen is on,
// per-screen models filtered with filterByScreen + screenGeometry (ADR-7
// update, Phase 7; stock taskmanager parity). Virtual desktop / activity
// state lives in DesktopService, which also imports org.kde.taskmanager —
// the §5.1 rule is that only the SERVICE LAYER may import it (UI never
// does). Every KWin window action funnels through the methods at the
// bottom.
//
// Phase 7 model arguments: every funnel takes an optional trailing `m`
// (the owning TasksModel). It defaults to the shared model, so Phase 2–6
// callers are unchanged; per-screen bars pass their own model so QModelIndex
// values stay model-consistent.

import QtQuick
import Quickshell
import org.kde.taskmanager as TaskManager
import qs.core
import qs.services

Singleton {
    id: root

    TaskManager.TasksModel {
        id: model

        // --- stock taskmanager mirrors (spec §7.1) ---
        groupMode: (Config.groupApplications && !root.forceUngrouped)
            ? TaskManager.TasksModel.GroupMode.GroupApplications
            : TaskManager.TasksModel.GroupMode.GroupDisabled
        groupInline: false
        sortMode: root.sortModeEnum(Config.sortMode)
        separateLaunchers: Config.separateLaunchers
        // User request 2026-12-28: pinned launchers must stay visible while
        // their app runs. The stock icons-only default (true) filters a
        // launcher row out whenever a matching window/startup task exists
        // (tasksmodel.cpp acceptsRow, hideActivatedLaunchers) — that made
        // pins vanish the moment their window opened. Off = pins persist.
        hideActivatedLaunchers: false
        // §7.12 showOnlyMinimized: stock filterNotMinimized keeps ONLY
        // minimized rows (verified 2026-12-23 against plasma-workspace
        // taskfilterproxymodel.cpp acceptsRow). Side effect: launcher/startup
        // rows (never "minimized") drop out too — documented.
        filterNotMinimized: Config.showOnlyMinimized
        filterByVirtualDesktop: Config.showOnlyCurrentDesktop
        filterByActivity: Config.showOnlyCurrentActivity
        virtualDesktop: DesktopService.currentDesktop
        activity: DesktopService.currentActivity
        // Phase 3 pins (ADR-4, §7.5). §7.12 hideLaunchers: the model has no
        // launcher-visibility property, so an empty list emulates it (pins
        // survive in PinStore; commitLauncherOrder keeps their order).
        launcherList: Config.hideLaunchers ? [] : PinStore.launchers

        onCountChanged: {
            Log.log("taskcount", "count -> " + count)
        }
        onLauncherListChanged: Log.log("taskcount", "launcherList count -> " + launcherList.length)
    }

    property alias tasksModel: model

    // §7.12 ungroupWhenFull: the bars report overflow via Taskbar's
    // debounced evaluation; when set, grouping is suppressed even though
    // Config.groupApplications is on (hysteresis lives in the bar — 10%
    // margin + 500 ms debounce, so it never flaps). Multi-bar caveat: the
    // last evaluating bar wins (single-bar setups unaffected).
    property bool forceUngrouped: false
    onForceUngroupedChanged: Log.log("taskcount", "ungroupWhenFull -> grouping "
        + (forceUngrouped ? "OFF (tiles overflow the bar)" : "ON (tiles fit)"))

    // --- Per-screen models (Phase 7; spec §7.8, ADR-7 update) ---
    // Lazily created on first modelForScreen() request, cached by screen
    // name, pruned when a screen goes away (hot-unplug, §7.8 exit
    // criterion — called from shell.qml's Quickshell.screensChanged
    // connection). With showOnlyCurrentScreen off (default) every bar uses
    // the shared model above: Phase 2–6 behaviour is untouched.
    property var screenModels: ({})

    // Mirrors the shared model's configuration — keep the two in sync.
    Component {
        id: screenModelComp
        TaskManager.TasksModel {
            property var screen

            groupMode: (Config.groupApplications && !root.forceUngrouped)
                ? TaskManager.TasksModel.GroupMode.GroupApplications
                : TaskManager.TasksModel.GroupMode.GroupDisabled
            groupInline: false
            sortMode: root.sortModeEnum(Config.sortMode)
            separateLaunchers: Config.separateLaunchers
            hideActivatedLaunchers: false     // pins stay visible while running (shared model, above)
            filterNotMinimized: Config.showOnlyMinimized
            filterByVirtualDesktop: Config.showOnlyCurrentDesktop
            filterByActivity: Config.showOnlyCurrentActivity
            virtualDesktop: DesktopService.currentDesktop
            activity: DesktopService.currentActivity
            launcherList: Config.hideLaunchers ? [] : PinStore.launchers

            // The screen filter itself (stock taskmanager parity).
            // ShellScreen geometry is logical global coordinates; that is
            // what screenGeometry expects (Q_PROPERTY list,
            // taskmanager.qmltypes).
            filterByScreen: true
            screenGeometry: screen
                ? Qt.rect(screen.x, screen.y, screen.width, screen.height)
                : Qt.rect(0, 0, 0, 0)

            onCountChanged: Log.log("taskcount", screen.name + " count -> " + count)
            onLauncherListChanged: Log.log("taskcount", screen.name + " launcherList -> " + launcherList.length)
        }
    }

    function modelForScreen(scr) {
        if (!Config.showOnlyCurrentScreen || scr === null || scr === undefined)
            return model
        const name = String(scr.name)
        const cached = screenModels[name]
        if (cached !== undefined && cached !== null) return cached
        const created = screenModelComp.createObject(root, { screen: scr })
        const map = screenModels
        map[name] = created
        screenModels = map
        Log.log("taskcount", "screen model created for " + name)
        return created
    }

    // Drop cached models whose screen is gone (hot-unplug, §7.8).
    function pruneScreenModels() {
        const live = {}
        const screens = Quickshell.screens
        for (let i = 0; i < screens.length; ++i) live[String(screens[i].name)] = true
        let dropped = 0
        const map = {}
        const keys = Object.keys(screenModels)
        for (let i = 0; i < keys.length; ++i) {
            const k = keys[i]
            if (live[k]) map[k] = screenModels[k]
            else { screenModels[k].destroy(); dropped++ }
        }
        screenModels = map
        if (dropped > 0) Log.log("taskcount", "pruned " + dropped + " screen model(s)")
    }

    // Config.sortMode string -> TasksModel.SortMode enum (stock sortModeEnumValue).
    function sortModeEnum(name) {
        switch (name) {
            case "manual":         return TaskManager.TasksModel.SortMode.SortManual
            case "alpha":          return TaskManager.TasksModel.SortMode.SortAlpha
            case "disabled":       return TaskManager.TasksModel.SortMode.SortDisabled
            case "lastActivated":  return TaskManager.TasksModel.SortMode.SortLastActivated
            case "virtualDesktop": return TaskManager.TasksModel.SortMode.SortVirtualDesktop
            case "activity":       return TaskManager.TasksModel.SortMode.SortActivity
            case "windowPosition": return TaskManager.TasksModel.SortMode.SortWindowPositionHorizontal
            default:
                Log.warn("taskcount", "unknown sortMode '" + name + "' -> manual")
                return TaskManager.TasksModel.SortMode.SortManual
        }
    }

    // Normalise a row number or QModelIndex to a QModelIndex in `m`
    // (defaults to the shared model).
    function toIndex(x, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        return (typeof x === "number") ? mod.makeModelIndex(x) : x
    }

    // --- KWin action funnel (all request* calls go through here, logged) ---

    function activate(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "activate " + describe(i, mod))
        mod.requestActivate(i)
    }
    function close(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "close " + describe(i, mod))
        mod.requestClose(i)
    }
    function toggleMinimized(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleMinimized " + describe(i, mod))
        mod.requestToggleMinimized(i)
    }
    function newInstance(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "newInstance " + describe(i, mod))
        mod.requestNewInstance(i)
    }
    function toggleGrouping(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleGrouping " + describe(i, mod))
        mod.requestToggleGrouping(i)
    }

    // --- Window-state toggles + desktop creation (Phase 6 menu; §7.6) ---
    function toggleKeepAbove(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleKeepAbove " + describe(i, mod))
        mod.requestToggleKeepAbove(i)
    }
    function toggleMaximized(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleMaximized " + describe(i, mod))
        mod.requestToggleMaximized(i)
    }

    // --- §7.17 activity membership + window operations (Phase 8c) ---
    // Activity state (currentActivity / runningActivityCount /
    // runningActivityNames / activityName / activityIcon) is exposed by
    // DesktopService, which INSTANTIATES TaskManager.ActivityInfo — a plain
    // `TaskManager.ActivityInfo` property reference yields an object with no
    // readable properties in this build (probe-verified 2026-12-23). Launcher
    // "all activities" bindings use the all-zeros null uuid in
    // kactivitymanagerd storage (probe-verified); resolved by
    // DesktopService.activityNullUuid.

    function setActivities(rowIndex, activities, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(rowIndex, m)
        Log.log("action", "setActivities " + describe(i, mod) + " -> [" +
                 (activities.length ? activities.join(", ") : "ALL activities") + "]")
        mod.requestActivities(i, activities)
    }
    function toggleKeepBelow(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleKeepBelow " + describe(i, mod))
        mod.requestToggleKeepBelow(i)
    }
    function toggleFullScreen(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleFullScreen " + describe(i, mod))
        mod.requestToggleFullScreen(i)
    }
    function toggleShaded(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleShaded " + describe(i, mod))
        mod.requestToggleShaded(i)
    }
    // §7.17 "No Titlebar and Frame": public requestToggleNoBorder exists in
    // 6.6.6 (taskmanager.qmltypes line 1426; roles HasNoBorder/CanSetNoBorder)
    // — included per spec rather than omitted.
    function toggleNoBorder(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "toggleNoBorder " + describe(i, mod))
        mod.requestToggleNoBorder(i)
    }
    // Interactive KWin operations (stock More menu): KWin enters move/resize
    // mode and waits for pointer input; the user exits with Esc. Logged so the
    // interactive session is visible in the journal (§5.2).
    function moveWindow(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "moveWindow (interactive — Esc exits) " + describe(i, mod))
        mod.requestMove(i)
    }
    function resizeWindow(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "resizeWindow (interactive — Esc exits) " + describe(i, mod))
        mod.requestResize(i)
    }
    // Launcher-activity bindings are URL-keyed (not model-index): the stock
    // applet passes LauncherUrlWithoutIcon to these (§7.17). Read-only call,
    // so no log line (called at menu build time).
    function launcherActivities(url, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        return mod.launcherActivities(url)
    }
    function addLauncherToActivity(url, activityId, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        Log.log("action", "addLauncherToActivity " + String(url) + " -> " + activityId)
        return mod.requestAddLauncherToActivity(url, activityId)
    }
    function removeLauncherFromActivity(url, activityId, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        Log.log("action", "removeLauncherFromActivity " + String(url) + " <- " + activityId)
        return mod.requestRemoveLauncherFromActivity(url, activityId)
    }
    // "New Desktop" (§7.6 Move-to-Desktop submenu). Stock passes the task's
    // QModelIndex to requestNewVirtualDesktop (ContextMenu.qml); the exact
    // semantics (create + move the window?) are verified in the Phase 6
    // live test.
    function newDesktop(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        Log.log("action", "newDesktop " + describe(i, mod))
        mod.requestNewVirtualDesktop(i)
    }

    // --- Virtual desktop moves (Phase 5; spec §5.2 moveToDesktop, §7.6/§7.7) ---
    // AbstractTasksModel::requestVirtualDesktops(index, desktops): the window
    // enters the listed desktops and leaves all others; an EMPTY list means
    // ALL desktops (header docs). Wayland desktop ids are uuid strings
    // (DesktopService.desktopIds). Guarded by IsVirtualDesktopsChangeable
    // (launcher/startup rows reject). Group parents pass through as-is;
    // grouped-move semantics are a Phase 6/8b concern (the user runs with
    // grouping off).
    function moveToDesktop(index, desktopIds, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = toIndex(index, m)
        if (!mod.data(i, TaskManager.AbstractTasksModel.IsVirtualDesktopsChangeable)) {
            Log.warn("action", "moveToDesktop: row not changeable — " + describe(i, mod))
            return false
        }
        const list = []
        for (let k = 0; k < desktopIds.length; ++k) list.push(String(desktopIds[k]))
        Log.log("action", "moveToDesktop " + describe(i, mod) + " -> [" +
                 (list.length ? list.join(", ") : "ALL desktops") + "]")
        mod.requestVirtualDesktops(i, list)
        return true
    }

    // "All Desktops" (§7.6 menu item): empty list = every desktop.
    function moveToAllDesktops(index, m) {
        return moveToDesktop(index, [], m)
    }

    // "Move to current desktop": joins the window to the desktop the user is
    // on. Also exposed as middleClickAction "bringToCurrentDesktop" (§7.13;
    // the full input-action matrix lands in Phase 8b).
    function bringToCurrentDesktop(index, m) {
        return moveToDesktop(index, [DesktopService.currentDesktop], m)
    }

    // Manual-sort row move (Phase 3b drag-reorder). TasksModel::move
    // enforces SortManual-only plus the launcher/window zone barrier
    // (separateLaunchers): launchers cannot leave the launcher rows,
    // windows cannot enter them. Returns false on rejection; logged only
    // on success to avoid per-pixel spam during a drag.
    function moveTask(row, newPos, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const ok = mod.move(row, newPos)
        if (ok) Log.log("drag", "move row " + row + " -> " + newPos)
        return ok
    }

    // Open URLs with the app of the given row (stock requestOpenUrls path;
    // a JS string array was verified 2026-12-22 to convert without throwing).
    function openUrls(rowIndex, urls, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const i = mod.makeModelIndex(rowIndex)
        Log.log("action", "openUrls " + describe(i, mod) + " (" + urls.length + " url(s))")
        mod.requestOpenUrls(i, urls)
    }

    // §7.12 textList group popup: plain-data view of a group parent's child
    // windows so the UI never reads model roles directly (§5.1 service-only
    // rule). Returns [{ index, title, isActive }] in display order; `index`
    // is the child QModelIndex (close/activate targets). Re-evaluated by the
    // popup whenever the tile's WinIdList changes (windows open/close).
    function windowRows(row, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const parentIndex = mod.makeModelIndex(row)
        const n = mod.rowCount(parentIndex)
        const out = []
        for (let i = 0; i < n; ++i) {
            const ci = mod.makeModelIndex(row, i)
            let title = ""
            try {
                const d = mod.data(ci, TaskManager.AbstractTasksModel.Display)
                if (d !== undefined && d !== null) title = String(d)
            } catch (e) { /* role read on a stale index — keep empty title */ }
            out.push({
                index: ci,
                title: title,
                isActive: !!mod.data(ci, TaskManager.AbstractTasksModel.IsActive),
            })
        }
        return out
    }

    // Child window indices of a group parent (stock: rowCount + makeModelIndex).
    function windowsOf(row, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        const parentIndex = mod.makeModelIndex(row)
        const n = mod.rowCount(parentIndex)
        const out = []
        for (let i = 0; i < n; ++i) out.push(mod.makeModelIndex(row, i))
        return out
    }

    // Short human label for logs: AppId of the index (in `m`, default
    // shared — a foreign index reads as "index" via the catch).
    function describe(index, m) {
        const mod = (m !== undefined && m !== null) ? m : model
        try {
            const appId = mod.data(index, TaskManager.AbstractTasksModel.AppId)
            return appId ? String(appId) : "row"
        } catch (e) {
            return "index"
        }
    }

    // --- Delegate geometry publication (Phase 7; spec §7.8) ---
    // Tells KWin where a task's tile lives so minimize/restore animations
    // target it. Verified against plasma-workspace 6.6 source:
    // WaylandTasksModel::requestPublishDelegateGeometry IGNORES the QRect
    // argument — it casts the delegate to QQuickItem and requires a parent
    // item + window with a live native Wayland surface, then reads the
    // item's position and sends that rect to KWin. So we pass the tile item
    // itself and a zero rect (kdockw parity). The model rejects
    // launcher/startup rows; TaskTile filters those out before calling.
    function publishDelegateGeometry(m, rowIndex, item) {
        if (item === null || item === undefined) return
        const mod = (m !== undefined && m !== null) ? m : model
        const i = mod.makeModelIndex(rowIndex)
        mod.requestPublishDelegateGeometry(i, Qt.rect(0, 0, 0, 0), item)
    }
}
