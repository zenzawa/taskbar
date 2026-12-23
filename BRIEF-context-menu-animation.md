# Brief: Context-menu appearance animation on a freshly-mapped layer-shell surface

**Project:** KDE-style taskbar built with Quickshell 0.3.0
**Repo:** `/home/zenzawa/Documents/clankers/workspaces/taskbar` (branch `main`)
**Status:** Phases 0–5 complete (bar, tiles, launchers, hover-preview popup, per-desktop filtering). Phase 6 (right-click context menu) is functionally complete; its **appearance animation** is the open problem. Paused pending lead-dev input.
**Date:** 2026-12-23 ~16:20 JDT

---

## 1. Environment

- NixOS 26.05, KDE Plasma / KWin **6.6.6**, Wayland session
- **Quickshell 0.3.0**, Qt **6.11.3**
- Display: eDP-2, 2048×1280 logical @ 1.25 scale
- Bar: bottom edge, 48px tall, one `PanelWindow` (layer-shell), custom QML (`shell.qml` + `ui/` + `services/`)
- Run: `bash run.sh` in the repo; logs to stdout (recent runs: `/tmp/qs-phase6*.log`)

## 2. The feature: right-click context menu (Phase 6)

KDE-style context menu on task tiles and launcher tiles: jump-list entries, "Open New Window", "Move to Desktop ▸" submenu (per-desktop + "All Desktops" + "New Desktop"), "Keep Above", "Minimize/Restore", "Maximize/Restore", "Pin/Unpin", "Close"/"Close All". Closes on outside-click, Esc, or action.

**Surface architecture** (`ui/TaskContextMenu.qml`): one **full-screen** layer-shell `PanelWindow` per screen, existing only while the menu is open:

- `anchors { top/bottom/left/right: true }` — covers the whole screen
- `exclusiveZone: -1`, `exclusionMode: ExclusionMode.Ignore`, `aboveWindows: true`
- `focusable: true` (so Esc can reach it)
- Contents: a full-screen invisible `MouseArea` "shield" (click outside menu = close), an Esc key catcher, the menu rect (`menuRoot`, aligned to the clicked tile, clamped to screen), and the submenu — all inside this one surface.
- `visible: controller.open` toggles the surface.

Contrast: the Phase-4 **hover-preview popup** (`ui/PreviewPopup.qml`) is a **content-sized** layer-shell `PanelWindow` (`implicitWidth/Height` = popup size, `focusable: false`). It has **no appearance animation** — it pops in, and nobody has complained. Its comment (lines 8–12) notes the surface deliberately exists only over the popup rect so pointer input passes through elsewhere.

## 3. The requirement (user's words, chronological)

1. "change the animation to more of a fade in and make it faster to 40ms"
2. after first attempt: "it does not have the same fade in animation as the hover" (menu pops in)
3. "it does not fade, just copy the exact animation you used in for the hover popup and implement it here, do not overcomplicate it"
4. "the hover popup was in phase 4"
5. after 200ms attempt: **"it is still not a fade in animation it is a grow in animation from top right"**

Reference animations the user likes:

- **Tile hover whitening** (`ui/TaskTile.qml:156–176`): `MultiEffect` over the icon; `brightness: 0.07` / `colorization: 0.35` driven by `hoverHandler.hovered`, `Behavior ... { NumberAnimation { duration: 40; easing.type: Easing.OutQuad } }`. Runs on the **already-mapped** bar surface.
- **Preview popup close button** (`ui/PreviewCard.qml:155–174`): `opacity: visible ? 1 : 0` + 50ms `Behavior` — fades **inside** an already-visible surface.

So: the user wants the menu to fade in like these — and insists on simplicity ("do not overcomplicate").

## 4. What we implemented and observed (evidence)

All attempts used the same primitive: `opacity: controller.open ? 1 : 0` + `Behavior on opacity { NumberAnimation { duration: D; easing.type: Easing.OutQuad } }` on `menuRoot` (and a 40ms one on the submenu).

| # | Attempt | Result |
|---|---------|--------|
| 1 | D = 40ms, plain binding | User: no fade, pops in |
| 2 | Gate fade on `QQuickWindow.afterRendering` | **Crash**: Quickshell 0.3 `PanelWindow` does not expose it (`Cannot assign to non-existent property "onAfterRendering"`) |
| 3 | 40ms Timer "presented" gate (arm fade after surface up) | User: still no fade |
| 4 | Back to plain binding + per-frame opacity logging | **Log proves the fade runs**: `surface visible=true` at T+0; opacity steps 0.278 → 0.510 → 0.698 → 0.840 → 0.938 → 0.990 → 1.000 over T+24ms…T+60ms (7 progressive steps). Whole fade lifetime ≈ 60ms ≈ 2–4 displayed frames. User still sees a pop. |
| 5 | D = 200ms OutQuad | User: **"grow in animation from top right"** — not a fade |
| 6 | Per-frame geometry logging on `menuRoot` (x/y/width/height) | **Geometry is static**: at open, w=257, x=354, h=248, y=930 settle in a single frame (16:10:01.325) and do not change until close. No size/position animation exists in our QML. |

Current on-disk state: fade **disabled** (commented out, `TaskContextMenu.qml:84–87`) + geometry logging active — an isolation test was about to run when work was paused: if the "grow" persists with zero animation running, it is compositor-side, not our QML. The running bar instance still has the 200ms fade + geometry logging.

## 5. Reading of the evidence

- The QML side is clean: geometry static, opacity `Behavior` ticks progressively when armed. Nothing in our code scales or animates position.
- A 40–60ms fade on a surface that appears from nothing is consumed by surface mapping/scanout (the compositor needs roughly that long to show the first frame of a freshly mapped layer-shell surface).
- The 200ms fade *survives* scanout but the user perceives a "grow from top right" instead of a fade — and our geometry logging says no such grow exists in QML. Open interpretations:
  - KWin applies some mapping/open effect to the freshly mapped surface (menu surface differs from the non-complained preview popup: **full-screen vs content-sized, focusable:true vs false**);
  - Quickshell/Qt scene-graph first-frame + commit timing interacts with the opacity ramp in a way that reads as growth;
  - scanout lands mid-fade and the OutQuad tail + partial surface reads oddly;
  - misdescription of something else on screen.
- Not yet explored: Quickshell source (`git.outfoxxed.me/quickshell/quickshell`; `src/window/` has `floatingwindow`, `panelinterface`, `popupwindow`, `proxywindow`, `windowinterface` — no `panelwindow.hpp`; `src/wayland/` unexplored); KWin's rules for animating `zwlr_layer_surface_v1` surfaces; whether Quickshell exposes input-region control (an always-mapped surface with empty input region would let a 40ms fade run on a live surface, the way hover works).

## 6. Questions for the lead dev

1. Does KWin 6.6 animate freshly-mapped **layer-shell** surfaces with its window open/close effects? Under what conditions (layer, `focusable`, full-screen size)? How would we check/disable it for one surface?
2. In Quickshell 0.3, when exactly is the first buffer committed after a `PanelWindow` flips `visible: true`? Is there any "surface is up / first frame rendered" hook (the equivalent of `afterRendering`, which 0.3 does not expose)?
3. What is the recommended way to fade in content on a freshly-mapped layer-shell surface? Options considered:
   - pre-map the surface before arming the fade (blocked: a mapped full-screen shield steals the pointer release that opens the menu);
   - keep the surface permanently mapped and fade inside it (blocked by Wayland input: a mapped full-screen surface consumes pointer events with no pass-through — unless Quickshell can set an empty input region when closed);
   - use a content-sized surface like the preview popup (works for input, but then outside-click-to-close needs another mechanism);
   - `xdg_popup`-style surface instead of layer-shell.
4. Does Quickshell 0.3 `PanelWindow` expose anything like `inputRegion`, or a way to make a mapped surface pointer-transparent?
5. Anything known about Quickshell 0.3 surface mapping on KWin 6.6 that produces "grow/scale" artifacts on first map?

## 7. Key file map

| File | Role |
|------|------|
| `ui/TaskContextMenu.qml` | Menu surface + menu rect + submenu + rows. Fade at lines 80–88 (currently disabled), geometry diagnostics 89–96, submenu fade 152–155 |
| `ui/MenuController.qml` | Open/close/toggle state, item building, submenu timers (250/300ms) |
| `ui/PreviewPopup.qml` | Phase-4 hover popup surface (content-sized, no appearance animation) |
| `ui/PreviewCard.qml` | Popup cards; close-button fade 155–174 (the only fades in the popup) |
| `ui/TaskTile.qml` | Tile hover whitening animation 156–176 (the user's reference) |
| `services/Actions.qml` | Menu item actions |
| `shell.qml` | `Variants` delegate instantiates the menu per screen |

Repro: run `bash run.sh`, right-click any tile on the bar. The menu opens above the bar aligned to the tile; watch its appearance.