# Brief — drag-reorder slide "glitches" (flicker + wrong drag ghost)

> For lead-dev review. Date: 2026-12-23 ~19:40 JDT. Fix NOT yet applied — awaiting sign-off.
> Phase 7 is committed on `main` (`9089aa2` feat, `af942d9`/`601eed8` docs). This brief
> covers one post-Phase-7 defect report. Bar running: PID 84207, log `/tmp/qs-phase7.log`
> (archived copy: `archive/logs/qs-phase7.log`).

## What we are building

A Quickshell KDE-Style Taskbar (NixOS 26.05, KDE Plasma/KWin 6.6.6 Wayland,
Quickshell 0.3.0, Qt 6.11.3, single screen eDP-2 2048×1280 @1.25).

**Phase 7** (just landed) added to the task-list `ListView` (~150 ms animations,
spec §7.2): `add`/`remove` fades on a plain `animOpacity` property (the tile root
opacity stays a binding for desktop dimming, so the fade runs on a separate
multiplier), and `displaced`/`move` x/y slides.

**Drag-to-reorder itself is unchanged since Phase 3b** and is a port of the stock
taskmanager (plasma-desktop `main.qml` dragHelper + `MouseHandler.qml`): a per-tile
`DragHandler` snapshots the icon via `grabToImage`, hands the gesture to a hidden
`QQuickDrag` item (`Drag.Automatic` + internal mime), a `DropArea` tracks the tile
under the cursor and **reorders live** via `TasksModel::move` on every cursor
crossing (manual-sort mode only; the model enforces the launcher/window zone
barrier), internal drags are rejected on drop (already reordered), and launcher
order is committed back to PinStore at drag end.

## Symptom (user report, 2026-12-23 ~19:35)

User confirmed Phase 7 is otherwise perfect, but: *"the slide on drag animation
sometimes glitches."* Follow-up answers:

- **Appearance**: (1) flicker/flash, (2) the drag ghost (the snapshot pixmap that
  follows the cursor) looks wrong — lag / stretch / stale.
- **Trigger**: dragging **window tiles** (reordering running apps). Not reported
  for launcher tiles. "Sometimes" — no fixed pattern.

## Relevant code (current `main`)

| File | Lines | What |
|---|---|---|
| `ui/Taskbar.qml` | 77–100 | ListView transitions: `add` (animOpacity 0→1, 150 ms OutQuad), `remove` (→0, 150 ms InQuad), `displaced` + `move` (ParallelAnimation, x/y, 150 ms OutQuad — **do not touch animOpacity**) |
| `ui/Taskbar.qml` | 160–207 | `beginDrag`/`endDrag`/`finishDrag`: async `grabToImage` with the BUG 466675 guard (snapshot dropped if the gesture ended first); fallback starts the drag **without an image** if `grabToImage` returns false |
| `ui/Taskbar.qml` | 230–268 | `dropArea.onPositionChanged`: `tileAt()` → live `moveTask(dragSource.rowIndex, above.rowIndex)` per cursor crossing; anti-thrash `ignoredItem` guard applies **only when `separateLaunchers` is false** (user has it true → guard disabled; comment claims separate-launcher mode needs none — see open question 3) |
| `ui/TaskTile.qml` | 51, 56 | `property real animOpacity: 1` + root `opacity: animOpacity * (onOtherDesktop ? 0.5 : 1.0)` — **nothing but the add/remove transitions ever writes animOpacity** |
| `ui/TaskTile.qml` | 344–357 | `DragHandler` (manual sort + non-startup), `onActiveChanged` → begin/endDrag |
| `ui/TaskTile.qml` | 385–399 | Phase 7 geometry timer: 50 ms-debounced `publishDelegateGeometry` on x/y/size changes (fires at most once per slide pause; publish only targets KWin minimize animations — no bar visual; considered and dismissed as a flicker source) |
| `services/TaskService.qml` | 245–250 | `moveTask(row, newPos, m)` → `mod.move()`, logs `"move row X -> Y"` on success only |

## Hypotheses

### H1 (leading, flicker): interrupted ListView transitions leave `animOpacity` stuck

The classic Qt Quick ListView pitfall: when an `add` transition is interrupted by a
`displaced`/`move` transition on the same item, the interrupted animation simply
stops — nothing completes it
([Stack Overflow: parallel add + displaced transitions](https://stackoverflow.com/questions/27838612/parallel-add-and-displaced-transitions-in-listview),
same family as [Qt forum: add/remove animations stuck in the middle](https://forum.qt.io/topic/121163/listview-the-add-and-remove-animations-remains-sometimes-stuck-in-the-middle-and-leaves-artifacts)).

Our `add` fade drives `animOpacity` 0→1, and `displaced`/`move` animate only x/y.
So: a window opens/closes while the user is mid-drag (or a reorder happens within
the 150 ms fade window) → the new tile's fade is interrupted → **the tile rests
semi-transparent** (or the slide stutters as transitions restart from mid-flight
values). "Sometimes" fits: it needs an add/remove overlapping a drag reorder.

**Candidate fix**: add a settle animation to `displaced` and `move`:
`NumberAnimation { properties: "animOpacity"; to: 1; duration: 150 }` inside the
existing ParallelAnimations. Any interrupted fade is restored to full opacity on
the next reorder; tiles already at 1 are a no-op. Low risk. (Alternative: drive
the fade from a per-delegate timer instead of a transition so it cannot be
interrupted at all — bigger change, loses the idiomatic pattern.)

### H2 (leading, ghost): snapshot quality/latency in the add-fade window + stock race

`beginDrag` snapshots `tile.iconItem` via `grabToImage` (two async hops: grab →
QQuickDrag image load). Failure/degradation modes:

1. **Mid-fade grab**: if the tile was added <150 ms ago, the snapshot captures a
   semi-transparent icon → ghost looks washed out/stale.
2. **Never-rendered grab**: `grabToImage` returns false for an item that has not
   rendered yet (brand-new delegate mid-fade) → fallback starts the drag with
   **no image** → no ghost / default cursor artifact.
3. **Latency**: grab + image-load latency makes the ghost appear after the gesture
   is already moving → lag.

Note: KDE bug **466675** (referenced in our code comment) is exactly this stock
race — stock plasma taskmanager has the same pattern and our port inherited it.
Phase 7 did not change the drag path, but the new add-fade creates a fresh
degradation window (first 150 ms after a tile appears) that did not exist before.

**Candidate fixes** (pick one, or instrument first):
- (a) Retry the grab once after ~160 ms when it fails (fade complete by then)
  before falling back to image-less; log the failure.
- (b) Pre-capture/cache a per-tile snapshot when idle; `beginDrag` uses it
  instantly (bigger change; cache invalidation on icon change is a risk).
- (c) Accept stock parity (466675) for latency; fix only the mid-fade case.

### H3 (lower): delegate context-property churn during `rowsMoved`

While rows move, delegate `index`/`model` context properties update; if any
binding transiently evaluates empty (e.g. icon name → blank icon for one frame),
the tile content could flicker. Qt updates these synchronously and icons are
cached by name, so this is unlikely — but a one-frame icon blink is a possible
secondary contributor.

### Ruled out

- **Drag mechanism regression**: unchanged since Phase 3b (verified working then).
- **Horizontal window-tile rendering**: Phase 7 changed only vertical-bar
  geometry; bottom-edge tile rendering is untouched.
- **Geometry publish during slides**: 50 ms debounce means at most one publish per
  slide pause; the call only feeds KWin minimize-animation targeting.
- **Model thrash loop**: live reordering is self-stabilizing per crossing (after
  `move(from, to)`, the cursor sits on the dragged tile → `dragSource === above`
  → no further move).

## Evidence already available in logs

- Every successful live reorder is logged: `"move row X -> Y"` (TaskService.qml:248).
- `count -> N` lines (taskcount logger) timestamp every add/remove.
  → A reproduce session can be reconstructed from the log: correlate move bursts
  with count changes (H1 overlap test) and with grab timing (once instrumented).

## Proposed next step (instrument → confirm → fix)

1. Add diagnostics: grab latency (`beginDrag` → `start()` callback, ms), whether
   the snapshot produced a URL, `grabToImage` failures, and rejected move attempts
   (logged on target change only, to avoid per-pixel spam).
2. Apply the H1 settle fix (pending sign-off below).
3. Restart, have the user reproduce (drag window tiles, including a freshly
   opened one; fast and slow sweeps), read the log, confirm/deny H1/H2.
4. Fix the ghost per the chosen option; commit + REPORT update.

## Open questions for lead-dev

1. **H1 fix**: approve the settle animation in `displaced`/`move`, or prefer the
   timer-driven fade (uninterruptible by construction)?
2. **Ghost (H2)**: retry-once (a), pre-cached snapshot (b), or accept 466675
   parity for latency (c)? Note the user reports it, so (c) alone may not suffice.
3. **Anti-thrash guard**: `Taskbar.qml:246-253` disables the stock `ignoredItem`
   guard when `separateLaunchers` is true ("needs no guard" comment). Correct for
   zone-separated launchers, but window-zone crossings still retarget mid-slide.
   Keep as-is, or apply the guard in both modes?