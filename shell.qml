import QtQuick
import Quickshell
import qs.core
import qs.services
import qs.ui

// Quickshell KDE-Style Taskbar — shell entry point.
// Spec: "Quickshell KDE-Style Taskbar Spec & Implementation Plan" v1.1.
//
// Phase 1: per-screen PanelWindow with edge anchoring + exclusiveZone,
// Config/Theme singletons with live reload, empty bar rendered with the
// user's KDE colours and font (FR-9, FR-10 partial; ADR-3).
// Phase 2: TaskService/Actions/AppInfo + Taskbar/TaskTile/TaskIndicator —
// running-app tiles with icons, grouping indicators, click/wheel behaviour
// ported from the stock taskmanager (spec §7.1–§7.3, §5.1–§5.2).
// Phase 4: hover preview popups — PreviewController (per-screen hover state
// machine) + PreviewPopup (own layer-shell surface, content-sized, dynamic
// margins) + PreviewCard (live PipeWire thumbnail via ScreencastingRequest,
// stock ToolTipInstance parity) — spec §7.4, ADR-2/ADR-3.
// Phase 7: vertical-edge layouts (left/right icon-only bars), entry/exit/
// reorder animations (~150 ms), per-screen task models with filterByScreen
// (showOnlyCurrentScreen), delegate geometry publication for KWin minimize
// animations, an IPC surface (IpcService: activate/cycle/togglePreview for
// KDE custom shortcuts), and the optional numbered desktop pager.
//
// Phase 0 spike archived at archive/phase0-spike.qml (see README).
//
// Run from this directory:  ./run.sh
//
// GOTCHA (verified 2026-12-22): the QML scanner stops collecting imports at
// the first line containing '{' while still in the file header (scan.cpp:
// inHeader flips on '{'). Keep all imports ABOVE any comment line that
// contains a brace, or `qs.*` imports silently fail with
// "module ... is not installed".
//
// Verified Quickshell 0.3.0 APIs (source at /nix/store/*-source + runtime):
//   - Variants: model list + delegate object declaring its own modelData
//     (variants.cpp sets it via createWithInitialProperties); runtime-verified.
//   - PanelWindow: anchors left/right/top/bottom, margins, exclusiveZone,
//     exclusionMode, screen, color, implicitWidth/Height (panelinterface.hpp).
//   - Quickshell.screens, Quickshell.env("HOME"), Quickshell.shellDir.
//   - FileView: preload/watchChanges/onLoaded/onFileChanged/reload/text()
//     (fileview.hpp/.cpp; text() force-loads synchronously when unprepared).
//   - JsonAdapter: property-per-key mapping with defaults (jsonadapter.hpp docs).

ShellRoot {
    id: root

    Component.onCompleted: {
        console.log("[taskbar] Phase 5 shell loaded | config:", Config.configPath,
                    "| loaded:", Config.loaded, "| screens:", Quickshell.screens.length,
                    "| tasks:", TaskService.tasksModel.count,
                    "| desktop:", DesktopService.currentDesktop);
    }

    // Global keystroke pipeline (user request 2026-12-27, evdev spec): the
    // Python daemon (services/key_listener.py) observes /dev/input/event*
    // passively and streams NDJSON; KeyListener reparses it. The state
    // machine below toggles the start menu on a SOLO Meta tap — Meta down
    // with no other modifier held, then up with no other key pressed in
    // between. Any other key down (Meta+Tab, Meta+Space, …) cancels the tap.
    // The daemon never grabs or blocks input (spec §6).
    //
    // User request 2026-12-27: this evdev path is the ONLY Meta route — the
    // KDE command-shortcut → IPC binding is discarded (IpcService.startMenu()
    // removed, kglobalshortcutsrc accelerator cleared, binding .desktop file
    // deleted). The toggle flips the first registered bar's startMenuOpen
    // directly; IpcService.firstBar() here is just the in-process bar
    // registry — no IPC involved.
    property bool metaSolo: false

    KeyListener {
        id: keys
        onKeyEvent: (key, state, mods, device) => {
            const isMeta = (key === "KEY_LEFTMETA" || key === "KEY_RIGHTMETA");
            if (isMeta && state === "down") {
                // Solo only if no other modifier is held at Meta-down time.
                root.metaSolo = !mods.ctrl && !mods.shift && !mods.alt;
            } else if (!isMeta && state === "down") {
                // Meta+printable chord -> open rofi drun (user request
                // 2026-12-27). Non-printable chords (Meta+Tab &c.) fall
                // through to the cancel below and stay with the desktop.
                const printable = ["KEY_A", "KEY_B", "KEY_C", "KEY_D", "KEY_E",
                                   "KEY_F", "KEY_G", "KEY_H", "KEY_I", "KEY_J",
                                   "KEY_K", "KEY_L", "KEY_M", "KEY_N", "KEY_O",
                                   "KEY_P", "KEY_Q", "KEY_R", "KEY_S", "KEY_T",
                                   "KEY_U", "KEY_V", "KEY_W", "KEY_X", "KEY_Y",
                                   "KEY_Z", "KEY_0", "KEY_1", "KEY_2", "KEY_3",
                                   "KEY_4", "KEY_5", "KEY_6", "KEY_7", "KEY_8",
                                   "KEY_9", "KEY_MINUS", "KEY_EQUAL", "KEY_LEFTBRACE",
                                   "KEY_RIGHTBRACE", "KEY_SEMICOLON", "KEY_APOSTROPHE",
                                   "KEY_GRAVE", "KEY_BACKSLASH", "KEY_COMMA", "KEY_DOT",
                                   "KEY_SLASH"];
                if (root.metaSolo && printable.includes(key)) {
                    const bar = IpcService.firstBar();
                    if (bar !== null) {
                        if (bar.startMenuOpen)
                            bar.startMenuOpen = false;
                        console.log("[taskbar:keys] Meta+" + key + " -> rofi drun");
                        Quickshell.execDetached(["rofi", "-show", "drun"]);
                    } else {
                        console.warn("[taskbar:keys] Meta chord, no bar registered yet");
                    }
                }
                // Another key pressed between the Metas -> cancel the tap.
                root.metaSolo = false;
            } else if (isMeta && state === "up") {
                if (root.metaSolo) {
                    const bar = IpcService.firstBar();
                    if (bar !== null) {
                        console.log("[taskbar:keys] solo Meta -> startMenu open="
                                    + !bar.startMenuOpen);
                        bar.startMenuOpen = !bar.startMenuOpen;
                    } else {
                        console.warn("[taskbar:keys] solo Meta, no bar registered yet");
                    }
                }
                root.metaSolo = false;
            }
        }
    }

    // One panel per screen; hot-plug creates/destroys panels automatically
    // (FR-8, spec §7.8).
    Variants {
        model: Quickshell.screens

        PanelWindow {
            property var modelData
            screen: modelData

            // §7.18 (Phase 8g): on-demand keyboard interactivity — engaged
            // only while this screen's bar holds focus mode, so the bar never
            // steals typing. KWin auto-activates Top-layer surfaces when the
            // property flips true (the context menu has used this mechanism
            // since Phase 6).
            focusable: FocusService.isActiveScreen(modelData)

            readonly property bool horizontal: Config.edge === "top" || Config.edge === "bottom"

            // ADR-3: layer-shell panel, anchored to the configured edge,
            // reserving screen space via exclusiveZone (§4, §7.8).
            anchors {
                top: horizontal ? Config.edge === "top" : true
                bottom: horizontal ? Config.edge === "bottom" : true
                left: horizontal ? true : Config.edge === "left"
                right: horizontal ? true : Config.edge === "right"
            }
            implicitWidth: horizontal ? 0 : Config.thickness
            implicitHeight: horizontal ? Config.thickness : 0
            exclusiveZone: Config.thickness
            exclusionMode: ExclusionMode.Normal
            color: "transparent"

            // Visible bar surface (ADR-3: transparent window + QML Rectangle).
            // Surface colour from config (user request 2026-12-24, sampled
            // from the reference image) instead of the theme background.
            // Phase 8a (§7.20): RTL mirroring — positioners and Layout-attached
            // children mirror when Config.rtl resolves true. NOTE: the ListView
            // delegate flow itself is not mirrored by LayoutMirroring; full RTL
            // list flow would need a positioner-based layout (documented
            // limitation in REPORT.md — grid mode mirrors correctly).
            Rectangle {
                // User request 2026-12-25: horizontal bars paint a visible
                // surface spanning Config.barWidthFraction of the screen's
                // width, centered on it. The PanelWindow stays full-span (the
                // exclusive zone keeps covering the whole edge, so window
                // avoidance is unchanged); vertical bars stay full-span.
                x: horizontal ? Config.barContentX(parent.width) : 0
                y: 0
                width: horizontal ? Config.barContentWidth(parent.width) : parent.width
                height: parent.height
                color: Config.barBackgroundColor
                LayoutMirroring.enabled: Config.rtl
                LayoutMirroring.childrenInherit: true

                // Phase 2: running-app tiles (spec §7.1–§7.3).
                Taskbar {
                    id: taskbarRoot
                    anchors.fill: parent
                    screen: modelData      // Phase 7: per-screen model routing
                    previewController: screenPreview
                    menuController: screenMenu
                }
            }

            // Phase 4 (spec §7.4): per-screen hover preview. The controller
            // holds the hover/timer state; the popup is its own nested
            // layer-shell surface (sized to content, positioned via margins,
            // exclusiveZone -1 — it never reserves space).
            PreviewController {
                id: screenPreview
                screen: modelData
                anchorItem: taskbarRoot
            }
            PreviewPopup {
                controller: screenPreview
            }
            // Phase 6 (spec §7.6): per-screen context menu. The controller
            // holds the open state + item snapshot; the surface is a
            // full-screen modal layer-shell window that exists only while
            // the menu is open.
            MenuController {
                id: screenMenu
                screen: modelData
                anchorItem: taskbarRoot
            }
            TaskContextMenu {
                controller: screenMenu
            }
            // Start menu (user request 2026-12-25): pixel-art surface opened by
            // the start button's click — state lives on the Taskbar; item clicks
            // and dismissals close it here. Item actions fire inside StartMenu
            // (trigger()); this handler only closes the surface.
            StartMenu {
                screen: modelData
                open: taskbarRoot.startMenuOpen
                onItemClicked: taskbarRoot.startMenuOpen = false
                onDismissed: taskbarRoot.startMenuOpen = false
            }
        }
    }

    // Live-reload feedback: log when config or theme change at runtime (FR-10).
    Connections {
        target: Config
        function onThicknessChanged() {
            console.log("[taskbar:config] thickness changed ->", Config.thickness);
        }
        function onEdgeChanged() {
            console.log("[taskbar:config] edge changed ->", Config.edge);
        }
    }
    Connections {
        target: Theme
        function onSchemeNameChanged() {
            console.log("[taskbar:theme] scheme changed ->", Theme.schemeName);
        }
    }

    // Phase 7 (spec §7.8 hot-unplug): prune cached per-screen task models
    // for screens that went away (Variants destroys their panels).
    Connections {
        target: Quickshell
        function onScreensChanged() {
            console.log("[taskbar] screens changed ->", Quickshell.screens.length);
            TaskService.pruneScreenModels();
        }
    }
}
