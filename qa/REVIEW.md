# Read a screen as a user would

Start with the current [design decisions](../docs/ELSEPIN-STYLE.md), the [review method](../docs/SCREEN-REVIEW.md) and the nearest working native screen. The references in [design](../docs/design) include sketches. Use them for choices, not exact pixel comparisons. Prefer same-device captures on the same runtime, fixture, theme and size. Check compact layout where implicated. Keep system text at standard size except for an explicitly requested text-size run.

## Inspect before grading

For each changed action, name the starting state and the exact tap. Look at the parent frame first. Predict the next tap without the test name. Inspect the resulting sheet, action, Cancel or Back, saved result and reopened state in time order. Include failed attempts. Check keyboard up and down, sheet detents, errors and a disabled or missing-data state where relevant. Use XCTest or a recording for tap edges and gestures. Use traces for latency. Never infer either from a still image.

| Criterion | What earns 2 points |
| --- | --- |
| Next action | A first-time user can identify the task, next tap and safe exit without guessing. |
| Meaning | Labels describe the actual route, speed, availability and consequences. No misleading status. |
| Visual consistency | Native type, compact spacing, icons, divider alignment, button hierarchy and contrast match the approved neighbor. |
| Reachability | Real actions work including row edges, with keyboard, overlays and safe areas accounted for. No clipping. |
| State and recovery | Cancel, Back, retry, save and reopening preserve the right data and session. Stop stays accessible. |

Score each criterion 2 when verified, 1 for a demonstrated minor issue, 0 for a blocker and ? for missing evidence. Pass needs at least 9/10 with every dimension verified and no blocker. Any missing dimension leaves the verdict unverified. A wrong movement, lost record, hidden Stop, privacy exposure, broken back path or inaccessible primary action blocks regardless of score. A missing screenshot stays missing. No automatic scoring from colors, pixels or test results.

**Example only** · Library → Routes → saved route → Add stop. If Save route appears instead of Save changes, check persisted identity, item count and metadata. A proven duplicate blocks even if the screen looks perfect. If the recording ends before save, mark preservation unknown.

## Decisions to preserve

- Keep [Settings A](../docs/design/Settings-order-A.png) and [Session safety A](../docs/design/Session-safety-A.png). Appearance first. Preserve the existing theme slider and Ultra Compact. No new card per control. Preserve full-row taps, native Back and edge swipe.
- Search leads to a pin with clear actions. A saved route edit keeps its identity at capacity. Review or preview never starts travel. Keep the planner's single indented Options list and automatic handoff without an irrelevant delay field.
- Route path is geometry. Movement and its speed are separate. Keep path stays first where applicable. A walking fallback must stay distinguishable from real bike directions. Do not change speed to make route type look right.
- Road speed limits stays below Add stop for Drive movement. Preserve saved gap speeds when toggling mapped limits. Estimates remain labeled. During travel use **⋯ → Mode & speed**. **⋯ → Route details** opens details without ending travel. Preserve Pause, Stop and route state.
- Stop confirmation has neutral **Stop spoofing** on the left and blue **Cancel** on the right. Widget actions require explicit in-app confirmation. No automatic travel from a widget.
- Only act on demonstrated harm. A low score directs investigation and never authorizes an aesthetic rewrite. Record test, step, expected, actual, evidence, five scores, verdict and one justified correction. Compare once after the fix and stop.
