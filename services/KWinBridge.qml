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

    // --- Present Windows (Phase 8b; spec §7.12 leftClickGroupAction) ---
    // Live-verified 2026-12-23 (KWin 6.6.6): the object lives at
    // /org/kde/KWin/Effect/WindowView1 (NOT under /Effects — busctl tree
    // nesting misleads) and exposes org.kde.KWin.Effect.WindowView1 with a
    // single method `activate(as)` — an array of window ids as strings.
    readonly property string viewPath: "/org/kde/KWin/Effect/WindowView1"
    readonly property string viewIface: "org.kde.KWin.Effect.WindowView1"
    property bool presentWindowsAvailable: true

    // Startup probe: introspect once; a missing effect (or busctl) disables
    // the feature so group clicks fall back to preview without per-click spam.
    Process {
        id: probeProc
        command: []
        running: false
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.presentWindowsAvailable = false
                Log.warn("kwinbridge", "WindowView1 probe failed (exit " + exitCode +
                         ") — Present Windows unavailable; group clicks fall back to preview")
            } else {
                Log.log("kwinbridge", "WindowView1 available — Present Windows enabled")
            }
        }
    }
    Component.onCompleted: {
        probeProc.command = ["busctl", "--user", "introspect", root.svc, root.viewPath]
        probeProc.running = true
        // Phase 8f: probe the HighlightWindow effect too (hover-peek).
        hlProbeProc.command = ["busctl", "--user", "introspect", root.hlSvc, root.hlPath]
        hlProbeProc.running = true
    }

    Process {
        id: viewProc
        command: []
        running: false
        property var pendingIds: null
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                Log.warn("kwinbridge", "WindowView1 activate failed (exit " + exitCode + ")")
            }
            if (viewProc.pendingIds !== null) {
                const ids = viewProc.pendingIds
                viewProc.pendingIds = null
                root.runPresent(ids)
            }
        }
    }

    // Show exactly these windows via KWin's Window View effect. Returns false
    // when unavailable (caller falls back to the preview popup, §7.12).
    function presentWindows(ids) {
        if (!root.presentWindowsAvailable || ids === null || ids.length === 0) return false
        if (viewProc.running) {
            viewProc.pendingIds = ids   // coalesce like the desktop switch
            return true
        }
        root.runPresent(ids)
        return true
    }

    function runPresent(ids) {
        // busctl array-argument syntax is COUNT-FIRST (verified live
        // 2026-12-23: `activate as 1 <id>` exits 0; plain element lists give
        // "Too few parameters for signature"). Unlike dbus-send/gdbus.
        const cmd = ["busctl", "--user", "call", root.svc,
                     root.viewPath, root.viewIface, "activate", "as",
                     String(ids.length)]
        for (let i = 0; i < ids.length; ++i) cmd.push(String(ids[i]))
        viewProc.command = cmd
        viewProc.running = true
        Log.log("kwinbridge", "present windows: [" + ids.join(", ") + "]")
    }

    // --- Hover-peek highlight (Phase 8f; spec §7.16) ---
    // Live-verified 2026-12-24 (KWin 6.6.6): the HighlightWindow effect
    // exposes org.kde.KWin.HighlightWindow at /org/kde/KWin/HighlightWindow
    // with one scriptable method `highlightWindows(as)`; both the dedicated
    // service name and org.kde.KWin answer it (the effect registers the
    // object under kwin's primary service as well — both probed, exit 0).
    // Semantics from the KWin source (src/plugins/highlightwindow/
    // highlightwindow.cpp): listed windows animate to full opacity while
    // every other normal/dialog window fades to ghost opacity (150 ms); an
    // empty list reverts everything. Deleted windows drop out of the set
    // automatically, but the remaining ghost state persists until an
    // explicit empty call — PeekService handles clear-on-close and the
    // watchdog. The effect does NOT track D-Bus clients, so a shell crash
    // mid-peek would stick: the startup probe below sweeps stale state on
    // every bar start.
    readonly property string hlSvc: "org.kde.KWin.HighlightWindow"
    readonly property string hlPath: "/org/kde/KWin/HighlightWindow"
    readonly property string hlIface: "org.kde.KWin.HighlightWindow"
    property bool highlightAvailable: true

    Process {
        id: hlProbeProc
        command: []
        running: false
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.highlightAvailable = false
                Log.warn("kwinbridge", "HighlightWindow probe failed (exit " + exitCode +
                         ") — hover peek disabled until shell restart")
            } else {
                Log.log("kwinbridge", "HighlightWindow available — hover peek enabled")
                // Stale-state sweep from a previous crashed/killed shell.
                root.runHighlight([])
            }
        }
    }

    Process {
        id: hlProc
        command: []
        running: false
        property var pendingIds: null
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.highlightAvailable = false
                Log.warn("kwinbridge", "highlightWindows call failed (exit " + exitCode +
                         ") — hover peek disabled until shell restart")
            }
            if (hlProc.pendingIds !== null) {
                const ids = hlProc.pendingIds
                hlProc.pendingIds = null
                root.runHighlight(ids)
            }
        }
    }

    // Highlight `ids` (window uuid strings): they stay at full opacity while
    // all other windows ghost out. False when unavailable — the caller
    // (PeekService) then skips peeking silently.
    function highlight(ids) {
        if (!root.highlightAvailable || ids === null) return false
        if (hlProc.running) {
            hlProc.pendingIds = ids   // coalesce like the other calls
            return true
        }
        root.runHighlight(ids)
        return true
    }

    // Revert every window to normal opacity. Always attempted, even after
    // the feature auto-disabled: a stuck ghost state is worse than one more
    // failing busctl call.
    function clearHighlight() {
        if (hlProc.running) {
            hlProc.pendingIds = []   // a clear supersedes any pending highlight
            return true
        }
        root.runHighlight([])
        return true
    }

    function runHighlight(ids) {
        // busctl array syntax is COUNT-FIRST (verified for WindowView1; same
        // "as" signature here — re-verified live 2026-12-24, exit 0).
        const cmd = ["busctl", "--user", "call", root.hlSvc,
                     root.hlPath, root.hlIface, "highlightWindows", "as",
                     String(ids.length)]
        for (let i = 0; i < ids.length; ++i) cmd.push(String(ids[i]))
        hlProc.command = cmd
        hlProc.running = true
        Log.log("kwinbridge", ids.length === 0 ? "clear highlight"
                                              : "highlight windows: [" + ids.join(", ") + "]")
    }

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
