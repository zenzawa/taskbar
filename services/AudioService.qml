pragma Singleton

// AudioService — PipeWire output-stream tracking (spec §7.15, FR-13).
//
// API survey (verified 2026-12-23 against the bundled qmltypes + docs):
// - Quickshell.Services.Pipewire is a singleton (isSingleton: true);
//   `Pipewire.nodes` is an UntypedObjectModel (QAbstractListModel-based)
//   exposing `values: QObjectList` with a `valuesChanged` notify, so any
//   binding that reads `.values` re-evaluates when the node graph changes.
// - PwObjectTracker.objects is a writable QObjectList; binding it to
//   `Pipewire.nodes.values` satisfies the spec's "bind nodes with a
//   PwObjectTracker before reading their audio state" rule (the binding
//   re-runs on valuesChanged and re-sets the list).
// - PwNode has no playback-state property; PwNodeAudio exposes only
//   muted/volume/channels/volumes. "Actively playing" is therefore derived
//   from PwNodePeakMonitor peaks (node/enabled/peaks/peak are all live).
//   A fixed pool of monitors is assigned to live stream nodes by
//   recompute(); streams beyond the pool cap report playing=false
//   (documented deviation, cap = 8 — typical desktops have far fewer).
//
// Matching (spec order): process id, then application.process.binary, then
// application name. The pid step matches the task's AppPid directly; a
// /proc child-process scan is NOT implemented (Quickshell exposes no proc
// API and shelling out per recompute was judged too heavy) — browsers and
// Electron apps are covered by the binary/name steps anyway, which is
// exactly the spec's stated reason for keeping those fallbacks. Flatpak
// streams that expose neither a usable pid nor binary degrade silently to
// no glyph (spec allows silent degradation).
//
// Change detection: node-list changes arrive via the valuesChanged binding;
// peak activity arrives via the monitor onPeakChanged handlers; muted and
// property drift are covered by a 1 s poll (recompute()). A poll was chosen
// over per-node signal wiring because PwNodeAudio's notify signals cannot
// be attached to objects we did not declare.
//
// Mute writability of PwNodeAudio.muted is verified live in Phase 8e
// testing; the busctl SetMute fallback (KWinBridge pattern) is the plan if
// the property turns out read-only here.

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.core
import qs.services

Singleton {
    id: root

    // Peak-monitor pool cap (see header).
    readonly property int monitorPoolSize: 8

    // Bumped whenever the derived stream table changes; UI bindings read it
    // so they re-evaluate (same seq-bump pattern as BadgeService.version).
    property int version: 0

    // Rebuilt stream records: { pid, binary, name, muted, playing, node }.
    // Plain JS objects (the `node` member holds a live PwNode reference used
    // only for mute toggling — never read from bindings).
    property var streams: []

    readonly property int streamCount: streams.length

    // Spec §7.15: bind nodes before reading audio state; re-sets on change.
    PwObjectTracker {
        id: tracker
        objects: Pipewire.nodes.values
    }

    // Peak monitor pool. Live probe (2026-12-24) showed Repeater delegates
    // never complete inside a Singleton on this build (0 registrations), so
    // the monitors are declared explicitly through an inline component —
    // same child-object pattern as BadgeService's dbus-monitor Process,
    // which does complete. Assigned to live stream nodes by recompute().
    component PeakMon: PwNodePeakMonitor {
        onPeakChanged: root.notePeak(node ? node.id : -1, peak)
    }

    PeakMon { id: mon0 }
    PeakMon { id: mon1 }
    PeakMon { id: mon2 }
    PeakMon { id: mon3 }
    PeakMon { id: mon4 }
    PeakMon { id: mon5 }
    PeakMon { id: mon6 }
    PeakMon { id: mon7 }

    readonly property var pool: [mon0, mon1, mon2, mon3, mon4, mon5, mon6, mon7]

    // Re-evaluates on every node-graph change (valuesChanged notify).
    property var nodeWatch: Pipewire.nodes.values
    onNodeWatchChanged: root.recompute()

    // Property-level drift (muted flips, prop keys) — cheap safety net.
    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.recompute()
    }

    Component.onCompleted: Log.log("audio-service", "AudioService started (pipewire nodes tracked, pool=" + root.monitorPoolSize + ")")

    // Peak activity -> record.playing with a single threshold; bump only on
    // state crossings so continuous audio does not spam the version counter.
    function notePeak(nodeId, peak) {
        for (const s of streams) {
            if (s.node && s.node.id === nodeId) {
                const playing = peak > 0.001
                if (playing !== s.playing) {
                    s.playing = playing
                    Log.log("audio-service", "node " + nodeId + " playing=" + playing)
                    version++
                }
                return
            }
        }
    }

    function recompute() {
        const out = []
        const values = Pipewire.nodes.values || []
        for (const node of values) {
            if (!node || !node.isStream) continue
            const props = node.properties || {}
            // PwNodePeakMonitor spawns its own capture stream (verified live
            // 2026-12-24): node.name is ".quickshell-wrapped" and the label
            // "Quickshell Peak Detect" lives only in the application.name /
            // node.description props. It is not application audio, so match
            // on those props directly (the QML name/description chain is
            // useless here — the name is always truthy).
            const label = String(props["application.name"] || props["node.description"] || "")
            if (/peak detect/i.test(label)) continue
            const pid = parseInt(props["application.process.id"] || "", 10)
            out.push({
                pid: isNaN(pid) ? 0 : pid,
                binary: String(props["application.process.binary"] || ""),
                name: String(props["application.name"] || props["node.description"] || ""),
                muted: node.audio ? node.audio.muted : false,
                playing: false, // refreshed by peak handlers / next poll
                node: node
            })
        }
        // Assign the monitor pool; extra streams stay playing=false.
        for (let i = 0; i < pool.length; i++) {
            const mon = pool[i]
            if (!mon) continue
            mon.node = i < out.length ? out[i].node : null
        }
        // Preserve playing flags across rebuilds when the same node survives.
        for (const s of out) {
            for (const old of streams) {
                if (old.node && old.node.id === s.node.id) {
                    s.playing = old.playing
                    break
                }
            }
        }
        const changed = JSON.stringify(out.map(s => [s.pid, s.binary, s.name, s.muted, s.playing]))
                    !== JSON.stringify(streams.map(s => [s.pid, s.binary, s.name, s.muted, s.playing]))
        streams = out
        if (changed) version++
    }

    // Match order per spec §7.15: pid, then binary, then app name.
    // Returns the record or null; TaskTile binds through this and reads
    // `version` so it re-evaluates on every change.
    function recordForApp(appId, appPid, appName) {
        const want = String(appId || "").toLowerCase()
        for (const s of streams) {
            if (appPid > 0 && s.pid === appPid) return s
        }
        for (const s of streams) {
            if (s.binary && s.binary.toLowerCase() === want) return s
        }
        const wantName = String(appName || "").toLowerCase()
        if (wantName) {
            for (const s of streams) {
                if (s.name && s.name.toLowerCase() === wantName) return s
            }
        }
        return null
    }

    // Glyph state for a tile: "playing" | "muted" | null (no matched stream).
    function stateFor(appId, appPid, appName) {
        const rec = recordForApp(appId, appPid, appName)
        if (!rec) return null
        return rec.muted ? "muted" : (rec.playing ? "playing" : "idle")
    }

    // Toggle mute for every stream matched to this app (spec: click toggles
    // mute for all matched streams). Logs the write result; if PwNodeAudio
    // .muted turns out read-only on this system, the busctl SetMute fallback
    // replaces this body (documented deviation path).
    function toggleMute(appId, appPid, appName) {
        let n = 0
        const want = String(appId || "").toLowerCase()
        for (const s of streams) {
            const isMatch = (appPid > 0 && s.pid === appPid)
                         || (s.binary && s.binary.toLowerCase() === want)
                         || (appName && s.name && s.name.toLowerCase() === String(appName).toLowerCase())
            if (!isMatch || !s.node || !s.node.audio) continue
            try {
                s.node.audio.muted = !s.node.audio.muted
                n++
            } catch (e) {
                Log.log("audio-service", "mute write failed for node " + s.node.id + ": " + e)
            }
        }
        Log.log("audio-service", "toggleMute(" + appId + "): toggled " + n + " stream(s)")
        recompute()
    }

    // Probe support (qs ipc call taskbar audioStatus).
    function statusText() {
        const m0 = pool[0]
        let diag = `mons=${pool.length} pool0=${m0 ? (m0.node ? String(m0.node.id) : "null") : "missing"}`
        for (const mon of pool) {
            if (mon && mon.node) diag += ` [mon node=${mon.node.id} en=${mon.enabled} peak=${mon.peak.toFixed(4)}]`
        }
        return streams.map(s => `${s.binary || s.name || "?"} pid=${s.pid} muted=${s.muted} playing=${s.playing}`).join("; ")
            + diag + (streams.length ? "" : " (no streams)")
    }
}
