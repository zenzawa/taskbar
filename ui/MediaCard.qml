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
// Layout: cover art (trackArtUrl, hidden when empty/broken) + title/artist,
// then prev / play-pause / next buttons gated by canGoPrevious / canPause /
// canGoNext per spec (play uses canPause literally as the spec names it;
// players that only expose CanPlay while stopped are a documented edge), and
// a seek bar rendered only when the player supports position. Buttons are
// symbolic icons tinted to the tooltip text colour, same technique as
// AudioGlyph — no QtQuick.Controls in this shell.
Item {
    id: mediaCard

    required property var player

    readonly property bool shown: player !== null && Config.showMediaControls
    visible: shown
    width: parent ? parent.width : 240
    height: shown ? contentCol.implicitHeight : 0

    readonly property int artSize: 56
    readonly property int buttonSize: 24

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

            // Cover art; empty or failed loads collapse to nothing.
            Item {
                width: mediaCard.artSize
                height: mediaCard.artSize
                Image {
                    anchors.fill: parent
                    cache: false
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: mediaCard.artSize
                    sourceSize.height: mediaCard.artSize
                    visible: mediaCard.player !== null && (mediaCard.player.trackArtUrl || "") !== ""
                             && status !== Image.Error
                    source: mediaCard.player !== null ? String(mediaCard.player.trackArtUrl || "") : ""
                }
            }

            Column {
                width: Math.max(0, mediaCard.width - 2 * mediaCard.artSize - 8 - 3 * mediaCard.buttonSize - 16)
                spacing: 2
                Text {
                    width: parent.width
                    text: mediaCard.player !== null ? (mediaCard.player.trackTitle || "") : ""
                    visible: text !== ""
                    color: Theme.tooltipText
                    font.family: Theme.fontFamily
                    font.pointSize: Theme.fontPointSize
                    font.bold: true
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

            Row {
                spacing: 4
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

        // Seek bar — only when the player supports position (spec §7.15).
        Item {
            width: parent.width
            height: 10
            visible: mediaCard.player !== null && mediaCard.player.positionSupported

            Rectangle {
                id: seekTrack
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 4
                radius: 2
                color: Qt.rgba(0, 0, 0, 0.18)
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 4
                radius: 2
                width: seekTrack.width * mediaCard.fraction
                color: Theme.accentColor
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                property real dragFraction: -1
                function apply(f) {
                    if (mediaCard.player !== null && mediaCard.duration > 0)
                        mediaCard.player.setPosition(f * mediaCard.duration)
                }
                onPressed: (mouse) => { dragFraction = Math.max(0, Math.min(1, mouse.x / width)); apply(dragFraction) }
                onPositionChanged: (mouse) => { if (pressed) { dragFraction = Math.max(0, Math.min(1, mouse.x / width)); apply(dragFraction) } }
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
            width: 16
            height: 16
            sourceSize: Qt.size(16, 16)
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