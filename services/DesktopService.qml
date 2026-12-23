pragma Singleton

// DesktopService — virtual desktop + activity state (spec §5.1/§5.2).
// Wraps VirtualDesktopInfo + ActivityInfo and feeds TaskService's shared
// TasksModel (virtualDesktop / activity bindings). The §5.1 rule is that
// only the service layer imports org.kde.taskmanager — UI never does.
//
// Desktop ids on Wayland are uuid strings (virtual-desktop protocol);
// desktopNames is expected position-parallel to desktopIds (checked by the
// phase-5 test harness, archive/phase5-desktop-test). Switching is NOT
// available through VirtualDesktopInfo (read-only) — it goes through
// KWinBridge (D-Bus VirtualDesktopManager.current, verified 2026-12-23).

import QtQuick
import Quickshell
import org.kde.taskmanager as TaskManager
import qs.core
import qs.services

Singleton {
    id: root

    TaskManager.VirtualDesktopInfo { id: vdi }
    TaskManager.ActivityInfo { id: activityInfo }

    // --- virtual desktops (feed TasksModel.virtualDesktop) ---
    // Guarded: before KWin populates VirtualDesktopInfo the QVariant is
    // invalid (undefined in JS); assigning that to a string-typed property
    // logs "Unable to assign [undefined] to QString" (seen 2026-12-23).
    readonly property string currentDesktop:
        vdi.currentDesktop ? String(vdi.currentDesktop) : ""
    readonly property int count: vdi.numberOfDesktops
    readonly property var desktopIds: vdi.desktopIds        // QVariantList of uuid strings
    readonly property var desktopNames: vdi.desktopNames    // QStringList, parallel to desktopIds

    onCurrentDesktopChanged:
        Log.log("desktop", "current desktop -> " + currentDesktop +
                 " (" + nameFor(currentDesktop) + ")")

    // --- activities (feed TasksModel.activity) ---
    readonly property string currentActivity: activityInfo.currentActivity
    readonly property int runningActivityCount: activityInfo.numberOfRunningActivities

    function runningActivityNames() { return activityInfo.runningActivities() }
    function activityName(id) { return activityInfo.activityName(id) }
    // §7.17 (Phase 8c): activity icon for menu rows. NOTE the access pattern:
    // ActivityInfo is INSTANTIATED here (`TaskManager.ActivityInfo { }`), not
    // referenced as a singleton — probe-verified 2026-12-23 that a plain
    // `TaskManager.ActivityInfo` property reference yields an object with no
    // readable properties in this build.
    function activityIcon(id) { return activityInfo.activityIcon(id) }
    // §7.17 (Phase 8c): the all-activities marker. Master's applet uses
    // ActivityInfo.nullUuid; 6.6.6's header may not declare it, so fall back to
    // the probe-derived constant — kactivitymanagerd storage represents "on all
    // activities" as a binding to the all-zeros uuid (probe-verified 2026-12-23:
    // pinned Kate returned [(1) 00000000-0000-0000-0000-000000000000]).
    readonly property string activityNullUuid:
        (activityInfo.nullUuid !== undefined && activityInfo.nullUuid !== null)
            ? String(activityInfo.nullUuid)
            : "00000000-0000-0000-0000-000000000000"

    // --- desktop helpers (Phase 6 menu/pager use) ---
    function indexOf(id) {
        const ids = desktopIds
        for (let i = 0; i < ids.length; ++i)
            if (String(ids[i]) === id) return i
        return -1
    }

    function nameFor(id) {
        const i = indexOf(id)
        return (i >= 0 && String(desktopNames[i])) ? String(desktopNames[i]) : "?"
    }

    // Switch the active virtual desktop (FR-6/§7.7). No-op when already
    // current or unknown id. Mechanism + failure handling live in
    // KWinBridge; VirtualDesktopInfo emits currentDesktopChanged when KWin
    // confirms, which re-filters the model live (spec §7.7).
    function switchTo(id) {
        if (!id) return
        if (id === currentDesktop) return
        if (indexOf(id) < 0) {
            Log.warn("desktop", "switchTo: unknown desktop id " + id)
            return
        }
        Log.log("desktop", "switchTo " + nameFor(id) + " (" + id + ")")
        KWinBridge.switchToDesktop(id)
    }
}
