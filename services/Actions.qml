pragma Singleton

// Actions — port of the stock taskmanager click/wheel behaviour
// (plasma-desktop 6.6 Task.qml + code/TaskTools.js + MouseHandler.qml).
// All KWin requests go through TaskService so they are logged in one place.
// Role constants are read once as ints (runtime-verified 2026-12-22:
// TaskManager.AbstractTasksModel.IsActive -> 272, IsLauncher -> 267).

import QtQuick
import Quickshell
import org.kde.taskmanager as TaskManager
import qs.core
import qs.services

Singleton {
    id: root

    readonly property int roleIsActive: TaskManager.AbstractTasksModel.IsActive
    readonly property int roleIsLauncher: TaskManager.AbstractTasksModel.IsLauncher
    readonly property int roleIsStartup: TaskManager.AbstractTasksModel.IsStartup
    readonly property int roleIsGroupParent: TaskManager.AbstractTasksModel.IsGroupParent
    readonly property int roleIsHidden: TaskManager.AbstractTasksModel.IsHidden
    readonly property int roleLastActivated: TaskManager.AbstractTasksModel.LastActivated
    readonly property int roleStackingOrder: TaskManager.AbstractTasksModel.StackingOrder
    readonly property int roleLauncherUrl: TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon

    // --- Left click (spec §7.3; stock TaskTools.activateTask) ---
    function leftClick(rowIndex, taskModel) {
        const m = TaskService.tasksModel
        const index = m.makeModelIndex(rowIndex)

        if (taskModel.IsGroupParent) {
            // Stock default (groupedTaskVisualization 0): cycle the group.
            if (Config.leftClickGroupAction !== "cycle") {
                Log.warn("actions", "leftClickGroupAction '" + Config.leftClickGroupAction +
                         "' not implemented until Phase 8b; cycling instead")
            }
            cycleGroup(rowIndex, m)
            return
        }
        if (taskModel.IsLauncher) {
            // Launchers have no windows; activating one launches it.
            // (Phase 2 has no pinned launchers; launcherList is empty.)
            TaskService.activate(index)
            return
        }
        if (taskModel.IsStartup) return   // startup tile: ignore clicks

        if (taskModel.IsMinimized) {
            TaskService.toggleMinimized(index)
            TaskService.activate(index)
        } else if (taskModel.IsActive) {
            TaskService.toggleMinimized(index)   // stock: minimizeActiveTaskOnClick
        } else {
            TaskService.activate(index)
        }
    }

    // Group cycle (stock activateTask IsGroupParent branch):
    // if a child is active, activate the next child (wrap); otherwise pick
    // the most recently used child (LastActivated, fallback StackingOrder).
    function cycleGroup(row, m) {
        const parentIndex = m.makeModelIndex(row)
        const n = m.rowCount(parentIndex)
        const children = []
        for (let i = 0; i < n; ++i) children.push(m.makeModelIndex(row, i))
        if (children.length === 0) return

        let anyActive = false
        for (let i = 0; i < children.length; ++i) {
            if (m.data(children[i], roleIsActive)) { anyActive = true; break }
        }

        if (anyActive) {
            for (let j = 0; j < children.length; ++j) {
                if (m.data(children[j], roleIsActive)) {
                    const next = (j + 1) % children.length
                    TaskService.activate(children[next])
                    break
                }
            }
        } else {
            let top = groupTopTask(children, roleLastActivated)
            if (top === undefined) top = groupTopTask(children, roleStackingOrder)
            if (top !== undefined) TaskService.activate(top)
        }
    }

    // Index of the child with the max value for `attribute`, or undefined.
    function groupTopTask(childList, attribute) {
        const m = TaskService.tasksModel
        let topAttribute = -1
        let topTaskIndex = undefined
        for (let i = 0; i < childList.length; ++i) {
            const attr = m.data(childList[i], attribute)
            if (attr !== undefined && attr > topAttribute) {
                topAttribute = attr
                topTaskIndex = childList[i]
            }
        }
        return topTaskIndex
    }

    // --- Middle click (spec §7.3; stock middle-click action) ---
    function middleClick(rowIndex, taskModel) {
        const index = TaskService.tasksModel.makeModelIndex(rowIndex)
        switch (Config.middleClickAction) {
            case "newInstance":     TaskService.newInstance(index); break
            case "close":           TaskService.close(index); break
            case "toggleMinimized": TaskService.toggleMinimized(index); break
            case "toggleGrouping":  TaskService.toggleGrouping(index); break
            // Phase 5: early availability of a §7.13 option so the
            // moveToDesktop funnel is user-testable now; Phase 8b completes
            // the middle-click matrix.
            case "bringToCurrentDesktop": TaskService.bringToCurrentDesktop(index); break
            default:
                Log.warn("actions", "middleClickAction '" + Config.middleClickAction +
                         "' unknown; doing nothing")
        }
    }

    // --- Wheel cycling (spec §7.3; port of TaskTools.activateNextPrevTask,
    //     wheelEnabled !== 2 path). next=true -> next task, false -> previous.
    function cycleTask(next) {
        if (Config.wheelAction !== "cycleTasks") {
            Log.warn("actions", "wheelAction '" + Config.wheelAction + "' != cycleTasks; ignoring")
            return
        }
        const m = TaskService.tasksModel
        const skipMin = Config.wheelSkipsMinimized
        const list = []
        for (let row = 0; row < m.count; ++row) {
            const mi = m.makeModelIndex(row)
            if (m.data(mi, roleIsLauncher) || m.data(mi, roleIsStartup)) continue
            if (m.data(mi, roleIsGroupParent)) {
                const n = m.rowCount(mi)
                for (let j = 0; j < n; ++j) {
                    const ci = m.makeModelIndex(row, j)
                    if (!skipMin || !m.data(ci, roleIsHidden)) list.push(ci)
                }
            } else if (!skipMin || !m.data(mi, roleIsHidden)) {
                list.push(mi)
            }
        }
        if (!list.length) return

        const active = m.activeTask
        let target = list[0]
        for (let i = 0; i < list.length; ++i) {
            if (list[i] === active) {
                if (next && i < list.length - 1) {
                    target = list[i + 1]
                } else if (!next) {
                    target = i ? list[i - 1] : list[list.length - 1]
                }
                break
            }
        }
        TaskService.activate(target)
    }

    // --- Pin / unpin (Phase 3; spec §7.5, FR-3) ---
    // Stopgap trigger: right-click toggles the pin state of the tile's app.
    // The full context menu (Pin to Task Manager / Unpin + window actions)
    // arrives in Phase 6; this makes pinning testable now so PinStore can be
    // verified to persist across restarts.
    function togglePin(rowIndex, taskModel) {
        const url = launcherUrlFor(taskModel)
        if (!url) {
            Log.warn("actions", "togglePin: no launcher url for row " + rowIndex)
            return
        }
        if (PinStore.contains(url)) {
            Log.log("actions", "unpin " + url)
            PinStore.unpin(url)
        } else {
            Log.log("actions", "pin " + url)
            PinStore.pin(url)
        }
    }

    // --- Context-menu dispatch (Phase 6; spec §7.6/§7.13) ---
    // Every menu item carries an actionId; this is the single resolution
    // point, so gestures, menu, keyboard and IPC all share these impls
    // (§7.13). `payload` carries item-specific data (a desktop index for
    // moveToDesktop, the DesktopAction itself for jump-list items).
    function menuAction(actionId, payload, tile) {
        if (tile === null || tile === undefined) return
        const row = tile.rowIndex
        switch (actionId) {
            case "newInstance":       TaskService.newInstance(row); break
            case "bringToCurrent":    TaskService.bringToCurrentDesktop(row); break
            case "moveToDesktop":     TaskService.moveToDesktop(row, [DesktopService.desktopIds[payload]]); break
            case "moveToAllDesktops": TaskService.moveToAllDesktops(row); break
            case "newDesktop":        TaskService.newDesktop(row); break
            case "toggleKeepAbove":   TaskService.toggleKeepAbove(row); break
            case "toggleMinimize":    TaskService.toggleMinimized(row); break
            case "toggleMaximize":    TaskService.toggleMaximized(row); break
            case "pin":
            case "unpin":             togglePin(row, tile.taskModel); break
            case "close":             TaskService.close(row); break
            case "desktopAction":     runDesktopAction(payload); break
            default:
                Log.warn("actions", "menuAction: unknown actionId '" + actionId + "'")
        }
    }

    // Run a .desktop jump-list action (stock: KIO::ApplicationLauncherJob on
    // the KServiceAction; Quickshell: DesktopAction::execute()).
    function runDesktopAction(action) {
        if (action === null || action === undefined) return
        Log.log("actions", "jump-list action: " + action.name + " [" + action.id + "]")
        try {
            action.execute()
        } catch (e) {
            Log.warn("actions", "desktop action execute failed: " + e)
        }
    }

    // Resolve the libtaskmanager launcher url for a tile. Prefers the model's
    // LauncherUrlWithoutIcon role (spec §7.5); falls back to deriving it from
    // AppId ("applications:<id>").
    function launcherUrlFor(taskModel) {
        const fromRole = taskModel.LauncherUrlWithoutIcon
        if (fromRole) {
            const s = String(fromRole)
            if (s.length > 0) return s
        }
        const appId = taskModel.AppId
        if (appId) {
            const s = String(appId)
            if (s.length > 0) return "applications:" + s
        }
        return ""
    }

    // --- Drag & drop (Phase 3b; spec §7.12; stock MouseHandler.qml + main.qml) ---

    // Readback commit after a launcher drag (stock syncLaunchers parity):
    // visible launcher rows in display order first, then pins whose launcher
    // tile is currently filtered out (hideActivatedLaunchers hides launchers
    // of running apps) sink to the end. PinStore.setOrder compares before
    // writing, so window-only drags never touch state.json.
    function commitLauncherOrder() {
        const m = TaskService.tasksModel
        const visible = []
        for (let row = 0; row < m.count; ++row) {
            const mi = m.makeModelIndex(row)
            if (m.data(mi, roleIsLauncher)) {
                const u = m.data(mi, roleLauncherUrl)
                if (u) visible.push(String(u))
            }
        }
        const current = PinStore.copyLaunchers()
        const hidden = []
        for (let i = 0; i < current.length; ++i)
            if (visible.indexOf(current[i]) === -1) hidden.push(current[i])
        PinStore.setOrder(visible.concat(hidden))
    }

    // Stock urlsDropped (main.qml): if every dropped URL is an application
    // desktop file, pin it at the drop position; otherwise open the URLs
    // with the app under the cursor. Stock uses backend.isApplication (a
    // KService type check); we approximate with the .desktop suffix — a
    // non-app .desktop (e.g. a link) would be pinned and degrade to the
    // letter-placeholder tile (right-click unpins; noted in REPORT).
    function handleUrlDrop(urls, tile) {
        const list = []
        for (let i = 0; i < urls.length; ++i) list.push(String(urls[i]))
        if (!list.length) return

        let allApps = true
        for (let i = 0; i < list.length; ++i)
            if (!isDesktopAppUrl(list[i])) { allApps = false; break }

        if (allApps) {
            // Drop position: the hovered launcher tile's pin index (stock
            // addLauncher(url, position) inserts at that row); otherwise
            // append (stock's move past the launcher zone is rejected).
            let pos = -1
            if (tile && tile.isLauncher) {
                pos = PinStore.indexOf(launcherUrlFor(tile.taskModel))
            }
            for (let i = 0; i < list.length; ++i) {
                const url = desktopUrlToLauncher(list[i])
                if (pos >= 0) PinStore.insertAt(url, pos + i)
                else PinStore.pin(url)
            }
            Log.log("dragdrop", "pinned " + list.length + " app(s)" +
                     (pos >= 0 ? " at index " + pos : " (appended)"))
            return
        }

        // Non-app URLs: open with the task under the cursor (spec §7.3).
        if (tile && !tile.isStartup) {
            TaskService.openUrls(tile.rowIndex, list)
        } else {
            Log.log("dragdrop", "dropped " + list.length +
                     " url(s) with no task under cursor; ignored")
        }
    }

    function isDesktopAppUrl(u) {
        const s = String(u)
        if (s.startsWith("applications:")) return s.endsWith(".desktop")
        let p = s
        if (p.startsWith("file://")) p = p.slice(7)
        p = p.split("?")[0].split("#")[0]
        return p.endsWith(".desktop")
    }

    function desktopUrlToLauncher(u) {
        const s = String(u)
        if (s.startsWith("applications:")) return s
        let p = s
        if (p.startsWith("file://")) p = p.slice(7)
        p = p.split("?")[0].split("#")[0]
        return "applications:" + p.split("/").pop()
    }
}
