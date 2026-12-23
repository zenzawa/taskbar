// Theme singleton — spec §5.2 / ADR-6.
//
// Parses the user's KDE colour scheme and font from ~/.config/kdeglobals and
// watches it for changes (FR-9: live updates when the scheme or font changes).
//
// ADR-6 prefers Kirigami.Theme when importable in Quickshell; that was not
// verified to import here, so this uses the documented fallback: parse
// kdeglobals directly. UI code only ever reads the properties below.
//
// kdeglobals value formats seen on this system (Plasma 6.6.6):
//   [General] ColorScheme=PlasmaOverdose
//   [General] font=Zpix,10,-1,5,500,0,0,0,0,0,0,0,0,0,0,1,Regular,0,0
//   [Colors:Window] BackgroundNormal=252,240,253   (also "#rrggbb" or names)
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // --- resolved values (defaults are placeholders until kdeglobals loads) ---
    property string schemeName: ""
    property string fontFamily: ""
    property int fontPointSize: 10
    property real animationFactor: 1.0   // KDE "Animation duration factor" (§7.18)

    property color backgroundColor: "#2a2a2a"     // [Colors:Window] BackgroundNormal
    property color textColor: "#eff0f1"           // [Colors:Window] ForegroundNormal
    property color accentColor: "#3daee9"         // [Colors:Window] ForegroundActive
    property color hoverColor: "#4d4d4d"          // [Colors:Window] DecorationHover
    property color selectionColor: "#becfFC"      // [Colors:Selection] BackgroundNormal
    property color tooltipBackground: "#1e1e1e"   // [Colors:Tooltip] BackgroundNormal
    property color tooltipText: "#eff0f1"         // [Colors:Tooltip] ForegroundNormal

    // Preview-popup palette — user-specified 2026-12-23, deliberately
    // independent of the KDE tooltip scheme: the taskbar background colour
    // (#fcf0fd = [Colors:Window] BackgroundNormal) with a slight grey tint
    // (~12% mixed with mid-grey).
    readonly property color popupBackground: "#ede3ee"

    readonly property string kdeglobalsPath: {
        const home = Quickshell.env("HOME");
        return home ? home + "/.config/kdeglobals" : "";
    }

    // Phase 8a (spec §7.11/§7.18 reduced motion): every animation duration
    // goes through this — KDE's AnimationDurationFactor scales it, and a
    // factor of 0 yields duration 0, disabling the animation entirely.
    function dur(ms) {
        return Math.max(0, Math.round(ms * root.animationFactor));
    }

    FileView {
        id: globals
        path: root.kdeglobalsPath
        preload: true
        watchChanges: true
        onLoaded: root.parse()
        onFileChanged: globals.reload()   // onLoaded fires again after reload
        onLoadFailed: (error) => {
            console.warn("[taskbar:theme] kdeglobals not loaded (error", error,
                         ") — using placeholder theme");
        }
    }

    function parse() {
        const text = globals.text();
        if (!text) return;

        const sections = {};
        let current = null;
        for (const raw of text.split("\n")) {
            const line = raw.trim();
            if (!line || line.startsWith("#") || line.startsWith(";")) continue;
            if (line.startsWith("[") && line.endsWith("]")) {
                current = line.slice(1, -1);
                if (!(current in sections)) sections[current] = {};
                continue;
            }
            if (!current) continue;
            const eq = line.indexOf("=");
            if (eq < 1) continue;
            sections[current][line.slice(0, eq).trim()] = line.slice(eq + 1).trim();
        }

        const general = sections["General"] || {};
        const window = sections["Colors:Window"] || {};
        const selection = sections["Colors:Selection"] || {};
        const tooltip = sections["Colors:Tooltip"] || {};

        root.schemeName = general["ColorScheme"] || "";

        // font=Family,PointSize,Weight,Style,...
        if (general["font"]) {
            const parts = general["font"].split(",");
            root.fontFamily = parts[0].trim();
            const pt = parseInt(parts[1]);
            if (!isNaN(pt) && pt > 0) root.fontPointSize = pt;
        }

        const af = parseFloat(general["AnimationDurationFactor"]);
        if (!isNaN(af) && af >= 0) root.animationFactor = af;

        const set = (prop, value) => {
            const c = root.parseColor(value);
            if (c !== null) root[prop] = c;
        };
        set("backgroundColor", window["BackgroundNormal"]);
        set("textColor", window["ForegroundNormal"]);
        set("accentColor", window["ForegroundActive"]);
        set("hoverColor", window["DecorationHover"]);
        set("selectionColor", selection["BackgroundNormal"]);
        set("tooltipBackground", tooltip["BackgroundNormal"]);
        set("tooltipText", tooltip["ForegroundNormal"]);

        console.log("[taskbar:theme] parsed scheme", root.schemeName,
                    "| font", root.fontFamily, root.fontPointSize + "pt",
                    "| bg", root.backgroundColor.toString(),
                    "| accent", root.accentColor.toString());
    }

    // Accepts "r,g,b", "#rrggbb", "#rgb" or a Qt colour name; null when unset.
    function parseColor(value) {
        if (!value) return null;
        const v = value.trim();
        if (!v) return null;
        if (v.startsWith("#")) {
            if (/^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$/.test(v)) return v;
            return null;
        }
        if (/^\d+,\d+,\d+$/.test(v)) {
            const [r, g, b] = v.split(",").map(n => parseInt(n));
            return Qt.rgba(r / 255, g / 255, b / 255, 1);
        }
        // Named colour (e.g. "Black", "White"): let Qt validate it.
        const c = Qt.color(v);
        return c.valid ? c : null;
    }
}
