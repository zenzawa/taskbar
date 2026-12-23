pragma Singleton

// MediaService — MPRIS player lookup for the preview media card (spec §7.15,
// FR-14; §7.4 popup mention).
//
// API survey (verified 2026-12-23 against the bundled qmltypes + docs):
// - Quickshell.Services.Mpris is a singleton with `players: UntypedObjectModel`
//   (values/valuesChanged like Pipewire.nodes), so bindings on `.values`
//   re-evaluate when players appear or disappear.
// - MprisPlayer exposes identity, desktopEntry, playbackState/isPlaying,
//   trackTitle/trackArtist(s)/trackAlbum/trackAlbumArtist/trackArtUrl,
//   position/positionSupported, length/lengthSupported, volume and the
//   canControl/canPlay/canPause/canTogglePlaying/canSeek/canGoNext/
//   canGoPrevious/canQuit/canRaise capability flags, plus methods play/
//   pause/stop/togglePlaying/next/previous/seek(offset)/openUri/raise/quit.
//   The media card binds to the returned player object directly, so track
//   and position updates are live without any service involvement.
//
// Matching (spec order): desktopEntry first, then identity name. desktopEntry
// may arrive as a full path or a bare id — both are normalised (basename +
// .desktop strip) before comparison with the task's AppId; identity is
// compared case-insensitively with the task's app name.
//
// Several players for one app (browser tabs): the spec wants "the one playing
// most recently". Per-app last-play timestamp is recorded while a player is
// playing; selection prefers playing players and, among them, the newest
// timestamp. With none playing the first matching player wins.
//
// This machine runs no real MPRIS players (busctl --user list shows only the
// activatable playerctld), so end-to-end validation in 8e uses a synthetic
// emitter registering org.mpris.MediaPlayer2.* over libdbus, mirroring the
// 8d badge-emitter route.

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.core
import qs.services

Singleton {
    id: root

    // Bumped when the app -> player mapping changes; UI reads it to re-evaluate.
    property int version: 0

    // Rebuilt each poll: app key -> chosen MprisPlayer.
    property var playersByApp: ({})

    readonly property int playerCount: (Mpris.players.values || []).length

    // Last-play wall clock per app key (for "most recently playing").
    property var _lastPlay: ({})

    // Re-evaluates on every player add/remove (valuesChanged notify).
    property var playerWatch: Mpris.players.values
    onPlayerWatchChanged: root.recompute()

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.recompute()
    }

    Component.onCompleted: Log.log("media-service", "MediaService started (mpris players tracked)")

    function normalizeDesktopEntry(s) {
        let v = String(s || "")
        const slash = v.lastIndexOf("/")
        if (slash >= 0) v = v.slice(slash + 1)
        return AppInfo.stripDesktopSuffix(v).toLowerCase()
    }

    function recompute() {
        const list = Mpris.players.values || []
        const byApp = {}
        for (const p of list) {
            if (!p) continue
            const key = normalizeDesktopEntry(p.desktopEntry) || String(p.identity || "").toLowerCase()
            if (!key) continue
            if (p.isPlaying) _lastPlay[key] = Date.now()
            const cur = byApp[key]
            if (!cur) {
                byApp[key] = p
                continue
            }
            // Prefer a playing player; among playing players, the most recent.
            const curPlaying = !!cur.isPlaying
            const nextPlaying = !!p.isPlaying
            if (nextPlaying && !curPlaying) {
                byApp[key] = p
            } else if (nextPlaying === curPlaying && nextPlaying) {
                const a = _lastPlay[key] || 0
                const b = _lastPlay[key + "#" + (p.identity || "")] || 0
                if (a >= b) byApp[key] = p
            }
        }
        const changed = JSON.stringify(Object.keys(byApp).sort()) !== JSON.stringify(Object.keys(playersByApp).sort())
        playersByApp = byApp
        if (changed) version++
    }

    // Spec order: desktopEntry, then identity name. Returns the player or null.
    function playerForApp(appId, appName) {
        const want = normalizeDesktopEntry(appId)
        const list = Mpris.players.values || []
        for (const p of list) {
            if (p && want && normalizeDesktopEntry(p.desktopEntry) === want) return p
        }
        const wantName = String(appName || "").toLowerCase()
        if (wantName) {
            for (const p of list) {
                if (p && String(p.identity || "").toLowerCase() === wantName) return p
            }
        }
        return null
    }

    // Probe support (qs ipc call taskbar mediaStatus).
    function statusText() {
        const list = Mpris.players.values || []
        if (!list.length) return "(no mpris players)"
        return list.map(p => `${p.identity || "?"} entry=${p.desktopEntry || "-"} state=${p.playbackState} title=${p.trackTitle || "-"}`).join("; ")
    }
}