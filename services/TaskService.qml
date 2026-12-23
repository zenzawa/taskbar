pragma Singleton

// TaskService — the shell's logged, auditable path to KWin (spec §5.1).
// Owns the shared TasksModel (ADR-7: shared model for Phase 2; per-screen
// models with filterByScreen + screenGeometry arrive in Phase 7). Virtual
// desktop / activity state lives in DesktopService, which also imports
// org.kde.taskmanager — the §5.1 rule is that only the SERVICE LAYER may
// import it (UI never does). Every KWin window action funnels through the
// methods at the bottom.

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
        groupMode: Config.groupApplications
            ? TaskManager.TasksModel.GroupMode.GroupApplications
            : TaskManager.TasksModel.GroupMode.GroupDisabled
        groupInline: false
        sortMode: root.sortModeEnum(Config.sortMode)
        separateLaunchers: Config.separateLaunchers
        hideActivatedLaunchers: true          // stock icons-only default
        filterNotMinimized: false             // §7.1; showOnlyMinimized toggle lands in 8b
        filterByVirtualDesktop: Config.showOnlyCurrentDesktop
        filterByActivity: Config.showOnlyCurrentActivity
        virtualDesktop: DesktopService.currentDesktop
        activity: DesktopService.currentActivity
        launcherList: PinStore.launchers      // Phase 3: pins (ADR-4, §7.5)

        onCountChanged: {
            Log.log("taskcount", "count -> " + count)
        }
        onLauncherListChanged: Log.log("taskcount", "launcherList count -> " + launcherList.length)
    }

    property alias tasksModel: model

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

    // Normalise a row number or QModelIndex to a QModelIndex.
    function toIndex(x) {
        return (typeof x === "number") ? model.makeModelIndex(x) : x
    }

    // --- KWin action funnel (all request* calls go through here, logged) ---

    function activate(index) {
        const i = toIndex(index)
        Log.log("action", "activate " + describe(i))
        model.requestActivate(i)
    }
    function close(index) {
        const i = toIndex(index)
        Log.log("action", "close " + describe(i))
        model.requestClose(i)
    }
    function toggleMinimized(index) {
        const i = toIndex(index)
        Log.log("action", "toggleMinimized " + describe(i))
        model.requestToggleMinimized(i)
    }
    function newInstance(index) {
        const i = toIndex(index)
        Log.log("action", "newInstance " + describe(i))
        model.requestNewInstance(i)
    }
    function toggleGrouping(index) {
        const i = toIndex(index)
        Log.log("action", "toggleGrouping " + describe(i))
        model.requestToggleGrouping(i)
    }

    // --- Window-state toggles + desktop creation (Phase 6 menu; §7.6) ---
    function toggleKeepAbove(index) {
        const i = toIndex(index)
        Log.log("action", "toggleKeepAbove " + describe(i))
        model.requestToggleKeepAbove(i)
    }
    function toggleMaximized(index) {
        const i = toIndex(index)
        Log.log("action", "toggleMaximized " + describe(i))
        model.requestToggleMaximized(i)
    }
    // "New Desktop" (§7.6 Move-to-Desktop submenu). Stock passes the task's
    // QModelIndex to requestNewVirtualDesktop (ContextMenu.qml); the exact
    // semantics (create + move the window?) are verified in the Phase 6
    // live test.
    function newDesktop(index) {
        const i = toIndex(index)
        Log.log("action", "newDesktop " + describe(i))
        model.requestNewVirtualDesktop(i)
    }

    // --- Virtual desktop moves (Phase 5; spec §5.2 moveToDesktop, §7.6/§7.7) ---
    // AbstractTasksModel::requestVirtualDesktops(index, desktops): the window
    // enters the listed desktops and leaves all others; an EMPTY list means
    // ALL desktops (header docs). Wayland desktop ids are uuid strings
    // (DesktopService.desktopIds). Guarded by IsVirtualDesktopsChangeable
    // (launcher/startup rows reject). Group parents pass through as-is;
    // grouped-move semantics are a Phase 6/8b concern (the user runs with
    // grouping off).
    function moveToDesktop(index, desktopIds) {
        const i = toIndex(index)
        if (!model.data(i, TaskManager.AbstractTasksModel.IsVirtualDesktopsChangeable)) {
            Log.warn("action", "moveToDesktop: row not changeable — " + describe(i))
            return false
        }
        const list = []
        for (let k = 0; k < desktopIds.length; ++k) list.push(String(desktopIds[k]))
        Log.log("action", "moveToDesktop " + describe(i) + " -> [" +
                 (list.length ? list.join(", ") : "ALL desktops") + "]")
        model.requestVirtualDesktops(i, list)
        return true
    }

    // "All Desktops" (§7.6 menu item): empty list = every desktop.
    function moveToAllDesktops(index) {
        return moveToDesktop(index, [])
    }

    // "Move to current desktop": joins the window to the desktop the user is
    // on. Also exposed as middleClickAction "bringToCurrentDesktop" (§7.13;
    // the full input-action matrix lands in Phase 8b).
    function bringToCurrentDesktop(index) {
        return moveToDesktop(index, [DesktopService.currentDesktop])
    }

    // Manual-sort row move (Phase 3b drag-reorder). TasksModel::move
    // enforces SortManual-only plus the launcher/window zone barrier
    // (separateLaunchers): launchers cannot leave the launcher rows,
    // windows cannot enter them. Returns false on rejection; logged only
    // on success to avoid per-pixel spam during a drag.
    function moveTask(row, newPos) {
        const ok = model.move(row, newPos)
        if (ok) Log.log("drag", "move row " + row + " -> " + newPos)
        return ok
    }

    // Open URLs with the app of the given row (stock requestOpenUrls path;
    // a JS string array was verified 2026-12-22 to convert without throwing).
    function openUrls(rowIndex, urls) {
        const i = model.makeModelIndex(rowIndex)
        Log.log("action", "openUrls " + describe(i) + " (" + urls.length + " url(s))")
        model.requestOpenUrls(i, urls)
    }

    // Child window indices of a group parent (stock: rowCount + makeModelIndex).
    function windowsOf(row) {
        const parentIndex = model.makeModelIndex(row)
        const n = model.rowCount(parentIndex)
        const out = []
        for (let i = 0; i < n; ++i) out.push(model.makeModelIndex(row, i))
        return out
    }

    // Short human label for logs: AppId of the index.
    function describe(index) {
        try {
            const appId = model.data(index, TaskManager.AbstractTasksModel.AppId)
            return appId ? String(appId) : "row"
        } catch (e) {
            return "index"
        }
    }
}
