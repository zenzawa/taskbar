// Phase 5 verification harness — NOT part of the taskbar shell.
// Run: ./run-test.sh (from this directory; mirrors the env run.sh sets).
//
// Verifies mechanically, with [p5test] log lines:
//   1. VirtualDesktopInfo data: currentDesktop, desktopIds/desktopNames
//      (parallelism check for DesktopService.nameFor).
//   2. TasksModel.requestVirtualDesktops moves a window to a chosen desktop
//      (VirtualDesktops role updates — the move really happens).
//   3. The D-Bus switch mechanism (VirtualDesktopManager.current via a
//      Quickshell.Io Process — the KWinBridge pattern) works from QML.
//   4. FR-6 cross-desktop activation: requestActivate on a window living on
//      ANOTHER desktop makes KWin switch to that desktop.
//   5. Dimming predicate inputs: VirtualDesktops / IsOnAllVirtualDesktops
//      role values (TaskTile.onOtherDesktop reads exactly these).
//   6. Cleanup: the window's desktop list and the current desktop restored.
//
// NOTE: this switches the user's desktops several times over ~8 seconds.

import QtQuick
import Quickshell
import Quickshell.Io
import org.kde.taskmanager as TaskManager

ShellRoot {
    id: root

    TaskManager.TasksModel { id: model }
    TaskManager.VirtualDesktopInfo { id: vdi }

    readonly property string tag: "[p5test]"

    // --- test state ---
    property int targetRow: -1
    property var originalDesktops: null   // VirtualDesktops role before the test
    property string originalCurrent: ""
    property string targetDesktop: ""     // desktop the window gets moved to
    property string thirdDesktop: ""      // desktop we switch to for FR-6
    property int step: 0

    // busctl helper — same Process pattern as KWinBridge.qml.
    Process {
        id: bus
        command: []
        running: false
        property string nextStep: ""
        onExited: (code, status) => {
            console.log(root.tag, "busctl exit", code, "-> step", bus.nextStep)
            if (code !== 0) console.log(root.tag, "NOTE: busctl exit", code)
            root.step = parseInt(bus.nextStep)
            t.restart()
        }
    }

    function busctl(args, next) {
        bus.nextStep = String(next)
        bus.command = ["busctl", "--user"].concat(args)
        bus.running = true
    }

    // One-shot step timer: each step does its action, then arms the next.
    Timer {
        id: t
        repeat: false
        interval: 800
        onTriggered: root.runStep()
    }

    function runStep() {
        switch (step) {
            case 1: stepFind(); break
            case 2: stepMove(); break
            case 3: stepVerifyMove(); break
            case 4: stepSwitchThird(); break   // busctl -> step 5
            case 5: stepVerifySwitch(); break
            case 6: stepActivate(); break
            case 7: stepVerifyActivate(); break
            case 8: stepCleanup(); break       // busctl -> step 9
            case 9: stepDone(); break
        }
    }

    // --- step 1: dump desktop info, pick a test window ---
    function stepFind() {
        console.log(tag, "currentDesktop:", vdi.currentDesktop,
                    "| count:", vdi.numberOfDesktops,
                    "| layoutRows:", vdi.desktopLayoutRows)
        const ids = vdi.desktopIds
        const names = vdi.desktopNames
        for (let i = 0; i < ids.length; ++i)
            console.log(tag, "desktop[" + i + "]:", String(ids[i]),
                        "=", String(names[i] !== undefined ? names[i] : "?"),
                        (String(ids[i]) === String(vdi.currentDesktop) ? "<- current" : ""))

        // Find a testable window row (not launcher, not startup, has a uuid).
        let row = -1
        for (let r = 0; r < model.count; ++r) {
            const mi = model.makeModelIndex(r)
            if (model.data(mi, TaskManager.AbstractTasksModel.IsLauncher)) continue
            if (model.data(mi, TaskManager.AbstractTasksModel.IsStartup)) continue
            const wins = model.data(mi, TaskManager.AbstractTasksModel.WinIdList)
            if (wins && wins.length > 0) { row = r; break }
        }
        if (row < 0) {
            console.log(tag, "FAIL: no testable window found — aborting")
            Qt.quit()
            return
        }
        targetRow = row
        originalCurrent = String(vdi.currentDesktop)
        const mi = model.makeModelIndex(row)
        originalDesktops = model.data(mi, TaskManager.AbstractTasksModel.VirtualDesktops) || []
        console.log(tag, "test window: row", row,
                    "| winIds:", JSON.stringify(originalDesktops.length >= 0 ? model.data(mi, TaskManager.AbstractTasksModel.WinIdList) : []),
                    "| VirtualDesktops:", JSON.stringify(originalDesktops),
                    "| IsOnAllVirtualDesktops:", model.data(mi, TaskManager.AbstractTasksModel.IsOnAllVirtualDesktops),
                    "| IsVirtualDesktopsChangeable:", model.data(mi, TaskManager.AbstractTasksModel.IsVirtualDesktopsChangeable))

        const ci = ids.map(String).indexOf(String(vdi.currentDesktop))
        targetDesktop = String(ids[(ci + 1) % ids.length])
        thirdDesktop = String(ids[(ci + 2) % ids.length])
        console.log(tag, "plan: move to", targetDesktop, "| FR-6 switch to", thirdDesktop)
        step = 2
        t.restart()
    }

    // --- step 2: move the window to targetDesktop ---
    function stepMove() {
        const mi = model.makeModelIndex(targetRow)
        console.log(tag, "requestVirtualDesktops(row", targetRow, ", [" + targetDesktop + "])")
        model.requestVirtualDesktops(mi, [targetDesktop])
        step = 3
        t.restart()
    }

    // --- step 3: verify the move + dimming predicate inputs ---
    function stepVerifyMove() {
        const mi = model.makeModelIndex(targetRow)
        const vds = model.data(mi, TaskManager.AbstractTasksModel.VirtualDesktops) || []
        const onAll = model.data(mi, TaskManager.AbstractTasksModel.IsOnAllVirtualDesktops)
        const moved = vds.map(String).indexOf(targetDesktop) !== -1
        console.log(tag, "after move: VirtualDesktops:", JSON.stringify(vds),
                    "| contains target:", moved, moved ? "PASS" : "FAIL")
        // Dimming predicate (TaskTile.onOtherDesktop) with current = original:
        const wouldDim = !onAll && vds.map(String).indexOf(originalCurrent) === -1
        console.log(tag, "dimming predicate inputs: IsOnAll:", onAll,
                    "| wouldDim on", originalCurrent + ":", wouldDim,
                    "(expected true — window is on", targetDesktop + ")")
        step = 4
        t.restart()
    }

    // --- step 4: switch to thirdDesktop via D-Bus (KWinBridge mechanism) ---
    function stepSwitchThird() {
        console.log(tag, "switching current ->", thirdDesktop, "via busctl")
        busctl(["set-property", "org.kde.KWin", "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager", "current", "s", thirdDesktop], 5)
    }

    // --- step 5: verify the switch landed ---
    function stepVerifySwitch() {
        const ok = String(vdi.currentDesktop) === thirdDesktop
        console.log(tag, "after busctl switch: currentDesktop:", vdi.currentDesktop,
                    "| expected:", thirdDesktop, ok ? "PASS" : "FAIL")
        step = 6
        t.restart()
    }

    // --- step 6: FR-6 — activate the window that lives on targetDesktop ---
    function stepActivate() {
        const mi = model.makeModelIndex(targetRow)
        console.log(tag, "FR-6: requestActivate on window on", targetDesktop,
                    "(current is", vdi.currentDesktop + ")")
        model.requestActivate(mi)
        step = 7
        t.restart()
    }

    // --- step 7: verify KWin switched to the window's desktop ---
    function stepVerifyActivate() {
        const ok = String(vdi.currentDesktop) === targetDesktop
        console.log(tag, "FR-6 result: currentDesktop:", vdi.currentDesktop,
                    "| expected:", targetDesktop, ok ? "PASS" : "FAIL",
                    ok ? "(activation switched desktop)" : "(activation did NOT switch desktop)")
        step = 8
        t.restart()
    }

    // --- step 8: cleanup — restore window desktops + current desktop ---
    function stepCleanup() {
        const mi = model.makeModelIndex(targetRow)
        console.log(tag, "cleanup: restoring VirtualDesktops:", JSON.stringify(originalDesktops),
                    "and current ->", originalCurrent)
        model.requestVirtualDesktops(mi, originalDesktops)
        busctl(["set-property", "org.kde.KWin", "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager", "current", "s", originalCurrent], 9)
    }

    // --- step 9: report cleanup + exit ---
    function stepDone() {
        const mi = model.makeModelIndex(targetRow)
        const vds = model.data(mi, TaskManager.AbstractTasksModel.VirtualDesktops) || []
        console.log(tag, "cleanup check: VirtualDesktops:", JSON.stringify(vds),
                    "| currentDesktop:", vdi.currentDesktop)
        console.log(tag, "DONE")
        Qt.quit()
    }

    Component.onCompleted: {
        console.log(tag, "harness started; model count:", model.count)
        step = 1
        t.interval = 1200   // let the model settle first
        t.restart()
    }
}
