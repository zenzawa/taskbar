// Config singleton — spec §7.9 (config.json schema, live-reloaded).
//
// Reads <shellDir>/config.json via FileView + JsonAdapter and watches it for
// external edits (FR-10). Keys absent from the file keep the defaults declared
// here, which mirror the spec's schema. The file is never written by this
// shell (no writeAdapter), so user edits are never clobbered.
//
// API note: every config key is re-exported as a typed alias, so UI code uses
// Config.thickness etc. and never touches the adapter directly.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string configPath: Quickshell.shellDir + "/config.json"

    FileView {
        id: configFile
        path: root.configPath
        watchChanges: true
        onFileChanged: configFile.reload()
        onLoadFailed: (error) => {
            // FileView.toString(error) exists on the C++ type; log the raw
            // enum value to stay wrapper-safe.
            console.warn("[taskbar:config] failed to load", root.configPath,
                         "error code", error, "— using defaults");
        }

        JsonAdapter {
            id: cfg

            // --- spec §7.9 defaults ---
            property string edge: "bottom"
            property int thickness: 48
            property int iconSize: 32
            // Window-tile icon size (user request 2026-12-24: the ~20% shrink
            // applies to open-window tiles only; pinned launchers keep iconSize).
            property int windowIconSize: 26
            property int padding: 6
            property int spacing: 4
            // End-margin padding insets the tile row from both ends of the
            // bar axis (user request 2026-12-24); tiles keep full thickness.
            property int barPadding: 6
            // Tile height as a percentage of the bar thickness, vertically
            // centred (user request 2026-12-24; 80 → 70 on 2026-12-25);
            // horizontal bars only. Window tiles AND the start button share
            // this band via tileCrossHeightView.
            property int tileHeightPercent: 70

            property string displayMode: "icons"
            property int minTileWidth: 40
            property int maxTileWidth: 220
            property int maxStripes: 1
            property bool forceStripes: false
            property bool fillFreeSpace: true

            property string layoutDirection: "auto"

            property string sortMode: "manual"
            property bool groupApplications: true
            property bool ungroupWhenFull: false
            property bool separateLaunchers: true

            // Start button (user request 2026-12-25): window-tile-styled button
            // fixed at the bar's leading edge, ahead of the pinned launchers.
            // Visual only for now; turning it off removes its reserved space too.
            property bool showStartButton: true

            property bool showOnlyCurrentDesktop: false
            property bool showOnlyCurrentActivity: false
            property bool showOnlyCurrentScreen: false
            property bool showOnlyMinimized: false
            property bool hideLaunchers: false
            // Phase 7 addition (spec §7.7 stretch "optional pager"): compact
            // numbered desktop switcher at the bar's trailing end; hidden
            // when there is a single desktop.
            property bool showPager: false

            // Beyond-spec §7.9 addition (Phase 5; spec §7.7 "optional dimming
            // flag for windows not on the current desktop"): dims tiles whose
            // window is not on the current virtual desktop. Meaningful with
            // showOnlyCurrentDesktop off.
            property bool dimOtherDesktopWindows: false

            property string leftClickGroupAction: "cycle"
            // §7.13: left-click on an already-active single window —
            // "minimize" (default, stock minimizeActiveTaskOnClick) or
            // "keepActive" (stay as-is).
            property string activeClickAction: "minimize"
            property string middleClickAction: "newInstance"
            property string wheelAction: "cycleTasks"
            property bool wheelSkipsMinimized: true
            property bool wheelReverse: false

            property bool showTooltips: true
            property int previewDelayMs: 250
            // User-requested hover buffer (2026-12-23): window-task previews
            // wait this long before popping up, so there is time to perform
            // other actions (notably right-click -> context menu) without the
            // card appearing. A right-click cancels the pending open outright
            // (TaskTile right-tap -> PreviewController.hide()). Launcher text
            // tooltips keep the snappy previewDelayMs.
            property int previewWindowDelayMs: 800
            property int previewCloseDelayMs: 200
            property bool peekOnHover: true
            property bool showMediaControls: true

            property bool showBadges: true
            property bool showProgress: true
            property bool showAudioIndicator: true

            // Task tile colours (active / inactive window tiles).
            property string activeTileColor: "#a2a0a8"
            property string inactiveTileColor: "#e1d1f5"

            // Tile top-border colours (active / inactive).
            property string activeBorderColor: "#4a5054"
            property string inactiveBorderColor: "#c3aded"

            // Uniform window-tile look (user request 2026-12-24): every open
            // window tile renders this background / outline / caption trio
            // regardless of active state; pinned launchers are untouched.
            // Values sampled from the user's reference image.
            property string windowTileColor: "#f6e1fa"
            property string windowTileOutlineColor: "#a388bd"
            property string windowTileTextColor: "#502b95"

            // Bar surface colour (user request 2026-12-24, sampled from the
            // reference image); replaces Theme.backgroundColor for the panel.
            property string barBackgroundColor: "#f7e0fa"

            // Clearance (px) between the group separator glyph and the tiles on
            // either side of it (user request 2026-12-25). Implemented as a
            // blank lead-in inset inside the first window tile — the tile
            // background matches the bar surface, so the inset reads as empty
            // space. Pinned tiles form a touching block while this is set.
            property int separatorGap: 4

            // Internal left/right padding (px) kept around a pinned launcher's
            // icon inside its slot (user request 2026-12-25: 2 → 4 → 6 → 5 the
            // same evening). The slot stride = iconSize + 2×pad, so neighbours
            // keep 2×pad of clear space.
            property int pinnedTilePad: 5

            property string touchMode: "auto"
            property int longPressMs: 500

            property bool keyboardFocus: true
        }
    }

    // --- Typed re-exports (stable Config API) ---
    property string edge: cfg.edge
    property int thickness: cfg.thickness
    property int iconSize: cfg.iconSize
    property int windowIconSize: cfg.windowIconSize
    property int padding: cfg.padding
    property int spacing: cfg.spacing
    property int barPadding: cfg.barPadding
    property int tileHeightPercent: cfg.tileHeightPercent

    property string displayMode: cfg.displayMode
    property int minTileWidth: cfg.minTileWidth
    property int maxTileWidth: cfg.maxTileWidth
    property int maxStripes: cfg.maxStripes
    property bool forceStripes: cfg.forceStripes
    property bool fillFreeSpace: cfg.fillFreeSpace

    property string layoutDirection: cfg.layoutDirection

    property string sortMode: cfg.sortMode
    property bool groupApplications: cfg.groupApplications
    property bool ungroupWhenFull: cfg.ungroupWhenFull
    property bool separateLaunchers: cfg.separateLaunchers
    property bool showStartButton: cfg.showStartButton

    property bool showOnlyCurrentDesktop: cfg.showOnlyCurrentDesktop
    property bool showOnlyCurrentActivity: cfg.showOnlyCurrentActivity
    property bool showOnlyCurrentScreen: cfg.showOnlyCurrentScreen
    property bool showOnlyMinimized: cfg.showOnlyMinimized
    property bool hideLaunchers: cfg.hideLaunchers
    property bool showPager: cfg.showPager
    property bool dimOtherDesktopWindows: cfg.dimOtherDesktopWindows

    property string leftClickGroupAction: cfg.leftClickGroupAction
    property string activeClickAction: cfg.activeClickAction
    property string middleClickAction: cfg.middleClickAction
    property string wheelAction: cfg.wheelAction
    property bool wheelSkipsMinimized: cfg.wheelSkipsMinimized
    property bool wheelReverse: cfg.wheelReverse

    property bool showTooltips: cfg.showTooltips
    property int previewDelayMs: cfg.previewDelayMs
    property int previewWindowDelayMs: cfg.previewWindowDelayMs
    property int previewCloseDelayMs: cfg.previewCloseDelayMs
    property bool peekOnHover: cfg.peekOnHover
    property bool showMediaControls: cfg.showMediaControls

    property bool showBadges: cfg.showBadges
    property bool showProgress: cfg.showProgress
    property bool showAudioIndicator: cfg.showAudioIndicator

    property string activeTileColor: cfg.activeTileColor
    property string inactiveTileColor: cfg.inactiveTileColor

    property string activeBorderColor: cfg.activeBorderColor
    property string inactiveBorderColor: cfg.inactiveBorderColor

    property string windowTileColor: cfg.windowTileColor
    property string windowTileOutlineColor: cfg.windowTileOutlineColor
    property string windowTileTextColor: cfg.windowTileTextColor
    property string barBackgroundColor: cfg.barBackgroundColor
    property int separatorGap: cfg.separatorGap
    property int pinnedTilePad: cfg.pinnedTilePad

    property string touchMode: cfg.touchMode
    property int longPressMs: cfg.longPressMs

    property bool keyboardFocus: cfg.keyboardFocus

    // --- Bar width / centering (user request 2026-12-25) ---
    // Horizontal bars paint their visible surface at this fraction of the
    // screen's width, centered on it. The layer surface itself stays
    // full-span, so exclusive-zone window avoidance keeps covering the whole
    // edge; only the painted Rectangle narrows. Vertical bars unaffected.
    readonly property real barWidthFraction: 0.71875

    // Visible-surface width and leading x for a screen of screenWidth logical
    // px — shared by shell.qml's Rectangle and StartMenu's button alignment
    // so both agree on where the centered bar starts.
    function barContentWidth(screenWidth: int): int {
        return Math.round(screenWidth * barWidthFraction)
    }
    function barContentX(screenWidth: int): int {
        return Math.round((screenWidth - barContentWidth(screenWidth)) / 2)
    }

    // True once the JSON file has been read (or failed); UI may rely on
    // defaults until then because JsonAdapter defaults match the spec.
    readonly property bool loaded: configFile.loaded

    // --- Phase 8a resolutions (spec §7.11 displayMode, §7.20 RTL) ---

    // Resolved layout direction: "auto" follows the Qt application direction
    // (locale); "ltr"/"rtl" force it.
    readonly property bool rtl: layoutDirection === "rtl"
        || (layoutDirection === "auto" && Qt.application.layoutDirection === Qt.RightToLeft)

    // displayMode validation (§7.13 rule: unknown values fall back with one
    // log line). Anything that is not exactly "icons-and-text" renders as
    // icons-only; the warning fires once per invalid value.
    readonly property bool iconsOnlyMode: displayMode !== "icons-and-text"

    property bool _displayModeWarned: false
    function checkDisplayMode() {
        if (displayMode !== "icons" && displayMode !== "icons-and-text" && !_displayModeWarned) {
            _displayModeWarned = true;
            console.warn("[taskbar:config] unknown displayMode '" + displayMode
                         + "' — falling back to 'icons' (valid: icons, icons-and-text)");
        }
    }
    Component.onCompleted: checkDisplayMode()
    onDisplayModeChanged: checkDisplayMode()
}
