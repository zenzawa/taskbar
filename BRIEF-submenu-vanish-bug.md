# Brief — Context-menu submenu vanishes mid-selection ("Move to Desktop" / "More")

> **RESOLVED — 2026-12-24 ~02:36**: lead-dev review answered all five questions
> (Q1 corrected: Qt 6 `MouseArea` hover *is* topmost-consumption → Hypothesis A was
> real; `subBgMouse` hover tracking removed entirely). Cleanup + fix committed as
> `4dda385`; user's live mouse test confirmed the fix. See REPORT.md newest section
> for the final state and the one next-login re-check caveat. The body below is kept
> as the pre-review record.

> For lead-dev review. Date: 2026-12-24 ~02:30 JDT.
> **Status: fix + diagnostics applied to the working tree but NOT committed and NOT yet loaded** — the running bar
> still executes the old code. No mouse-driven verification is possible headlessly (Phase 0 finding: screenshots
> cannot capture Quickshell surfaces). A candidate fix is in place; this brief documents the problem, the analysis,
> what was changed, and the open questions.

## 1. Symptom (user report, verbatim)

> "there is a bug in the action menu the sub menu disappears in the mid way of me selecting the action in the sub menu
> for like move desktops or more actions"

Parsed: the submenu opens correctly; while the pointer travels from the parent row toward an item **inside** the
submenu, the submenu closes before the pointer arrives. Reported for the "Move to Desktop" and "More" submenus —
notably the two whose items sit far from the parent row's vertical centre (tall panels: 10-item desktop list ≈260 px;
6-item More list ≈170 px).

## 2. Environment

- NixOS, KDE Plasma / KWin **6.6.6** Wayland, **Quickshell 0.3.0**, Qt **6.11.3**
- Display eDP-2, 2048×1280 logical @ **1.25 scale**; bottom-edge bar (48 px), menu nudged 50 px up
- Menu surface: one permanently-mapped full-screen `PanelWindow` per screen, pointer input gated by a Subtract mask
  when closed (`ui/TaskContextMenu.qml` header, lines 7–32). Same architecture as documented in
  `BRIEF-context-menu-animation.md`.

## 3. How the menu works today (pre-change state)

All in `ui/TaskContextMenu.qml` (411 lines pre-change) + `ui/MenuController.qml` (429 lines):

- **Timers** (MenuController L44–53): `submenuEnterTimer` **250 ms** (hover on a submenu-parent row queues the open
  via `queueSubmenu` → `openSubmenu()`); `submenuHideTimer` **300 ms** → `submenuOpen = false`.
- **Geometry**: menu rect `menuRoot` aligned to the clicked tile, clamped; submenu rect `subMenu` sits
  `gap = 4` px right of `menuRoot` (flipped left near the right screen edge), vertically centred on the parent row's
  centre (`subAnchorY`), clamped to screen (TaskContextMenu L197–244 pre-change).
- **Three overlapping hover trackers** (pre-change):
  1. every `MenuRow`'s `rowMouse` (hoverEnabled) — parent rows queue the submenu on enter; parent-row exit arms the
     hide timer only when `!subHover.hovered`;
  2. `subBg`'s MouseArea (hoverEnabled, fills the whole submenu rect) — enter stops the hide timer, **exit restarts
     it unconditionally**;
  3. `subHover` HoverHandler on the whole submenu rect — hovered → stop, else → restart (added 2026-12-23 because
     "leaving a row into the padding gap used to miss subBg's onExited" — lead-dev note, see §5 hypothesis A).
- **Known history**: Phase 6 fixed an empty-submenu geometry bug (`BRIEF-submenu-empty-bug.md`); Phase 8c fixed wrong
  submenu anchoring (REPORT.md ~L257). The Phase 6 carry-over list (REPORT.md ~L527) explicitly noted
  "submenu click actions + **~300ms hover-exit hide**" as *needs mouse/user* — this hide path was never exercised
  with a real pointer until now.

## 4. The defect analysis

### 4.1 The uncovered corridor (primary suspect)

Moving from the parent row to the submenu, the pointer crosses a strip that **no hover area covers**:

```
row right edge ──► menuPad (6 px, inside menuRoot, no hover area: menuBg's MouseArea has hoverEnabled=false)
              ──► gap (4 px, between menuRoot and subMenu — nobody's rect)
              ──► subMenu left edge (subBg/subHover take over)
```

Leaving the parent row fires `rowMouse.onExited` → the hide timer starts (300 ms). The pointer is then in dead air:
no enter event stops the timer anywhere until it reaches `subMenu`. Total dead-air width ≈ **10 px**, but the time
spent there depends on traverse speed and angle:

- Straight, fast moves cross in <100 ms → works (this is why Phase 6/8c testing didn't catch it).
- **Diagonal moves toward an item far from the parent row's y** — exactly "Move To Current Desktop" (top of a 260 px
  panel) or "Move"/"Resize" (top of More) — have a shallow horizontal component; careful/aimed movement or a brief
  pause near the menu edge easily exceeds 300 ms → **the submenu closes under the cursor mid-travel**. This matches
  the report's "midway of me selecting" and the two named submenus.

### 4.2 Event-order hazard (secondary, real)

`subBg.onExited` restarted the hide timer **unconditionally**, while entering any sibling hover area (a submenu row,
the bridge below) stops it on enter. Sibling hover-area event order is not guaranteed; an exit-restart processed
after a neighbour's enter-stop leaves the timer running with the pointer safely inside a keep-open region → late
close even while stationary. The same pattern existed on `subHover` exit and parent-row exit (the latter guarded only
by `!subHover.hovered`, blind to the corridor).

### 4.3 Phantom-open (unrelated latent defect found during analysis)

`submenuEnterTimer` is never cancelled when the pointer leaves a parent row before the 250 ms fires, and moving onto
a **non-submenu** row doesn't cancel a pending queue either. A quick sweep past "Move to Desktop" pops its submenu
open late, far from where the pointer ended up. Opposite symptom, same code path; fixed together.

### 4.4 Hypotheses considered and ruled out

| # | Hypothesis | Verdict | Evidence |
|---|------------|---------|----------|
| A | Nested-hover semantics: `subBg`'s MouseArea exits when a child row takes hover → restart while pointer sits on a submenu row | **Ruled out** (for this codebase) | The 2026-12-23 lead-dev note in the source: moving from a row into the padding "missed subBg's onExited" — i.e. MouseArea hover here behaves by **containment**, not topmost-consumption; `subBg` stays entered while the pointer is anywhere in its rect, including over child rows. (Qt-level confirmation still wanted — see §7 Q1.) |
| B | Dead-air corridor + slow/diagonal traverse outlasting the 300 ms hide timer | **Primary suspect** | §4.1 geometry; matches reported submenus (tall panels, far-from-anchor items); hide path never mouse-tested before (REPORT ~L527) |
| C | Event-order races between sibling hover areas (§4.2) | Real hazard, addressed defensively | Mutual `containsMouse` checks now make every exit path order-independent |
| D | HoverHandler `hovered` unreliable on freshly-visible items | Unlikely to be primary | `subBg` containment covers the same rect; enter is triple-covered (row enter, subBg enter, subHover) |

## 5. Changes applied (working tree, uncommitted)

`git diff` shows exactly two modified files. Summary per change:

1. **Central hide policy — `armHideIfOutside()`** (TaskContextMenu L91–94): every hover exit now re-checks whether
   the pointer is inside ANY keep-open region before restarting the timer:
   ```qml
   function armHideIfOutside() {
       if (!subHover.hovered && !subBgMouse.containsMouse && !bridgeArea.containsMouse)
           controller.submenuHideTimer.restart()
   }
   ```
   Wired into: `subBg` exit (L315–317), `subHover` exit (L347–350), corridor exit (L135–137), parent-row exit
   (L469–476). Enters still stop unconditionally.

2. **Hover corridor — `hoverBridge`** (TaskContextMenu L104–139): invisible hoverEnabled MouseArea spanning the dead
   strip plus ~3 px seam overlap into both rects; flip-aware (`subMenu.x < menuRoot.x` → mirrored to the submenu's
   right side); vertical span = union of both rects ±2 px. Enter → stop timer; exit → `armHideIfOutside()`.
   **Z-order is deliberate**: declared above the shield but *below* `menuRoot`/`subMenu`, so clicks on the menu's own
   padding still hit `menuBg` (swallow — unchanged policy), and only true gap clicks land on the bridge
   (`onClicked: controller.close()` = outside-click parity). Hover works under either Qt hover-delivery model
   because no other hover-accepting area exists in the corridor.

3. **Phantom-open cancel** (TaskContextMenu L455–476): entering a non-submenu row while nothing is open stops
   `submenuEnterTimer`; leaving a submenu-parent row before it fires also stops it (when `!submenuOpen`).

4. **TEMP diagnostics** (to be removed before the final commit): every hover transition logs
   (`TEMP-DIAG corridor/subBg/subHover enter|exit`, parent-row enter/exit with row text + pointer coords), and the
   hide timer logs `Log.warn` when it fires (MenuController L49–58). If the bug persists after this change, the log
   sequence pinpoints exactly which path armed the timer.

**Policy notes**: submenu-close policy is otherwise unchanged — moving onto a sibling main-menu row still closes an
open submenu (stock-ish); the corridor only absorbs the 10 px strip between menu and submenu. Hide interval stays
300 ms (no tuning changed).

## 6. Verification status

| Step | State |
|------|-------|
| Code applied to working tree | ✅ done (uncommitted; HEAD is `e929f28`) |
| Bar restarted with new code | ❌ **not done** — running bar (PID at time of writing, started ~02:16) still loads the pre-change QML. Restart recipe below. |
| Boot health check (0 errors / 0 binding loops) | ❌ pending restart |
| Mouse-driven repro of the fix | ❌ impossible headlessly; **needs the user** |
| Commit | ❌ held until behavioural confirmation; TEMP diagnostics removed first |

Restart recipe (from this session's established pattern — note `run.sh` falls back to `nix shell` in non-login
shells, adding ~15 s before the bar is up; poll for readiness):

```sh
cd /home/zenzawa/Documents/clankers/workspaces/taskbar
PID=$(ps -eo pid,cmd | grep quickshell | grep -v grep | grep -v "ipc call" | awk '{print $1}' | head -1)
[ -n "$PID" ] && kill $PID && sleep 1.5
nohup setsid bash run.sh </dev/null >/tmp/qs-menu-diag.log 2>&1 & disown
for i in $(seq 1 40); do grep -q "IPC target 'taskbar' ready" /tmp/qs-menu-diag.log 2>/dev/null && break; sleep 1; done
grep -c ERROR /tmp/qs-menu-diag.log   # expect 0
```

Repro / test procedure (user or lead dev, with a real pointer):

1. Right-click a **window** tile (e.g. Chromium/Konsole) → main menu opens.
2. Hover "Move to Desktop" ≥250 ms → submenu appears right of the menu.
3. Move **slowly / diagonally** toward "Move To Current Desktop" (top item) or a far desktop entry — pre-fix, the
   submenu tends to vanish in the ~10 px strip between menu and submenu; post-fix it should stay open.
4. Repeat for "More" → "Move"/"Resize".
5. Negative checks: click in the gap between menu and submenu still closes the whole menu; Esc/outside-click unchanged;
   moving onto a sibling row (e.g. "Keep Above") still closes the submenu after ≤300 ms; quick sweep past a parent row
   no longer pops it late.
6. If anything still misbehaves: read `/tmp/qs-menu-diag.log` — the `TEMP-DIAG` sequence shows which handler armed
   the hide timer and from where.

## 7. Open questions for lead dev

1. **Qt hover delivery semantics (confirm hypothesis A's exclusion)**: in Qt 6.11, is a hoverEnabled `MouseArea`'s
   entered/exited determined by *containment* of the cursor (ancestor stays "entered" while a nested hoverEnabled
   child MouseArea holds the cursor), or by topmost-consumption? Source pointers: `src/quick/items/qquickwindow.cpp`
   (hover delivery / `deliverHoverEvent`), `qquickmousearea.cpp`. Our exclusion rests on the Phase-6 behavioural note,
   not on source.
2. **HoverHandler vs child hover areas**: does a `HoverHandler` report `hovered` while the cursor is over a nested
   hoverEnabled child (the Phase-6 note claims it tracks "the full rect regardless of the child MouseAreas")? Same
   source area as Q1.
3. **Idiomatic pattern**: is a z-below invisible corridor MouseArea the right way to bridge menu↔submenu hover, or
   does Quickshell/KDE practice prefer e.g. one HoverHandler on a container spanning both rects, or extending the
   submenu rect's hit area? Stock `PlasmaExtras.Menu` (used by the vendored reference for "More") keeps its submenu
   hover logic in C++/private QML that is **not** vendored in `kde-ref/`, so no local parity source exists.
4. **Policy sanity**: should hovering the menu's right padding strip (now corridor-covered) keep an open submenu, or
   should the corridor start strictly at `menuRoot.right`? Current choice: cover the padding too (fixes slow
   traverses fully); click policy on that strip is unchanged (swallow via `menuBg`).
5. **Hide interval**: is 300 ms still right once the corridor removes the dead-air trap, or does stock's effective
   tolerance suggest a different value? (Not changed in this fix.)

## 8. Relevant files

| File | Role |
|------|------|
| `ui/TaskContextMenu.qml` | **The bug surface + the fix**: menu/submenu rects, three hover trackers, new `armHideIfOutside()` (L91), `hoverBridge` corridor (L104–139), row enter/exit rework (L455–476), TEMP diagnostics throughout |
| `ui/MenuController.qml` | Submenu state machine: enter/hide timers (L44–58, hide-timer TEMP warn at L55), `queueSubmenu`/`openSubmenu`/`toggleSubmenu` (L106–119) |
| `BRIEF-submenu-empty-bug.md` | Phase 6 geometry history (width-0 tautology, ColumnLayout fix) — explains why submenu geometry looks the way it does |
| `BRIEF-context-menu-animation.md` | Surface architecture (permanently-mapped full-screen surface, mask gating, fade diagnosis) |
| `REPORT.md` ~L257 | Phase 8c hotfix: submenu anchored by `submenuKind` (wrong-anchor bug, since fixed) |
| `REPORT.md` ~L498–527 | Phase 6 completion + the carry-over note listing "~300ms hover-exit hide" as mouse-untested |
| `kde-ref/applet/ContextMenu.qml` L602–640 | Stock "More" item → `PlasmaExtras.Menu` with `visualParent` (stock hover/timing logic not vendored) |
| `core/Log.qml` | `Log.log(scope,msg)` / `Log.warn(scope,msg)` used by the diagnostics |

## 9. Repo state at time of writing

- HEAD: `e929f28` (docs; follows `df795e7` = Phase 8f hover-peek revert per user request — unrelated to this bug,
  noted only so the log isn't confusing).
- Working tree: `M ui/MenuController.qml`, `M ui/TaskContextMenu.qml` (this fix + TEMP diagnostics); `?? ned/` is
  out-of-scope and must stay untouched.
- Phase 8 context: 8a–8e done + signed off; 8f implemented then removed per user request; **8g (keyboard/
  accessibility/touch) is hard-gated on explicit user approval** — this menu fix is bug work on shipped Phase 6/8c
  functionality, not 8g.
- Commit plan: restart bar → boot check → user mouse re-test (+ log review if needed) → strip TEMP diagnostics →
  commit `fix(menu): ...` with REPORT.md section. Do not commit before behavioural confirmation.
