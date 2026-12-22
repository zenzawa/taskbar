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
}
