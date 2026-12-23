import QtQuick
import Quickshell
import QtQuick.Effects
import qs.core
import qs.services

// Preview-popup media card (spec §7.15, FR-14; §7.4 popup mention). Shown for
// the hovered tile's app when MediaService matches a live MPRIS player and
// Config.showMediaControls is on; "running apps only" falls out of player
// matching (players exist only while the app runs).
//
// Layout per user request 2026-12-24: NO cover art — plain (non-bold) title
// with the description (artist) beneath it, media controls directly beside
// that text block, enlarged buttons, and a seekable progress bar below (click
// or drag sets position; rendered only when the player supports position). Buttons are
// symbolic icons tinted to the tooltip text colour, same technique as
// AudioGlyph — no QtQuick.Controls in this shell. Play gating uses canPause
// literally as the spec names it.
Item {
    id: mediaCard

    required property var player

    readonly property bool shown: player !== null && Config.showMediaControls
    visible: shown
    width: parent ? parent.width : 240
    height: shown ? contentCol.implicitHeight : 0

    // Enlarged control buttons (user request 2026-12-24, was 24).
    readonly property int buttonSize: 32
    readonly property int buttonIconSize: 20
    readonly property int buttonSpacing: 6

    readonly property real duration: player !== null && player.lengthSupported
        ? player.length : 0
    readonly property real fraction: duration > 0
        ? Math.max(0, Math.min(1, (player ? player.position : 0) / duration)) : 0

    Column {
        id: contentCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 6

        Row {
            spacing: 8
            // Explicit width: a Row child of Column is not auto-sized, and the
            // text column below binds against stable widths (user report
            // 2026-12-24: title invisible after layout revision — parent.width
            // resolved to the Row's default 0).
            width: parent.width

            // Text block: bold title with the description beneath it.
            Column {
                width: Math.max(0, mediaCard.width - (3 * mediaCard.buttonSize
                         + 2 * mediaCard.buttonSpacing) - 8)
                spacing: 2
                Text {
                    width: parent.width
                    text: mediaCard.player !== null ? (mediaCard.player.trackTitle || "") : ""
                    visible: text !== ""
                    color: Theme.tooltipText
                    font.family: Theme.fontFamily
                    font.pointSize: Theme.fontPointSize
                    // Not bold — user request 2026-12-24 (follow-up).
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: mediaCard.player !== null ? (mediaCard.player.trackArtist || "") : ""
                    visible: text !== ""
                    color: Theme.tooltipText
                    opacity: 0.75
                    font.family: Theme.fontFamily
                    font.pointSize: Theme.fontPointSize - 1
                    elide: Text.ElideRight
                }
            }

            // Controls beside the text block (user request 2026-12-24).
            Row {
                spacing: mediaCard.buttonSpacing
                anchors.verticalCenter: parent.verticalCenter

                MediaButton {
                    iconName: "media-skip-backward-symbolic"
                    enabledWhen: mediaCard.player !== null && mediaCard.player.canGoPrevious
                    onClickedAction: mediaCard.player.previous()
                }
                MediaButton {
                    iconName: mediaCard.player !== null && mediaCard.player.isPlaying
                        ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                    enabledWhen: mediaCard.player !== null && mediaCard.player.canPause
                    onClickedAction: mediaCard.player.togglePlaying()
                }
                MediaButton {
                    iconName: "media-skip-forward-symbolic"
                    enabledWhen: mediaCard.player !== null && mediaCard.player.canGoNext
                    onClickedAction: mediaCard.player.next()
                }
            }
        }

        // Seekable progress bar (user request 2026-12-24): click or drag sets
        // the position; only rendered when the player supports position.
        Item {
            width: parent.width
            height: 12
            visible: mediaCard.player !== null && mediaCard.player.positionSupported

            Rectangle {
                id: seekTrack
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 5
                radius: 2
                color: Qt.rgba(0, 0, 0, 0.18)
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 5
                radius: 2
                width: seekTrack.width * mediaCard.fraction
                color: Theme.accentColor
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                // Absolute seek via the writable `position` property (Quickshell
                // 0.3.0 exposes setPosition only as the property write slot, not
                // as a method — calling player.setPosition() is a TypeError).
                // This is the standard MPRIS SetPosition path, so real players
                // (e.g. Chromium) honour it; seek(offset) stays relative-only.
                function apply(mouse) {
                    const f = Math.max(0, Math.min(1, mouse.x / width))
                    if (mediaCard.player !== null && mediaCard.duration > 0)
                        mediaCard.player.position = f * mediaCard.duration
                }
                onPressed: (mouse) => apply(mouse)
                onPositionChanged: (mouse) => { if (pressed) apply(mouse) }
            }
        }
    }

    // One control button: tinted symbolic icon, dimmed + click-dead when the
    // capability gate is false.
    component MediaButton: Item {
        id: btn
        property string iconName: ""
        property bool enabledWhen: false
        signal clickedAction()
        width: mediaCard.buttonSize
        height: mediaCard.buttonSize
        opacity: enabledWhen ? 1.0 : 0.35

        Image {
            id: btnIcon
            anchors.centerIn: parent
            width: mediaCard.buttonIconSize
            height: mediaCard.buttonIconSize
            sourceSize: Qt.size(mediaCard.buttonIconSize, mediaCard.buttonIconSize)
            cache: false
            source: Quickshell.iconPath(btn.iconName, "media-playback-start-symbolic")
        }
        MultiEffect {
            anchors.fill: btnIcon
            source: btnIcon
            colorizationColor: Theme.tooltipText
            brightness: 0
            colorization: 1.0
        }
        MouseArea {
            anchors.fill: parent
            enabled: btn.enabledWhen
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: btn.clickedAction()
        }
    }
}