import QtQuick
import Quickshell
import QtQuick.Effects
import qs.core
import qs.services

// Speaker/mute glyph for task tiles and preview cards (spec §7.15, FR-13).
// `state` comes from AudioService.stateFor(): "playing" | "muted" | "idle";
// null means no matched stream and the caller hides the glyph entirely.
// Symbolic breeze icons are monochrome, so MultiEffect tints them to the
// current text colour (same technique as the launcher hover whitening in
// TaskTile) — needed because the popup palette is light per user request
// 2026-12-23 and untinted white symbols would vanish on it.
// When `interactive`, a left click toggles mute for every stream matched to
// the app (AudioService.toggleMute). The glyph is a child item, so its tap
// handler wins over the tile/card handlers inside this small area only.
Item {
    id: glyph

    property string state: ""
    property bool interactive: false
    // Match inputs for the mute toggle (task identity of the owner tile).
    property string appId: ""
    property int appPid: 0
    property string appName: ""

    readonly property real glyphSize: 14
    readonly property real hitSize: 18
    width: hitSize
    height: hitSize

    readonly property string iconName: state === "muted"
        ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
    readonly property color glyphColor: state === "muted"
        ? Theme.tooltipText : Theme.textColor

    Image {
        id: glyphIcon
        anchors.centerIn: parent
        width: glyph.glyphSize
        height: glyph.glyphSize
        sourceSize: Qt.size(glyph.glyphSize, glyph.glyphSize)
        cache: false
        source: Quickshell.iconPath(glyph.iconName, "audio-x-generic")
    }

    MultiEffect {
        anchors.fill: glyphIcon
        source: glyphIcon
        colorizationColor: glyph.glyphColor
        brightness: 0
        colorization: 1.0
    }

    TapHandler {
        enabled: glyph.interactive && glyph.state !== ""
        acceptedButtons: Qt.LeftButton
        onTapped: AudioService.toggleMute(glyph.appId, glyph.appPid, glyph.appName)
    }
}