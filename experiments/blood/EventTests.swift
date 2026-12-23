import CoreGraphics

struct Trace {
  var swift = TilingModel()
  var native = NativeMachine()
  var full = NativeMachine(incremental: false)
  var steps = 0

  mutating func run(_ events: [TilingInput]) {
    for input in events {
      steps += 1
      let expected = swift.update(input)
      let actual = native.update(input)
      let baseline = full.update(input)
      let blood = native.read()
      let label = "event \(steps) \(input)"
      requireParity(
        ordered(actual) == ordered(expected), "\(label)\nBlood \(actual)\nSwift \(expected)")
      requireParity(ordered(baseline) == ordered(expected), label + " full snapshot")
      let s = blood.state
      requireParity(
        s.timer == flag(swift.scheduledTimers.contains(.reconcile))
          && s.polling == flag(swift.scheduledTimers.contains(.membershipPoll)), label + " timers")
      requireParity(
        s.current == swift.activeSpace.current ?? 0 && s.last == swift.activeSpace.last ?? 0,
        label + " space")
      requireParity(
        s.countdown == swift.factRetry.countdown && s.interval == swift.factRetry.interval,
        label + " backoff")
      requireParity(swift.pendingReconcile?.followUps ?? [] == blood.follow, label + " followups")
      switch swift.pendingReconcile?.stage {
      case nil: requireParity(s.stage == 0, label + " idle")
      case .awaitingSnapshot: requireParity(s.stage == 1, label + " waiting")
      case .placing(_, let snapshot, let count):
        requireParity(
          s.stage == 2 && s.remaining == count && snapshot == blood.waiting, label + " placing")
      case .awaitingRefresh: requireParity(s.stage == 3, label + " refresh")
      }
      requireParity(
        swift.topology == blood.topology && swift.movingWindowIDs == blood.moving
          && swift.unavailableFactWindowIDs == blood.unavailable, label + " topology")
      requireParity(
        swift.defaults.settings == blood.defaults && swift.spaceSettings.snapshot() == blood.space
          && swift.rules == blood.table.rules, label + " settings")
      requireParity(
        swift.minimumSizes == blood.minima && swift.nextDwindleAttemptNumber == s.next_attempt
          && swift.dwindleAttempts.keys.sorted() == blood.attempts.keys.sorted(),
        label + " attempts")
      for (k, a) in swift.dwindleAttempts {
        let b = blood.attempts[k]!
        requireParity(
          a.number == b.number && flag(a.isPending) == b.pending && flag(a.needsRefit) == b.refit
            && flag(a.verified) == b.verified && a.context == blood.contexts[k], label + " delivery"
        )
      }
      requireParity(
        swift.layouts.keys.sorted() == blood.layouts.keys.sorted()
          && (swift.pendingFocusedWindowID ?? 0) == blood.pending, label + " layouts")
      for (k, l) in blood.layouts {
        let ref = swift.layouts[k]!
        let tree = l.nodes.isEmpty ? nil : decodeTree(l.nodes, l.nodes.count - 1)
        let omitted = Set(
          blood.rows.filter { blood.key($0.layout) == k && $0.omitted != 0 }.map(\.id))
        requireParity(
          tree == ref.tree && ref.settings == l.settings && omitted == ref.omittedWindowIDs
            && (ref.focusedWindowID ?? 0) == l.focus, label + " tree \(k)")
      }
      for row in blood.rows {
        let record = swift.windows[row.id]
        requireParity(
          record?.disposition == dispositions[Int(row.kind)]
            && record?.fixedSizeLayoutID == blood.key(row.fixed), label + " disposition")
      }
      for (id, record) in swift.windows {
        requireParity(
          record.manualFloating == blood.manual[id]
            && record.layoutID == blood.key(blood.prior[id] ?? 0),
          label + " record")
        if let d = blood.decisions[id] {
          requireParity(
            record.ruleActions?.manage == (d.manage == 0 ? nil : (d.manage == 1))
              && record.ruleActions?.placement == blood.table.decode(d.desired), label + " actions")
          requireParity(
            record.floatingOverride == (d.floating != 0)
              && (record.appliedPlacement ?? .init()) == blood.table.decode(d.applied)
              && record.ruleMoved == (d.moved != 0), label + " rules")
        }
      }
    }
  }
}

func checkEvents() throws -> Int {
  let k = keys[0]
  let windows = [window(1), window(2), window(3)]
  func snapshot(_ ws: [TilingWindowSnapshot]) -> TilingInput {
    let t = world(ws, screens: ["A"], shared: true)
    return .snapshot(
      .init(
        windows: ws, topology: t,
        placementContext: .init(spaceIDs: [10, 11, 12], displayIDs: ["A"])))
  }
  let snap = snapshot(windows)
  let request = TilingInput.command(.reconcile(reflow: true))
  let reflow = TilingInput.command(.reflow(spaceID: nil))
  let missing = TilingInput.snapshot(.init(windows: [], topology: nil))
  var t = Trace()
  t.run([
    .activeSpaceChanged(10), .activeSpaceUnavailable, .activeSpaceUnavailable,
    .activeSpaceChanged(10), .activeSpaceChanged(11), .activeSpaceUnavailable,
    .activeSpaceChanged(12),
    .windowFocused(2), .windowFrameChanged(1), .windowFrameChanged(2),
    .command(.reconcile(reflow: false)),
    request, request, .timerFired(.reconcile), snap, .command(.setLayout(.master, spaceID: 99)),
    .command(.setLayout(.master, spaceID: 10)), .timerFired(.membershipPoll),
    .command(.cycleMasterPlacement(.next, spaceID: 10)),
    .command(.setMasterPlacement(.right, spaceID: nil)),
    .command(.changeMasterRatio(.relative(0.15), spaceID: 10)), .command(.swapWindowWithMaster(3)),
    .command(.swapWindowWithMaster(99)), .command(.swapWindowInOrder(1, .next)),
    .command(.swapWindow(2, .right)),
    .command(.setGap(10, spaceID: 10)),
    .command(
      .setPadding(
        .init(top: 10, bottom: 30, left: 15, right: 5), sides: [.top, .right], spaceID: nil)),
    .command(.setWindowLayout(.float, 1)), .command(.setWindowLayout(.float, 1)), request, snap,
    .windowFrameChanged(1), .windowFocused(1), .command(.setWindowLayout(.toggle, 1)), snap,
    .command(.setLayout(.monocle, spaceID: 10)), .interactionEnded, snap,
    .command(.cancelAnimations),
    .command(.setLayout(.float, spaceID: 10)), snap,
    .command(
      .swapWindow(
        1, .right,
        floatingFrames: [
          1: CGRect(x: 0, y: 0, width: 100, height: 200),
          2: CGRect(x: 200, y: 0, width: 90, height: 120),
        ])),
    .command(.setLayout(.master, spaceID: nil)), .command(.setLayout(.float, spaceID: nil)), snap,
    request, missing, .membershipRead([:]), snap,
  ])
  let base = TilingModel().defaults.settings
  let restore = TilingInput.command(.restoreLayoutSettings(defaults: base, byLayoutID: [:]))
  let spacing = TilingInput.command(
    .restoreSpaceSettings(.init(defaults: .defaults, bySpaceID: [:])))
  t.run([
    spacing, spacing, .command(.setLayout(.dwindle, spaceID: 10)),
    .command(.setSplitDirectionPreservation(true, spaceID: 10)),
    .command(.toggleDwindleSplit(1)), .command(.swapDwindleSplit(2)),
    .command(.changeDwindleSplitRatio(.absolute(0.3), 1)),
    .command(.changeDwindleSplitRatio(.relative(2), 3)),
    .command(.changeSplitRatio(.relative(-0.2), spaceID: nil)), restore, restore,
  ])
  var total = t.steps
  var d = Trace()
  let target = CGRect(x: 0, y: 0, width: 600, height: 800)
  func refusal(_ id: UInt32, _ width: CGFloat) -> TilingInput {
    .frameRefused(id, target: target, actual: CGRect(x: 0, y: 0, width: width, height: 800))
  }
  func delivered(_ number: Int, _ ok: Bool) -> TilingInput {
    .dwindleFramesDelivered(k, attempt: number, results: [1: ok, 2: true])
  }
  d.run([
    .command(.setLayout(.dwindle, spaceID: nil)), snap, reflow, reflow, refusal(1, 601),
    refusal(1, 650), refusal(1, 640), refusal(2, 610), delivered(99, true), delivered(0, false),
    .timerFired(.reconcile), snap, delivered(0, true), delivered(1, true), .windowFrameChanged(1),
    .timerFired(.reconcile), snap, delivered(2, false), reflow, .interactionEnded, snap,
    .command(.setGap(2000, spaceID: 10)), reflow, .command(.setGap(-1, spaceID: 10)),
    .command(.cancelAnimations), delivered(5, false), refusal(1, 700), request,
    snapshot([window(2)]), missing,
  ])
  total += d.steps
  var poll = Trace()
  let membership: [UInt32: Set<UInt64>] = [1: [10], 2: [10]]
  poll.run([request, snapshot([window(1, missing: true), window(2, missing: true)])])
  for _ in 0..<36 { poll.run([.membershipRead(membership)]) }
  poll.run([
    .factsRead(stillUnavailable: [1, 2], checked: [1, 2]),
    .factsRead(stillUnavailable: [], checked: [2, 1]),
    snap, .membershipRead([2: [11], 1: [10]]), snap, .spaceMoveFinished(2), snap,
  ])
  total += poll.steps
  let grid = WindowGrid(argument: "2:1:1:0:1:1")!
  let placement = WindowRulePlacement(grid: grid)
  let rule = try WindowRule.parse(arguments: ["grid=2:1:1:0:1:1", "title!=Ignore"])
  for reply: WindowRulePlacementResult in [.applied, .failed, .deferred] {
    var r = Trace()
    let pair = snapshot([window(2, title: "A"), window(1, title: "B")])
    r.run([
      .command(.setRules([rule])), pair, pair, request, .placementFinished(placement, 2, reply),
      .placementFinished(placement, 1, .deferred), pair,
      .windowTitleChanged(1, .init(app: "Editor", title: "Ignore", bundleID: nil)),
      .timerFired(.reconcile), missing,
    ])
    total += r.steps
  }
  var move = Trace()
  let rules = try [["display=1", "app=Other"], ["space=2", "title=Move"]].map {
    try WindowRule.parse(arguments: $0)
  }
  move.run([
    .command(.setRules(rules)), snapshot([window(1, title: "Move")]), .spaceMoveFinished(1), snap,
  ])
  var interrupted = Trace()
  let one = snapshot([window(1, title: "A")])
  interrupted.run([
    .command(.setRules([rule])), one, missing,
    .command(.reconcile(reflow: false)), one, .placementFinished(placement, 1, .failed),
    snapshot([window(2, title: "B")]), .command(.setWindowLayout(.tile, 99)),
  ])
  // Seed 42, step 143: after losing topology a closed non-resizable
  // window has neither a previous membership nor a layout to cancel.
  var closed = Trace()
  closed.run([snapshot([window(1), window(2, resizable: false)]), missing, snapshot([window(1)])])
  total += closed.steps
  var replay = Trace()
  replay.run(mixedEvents())
  var changes = Trace()
  changes.run(displayChanges())
  for trace in [replay, changes] {
    let direct = trace.native.increments
    let layouts = trace.native.layoutUpdates
    requireParity(direct > 0 && layouts > 0, "incremental paths unused")
    print(
      "Storage for \(trace.steps) events: \(direct) direct, \(layouts) layout, \(trace.steps-direct-layouts) full"
    )
  }
  return total + move.steps + interrupted.steps + replay.steps + changes.steps
}

// Keep both displays live while membership, visibility and focus change.
// The generator is fixed so a failure can be replayed by step number.
func mixedEvents() -> [TilingInput] {
  var seed: UInt64 = 42
  func pick(_ n: Int) -> Int {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1
    return Int((seed >> 32) % UInt64(n))
  }
  func refresh() -> TilingInput {
    let list = (1...6).compactMap { index -> TilingWindowSnapshot? in
      if pick(12) == 0 { return nil }
      return window(
        UInt32(index), pick(3) == 0 ? "B" : "A", minimized: pick(6) == 0, missing: pick(9) == 0)
    }
    return .snapshot(.init(windows: list, topology: world(list)))
  }
  var events: [TilingInput] = [.command(.setLayout(.dwindle, spaceID: nil)), refresh()]
  for _ in 0..<600 {
    let id = UInt32(pick(6) + 1)
    let space: UInt64 = pick(2) == 0 ? 10 : 11
    let event: TilingInput
    switch pick(20) {
    case 0: event = .command(.setLayout(modes[pick(3)], spaceID: space))
    case 1: event = .command(.changeSplitRatio(.relative(0.05), spaceID: space))
    case 2: event = .command(.setSplitDirectionPreservation(pick(2) == 0, spaceID: space))
    case 3: event = .command(.toggleDwindleSplit(id))
    case 4: event = .command(.swapDwindleSplit(id))
    case 5: event = .command(.changeDwindleSplitRatio(.relative(-0.1), id))
    case 6: event = .command(.swapWindow(id, directions[pick(4)]))
    case 7: event = .command(.setWindowLayout(.toggle, id))
    case 8: event = .command(.swapWindowInOrder(id, .prev))
    case 9: event = .command(.setGap(pick(12), spaceID: nil))
    case 10: event = .command(.reflow(spaceID: nil))
    case 11: event = .windowFocused(id)
    case 12: event = .windowFrameChanged(id)
    case 13: event = .timerFired(.reconcile)
    case 14: event = .command(.setMasterPlacement(edges[pick(4)], spaceID: space))
    case 15: event = .command(.reconcile(reflow: true))
    default: event = refresh()
    }
    events.append(event)
  }
  return events
}

// Exercise the same interface used by the staged daemon, including per-call
// runtime registration, after the standalone ABI tests leave the runtime.
func checkShellQueries() -> Int {
  var count = 0
  for trace in [mixedEvents(), displayChanges()] {
    var swift = ShellBackend(activeSpaceID: nil, mode: nil)
    var blood = ShellBackend(activeSpaceID: nil, mode: "blood")
    requireParity(swift.usesSwiftModel && !blood.usesSwiftModel, "backend selection")
    for input in trace {
      count += 1
      let label = "shell step \(count) \(input)"
      requireParity(ordered(swift.update(input)) == ordered(blood.update(input)), label)
      requireParity(
        swift.scheduledTimers == blood.scheduledTimers && swift.activeSpace == blood.activeSpace
          && swift.spaceSettings == blood.spaceSettings && swift.defaults == blood.defaults
          && swift.rules == blood.rules, label + " settings")
      requireParity(
        swift.windowLayouts == blood.windowLayouts && swift.layouts == blood.layouts
          && swift.attemptIDs.sorted() == blood.attemptIDs.sorted(), label + " assignments")
      for k in swift.layouts.keys.sorted() {
        var reference = swift
        requireParity(reference.layoutPlan(for: k) == blood.layoutPlan(for: k), label + " plan")
        requireParity(
          swift.layoutState(for: k.spaceID) == blood.layoutState(for: k.spaceID), label + " layout")
        for direction in [CycleDirection.next, .prev] {
          requireParity(
            swift.cycledWindowID(from: nil, in: direction, fallbackSpaceID: k.spaceID)
              == blood.cycledWindowID(from: nil, in: direction, fallbackSpaceID: k.spaceID),
            label + " fallback")
        }
      }
      for id in swift.windowLayouts.keys {
        requireParity(
          swift.tilingStatus(for: id) == blood.tilingStatus(for: id)
            && swift.isWindowTiled(id) == blood.isWindowTiled(id)
            && swift.masterWindowID(inLayoutContaining: id)
              == blood.masterWindowID(inLayoutContaining: id)
            && swift.floatingSwapCandidates(for: id) == blood.floatingSwapCandidates(for: id),
          label + " window \(id)")
        for direction in [CycleDirection.next, .prev] {
          requireParity(
            swift.cycledWindowID(from: id, in: direction, fallbackSpaceID: nil)
              == blood.cycledWindowID(from: id, in: direction, fallbackSpaceID: nil),
            label + " cycle \(id)")
        }
      }
    }
  }
  return count
}

// Invalid lengths must be rejected before any output is written.
func checkStore() {
  var header = tiler_Ledger()
  var layout = tiler_SavedLayout()
  layout.fields.count = 1
  requireParity(swm_save(0, &header, 1, &layout, 1, nil, 0, nil, 0, nil, 0) == 0, "missing tree")
  layout.fields.count = 0
  layout.spacing.count = 1
  requireParity(swm_save(0, &header, 1, &layout, 1, nil, 0, nil, 0, nil, 0) == 0, "missing context")
  let handle = swm_save(0, &header, 1, nil, 0, nil, 0, nil, 0, nil, 0)
  requireParity(handle != 0, "empty store")
  defer { requireParity(swm_drop(handle) == 1, "drop store") }
  var signal = tiler_Event(kind: Signal.activate.rawValue, arg: 0, space: 99)
  var work = [UInt32](repeating: 0, count: 6)
  requireParity(swm_increment(handle, &signal, 1, &work, 5) == -1, "undersized work list")
  signal.kind = Signal.snapshot.rawValue
  requireParity(swm_increment(handle, &signal, 1, &work, 6) == -1, "unsupported fast path")
  var status = tiler_LoopState()
  requireParity(
    swm_status(handle, &status, 1) == 1 && status.current == 0, "failed update mutated state")
  layout.spacing.count = 0
  requireParity(
    swm_save(handle, &header, 1, &layout, 1, nil, 0, nil, 0, nil, 0) == 0, "incompatible reuse")
  header.pending = 42
  requireParity(
    swm_load(handle, &header, 1, &layout, 1, nil, 0, nil, 0, nil, 0) == -1 && header.pending == 42,
    "wrong output size")
  requireParity(
    swm_load(handle, &header, 1, nil, 0, nil, 0, nil, 0, nil, 0) == 1 && header.pending == 0,
    "read after rejection")
  requireParity(swm_owner(handle, 42) == 1, "absent window")
}
