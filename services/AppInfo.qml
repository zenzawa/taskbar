pragma Singleton

// AppInfo — maps a window's AppId to desktop-entry metadata (icon, name) and
// is the launch path for Phase 6. Built on Quickshell's DesktopEntries scanner.
//
// NOTE (verified 2026-12-22): the first access to DesktopEntries runs the
// (synchronous, blocking) scan and applies its results only on the next
// event-loop pass, so lookups made immediately after startup may return
// null. Every consumer must degrade gracefully: icons fall back to the
// AppId-as-icon-name chain (which the icon theme resolves directly), and
// names fall back to the model's AppName role. A startup Timer primes the
// scan so later lookups (jump lists, Phase 6) hit a warm cache.

import QtQuick
import Quickshell
import qs.core

Singleton {
    id: root

    // Prime the desktop-entry scan shortly after startup, off the render path.
    Timer {
        running: true
        interval: 300
        repeat: false
        onTriggered: {
            const n = DesktopEntries.applications.values.length
            Log.log("appinfo", "desktop entries scanned: " + n)
        }
    }

    function stripDesktopSuffix(s) {
        return s.endsWith(".desktop") ? s.slice(0, -8) : s
    }

    function entryFor(appId) {
        if (!appId) return null
        let e = DesktopEntries.heuristicLookup(appId)
        if (!e) e = DesktopEntries.byId(appId)
        if (!e) {
            const bare = stripDesktopSuffix(appId)
            if (bare !== appId) {
                e = DesktopEntries.byId(bare)
                if (!e) e = DesktopEntries.heuristicLookup(bare)
            }
        }
        return e
    }

    // Icon name chain: desktop-entry icon -> AppId (minus .desktop) -> AppId.
    function iconFor(appId) {
        if (!appId) return ""
        const e = entryFor(appId)
        if (e && e.icon) return e.icon
        return stripDesktopSuffix(appId)
    }

    function nameFor(appId) {
        if (!appId) return ""
        const e = entryFor(appId)
        if (e && e.name) return e.name
        return stripDesktopSuffix(appId)
    }

    // Jump-list actions of the desktop entry (Phase 6; stock ContextMenu.qml
    // loadDynamicLaunchActions -> KService::serviceByDesktopPath ->
    // service->actions()). Returns an empty list when no entry is known
    // (cold scan, unknown app). NOTE: stock skips actions flagged NoDisplay;
    // Quickshell's DesktopAction exposes no such flag, so whatever filtering
    // the scanner does is out of our hands (REPORT.md).
    function jumpActionsFor(appId) {
        const e = entryFor(appId)
        if (e === null || e === undefined || e.actions === undefined) return []
        return e.actions
    }
}
