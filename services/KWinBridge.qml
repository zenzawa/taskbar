pragma Singleton

// KWinBridge — the single place that talks to KWin D-Bus features with no
// QML-visible API (spec §5.2: "any other D-Bus call … short-lived Process
// calls to busctl --user … Every call is logged, and auto-disables its
// feature on failure"). Created early in Phase 5 for virtual-desktop
// switching; Phase 8b/8f extend it (window highlight/peek, Present
// Windows effect).
//
// Mechanism (live-verified 2026-12-23, KWin 6.6.6 Wayland):
//   org.kde.KWin  /VirtualDesktopManager  org.kde.KWin.VirtualDesktopManager
//   - `current` (s) is WRITABLE and emits changes: setting it switches the
//     active virtual desktop. There is no switchToDesktop method — the
//     writable property IS the switch.
//   - `desktops` is a(uss): (uuid, name, position) per desktop.
// The spec's first choice (the private plasma plugin
// org.kde.plasma.private.taskmanager) was not pursued; busctl is the
// documented fallback and is fine for low-frequency menu actions.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.core

Singleton {
    id: root

    readonly property string svc: "org.kde.KWin"
    readonly property string objPath: "/VirtualDesktopManager"
    readonly property string iface: "org.kde.KWin.VirtualDesktopManager"

    // Auto-disable (spec §5.2): after a failed busctl call the desktop-switch
    // feature stops being attempted until the shell restarts, so a missing or
    // broken busctl never spams the log on every menu action.
    property bool desktopSwitchAvailable: true

    Process {
        id: proc
        command: []
        running: false

        // A switch requested while a previous busctl call is still running:
        // keep the latest id and fire it when the process exits (coalesce).
        property string pendingId: ""

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.desktopSwitchAvailable = false
                Log.warn("kwinbridge", "busctl set-property current failed " +
                         "(exit " + exitCode + ") — desktop switching disabled " +
                         "until shell restart")
            }
            if (proc.pendingId !== "") {
                const id = proc.pendingId
                proc.pendingId = ""
                root.runSwitch(id)
            }
        }
        // NOTE: Quickshell 0.3 Process does not expose QProcess's
        // errorOccurred as a QML handler (slot, not signal — verified in
        // quickshell-io.qmltypes), so a start failure (missing busctl) is
        // only caught via the non-zero exit above, if the platform emits
        // one at all. busctl is present on this system; revisit if the
        // fallback ever needs to degrade more gracefully.
    }

    // Switch the active virtual desktop to `id` (a desktop uuid).
    // Fire-and-forget: KWin emits currentChanged either way, and
    // VirtualDesktopInfo (DesktopService) tracks the confirmed result —
    // which re-filters the task model live (spec §7.7).
    function switchToDesktop(id) {
        if (!id) return
        if (!desktopSwitchAvailable) {
            Log.warn("kwinbridge", "switchToDesktop ignored — feature disabled")
            return
        }
        if (proc.running) {
            proc.pendingId = id
            return
        }
        runSwitch(id)
    }

    function runSwitch(id) {
        proc.command = ["busctl", "--user", "set-property", root.svc,
                        root.objPath, root.iface, "current", "s", id]
        proc.running = true
        Log.log("kwinbridge", "switch desktop -> " + id)
    }
}
