# Blood tiling experiment

Run from the repository root on macOS with Xcode and Blood 0.0.19.

```sh
experiments/blood/run
experiments/blood/run --bench
(cd experiments/blood && ~/.blood/bin/blood lint . && swift format lint --strict *.swift)
```

Set `BLOOD` to override the compiler path for the runner. The script builds a
release dylib and its C header, then compiles the harness and the original
SwmCore sources together with `swiftc -O -whole-module-optimization`.
Generated files stay under the experiment's ignored .build and .blood directories.
The app, Swift package and daemon do not load Blood. The comparison needs
neither a running daemon nor Accessibility access.

## What is compared

Fixtures.swift adapts inputs from the Dwindle, Master and Monocle tests in
Tests/SwmCoreTests/Tiling/Layouts and adds a deterministic sweep over window
counts, fractional dimensions, padding, gaps, ratios, placements and minimum
sizes. Each fixture supplies both the live Swift reference and Blood. The harness
compares complete optional frame dictionaries by window ID with exact CGRect
equality. An empty layout succeeds with no frames. An impossible layout must
produce nil, including when a later split fails after earlier frames were written.

TreeTests.swift adapts TilingTreeTests. It checks whether edits apply and
decodes the Blood result back to a Swift tree to compare leaf order, topology,
ratios and stored directions. It covers insertion fallback, removal and branch
collapse, window and subtree swaps, relative and absolute ratio changes,
direction resolution and toggling, hidden siblings and whole-tree resets.
The cases are maintained here by hand. New Swift tests are not automatically
imported. A mismatch or ABI trap exits unsuccessfully.

## Geometry, Space topology and command replay

GeometryTests.swift checks directional selection (including alignment, distance
and ID tie breaks), tolerance and largest intersection, numeric grid placement,
display transfer, and screen coordinates. Frame mutations use simulated
move and resize replies. The harness compares both the outcome and the exact
operation order, including rollback after a failed second write.

TopologyTests.swift compares normal Space membership, all and visible layout IDs,
and the layout selected for a window. It covers separate and shared Spaces,
disconnected displays, missing or ambiguous membership, fullscreen Spaces and
64-bit IDs. The ABI uses nonzero display tokens in place of display strings.
Each output row contains a membership flag followed by a bitmask per display
(existing = 1, visible = 2, selected = 4).

Replay.swift initializes a Swift TilingModel and a Blood layout from the same
fixture. Each sequence encodes the tree once. Blood updates the persistent
state and tree buffers in place, using separate scratch buffers for the active
tree and frames. After every command, the harness compares the command's
success or cycle target, current and pending focus, split directions and ratios,
tree order, layout selection, master settings and the entire optional frame plan.
The sequences include empty, single-window, partially omitted and fully omitted
layouts, and bounds too small for a split. Cycle queries return an ID. A focus
event records the actual change, just as in Swift.

Run the same commands above for all phases. The benchmark still times only
individual layout calls. It does not measure command replay.

## Rules and reconciliation

The runner also compares the following stages against WindowRule and
TilingModel using synthetic snapshots. None of the effects reach macOS.

- **Parsing and matching.** Blood reads UTF-8 argument ranges, checks keys,
  inversion, duplicates, numeric values and incompatible actions. Tests compare
  acceptance or rejection. Foundation supplies regex and UUID validity, regex
  hits and string equality. Swift interns typed grid and display values.
  Blood combines filter results, handles missing values, resolves actions in
  rule order and gives manual overrides precedence.
- **Placement.** Blood tracks applied fields per window and requests a Space
  move or a display or grid placement. The harness checks ordered requests
  and simulates success, failure and deferral. A changed display can require
  reapplying a grid. A Space move temporarily omits the moving window.
- **Reconciliation.** Blood classifies live windows, retains unresolved layouts,
  inherits settings on new displays, prunes closed leaves and inserts arrivals
  beside the focus anchor in ID order. Replay checks fixed-size assignments,
  omitted leaves, focus, settings, exact trees, cancellation and retention of
  animations, and the resulting frame plans. The eligibility sweep covers
  128 combinations of window facts across six Space memberships.

ReconcileTests.swift uses the same snapshot adapter as the event replay.
The fixture maps two displays and three Spaces to stable tokens. It passes
membership facts and topology differences to Blood and simulates placement
replies synchronously. The refresh fixture changes window displays while
keeping the live ID set stable. Parsing checks exclude error message text.

## Event replay

Run `experiments/blood/run` for all comparisons. EventTests.swift feeds
identical TilingInput values to the production TilingModel and an independent
experimental model. Each step compares the command result, emitted effects,
timers, active Space, pending stage and follow-ups, retry counters, layouts,
window records, learned minima and Dwindle attempts. Global resets in Swift
iterate dictionaries. The test sorts consecutive cancelAnimations effects
within each run, keeping duplicate cancellations. Other effects must match
in order, including the positions of those runs.

The traces cover every input and command case. They include overlapping
reconcile requests, snapshots arriving during placement, failed and deferred
writes, missing topology, stale delivery numbers, frame refusals, automatic
retry backoff and polling while switching between floating and tiled layouts.
A fixed-seed trace mixes 600 changes on two displays after initialization.
The runner reports the failing event and its position in the trace.

- **Blood** keeps the timer flags, active Space history, reconcile stage,
  outstanding placement count and delivery attempt state. It returns ordered
  work items and calls the same rule, tree and layout routines as the earlier
  suites. A refused frame can increase either minimum dimension. Pending
  batches defer the refit until delivery completes.
- **Swift adapter** stores the typed snapshots, settings, window and layout
  dictionaries, follow-ups and frame buffers. It dispatches commands across
  layouts, computes set and context differences, and translates Blood work
  items into TilingEffects. It never executes those effects on macOS. Timers,
  reads and placement replies advance only through explicit replay inputs.

The experiment is a hybrid implementation. The reducer runs through several
C calls per input. The ABI assumes nonzero Space IDs, the fixture's display
and Space token table, and trusted input. Replay does not measure live event
timing, concurrent delivery or daemon performance.

## Boundary

Swift owns all buffers. Blood's generated header describes each slice as a
pointer and a count. Input and output buffers are disjoint. The harness enters
and leaves the Blood runtime on one thread. No pointers survive the call.

- Dwindle uses postorder nodes with the root last. Nonzero IDs are leaves with
  their known minimum sizes. ID zero denotes a branch with two child indices,
  a ratio and an axis (0 automatic, 1 vertical, 2 horizontal). The minima flag
  distinguishes an empty dictionary from explicit zero minima.
- Master and Monocle take leaves in window order. Master transposes top and
  bottom placements and uses the output buffer for stack partition scratch.
- `swm_layout` writes rectangles at leaf indices. Status 1 means success,
  2 means unusable geometry and -1 means a bad argument. Zero is reserved for
  runtime traps. Only successful frames are consumed.
- `swm_edit` and `swm_resolve` write separate node buffers and return the
  new node count plus one, so removing every leaf differs from a trap.
  An inapplicable edit returns -1. Edit codes follow the Swift Edit enum.

This is a private, trusted ABI for small trees, unique nonzero IDs, finite
geometry and nonnegative gaps, padding and minima. It does not validate
arbitrary graphs or limit recursion depth. The standalone layout and edit calls remain independent.
The persistent `swm_step` call takes one visible tiled layout with fixed
membership. Swift supplies omitted IDs each step. The call returns one plus
the command result, reserving zero for traps. Replay covers Dwindle, Master
and Monocle. The event suite uses `swm_control` for layout mutations,
including returning the selected split ratio, and requests plans separately.
The production daemon continues to use the original Swift model.

## Timing

The benchmark first verifies each input. It uses 3024 × 1964 bounds, a gap
of 5, equal ratios, a right-deep Dwindle tree and left Master placement.
Window 2 has a 300 × 250 minimum for Dwindle and Master. Each path warms up
for 500 calls and reports the median of seven batches of 10,000 calls in
nanoseconds per layout. All paths build Swift frame dictionaries and consume
a window width and the frame count.

**Prepared** reuses encoded nodes and allocated output storage. It includes
the ABI call and dictionary reconstruction. **Full** also encodes the Swift
input and allocates buffers on every call. Fixture construction and tree edits
are outside all timings.

One local run on Apple M5 with Swift 6.4.4 and Blood 0.0.19 gave these results.

| Layout | Windows | Swift | Blood prepared | Blood full |
| --- | ---: | ---: | ---: | ---: |
| Dwindle | 4 | 202 | 210 | 365 |
| Dwindle | 10 | 595 | 794 | 1074 |
| Master | 4 | 284 | 152 | 254 |
| Master | 10 | 511 | 301 | 434 |
| Monocle | 4 | 74 | 141 | 232 |
| Monocle | 10 | 111 | 258 | 354 |

Only Master was faster with full conversion in this run. These short timings
vary with system load, allocation and dictionary hashing. They exclude event
processing and applying frames to windows. They provide no estimate of
end-to-end daemon latency.
