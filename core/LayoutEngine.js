.pragma library

// LayoutEngine — Phase 8a (spec §7.11): port of the stock taskmanager's
// layout math into pure functions.
//
// ORACLE: plasma-desktop master `applets/taskmanager/qml/code/LayoutMetrics.js`
// (+ the stripe logic in `applets/taskmanager/qml/TaskList.qml`), fetched
// 2026-12-23 from https://github.com/KDE/plasma-desktop (raw.githubusercontent).
// The stock code is Kirigami-unit based (gridUnit, smallSpacing, iconSizes) and
// Kirigami is not importable in Quickshell here, so every stock unit constant
// is replaced by a config-driven metric (spec §7.9 keys: iconSize, padding,
// minTileWidth, maxTileWidth, maxStripes...). Each function names the stock
// formula it mirrors and any deliberate divergence. All functions are pure:
// inputs = a params object + optional per-tile text width; outputs = numbers.
//
// Params object `p`:
//   vertical       bool   bar is a vertical (left/right) edge
//   iconsOnly      bool   displayMode === "icons" (or forced by verticality)
//   count          int    number of rows in the model
//   length         real   available list length along the bar axis (px)
//   thickness      int    bar thickness (cross axis for horizontal bars,
//                         tile width for vertical bars)
//   minTileWidth   int    Config.minTileWidth
//   maxTileWidth   int    Config.maxTileWidth
//   maxStripes     int    Config.maxStripes
//   forceStripes   bool   Config.forceStripes
//   fillFreeSpace  bool   Config.fillFreeSpace
//   iconSize       int    Config.iconSize
//   windowIconSize int    Config.windowIconSize (window-tile widths only)
//   padding        int    Config.padding
//   spacing        int    Config.spacing (between tiles)
//   widthScale     real   user tuning factor applied to content-preferred
//                         widths and the max cap (1.17, kept from the
//                         2026-12-22 tuning rounds; see TaskTile history)

// Stock: preferredMinHeight() = Kirigami iconSizes.sizeForLabels + 4 (font-metric
// based). Ours derives the minimum tile cross size from the configured icon
// size — documented divergence (no font descender metrics available here).
function minTileThickness(p) {
    return Math.max(p.iconSize, 24) + 4;
}

// Stock: preferredMinLauncherWidth() ≈ a square tile sized by the panel
// cross-axis. Ours: launchers are always thickness×thickness squares (stock
// parity for the label rule — stock never shows a caption on launcher rows,
// Task.qml label visible: `!iconsOnly && !IsLauncher`).
function launcherWidth(p) {
    return p.thickness;
}

// Stock TaskList.qml stripeCount + spec §7.11:
//   actual stripes = min(maxStripes, floor(thickness / minimum tile thickness));
//   forceStripes uses maxStripes even if tiles then shrink (spec — stock
//   clamps by the size limit instead; documented divergence, spec wins);
//   plus the stock count-awareness: never open a stripe that would not fill.
function stripeCount(p) {
    if (p.maxStripes <= 1) return 1;
    if (p.vertical) return 1;   // vertical bars stay a single column (Phase 7 squares)
    // Icons-only mode renders square tiles on a single row (stock parity: the
    // icons-only taskbar's tiles are fixed squares; striping them would need
    // the uniform grid widths, which would distort the squares).
    if (p.iconsOnly) return 1;
    const sizeLimit = Math.max(1, Math.floor(p.thickness / minTileThickness(p)));
    const allowed = Math.min(p.maxStripes, sizeLimit);
    if (p.forceStripes) return p.maxStripes;
    // Stock: maxTasksPerStripe = ceil(length / preferredMinWidth); stripes only
    // grow as far as the task count actually needs.
    const minWidth = Math.max(p.minTileWidth, p.iconSize + 2 * p.padding);
    const perStripe = Math.max(1, Math.ceil(p.length / minWidth));
    return Math.min(Math.max(1, Math.ceil(p.count / perStripe)), allowed);
}

// Number of tiles along one stripe (stock: orthogonalCount).
function columnsFor(p) {
    const stripes = stripeCount(p);
    return Math.max(1, Math.ceil(p.count / stripes));
}

// Tile cross size (height on a horizontal bar). Stock Task.qml implicitHeight:
// max(panel height / maxStripes, preferredMinHeight). Ours: exactly thickness
// split over the stripes — stripeCount's size limit already guarantees each
// stripe is >= minTileThickness unless forceStripes shrinks it (spec §7.11).
function tileCrossSize(p) {
    if (p.vertical) return p.thickness;
    const stripes = stripeCount(p);
    return stripes > 1 ? Math.floor(p.thickness / stripes) : p.thickness;
}

// Content-preferred width of a window tile in icons-and-text mode (horizontal).
// Mirrors the pre-8a TaskTile formula (user-tuned 2026-12-22): icon + margins
// + one-line text probe, scaled, clamped to [minTileWidth, maxTileWidth*scale].
// `textWidth` = the delegate's NoWrap probe implicitWidth.
function preferredWindowWidth(p, textWidth) {
    const scale = p.widthScale > 0 ? p.widthScale : 1;
    // Window-tile widths hug the window icon size; pinned launchers are square
    // (width == thickness) and never consult this function.
    const icon = p.windowIconSize ?? p.iconSize;
    const content = (icon + 3 * p.padding + textWidth) * scale;
    return Math.round(Math.min(p.maxTileWidth * scale,
                               Math.max(p.minTileWidth, content)));
}

// Extra width each tile gains when fillFreeSpace is on (spec §7.11: "the list
// stretches to fill the bar"; stock distributes available width across tiles
// via Layout.fillWidth capped at preferredMaxWidth — we keep the user-tuned
// content-hug character and add the leftover share, capped by the caller per
// tile). baseTotal = sum of content-preferred widths of all tiles.
function fillExtra(p, baseTotal) {
    if (!p.fillFreeSpace || p.count <= 0 || p.iconsOnly || p.vertical) return 0;
    const used = baseTotal + p.spacing * Math.max(0, p.count - 1);
    return Math.max(0, Math.floor((p.length - used) / p.count));
}

// Uniform tile width for multi-stripe (grid) mode: the available length split
// evenly across the columns of a stripe, clamped to [minTileWidth, maxTileWidth].
// Stock parity: GridLayout fillWidth distributes evenly, capped at max width.
// (fillFreeSpace is not consulted here — stripe mode always fills its rows;
// documented divergence, stripes are an advanced config.)
function stripeTileWidth(p) {
    const cols = columnsFor(p);
    const avail = Math.floor((p.length - p.spacing * (cols - 1)) / cols);
    return Math.max(p.minTileWidth, Math.min(p.maxTileWidth, avail));
}

// Floor of the overflow ladder (user request 2026-12-25): when even the
// squeezed per-tile budget cannot fit a readable caption, window tiles drop
// to icon + the FIRST character of the caption — no elision. One glyph is
// estimated at ~0.62 × the caption pixel size plus slack so it always fits;
// scaled like every other content width (p.captionPixelSize mirrors the
// TaskTile label's fixed 16px).
function minimalTileWidth(p) {
    const scale = p.widthScale > 0 ? p.widthScale : 1;
    const icon = p.windowIconSize ?? p.iconSize;
    const charW = Math.ceil(0.62 * (p.captionPixelSize || 16)) + 2;
    return Math.round((icon + 2 * p.padding + charW) * scale);
}
