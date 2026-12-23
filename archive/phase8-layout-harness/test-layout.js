#!/usr/bin/env node
// Phase 8a layout-harness (spec §10 8a exit: "output matches the stock layout
// for a set of recorded inputs"). Runs core/LayoutEngine.js under plain node
// and checks it against:
//   A) hand-computed values from the stock formulas (oracle fetched
//      2026-12-23: plasma-desktop master LayoutMetrics.js + TaskList.qml),
//      with Kirigami unit constants replaced by our config-driven metrics;
//   B) invariants over a small parameter sweep.
// Usage: node test-layout.js   (exit 0 = all pass)

const fs = require("fs");
const path = require("path");

// Strip the QML-only `.pragma library` line so plain node can eval the file.
const src = fs.readFileSync(path.join(__dirname, "..", "..", "core", "LayoutEngine.js"), "utf8")
    .split("\n").filter(l => !l.trimStart().startsWith(".pragma")).join("\n");
const Layout = new Function(src + "\nreturn { minTileThickness, launcherWidth, stripeCount, columnsFor, tileCrossSize, preferredWindowWidth, fillExtra, stripeTileWidth };")();

let pass = 0, fail = 0;
function check(name, got, want) {
    const ok = got === want;
    console.log(`${ok ? "PASS" : "FAIL"}  ${name}: got ${got}, want ${want}`);
    ok ? pass++ : fail++;
}

// --- Reference params mirroring the user's config.json ---------------------
const base = {
    vertical: false, iconsOnly: false, count: 5, length: 2048, thickness: 48,
    minTileWidth: 40, maxTileWidth: 220, maxStripes: 1, forceStripes: false,
    fillFreeSpace: true, iconSize: 32, padding: 6, spacing: 2, widthScale: 1.17,
};

console.log("== A) stock-formula oracle checks ==");

// minTileThickness vs stock preferredMinHeight() = sizeForLabels + 4.
// Stock sizeForLabels ~ 32 for a default font; our iconSize=32 maps to the
// same value (documented divergence: config-driven, not font-metric).
check("minTileThickness(iconSize=32) == stock preferredMinHeight(sizeForLabels=32)",
      Layout.minTileThickness(base), 36);

// stripeCount — stock TaskList logic: maxStripes=3, thickness=100, min=36 ->
// sizeLimit = floor(100/36) = 2; length=400, minWidth=max(40,32+12)=44 ->
// perStripe = ceil(400/44) = 10; count=25 -> ceil(25/10) = 3 -> min(3, 2) = 2.
check("stripeCount: size-limited to 2",
      Layout.stripeCount({ ...base, maxStripes: 3, thickness: 100, length: 400, count: 25 }), 2);

// Count-awareness: few tasks never open a second stripe.
check("stripeCount: count fits one stripe -> 1",
      Layout.stripeCount({ ...base, maxStripes: 3, thickness: 100, length: 400, count: 8 }), 1);

// forceStripes (spec §7.11 override): uses maxStripes even when tiles shrink.
check("stripeCount: forceStripes ignores size limit (spec divergence)",
      Layout.stripeCount({ ...base, maxStripes: 3, thickness: 48, forceStripes: true }), 3);

// maxStripes=1 short-circuits (stock TaskList first branch).
check("stripeCount: maxStripes=1 -> 1", Layout.stripeCount(base), 1);

// Icons-only mode stays a single row of squares.
check("stripeCount: iconsOnly -> 1",
      Layout.stripeCount({ ...base, iconsOnly: true, maxStripes: 3, thickness: 100 }), 1);

// tileCrossSize: stock implicitHeight = max(thickness/maxStripes, minHeight);
// ours splits thickness exactly over the stripes.
check("tileCrossSize single stripe == thickness",
      Layout.tileCrossSize(base), 48);
check("tileCrossSize 2 stripes (thickness 100) == 50",
      Layout.tileCrossSize({ ...base, thickness: 100, maxStripes: 2, forceStripes: true }), 50);

// preferredWindowWidth vs the pre-8a TaskTile formula (user-tuned 2026-12-22):
// round(min(maxTileWidth*scale, max(minTileWidth, (icon+3*pad+text)*scale)))
// (32 + 18 + 120) * 1.17 = 198.81 -> 199.
check("preferredWindowWidth mid caption",
      Layout.preferredWindowWidth(base, 120), 199);
// Long caption caps at maxTileWidth*scale = 257.4 -> min gives 257.4, round 257.
check("preferredWindowWidth long caption capped",
      Layout.preferredWindowWidth(base, 400), 257);
// Tiny caption: content (32+18+0)*1.17 = 58.5 sits above the default floor of
// 40 -> 59. Raise minTileWidth to 80 to exercise the floor branch -> 80.
check("preferredWindowWidth tiny caption above floor",
      Layout.preferredWindowWidth(base, 0), 59);
check("preferredWindowWidth tiny caption floored at raised minTileWidth",
      Layout.preferredWindowWidth({ ...base, minTileWidth: 80 }, 0), 80);

// fillExtra: leftover split evenly; used = 4*100 + 2*3 = 406 -> (1000-406)/4 = 148.5 -> 148.
check("fillExtra distributes leftover",
      Layout.fillExtra({ ...base, length: 1000, count: 4 }, 400), 148);
check("fillExtra off -> 0",
      Layout.fillExtra({ ...base, fillFreeSpace: false }, 400), 0);
check("fillExtra icons-only -> 0 (squares never stretch)",
      Layout.fillExtra({ ...base, iconsOnly: true }, 400), 0);
check("fillExtra no leftover -> 0",
      Layout.fillExtra({ ...base, length: 406, count: 4 }, 400), 0);

// stripeTileWidth: stripes=2 -> cols=ceil(5/2)=3; avail=floor((1000-2*2)/3)=332;
// clamped to maxTileWidth 220.
check("stripeTileWidth caps at maxTileWidth",
      Layout.stripeTileWidth({ ...base, length: 1000, count: 5, thickness: 100, maxStripes: 2, forceStripes: true }), 220);
// Narrow bar: avail below minTileWidth floors at minTileWidth.
check("stripeTileWidth floors at minTileWidth",
      Layout.stripeTileWidth({ ...base, length: 100, count: 5, thickness: 100, maxStripes: 2, forceStripes: true }), 40);

console.log("== B) invariants over a parameter sweep ==");
let invFail = 0;
for (const thickness of [32, 48, 64, 96, 128]) {
    for (const maxStripes of [1, 2, 3, 4]) {
        for (const count of [0, 1, 5, 12, 40]) {
            for (const forceStripes of [false, true]) {
                const p = { ...base, thickness, maxStripes, count, forceStripes };
                const s = Layout.stripeCount(p);
                const cols = Layout.columnsFor(p);
                const cross = Layout.tileCrossSize(p);
                const w = Layout.stripeTileWidth(p);
                const okRange = s >= 1 && (forceStripes ? s === maxStripes : s <= maxStripes)
                    && cols === Math.max(1, Math.ceil(count / s))
                    && cross >= 1 && cross <= thickness + (forceStripes ? 0 : 0)
                    && w >= p.minTileWidth && w <= p.maxTileWidth;
                if (!okRange) {
                    console.log(`FAIL  invariant thickness=${thickness} maxStripes=${maxStripes} count=${count} force=${forceStripes}: s=${s} cols=${cols} cross=${cross} w=${w}`);
                    invFail++;
                }
            }
        }
    }
}
check("invariant sweep (160 cases)", invFail, 0);

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail === 0 ? 0 : 1);