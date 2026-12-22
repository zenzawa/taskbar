// Phase 0 feasibility spike — Quickshell KDE-Style Taskbar
// Spec: "Quickshell KDE-Style Taskbar Spec & Implementation Plan" §10 Phase 0.
//
// Run (from this directory):  ./run-spike.sh
// Or manually with the env vars run-spike.sh sets:
//   qs -p /home/zenzawa/Documents/clankers/workspaces/taskbar
//
// Gate criteria covered here:
//   (a) import of org.kde.taskmanager succeeds
//   (b) TasksModel.count reflects open windows   [needs KWin session + §8 authorisation]
//   (c) desktop changes are reflected live       [needs KWin session]
//   (d) a thumbnail renders for a visible window [needs KWin session; the test
//       window below shows the live source or a clear "pending" status]
// Under a non-KWin session (e.g. Hyprland) only (a) plus object creation can
// pass; (b)-(d) must be re-tested in a Plasma Wayland session. The spike must
// degrade gracefully (log pending, show status text), never crash.
//
// Verified APIs (plasma-workspace Plasma/6.6 sources + installed qmltypes):
//   - WinIdList role on Wayland returns QVariantList{ PlasmaWindow.uuid }
//     (waylandtasksmodel.cpp: `return QVariantList{window->uuid};`)
//   - ScreencastingRequest.uuid is documented as PlasmaWindow::uuid and
//     "@see TasksModel::WinIdList" (screencastingrequest.h); nodeId is the
//     offered PipeWire node id.
//   - Stock applet does the same: PipeWireThumbnail.qml binds
//     `ScreencastingRequest.uuid` to the window's winId (= WinIdList entry,
//     see Task.qml `mainItem.windows = model.WinIdList` and ToolTipInstance.qml)
//     and PipeWireSourceItem to `request.nodeId`; `ready` = hasThumbnail.
//   - Quickshell 0.3.0 PanelWindow (src/window/panelinterface.hpp):
//     anchors{left,right,top,bottom}, margins, exclusiveZone, exclusionMode,
//     aboveWindows; window props from QsWindow: visible, color, width, height,
//     implicitWidth/Height, contentItem; children go into the window content.

import QtQuick
import Quickshell
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

ShellRoot {
    id: root

    // --- Criterion (a): the import above failing would abort the whole file. ---
    Component.onCompleted: {
        console.log("[phase0] shell.qml loaded — import org.kde.taskmanager OK");
        console.log("[phase0] TasksModel:", typeof TaskManager.TasksModel,
                    "| VirtualDesktopInfo:", typeof TaskManager.VirtualDesktopInfo,
                    "| ScreencastingRequest:", typeof TaskManager.ScreencastingRequest,
                    "| PipeWireSourceItem:", typeof PipeWire.PipeWireSourceItem);
    }

    // =====================================================================
    // Criterion (d) plumbing: pick the first visible window's uuid, request a
    // screencast for it, render the PipeWire source in the test window below.
    // =====================================================================

    property string thumbUuid: ""   // uuid of the window we are thumbnailing

    // Scan the model for the first window task and take WinIdList[0].
    // Called on count changes and periodically (windows appear/change without
    // necessarily changing the total count).
    function refreshThumbUuid() {
        for (var i = 0; i < tasks.count; ++i) {
            var idx = tasks.index(i, 0);
            if (!tasks.data(idx, TaskManager.AbstractTasksModel.IsWindow)) continue;
            var winIds = tasks.data(idx, TaskManager.AbstractTasksModel.WinIdList);
            if (winIds && winIds.length > 0) {
            var uuid = String(winIds[0]);
            if (uuid !== root.thumbUuid) {
                console.log("[phase0] thumb uuid ->", uuid, "(row", i, ")",
                            "| AppName:", tasks.data(idx, TaskManager.AbstractTasksModel.AppName),
                            "| IsMinimized:", tasks.data(idx, TaskManager.AbstractTasksModel.IsMinimized),
                            "| IsActive:", tasks.data(idx, TaskManager.AbstractTasksModel.IsActive));
                root.thumbUuid = uuid;
            }
            return;
            }
        }
        if (root.thumbUuid !== "") {
            console.log("[phase0] thumb uuid -> (none; no window tasks)");
            root.thumbUuid = "";
        }
    }

    // --- The unified task model (spec §7.1 mirrors the stock applet) ---
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupApplications

        // Seed a few launchers so the model pipeline can be exercised even
        // before KWin authorisation exists (launchers are resolved locally,
        // windows are not). Replaced by PinStore in Phase 3.
        launcherList: [
            "preferred://browser",
            "applications:org.kde.dolphin.desktop",
            "applications:org.kde.konsole.desktop"
        ]

        onCountChanged: {
            console.log("[phase0] tasks.count changed ->", count);
            if (count > 0) {
                var i0 = index(0, 0);
                console.log("[phase0] row0 AppId:", tasks.data(i0, TaskManager.AbstractTasksModel.AppId),
                            "| IsWindow:", tasks.data(i0, TaskManager.AbstractTasksModel.IsWindow),
                            "| IsActive:", tasks.data(i0, TaskManager.AbstractTasksModel.IsActive));
            }
            root.refreshThumbUuid();
        }
        onLauncherListChanged:
            console.log("[phase0] launcherList changed ->", JSON.stringify(launcherList));
    }

    // --- Criterion (c): virtual desktops ---
    TaskManager.VirtualDesktopInfo {
        id: vdi
        onCurrentDesktopChanged:
            console.log("[phase0] currentDesktop changed ->", currentDesktop,
                        "of", numberOfDesktops);
        onNumberOfDesktopsChanged:
            console.log("[phase0] numberOfDesktops changed ->", numberOfDesktops);
    }

    // Maps PipeWire.PipeWireSourceItem.StreamState (scoped enum declared as
    // { Error, Unconnected, Connecting, Paused, Streaming }) to a name for
    // readable diagnostic logs.
    function stateName(s) {
        var names = ["Error", "Unconnected", "Connecting", "Paused", "Streaming"];
        return (typeof s === "number" && s >= 0 && s < names.length) ? names[s] : String(s);
    }

    // Periodic status line (spec §10 snippet) + uuid refresh.
    Timer {
        interval: 2000; running: true; repeat: true
        onTriggered: {
            console.log("[phase0] tasks", tasks.count,
                        "launchers", tasks.launcherCount,
                        "desktop", vdi.currentDesktop, "of", vdi.numberOfDesktops);
            console.log("[phase0] testWindow w/h/vis/bvis:", testWindow.width, testWindow.height,
                        testWindow.visible, testWindow.backingWindowVisible,
                        "| min/max/fs:", testWindow.minimized, testWindow.maximized, testWindow.fullscreen,
                        "| screen:", testWindow.screen ? testWindow.screen.name : "<null>");
            root.refreshThumbUuid();
            // Run-3 stream diagnostics (narrowly scoped, 2026-12-22): the
            // kpipewire stream lifecycle discriminates why nodeId was
            // delivered but `ready` never flipped (README rev. 5).
            console.log("[phase0] stream: state", stateName(pipewireSource.state),
                        "| ready", pipewireSource.ready,
                        "| nodeId", pipewireSource.nodeId,
                        "| fd", pipewireSource.fd,
                        "| streamSize", pipewireSource.streamSize.width + "x" + pipewireSource.streamSize.height,
                        "| usingDmaBuf", pipewireSource.usingDmaBuf);
        }
    }

    // Screencast request for the chosen window. On KWin with §8 authorisation
    // and a visible (non-minimized, non-capture-excluded) window this yields a
    // nonzero nodeId. Under Hyprland / without authorisation it stays 0.
    TaskManager.ScreencastingRequest {
        id: screencast
        uuid: root.thumbUuid
        onNodeIdChanged:
            console.log("[phase0] ScreencastingRequest nodeId ->", nodeId,
                        "(uuid:", uuid === "" ? "<empty>" : uuid, ")")
    }

    // =====================================================================
    // Test window: renders the live PipeWire source when ready, otherwise a
    // clear status text (icon/text fallback per spec §3.2 degradation rule).
    //
    // PHASE 0 FINDINGS (KDE Plasma 6.6.6 / KWin 6.6, quickshell 0.3.0 + Qt 6.11.3):
    //   1. BOTH window types RENDER correctly under KWin — user-confirmed:
    //      the grey FloatingWindow (runs 6-8, 10) and the dark-blue bottom-right
    //      PanelWindow (run 10, 22:23-22:25, configure 0->360x200 received).
    //      An earlier "PanelWindow does not render" conclusion was WRONG: it was
    //      based on (a) screenshot pixel analysis, which is invalid because
    //      KWin's ScreenShot/spectacle capture appears to OMIT quickshell
    //      windows entirely (waybar and konsole ARE captured; quickshell
    //      windows never are, in any run), and (b) a user "not visible" answer
    //      for run 9, which never actually ran (empty log, dead job).
    //   2. Consequence for the harness: screenshots CANNOT verify quickshell
    //      windows on this system. Visibility must be confirmed by a human
    //      observer (or a capture path that includes these surfaces).
    //   3. The test window below (FloatingWindow) and the PanelWindow test
    //      window further down are both kept as live visibility controls.
    // =====================================================================
    FloatingWindow {
        id: testWindow
        implicitWidth: 420
        implicitHeight: 260
        color: "#e0202020"
        visible: true
        title: "Phase 0 Thumbnail Test"

        // --- Phase 0 visibility diagnostics (harness only) ---
        onWidthChanged: console.log("[phase0] testWindow width ->", width)
        onHeightChanged: console.log("[phase0] testWindow height ->", height)
        onVisibleChanged: console.log("[phase0] testWindow visible ->", visible)
        onBackingWindowVisibleChanged:
            console.log("[phase0] testWindow backingWindowVisible ->", backingWindowVisible)
        onScreenChanged:
            console.log("[phase0] testWindow screen ->", screen ? screen.name : "<null>")
        onMinimizedChanged: console.log("[phase0] testWindow minimized ->", minimized)
        onMaximizedChanged: console.log("[phase0] testWindow maximized ->", maximized)
        onFullscreenChanged: console.log("[phase0] testWindow fullscreen ->", fullscreen)

        // Live thumbnail source (stock pattern: PipeWireThumbnail.qml).
        //
        // RUN-3 FIX (2026-12-22): the previous `visible: ready` binding was a
        // deadlock. PipeWireSourceItem::itemChange() deactivates the PipeWire
        // stream while the item is invisible (setActive(isVisible())), a
        // paused stream never dequeues/delivers frames, KWin's ScreenCastStream
        // pauses its source in lockstep (screencaststream.cpp: PAUSED ->
        // m_source->pause(); record() drops frames unless STREAMING), and
        // `ready` only flips true on the FIRST frame (processFrame ->
        // updateTexture* -> setReady(true)). So visible:ready meant: hidden ->
        // paused -> no frames -> never ready -> never visible. The stock
        // applet never binds visibility to ready; the item stays visible and
        // paints nothing until frames arrive (updatePaintNode -> nullptr).
        PipeWire.PipeWireSourceItem {
            id: pipewireSource
            anchors.fill: parent
            nodeId: screencast.nodeId
            // Run-3 diagnostics: log every kpipewire stream state transition.
            onStateChanged:
                console.log("[phase0] pipewireSource state ->", stateName(pipewireSource.state),
                            "| streamSize:", pipewireSource.streamSize.width + "x" + pipewireSource.streamSize.height,
                            "| fd:", pipewireSource.fd,
                            "| nodeId:", pipewireSource.nodeId,
                            "| ready:", pipewireSource.ready);
            onReadyChanged: {
                // error() is intentionally NOT called here: kpipewire 6.6.6
                // PipeWireSourceStream::error() null-derefs while no stream
                // exists yet (SIGSEGV 2026-12-22; see README rev. 4).
                console.log("[phase0] PipeWireSourceItem ready ->", ready,
                            "| state:", stateName(pipewireSource.state));
                if (ready) console.log("[phase0] THUMBNAIL RENDERING — criterion (d) candidate PASS");
            }
        }

        // Status overlay shown whenever the source is not ready. Keyed off
        // `ready` (NOT `visible`): the source item now stays visible at all
        // times per the stock PipeWireThumbnail pattern.
        Column {
            anchors.centerIn: parent
            width: parent.width - 24
            spacing: 6
            visible: !pipewireSource.ready

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: "#eeeeee"
                wrapMode: Text.Wrap
                text: "Phase 0 thumbnail test"
                font.pixelSize: 16
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: "#aaaaaa"
                wrapMode: Text.Wrap
                // error() is intentionally NOT part of the status text: kpipewire
                // 6.6.6 PipeWireSourceStream::error() null-derefs while no stream
                // exists yet — this binding was the SIGSEGV site on 2026-12-22
                // (stack: QQmlBinding::doUpdate; see README rev. 4).
                text: screencast.uuid === ""
                    ? "No window task with a WinIdList uuid.\nKWin denied org_kde_plasma_window_management\n(no authorization desktop file) — see README."
                    : "uuid: " + screencast.uuid + "\nnodeId: " + screencast.nodeId +
                      "\nready: " + pipewireSource.ready +
                      "\nstate: " + stateName(pipewireSource.state)
            }
        }
    }

    // Second test window: the ORIGINAL PanelWindow (wlr-layer-shell), bottom-right
    // anchored, in a distinct dark-blue color so a human observer can tell it
    // apart from the grey FloatingWindow above. Screenshots cannot be trusted
    // for quickshell windows (see README: capture appears to omit them), so this
    // run asks the user whether they see a dark-blue panel in the bottom-right
    // corner above the taskbar.
    PanelWindow {
        id: panelWindow
        anchors { bottom: true; right: true }
        margins { bottom: 24; right: 24 }
        implicitWidth: 360
        implicitHeight: 200
        color: "#e0183050"
        visible: true

        onWidthChanged: console.log("[phase0] panelWindow width ->", width)
        onHeightChanged: console.log("[phase0] panelWindow height ->", height)
        onVisibleChanged: console.log("[phase0] panelWindow visible ->", visible)
        onBackingWindowVisibleChanged:
            console.log("[phase0] panelWindow backingWindowVisible ->", backingWindowVisible)
        onScreenChanged:
            console.log("[phase0] panelWindow screen ->", screen ? screen.name : "<null>")

        Text {
            anchors.centerIn: parent
            width: parent.width - 16
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: "#eeeeee"
            text: "PANELWINDOW TEST\n(dark-blue, bottom-right\nanchor, above taskbar)"
            font.pixelSize: 15
        }
    }

    Component.onDestruction:
        console.log("[phase0] shell.qml destroyed")
}
