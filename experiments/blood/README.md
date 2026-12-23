# Blood tiling experiment

Run from the repository root on macOS with Xcode and Blood 0.0.19.

```sh
experiments/blood/run
experiments/blood/run --events
experiments/blood/run --bench
(cd experiments/blood && ~/.blood/bin/blood lint . && swift format lint --strict *.swift integration/*.swift)
```

Set `BLOOD` to override the compiler path for the runner. The script builds a
release dylib and its C header, then compiles the harness and the original
SwmCore sources together with `swiftc -O -whole-module-optimization`.
Generated files stay under the experiment's ignored .build and .blood directories.
The production Swift package and daemon do not load Blood. The standalone runner needs
neither a running daemon nor Accessibility access. Only the opt-in
[real window benchmark](#live-macos-frame-delivery) requires Accessibility.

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

The default run checks all phases. Add `--events` for event replay timings
or `--bench` for both layout and event timings.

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
A second trace redistributes 12 windows across one to three displays,
including changes in slot order and 64-bit Space IDs.
The runner reports the failing event and its position in the trace.

- **Blood** keeps the timer flags, active Space history, reconcile stage,
  outstanding placement count and delivery attempt state. It returns ordered
  work items and calls the same rule, tree and layout routines as the earlier
  suites. A refused frame can increase either minimum dimension. Pending
  batches defer the refit until delivery completes.
- **Swift adapter** stores typed platform snapshots, Space settings, rule
  metadata and display names. It dispatches commands across
  layouts, computes set and context differences, and translates Blood work
  items into TilingEffects. Replay never executes those effects on macOS. Timers,
  reads and placement replies advance only through explicit replay inputs.

The experiment is a hybrid implementation. The reducer runs through several
C calls per input. The ABI assumes nonzero Space IDs and trusted input.
Each snapshot assigns display tokens dynamically and remaps previous window
assignments before dropping obsolete layouts.

## Stress and memory tests

Run these separately from the repository root. The runner rebuilds the
experiment each time. To repeat a test on the same binary, replace
`experiments/blood/run` with `experiments/blood/.build/compare`.

```sh
experiments/blood/run --stress
experiments/blood/run --stress 42 143 12
experiments/blood/run --soak 2000
```

`--stress` streams 25,000 events per seed for four seed/window-limit pairs
(42/12, 1/4, 100/24 and 999/48). It varies window membership, display
availability, missing facts, visibility, focus, layouts, frame refusals,
delivery numbers, timers and command order. Each input compares Swift
results and effects to both Blood storage paths and checks the incremental
state using the event replay assertions above. The generator bounds window
IDs and does not retain the input history.

For a single trace, supply an unsigned seed, positive input count and
window limit from 1 to 256. The runner prints the seed and limit before
replay. Use the failing event number as the count to replay a prefix.
The second example reproduces the sequence that exposed redundant
animation cancellations after topology loss. The default parity suite
also includes a three-event regression for this case.

`--soak` runs Swift, independent Blood and checked mode in separate processes.
Each keeps one shell model alive through ten warmup cycles and then the
requested number of measured cycles (500 by default). Each cycle replays
the same 803 mixed and display inputs. Workers must agree on the effect
checksum, including warmup. Checked mode also verifies every update and
fails on fallback. A checksum alone cannot establish state parity.

The runner samples process resident memory with Mach task info and bytes
in use across malloc zones after each cycle. It reports start, midpoint,
end and maximum sampled RSS in KiB. Measurements include the runtime,
allocator and test inputs. The maximum excludes peaks within a cycle.
Memory changes are reported for inspection without a fixed threshold.

A local 2,000-cycle run on Apple M5 processed 1,606,000 measured inputs
per backend. All three checksums matched and checked mode stayed active.
Values are KiB at start, midpoint and end.

| Mode | Resident memory | Heap in use |
| --- | ---: | ---: |
| Swift | 8032 / 8320 / 8320 | 709 / 964 / 964 |
| Blood | 8448 / 8944 / 8944 | 677 / 1155 / 1155 |
| Checked | 8720 / 9104 / 9104 | 828 / 1179 / 1179 |

Both measures levelled off on this bounded workload. This cannot rule out
leaks with other workloads, continuously changing rules or live macOS callbacks.

## Native state ownership

The event suite, both Blood daemon modes and the Blood replay workers use
`NativeMachine.swift` and `store.blood`. Blood owns a single allocation
with the following sections.

- Layout slots, settings, visibility, focus and postorder trees
- Dwindle attempts and their original trees, bounds, padding, gaps and minima
- Window assignments, rule decisions, placement history, manual overrides,
  learned minima, moves and missing facts
- Timer flags, active Space history, reconcile stage, outstanding placements,
  retry state, pending focus and ordered follow-ups

Assignments and decisions can refer to different windows during placement.
Presence bits distinguish absent records from zero values. A follow-up can
refer to a removed display, so its name stays interned until the work drains.

Swift retains an opaque handle and section lengths. Copies share a snapshot
until either copy changes. Only a uniquely referenced handle can be mutated
in place. A shared handle takes the full copy path. ARC releases the last
reference through `swm_drop`. The private ABI requires live handles, serialized
access and exclusive ownership for mutation. Forged, stale or double-freed
handles are unsafe. Allocation failure stops the experiment.

The runner reports how often each update path runs.

- **Direct** uses `swm_increment` for focus, frame changes, timer firings,
  active Space changes and reconcile requests. Blood applies the event to
  the existing records and returns ordered effects in one call. A pending
  visible reflow can be appended once without growing the follow-up array.
- **Layout** reuses the native window records. Swift reads assignments,
  minima and the edited window's decision for layout commands. It still
  receives the window buffer on load. On commit Blood rewrites the layout
  sections in place if their lengths match. Resizing copies the window
  table within Blood.
- **Full** rebuilds the snapshot for reconciliation, rule changes, manual
  overrides, asynchronous placement and delivery replies, and shared state.
  Window assignments are matched against the display grid in a batch per
  reconciliation pass via `swm_assign_slots`.

`swm_status` reads the event state directly. `swm_owner` scans native window
records for a layout slot. Other queries still reconstruct temporary Swift
dictionaries via `swm_load`. The adapter retains the typed topology, pending
platform snapshot, rule table, Space overrides and token names between events.

The standalone suite checks both full and incremental results against Swift.
It checks malformed counts, an empty snapshot, missing windows, incompatible
reuse and a valid read after rejected updates. The staged tests also exercise
copying, updating and releasing snapshots independently.

## Experimental daemon backends

From the repository root with Python 3 available, run these separately.
They share the same staging directory.

```sh
experiments/blood/daemon test
experiments/blood/daemon bench
experiments/blood/daemon build
```

The script builds Blood as a static library. It refreshes copies of Sources
and Tests in `experiments/blood/.build/daemon`, adds the bridge and patches
the staged Tiling entry point and invariant checks. Staging fails if a hook
no longer matches exactly once. The normal SwiftPM build is unchanged.

The staged binary reads `SWM_EXPERIMENTAL_BACKEND` when Tiling starts.

- `swift` (default, including unknown values) uses the production TilingModel.
- `blood` now runs independently. It creates no TilingModel. The Swift adapter
  reads Blood timer flags and Space history, decodes layout trees and window
  assignments, handles query filtering and calls Blood for frame plans.
  Swift owns temporary working buffers and platform services.
  An unsupported rule update returns ignored and preserves existing rules.
  There is no live Swift state for fallback.
- `checked` gives the previous phase's checked behaviour. Swift provides
  queries and timers. The shell executes one set of effects, using Blood's
  output only when results and effects match under the ordering rule above.
  A mismatch, unsupported rule or runtime registration failure logs to stderr
  and switches that instance to Swift for the current and subsequent inputs.

Both Blood modes run in process. A trap or ABI assertion can terminate the
daemon. Independent mode also requires successful runtime registration.
To try a mode on a real desktop, first ensure no other swm daemon is running.
This uses the normal socket, requires the usual permissions and can move windows.

```sh
SWM_EXPERIMENTAL_BACKEND=checked experiments/blood/.build/daemon/.build/release/swm start
```

`daemon test` runs the staged suite in a separate process for each mode.
Checked shell updates must never fall back during the suite. A dedicated
verifier test deliberately triggers fallback. The standalone `run` also
compares shell queries after 803 inputs across both benchmark traces,
including active Space history, scheduled timers, frame plans, window status,
focus cycling, floating swap candidates and master selection.

## Replay and delivery measurements

Each release replay worker runs one backend and trace in a fresh process.
After warmup it reports the median of seven batches of ten replays, starting
with a new model each time. Timing includes effect consumption and excludes
trace construction and OS calls. The parity suite checks state and effects
before timing. The checksum summarizes effect counts and frame payloads.
Peak RSS includes the whole worker, runtime and fixtures. Small differences
can vary between runs.

Sample on Apple M5, macOS 27.2.1, Swift 6.4.4 and Blood 0.0.19. Each cell
gives milliseconds per trace and peak MiB, taking the median of three
independent runs of `experiments/blood/.build/compare --events` after building.

| Trace | Swift | Blood full | Blood incremental | Checked |
| --- | ---: | ---: | ---: | ---: |
| Mixed (602 inputs) | 3.081 / 7.5 | 3.532 / 8.0 | 2.835 / 7.9 | 6.273 / 8.3 |
| Screens (201 inputs) | 1.703 / 7.2 | 1.338 / 7.5 | 0.966 / 7.4 | 2.805 / 7.9 |

`full` disables incremental storage in the same binary. Both Blood workers
use batched topology and register the runtime once per worker. The daemon
registers it on each input and each Blood plan query. Checked mode uses
incremental storage and runs the Swift reference alongside it.

Mixed replay used 121 direct updates, 337 layout commits and 144 full
commits. Screens used 80 direct, 80 layout and 41 full. The phase 8 sample
before batching and incremental updates took 3.867 ms and 1.641 ms for
Blood respectively. Use the same-run full worker to isolate the storage
change from the topology change.

`daemon bench` measures release builds from Tiling.send through asynchronous
frame delivery until the reconciler is idle. Four fake windows cycle through
Dwindle, Master and Monocle with animations and the 100 ms settlement delay
disabled. After 30 warmup changes, it reports the median of seven batches
of 30 changes. Outside the timer it verifies each frame against the active
plan and compares the complete sequence to the Swift run. Scheduling and
yielding are included. This test uses FakePlatform and a fake application,
so it excludes IPC, Accessibility and WindowServer latency.

On the same machine all three runs delivered the same 960 frames including
warmup. Median time per change was 30.10 µs for Swift, 33.65 µs for independent
Blood and 39.38 µs for checked delivery. The short batches are sensitive
to scheduling noise. With the default settlement delay in an earlier run,
Swift and checked delivery both took about 104 ms per change.

## Live macOS frame delivery

Run `experiments/blood/daemon live` separately from the other staged
commands. This opt-in benchmark requires a logged-in graphical macOS
session and Accessibility access for the test process. It checks existing
permission without requesting it. The normal test suite does not run it.

The script compiles a separate AppKit accessory helper and runs the staged
release test once per backend. Each test launches its own helper with four
nearly transparent, nonactivating utility panels that ignore mouse events.
The test selects only AX windows belonging to that child PID and checks
their subroles and titles. The normal swm daemon ignores accessory panels
with this subrole. The helper is terminated on test exit and has a 90-second
lifetime limit. No daemon is started or stopped and no IPC commands are sent.

The staged build exposes the existing AnimationAXHandles type to the test.
Tiling sends Dwindle, Master and Monocle changes through the production
reconciler, application lane, AX reads and AX writes. The test supplies
synthetic tiling eligibility and Space membership for the panels, using
a region of up to 800 × 600 points on the primary screen. It excludes
discovery, IPC, user configuration, animation interpolation and unrelated
applications. On-screen presentation time is outside the measurement.

For each settlement delay the test discards six warmup changes and measures
30 more from command dispatch until the reconciler is idle. It yields while
waiting at zero delay and polls at 1 ms with the normal 100 ms delay.
Outside timing it reads back all four AX frames, validates them against the
active layout plan and compares the entire sequence to the Swift run.
A checked fallback or frame mismatch fails the test.

On the same M5 Mac, three runs of the release test verified 2,592 AX
frames including warmups. Each column shows the median of three per-run
statistics in milliseconds per layout change. The runner prints nanoseconds.

| Backend | Zero delay median | Zero delay p95 | 100 ms delay median | 100 ms delay p95 |
| --- | ---: | ---: | ---: | ---: |
| Swift | 1.576 | 6.168 | 105.191 | 109.825 |
| Blood | 1.622 | 6.185 | 105.673 | 106.966 |
| Checked | 1.605 | 6.541 | 105.701 | 111.192 |

Swift and Blood traded places between runs at zero delay. With normal
settlement, the difference between their medians was under 0.5 ms.
These results show no consistent delivery advantage for Blood. The small
sample, fixed backend order and single helper app limit generalization.

## Boundary

Swift owns the transfer buffers. Blood's header describes each slice as a
pointer and a count. Input and output buffers are disjoint. The harness enters
and leaves the Blood runtime on one thread. Only the opaque store handle
survives across calls.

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

## Layout timing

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
