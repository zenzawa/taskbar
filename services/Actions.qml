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

    // §7.12 group-click popups that the UI layer must own (preview/textList):
    // Actions resolves the config option, then asks Taskbar (which holds the
    // per-screen PreviewController) to open it sticky. `kind`: "preview" |
    // "grouplist". Layering: services never touch ui/ directly (§5.1).
    signal popupRequested(string kind, var tile)

    // §7.13 exit criterion — unknown config action values fall back to the
    // documented default with exactly ONE log line per value change.
    property bool _warnedMiddleClick: false
    property bool _warnedWheel: false
    property bool _warnedGroupAction: false
    property bool _warnedActiveClick: false
    property bool _warnedPresentFallback: false

    readonly property int roleIsActive: TaskManager.AbstractTasksModel.IsActive
    readonly property int roleIsLauncher: TaskManager.AbstractTasksModel.IsLauncher
    readonly property int roleIsStartup: TaskManager.AbstractTasksModel.IsStartup
    readonly property int roleIsGroupParent: TaskManager.AbstractTasksModel.IsGroupParent
    readonly property int roleIsHidden: TaskManager.AbstractTasksModel.IsHidden
    readonly property int roleLastActivated: TaskManager.AbstractTasksModel.LastActivated
    readonly property int roleStackingOrder: TaskManager.AbstractTasksModel.StackingOrder
    readonly property int roleLauncherUrl: TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon

    // --- Left click (spec §7.3; stock TaskTools.activateTask) ---
    // `m` (optional) is the owning TasksModel — per-screen bars pass their
    // own so QModelIndex values stay model-consistent (Phase 7); it
    // defaults to the shared model. `tile` (optional, Phase 8b) is the
    // delegate item — needed by the preview/textList group actions to anchor
    // the popup; cycle and presentWindows work from the model alone.
    function leftClick(rowIndex, taskModel, m, tile) {
        const mod = (m !== undefined && m !== null) ? m : TaskService.tasksModel
        const index = mod.makeModelIndex(rowIndex)

        if (taskModel.IsGroupParent) {
            // §7.12 leftClickGroupAction matrix (stock default: cycle).
            dispatchGroupAction(rowIndex, taskModel, mod, tile)
            return
        }
        if (taskModel.IsLauncher) {
            // Launchers have no windows; activating one launches it.
            TaskService.activate(index)
            return
        }
        if (taskModel.IsStartup) return   // startup tile: ignore clicks

        if (taskModel.IsMinimized) {
            TaskService.toggleMinimized(index)
            TaskService.activate(index)
        } else if (taskModel.IsActive) {
            // §7.13 activeClickAction: minimize (default, stock
            // minimizeActiveTaskOnClick) or keepActive (no request sent).
            const act = Config.activeClickAction
            if (act === "keepActive") {
                // stay active — deliberately nothing happens
            } else {
                if (act !== "minimize" && !root._warnedActiveClick) {
                    root._warnedActiveClick = true
                    Log.warn("actions", "activeClickAction '" + act +
                             "' unknown; falling back to 'minimize'")
                }
                TaskService.toggleMinimized(index)
            }
        } else {
            TaskService.activate(index)
        }
    }

    // §7.12 leftClickGroupAction: cycle | preview | presentWindows | textList.
    // Unknown values warn once and fall back to 'cycle' (stock default).
    // presentWindows goes through KWinBridge (WindowView1, live-verified
    // 2026-12-23: org.kde.KWin /org/kde/KWin/Effect/WindowView1
    // org.kde.KWin.Effect.WindowView1.activate(as)); when unavailable it
    // degrades to the preview popup (spec-mandated fallback).
    function dispatchGroupAction(rowIndex, taskModel, mod, tile) {
        const action = Config.leftClickGroupAction
        if (action !== "cycle" && action !== "preview" &&
            action !== "presentWindows" && action !== "textList") {
            if (!root._warnedGroupAction) {
                root._warnedGroupAction = true
                Log.warn("actions", "leftClickGroupAction '" + action +
                         "' unknown; falling back to 'cycle'")
            }
            cycleGroup(rowIndex, mod)
            return
        }
        if (action === "cycle") {
            cycleGroup(rowIndex, mod)
        } else if (action === "presentWindows") {
            const ids = taskModel.WinIdList ? taskModel.WinIdList : []
            if (ids.length > 0 && KWinBridge.presentWindows(ids)) return
            if (!root._warnedPresentFallback) {
                root._warnedPresentFallback = true
                Log.warn("actions", "presentWindows unavailable — group clicks fall back to 'preview'")
            }
            root.popupRequested("preview", tile)
        } else if (action === "preview") {
            root.popupRequested("preview", tile)
        } else if (action === "textList") {
            root.popupRequested("grouplist", tile)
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
    function groupTopTask(childList, attribute, m) {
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

    // --- Middle click (spec §7.3/§7.13; stock middle-click action) ---
    // Full matrix: none | newInstance (default) | close | toggleMinimized |
    // toggleGrouping | bringToCurrentDesktop. Unknown values warn once and
    // fall back to the default (newInstance), per §7.13.
    function middleClick(rowIndex, taskModel, m) {
        const mod = (m !== undefined && m !== null) ? m : TaskService.tasksModel
        const index = mod.makeModelIndex(rowIndex)
        switch (Config.middleClickAction) {
            case "none":            break   // silent, per §7.13
            case "close":           TaskService.close(index); break
            case "toggleMinimized": TaskService.toggleMinimized(index); break
            case "toggleGrouping":  TaskService.toggleGrouping(index); break
            // Phase 5: early availability of a §7.13 option so the
            // moveToDesktop funnel is user-testable now.
            case "bringToCurrentDesktop": TaskService.bringToCurrentDesktop(index); break
            case "newInstance":     TaskService.newInstance(index); break
            default:
                if (!root._warnedMiddleClick) {
                    root._warnedMiddleClick = true
                    Log.warn("actions", "middleClickAction '" + Config.middleClickAction +
                             "' unknown; falling back to 'newInstance'")
                }
                TaskService.newInstance(index)
        }
    }

    // --- Wheel cycling (spec §7.3/§7.13; port of TaskTools.activateNextPrevTask,
    //     wheelEnabled !== 2 path). next=true -> next task, false -> previous.
    // Gating lives here so gestures, IPC notes and any future keyboard binding
    // share one resolution point: "none" is silent, unknown values warn once
    // and fall back to the default (cycleTasks). wheelSkipsMinimized /
    // wheelReverse are applied by the caller (Taskbar WheelHandler) and in
    // cycleTasks below.
    function cycleTask(next, m) {
        const wa = Config.wheelAction
        if (wa === "none") return
        if (wa !== "cycleTasks" && !root._warnedWheel) {
            root._warnedWheel = true
            Log.warn("actions", "wheelAction '" + wa + "' unknown; falling back to 'cycleTasks'")
        }
        cycleTasks(next, m)
    }

    // Pure cycling implementation, shared by the wheel (cycleTask) and the
    // IPC surface (IpcService.cycle, spec §7.10 — an IPC call is an
    // explicit command and skips the wheelAction gate). `m` defaults to
    // the shared model; per-screen bars pass their own (Phase 7).
    function cycleTasks(next, m) {
        const mod = (m !== undefined && m !== null) ? m : TaskService.tasksModel
        const skipMin = Config.wheelSkipsMinimized
        const list = []
        for (let row = 0; row < mod.count; ++row) {
            const mi = mod.makeModelIndex(row)
            if (mod.data(mi, roleIsLauncher) || mod.data(mi, roleIsStartup)) continue
            if (mod.data(mi, roleIsGroupParent)) {
                const n = mod.rowCount(mi)
                for (let j = 0; j < n; ++j) {
                    const ci = mod.makeModelIndex(row, j)
                    if (!skipMin || !mod.data(ci, roleIsHidden)) list.push(ci)
                }
            } else if (!skipMin || !mod.data(mi, roleIsHidden)) {
                list.push(mi)
            }
        }
        if (!list.length) return

        const active = mod.activeTask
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
        TaskService.activate(target, mod)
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
        // Per-screen bars pass their own model (Phase 7); falls back to the
        // shared one. Keeps QModelIndex values model-consistent.
        const m = (tile.taskbar !== null && tile.taskbar !== undefined)
            ? tile.taskbar.tasksModel : undefined
        switch (actionId) {
            case "newInstance":       TaskService.newInstance(row, m); break
            case "bringToCurrent":    TaskService.bringToCurrentDesktop(row, m); break
            case "moveToDesktop":     TaskService.moveToDesktop(row, [DesktopService.desktopIds[payload]], m); break
            case "moveToAllDesktops": TaskService.moveToAllDesktops(row, m); break
            case "newDesktop":        TaskService.newDesktop(row, m); break
            case "toggleKeepAbove":   TaskService.toggleKeepAbove(row, m); break
            case "toggleMinimize":    TaskService.toggleMinimized(row, m); break
            case "toggleMaximize":    TaskService.toggleMaximized(row, m); break
            // §7.17 (Phase 8c): activity membership + More-menu operations.
            // Activity lists are computed at menu-build time (snapshot) and
            // arrive pre-resolved in payload.activities; launcher binding
            // toggles carry {url, activityId, checked}.
            case "setActivities":         TaskService.setActivities(row, payload.activities, m); break
            case "toggleKeepBelow":      TaskService.toggleKeepBelow(row, m); break
            case "toggleFullScreen":     TaskService.toggleFullScreen(row, m); break
            case "toggleShaded":         TaskService.toggleShaded(row, m); break
            case "toggleNoBorder":       TaskService.toggleNoBorder(row, m); break
            case "moveWindow":           TaskService.moveWindow(row, m); break
            case "resizeWindow":         TaskService.resizeWindow(row, m); break
            case "launcherActivityToggle":
                if (payload.checked)
                    TaskService.removeLauncherFromActivity(payload.url, payload.activityId, m)
                else
                    TaskService.addLauncherToActivity(payload.url, payload.activityId, m)
                break
            case "pin":
            case "unpin":             togglePin(row, tile.taskModel); break
            case "close":             TaskService.close(row, m); break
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
    // `m` (optional) is the owning TasksModel; defaults to the shared one.
    // Caveat: with showOnlyCurrentScreen on, launchers filtered out of this
    // screen's model count as "hidden" and sink to the pin order's end.
    function commitLauncherOrder(m) {
        const mod = (m !== undefined && m !== null) ? m : TaskService.tasksModel
        const visible = []
        for (let row = 0; row < mod.count; ++row) {
            const mi = mod.makeModelIndex(row)
            if (mod.data(mi, roleIsLauncher)) {
                const u = mod.data(mi, roleLauncherUrl)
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
            TaskService.openUrls(tile.rowIndex, list,
                tile.taskbar ? tile.taskbar.tasksModel : undefined)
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
