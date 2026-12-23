pragma Singleton

// BadgeService — Unity LauncherEntry badges + progress (spec §7.14, FR-12).
//
// Source survey (verified 2026-12-23):
// - org.kde.plasma.private.taskmanager does NOT exist in plasma-workspace
//   6.6.6 (its private-plugin list has no taskmanager), and neither
//   plasma-desktop nor plasma-workspace contains "Unity.LauncherEntry" /
//   "unitylauncher" strings — Plasma 6.6 dropped Unity support, so the
//   spec's preferred path is unavailable here.
// - org.kde.notificationmanager is not running on this system (busctl
//   --user list --activated shows nothing matching notif/unity/canonical)
//   and no Quickshell module imports it — the spec's optional second source
//   is omitted with reason (its own "verify" clause).
// So this service takes the spec's fallback path: a long-lived
// `dbus-monitor --session` Process filtered to com.canonical.Unity.LauncherEntry,
// parsed incrementally (Quickshell.Io SplitParser, default \n split), keeping
// the latest state per app id. Updates are partial (only changed properties
// are present) so they are MERGED into per-app records; counts clamp to >= 0,
// progress clamps to 0..1, unknown keys/types are ignored (reference dock
// semantics — wiki.ubuntu.com/Unity/LauncherAPI, electron's launcher_entry.cc,
// penso/dock docs/badges.md).
//
// Wire format: signal Update(s app_uri, a{sv} props) on interface
// com.canonical.Unity.LauncherEntry; app_uri = "application://<id>.desktop";
// keys: count (int), count-visible (bool), progress (double 0..1),
// progress-visible (bool), urgent (bool).
//
// Matching (spec §7.14): normalise desktop ids (strip application:// and
// .desktop, lower-case) and match to the task's AppId; when the AppId is
// not the desktop-file id (verified case: chromium's Exec=chromium vs
// chromium-browser.desktop), the app's DesktopEntry id is tried as a
// fallback — see recordForAppId(); TaskTile binds through it.
//
// Known limitation (documented deviation): state is keyed by app id only,
// not per D-Bus sender — a sender that exits without sending a clearing
// update leaves its badge until the next update for that app. The spec's
// exit criterion ("clear correctly" via app-sent clears) is met; NameDied-
// based cleanup could be added later if stale badges become a problem.
//
// Auto-disable on failure (§5.2 risk table): a monitor that exits sets
// available=false and logs once; UI hides all badge chrome. (0.3.0 exposes
// no start-failure signal — see the Process note below.)
import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.services

Singleton {
    id: root

    // False once the monitor has failed — UI hides all badge chrome.
    property bool available: true
    // Bumped on every applied update; UI bindings read it via
    // recordForAppId() so tiles re-evaluate when state changes.
    property int version: 0
    // Normalised app id -> {count, countVisible, progress, progressVisible, urgent}
    property var records: ({})

    Process {
        id: monitor
        command: []
        running: false
        stdout: SplitParser {
            onRead: line => root.feedLine(line)
        }
        onExited: (exitCode, exitStatus) => {
            if (root.available) {
                root.available = false
                Log.warn("badges", "unity monitor exited (" + exitCode +
                         ") — badges disabled for this session")
            }
        }
        // NOTE: quickshell 0.3.0 exposes no Process error/start-failure signal
        // (onErrorOccurred is rejected at load — added in a later release).
        // dbus-monitor's presence is verified on this system; if it ever fails
        // to start, running stays false and no records accumulate, so badges
        // simply never appear (graceful degradation).
    }

    Component.onCompleted: {
        // Match rule is one argv element; dbus-monitor parses it itself.
        // Bare-binary pattern matches KWinBridge's busctl calls.
        monitor.command = ["dbus-monitor", "--session",
                           "type='signal',interface='com.canonical.Unity.LauncherEntry'"]
        monitor.running = true
        Log.log("badges", "unity launcher monitor started")
    }

    // --- incremental parser (dbus-monitor text output, line-at-a-time) ---
    // 0 idle; 1 header seen (expecting the uri string arg); 2 inside the
    // a{sv} argument array (dict entries: key string + variant value).
    property int parseState: 0
    property string pendingUri: ""
    property string pendingKey: ""
    property var pendingProps: ({})

    function feedLine(raw) {
        const line = raw.trim()
        if (root.parseState === 0) {
            if (line.indexOf("member=Update") >= 0) {
                root.parseState = 1
                root.pendingUri = ""
                root.pendingKey = ""
                root.pendingProps = ({})
            }
            return
        }
        if (root.parseState === 1) {
            // First string argument is the app uri.
            const m = line.match(/^string\s+"(.*)"$/)
            if (m) {
                root.pendingUri = m[1]
                root.parseState = 2
            }
            return
        }
        // State 2: inside the array. "]" closes it -> apply the merge.
        if (line === "]") {
            root.applyUpdate(root.pendingUri, root.pendingProps)
            root.parseState = 0
            return
        }
        const km = line.match(/^string\s+"(.*)"$/)
        if (km) { root.pendingKey = km[1]; return }
        const vm = line.match(/^variant\s+(\S+)\s+(.*)$/)
        if (vm && root.pendingKey !== "") root.ingest(vm[1], vm[2])
    }

    function ingest(type, val) {
        switch (root.pendingKey) {
            case "count": {
                const n = parseInt(val, 10)
                if (!isNaN(n)) root.pendingProps.count = Math.max(0, n)
                break
            }
            case "count-visible":
                root.pendingProps.countVisible = (val === "true")
                break
            case "progress": {
                const p = parseFloat(val)
                if (!isNaN(p)) root.pendingProps.progress = Math.min(1, Math.max(0, p))
                break
            }
            case "progress-visible":
                root.pendingProps.progressVisible = (val === "true")
                break
            case "urgent":
                root.pendingProps.urgent = (val === "true")
                break
            default:
                break   // unknown key or unexpected type — ignored (reference semantics)
        }
    }

    function applyUpdate(uri, props) {
        const id = root.normalizeId(uri)
        if (id === "") return
        const prev = root.records[id]
        const rec = prev !== undefined
            ? Object.assign({}, prev)
            : { count: 0, countVisible: false, progress: 0, progressVisible: false, urgent: false }
        // Updates are partial — merge only the keys present in this update.
        if (props.count !== undefined) rec.count = props.count
        if (props.countVisible !== undefined) rec.countVisible = props.countVisible
        if (props.progress !== undefined) rec.progress = props.progress
        if (props.progressVisible !== undefined) rec.progressVisible = props.progressVisible
        if (props.urgent !== undefined) rec.urgent = props.urgent
        const next = Object.assign({}, root.records)
        next[id] = rec
        root.records = next
        root.version++
        Log.log("badges", "update " + id + ": count=" + rec.count +
                (rec.countVisible ? "(vis)" : "") + ", progress=" + rec.progress.toFixed(2) +
                (rec.progressVisible ? "(vis)" : "") + (rec.urgent ? ", urgent" : ""))
    }

    // Strip application:// and .desktop, lower-case (spec §7.14 rule).
    function normalizeId(s) {
        let v = s || ""
        v = v.replace(/^application:\/\//, "")
        if (v.endsWith(".desktop")) v = v.slice(0, -8)
        return v.toLowerCase()
    }

    // Tile-facing lookup. Reading `version` here makes any binding that
    // calls this re-evaluate on every applied update (seq-bump pattern).
    function recordForAppId(appId) {
        if (!root.available || !appId) return null
        const _seq = root.version   // binding dependency read
        const direct = root.records[root.normalizeId(appId)]
        if (direct !== undefined) return direct
        // Unity keys by desktop-file id, but KWin's AppId can differ
        // (chromium vs chromium-browser.desktop) — try the entry id too.
        const entry = AppInfo.entryFor(appId)
        if (entry !== null && entry.id !== "") {
            const viaEntry = root.records[root.normalizeId(entry.id)]
            if (viaEntry !== undefined) return viaEntry
        }
        return null
    }
}