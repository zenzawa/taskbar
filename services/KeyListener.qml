import QtQuick
import Quickshell
import Quickshell.Io

// Headless keystroke listener (user request 2026-12-27, evdev spec
// deliverable C). Spawns services/key_listener.py — a passive evdev daemon
// that streams unbuffered NDJSON lines on stdout — and reparses each line
// into reactive properties + a keyEvent signal for shell.qml's solo-Meta
// state machine. The daemon restarts itself 3 s after an unexpected exit.
// Runs against the system python3, which bundles evdev (flake
// home/packages.nix); no nix-shell shebang needed.
Scope {
    id: root

    property string lastKey: ""
    property string lastState: ""
    property string lastDevice: ""
    property var activeMods: ({ ctrl: false, shift: false, alt: false, meta: false })
    readonly property bool running: keyProc.running

    signal keyEvent(string key, string state, var mods, string device)

    Process {
        id: keyProc
        command: ["python3", Quickshell.shellDir + "/services/key_listener.py"]
        running: true

        stdout: SplitParser {
            onRead: (data) => {
                const line = data.trim();
                if (!line) return;
                try {
                    const evt = JSON.parse(line);
                    root.lastKey = evt.key ?? "";
                    root.lastState = evt.state ?? "";
                    root.lastDevice = evt.device ?? "";
                    if (evt.mods) {
                        root.activeMods = evt.mods;
                    }
                    root.keyEvent(root.lastKey, root.lastState, root.activeMods, root.lastDevice);
                } catch (err) {
                    console.warn("[KeyListener] Failed to parse JSON line:", line, err);
                }
            }
        }

        stderr: SplitParser {
            onRead: (data) => {
                console.warn("[KeyListener]", data.trim());
            }
        }

        onExited: (exitCode, exitStatus) => {
            console.warn("[KeyListener] Process exited with code:", exitCode, "status:", exitStatus);
            restartTimer.restart();
        }
    }

    Timer {
        id: restartTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (!keyProc.running) {
                keyProc.running = true;
            }
        }
    }
}
