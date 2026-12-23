# Brief — "Move to Desktop" side submenu renders empty

> For lead-dev review. Date: 2026-12-23 ~17:55 JDT. Fix NOT yet applied — awaiting sign-off.
> All Phase 6 work is uncommitted on `main`; this brief covers the one blocking bug.

## What we are building

A Quickshell KDE-Style Taskbar (NixOS, KDE Plasma/KWin 6.6.6 Wayland, Quickshell 0.3.0,
Qt 6.11.3). Phase 6 adds a right-click context menu on task tiles (stock
`kde-ref/applet/ContextMenu.qml` parity, spec §7.6). The menu has one submenu:
**"Move to Desktop"** (virtual-desktop actions), which should pop out beside the menu.

## Symptom

Right-click a window tile → menu opens correctly → hover "Move to Desktop" →
a **small empty box** (~12×12 px) appears beside the menu instead of the
desktop list. No errors in the Quickshell log. Data layer is proven healthy:
the log shows `submenu built: 10 item(s)` with correct labels
("Move To Current Desktop", "All Desktops", Desktop 1–5, "New Desktop").

## Diagnosis (complete, root cause found)

Render-time instrumentation (temporary, in working tree) dumped the live scene:

```
MAIN MENU (works):
  diag menuOpen: box 257x260 colChildren=11 colImpl=245x248
  mchild 0: size=245x28 impl=160x0 y=0    <- rows stacked correctly
  mchild 3: size=245x28 impl=166x0 y=68   (y = 0, 28, 56, 68, 96, ...)
SUBMENU (broken):
  diag submenuOpen: box 12x12 at (411,1000) items=10 colChildren=11 colImpl=0x0
  child 0: size=0x28 impl=203x0 vis=true y=0   <- ALL rows: width 0, y 0
  child 3: size=0x28 impl=102x0 vis=true y=0   (nothing laid out)
```

All 10 submenu rows exist with correct heights (28/12) and correct
`implicitWidth` (102–203), but **width 0** and **never positioned** (y=0),
so the Column reports implicit size 0×0 and the box collapses to padding
(2×`menuPad`=6 → 12×12).

### Why the rows have width 0 — a binding tautology

In `ui/TaskContextMenu.qml` the submenu width chain is self-referential:

```
subMenu.width  ← subCol.implicitWidth + 2*menuPad
subCol.width   ← subMenu.width - 2*menuPad
delegate width ← subCol.width
Column implicit width ← max(child widths)   (Qt computes this from
                                             positioned children — see below)
```

Every link depends on the first → tautology with initial value 0 → Qt never
converges; widths stay 0.

### Why width 0 kills the whole Column (Qt source, v6.11.3)

`src/quick/items/qquickpositioners.cpp`:

- L323/L355: `if (!childPrivate->explicitVisible || !child->width() || !child->height())
  posItem.isVisible = false;` — **zero-width children are skipped** by the
  positioner (not positioned, not counted).
- `doPositioning()` accumulates `contentSize` only from positioned children
  (width = max child width, height += child height), then
  `setImplicitSize(contentSize...)` (L422).

So: width-0 rows → skipped → `contentSize` stays (0,0) → Column implicit
size 0×0 → box = padding only, rows never stacked. Matches every observed
number exactly.

### Why the main menu is unaffected (and latently fragile)

`menuRoot.width ← Math.max(tileW, contentCol.implicitWidth + 2*menuPad)` —
the external `tileW` anchor breaks the tautology (converges to `tileW`).
Side effect: the menu width can never exceed the tile width, so menu content
wider than a narrow tile would overflow the background (no clipping).
Currently masked (Konsole tile 257 px vs content 245 px). Same latent
tautology, different resolution.

## Proposed fix (not yet applied)

Break the cycle by measuring the widest row **imperatively** (a plain
property written from code, never a binding target of row geometry):

```qml
Item {
    id: subMenu
    visible: controller.submenuOpen
    // Widest row's implicitWidth, measured imperatively after the Repeater
    // populates. A width BINDING here is a tautology (subMenu.width <-
    // subCol.implicitWidth <- child widths <- subCol.width) and Qt's
    // positioner skips zero-width children (qquickpositioners.cpp L323),
    // collapsing the whole submenu. 2026-12-23.
    property real subRowW: 0
    width: subRowW + 2 * menuWin.menuPad
    height: subCol.implicitHeight + 2 * menuWin.menuPad   // works once rows have width
    ...
    Column {
        id: subCol
        x: menuWin.menuPad
        y: menuWin.menuPad
        width: subMenu.subRowW
        Repeater {
            model: controller.submenuItems
            delegate: MenuRow { d: modelData; width: subMenu.subRowW }
        }
    }
    Connections {
        target: controller
        function onSubmenuItemsChanged() {
            Qt.callLater(() => {
                let w = 0
                for (const c of subCol.children)
                    if (c.implicitWidth > w) w = c.implicitWidth
                subMenu.subRowW = w
            })
        }
    }
}
```

`MenuRow.implicitWidth` depends only on text/font (`labelX + label.implicitWidth
+ mark + rowPad`), never on the row's own width → no cycle. Height chain is
then fine: rows have width → positioner runs → `subCol.implicitHeight` = Σ
row heights (proven by the main menu: 248).

**Alternative** (more deterministic, more code): drop the Column for the
submenu and position rows manually with cumulative-JS `y` (same pattern
`subAnchorY` already uses) plus JS-summed height. Width would still need the
imperative measurement (text metrics aren't available to JS bindings).

**Open question for lead dev:** apply the same `subRowW` pattern to the main
menu to remove its latent tile-width ceiling / content overflow?

## Relevant files

| File | Role in this bug |
|---|---|
| `ui/TaskContextMenu.qml` | **The bug** — submenu geometry block (`subMenu`/`subCol`, ~L207–275); also main-menu `menuRoot` width tautology (latent). Contains temporary diagnostics. |
| `ui/MenuController.qml` | `buildSubmenu()`/`mkItem()` — data proven correct (10 items). Carries temporary open/close tracing. |
| `ui/Taskbar.qml` | Temporary auto-repro timers (auto-open menu+submenu 4 s after load) — remove after fix. |
| `services/TaskService.qml` | Temporary per-row role diagnostics (`vdc=` etc.) — remove after fix. |
| `services/Actions.qml` | Temporary `menuAction` dispatch trace — remove after fix. |
| Qt: `qquickpositioners.cpp` v6.11.3 | External reference — positioner skips zero-width children (L323/L355), implicit size from positioned children (L422). |

## Notes

- All temporary diagnostics/traces above are clearly commented
  `TEMP DIAGNOSTICS`/`TEMP TRACE` and will be removed before the
  `feat(phase6)` commit.
- Unrelated oddity hit while writing the auto-repro: `ListView.itemAt(i)`
  inside a `Timer.onTriggered` threw `Error: Insufficient arguments`
  (worked around via `list.contentItem.children`). Flagging in case it
  matters elsewhere; not part of this bug.
- Everything else in Phase 6 tested so far works: menu fade, click-through,
  Esc/outside-click close, hover buffer, tile brightening, row highlight.