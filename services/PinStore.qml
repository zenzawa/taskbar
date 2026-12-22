pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.core

// PinStore — persists the ordered pinned-launcher list across restarts
// (spec ADR-4, §7.5). It is the single source of truth for pins: TaskService
// binds TasksModel.launcherList to `launchers`, and every pin/unpin/reorder
// mutates the persisted adapter state here, which mirrors to `launchers` and
// autosaves.
//
// Loop-freedom: state.json sits beside config.json (gitignored, spec §9) and is
// read/written by FileView + JsonAdapter with atomicWrites (temp + rename).
// Loading from disk blocks adapter changes (no echo write); watchChanges is off
// so our own atomic writes never trigger a reload. PinStore is authoritative and
// never mirrors launcherListChanged back, so there is no write loop.
Singleton {
    id: root

    readonly property string statePath: Quickshell.shellDir + "/state.json"

    // Ordered launcher urls in libtaskmanager format, e.g.
    // "applications:org.kde.dolphin.desktop". Mirrors the persisted state.
    property list<string> launchers: state.launchers

    // True once state.json has been read or first-run defaults seeded.
    readonly property bool loaded: stateFile.loaded

    FileView {
        id: stateFile
        path: root.statePath
        atomicWrites: true          // write temp + rename (spec §7.5)
        watchChanges: false         // we own the file; ignore our own writes
        onAdapterUpdated: stateFile.writeAdapter()
        onLoadFailed: (error) => root.seedDefaults(error)

        JsonAdapter {
            id: state
            property int version: 1
            property list<string> launchers: []
        }
    }

    function seedDefaults(error) {
        // First run / unreadable file. No Plasma-pin importer yet (optional,
        // deferred — see REPORT); start empty so no broken tiles appear.
        Log.log("pinstore", "state.json unreadable (code " + error +
                 ") — seeding empty defaults");
        stateFile.writeAdapter();
    }

    // --- public pin API (mutate state.launchers -> mirror + autosave) ---

    function contains(url) {
        for (let i = 0; i < launchers.length; ++i)
            if (launchers[i] === url) return true;
        return false;
    }

    function pin(url) {
        if (!url || contains(url)) return;
        const next = copyLaunchers();
        next.push(url);
        state.launchers = next;
    }

    function unpin(url) {
        let idx = -1;
        for (let i = 0; i < launchers.length; ++i)
            if (launchers[i] === url) { idx = i; break; }
        if (idx === -1) return;
        const next = copyLaunchers();
        next.splice(idx, 1);
        state.launchers = next;
    }

    function move(from, to) {
        const n = launchers.length;
        if (from === to || from < 0 || from >= n) return;
        const dest = Math.max(0, Math.min(n - 1, to));
        const next = copyLaunchers();
        const item = next.splice(from, 1)[0];
        next.splice(dest, 0, item);
        state.launchers = next;
    }

    function indexOf(url) {
        for (let i = 0; i < launchers.length; ++i)
            if (launchers[i] === url) return i;
        return -1;
    }

    // Insert `url` at pin position `index` (clamped), pushing later pins
    // right. Used by drag-and-drop pinning (Phase 3b): dropping .desktop
    // files onto a launcher tile inserts at that tile's pin position
    // (stock addLauncher(url, position) semantics, main.qml).
    function insertAt(url, index) {
        if (!url || contains(url)) return;
        const next = copyLaunchers();
        const i = Math.max(0, Math.min(next.length, index));
        next.splice(i, 0, url);
        state.launchers = next;
    }

    // Commit a new pin order (Phase 3b: readback of the model's display
    // rows after a launcher drag — stock syncLaunchers parity). Dedupes,
    // drops empties, and compares before writing so a no-op reorder never
    // touches state.json (no write loops).
    function setOrder(urls) {
        const next = [];
        for (let i = 0; i < urls.length; ++i) {
            const u = String(urls[i]);
            if (u && next.indexOf(u) === -1) next.push(u);
        }
        let same = next.length === launchers.length;
        for (let i = 0; same && i < next.length; ++i)
            if (next[i] !== launchers[i]) same = false;
        if (same) return;
        Log.log("pinstore", "reorder pins -> " + next.join(", "));
        state.launchers = next;
    }

    // Plain JS-array copy of the launcher list (list<string> lacks array methods).
    function copyLaunchers() {
        const out = [];
        for (let i = 0; i < launchers.length; ++i) out.push(launchers[i]);
        return out;
    }
}
