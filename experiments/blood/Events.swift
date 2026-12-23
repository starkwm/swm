import CoreGraphics

// Event tags and work items cross the ABI as integers. The typed Swift
// payloads stay alive here until Blood requests their corresponding work.
enum Signal: UInt32 {
  case request, schedule, reconcileTimer, pollTimer, syncPoll, membership, unchanged, recovered
  case activate, invalidate, snapshot, placements, reply, reconciled, rules, interaction, cancel,
    moved, focus, frame, title, overrideWindow
}

private enum Work: UInt32 {
  case end, schedule, cancel, snapshot, visible, specific, membership, poll, stop
  case changed, facts, recovered, suspend, begin, finish, reconciled, follow, retry, cancelAll,
    moved, pending, focused, invalidate, float, tile
}

struct EventMachine {
  var unsupported = false
  var state = tiler_LoopState()
  var layouts = [TilingLayoutID: Layout]()
  var defaults = TilingLayoutSettings(
    selection: .float, masterRatio: 0.5, masterPlacement: .left, splitRatio: 0.5,
    preserveSplitDirections: false)
  var space = SpaceSettingsSnapshot(defaults: .defaults, bySpaceID: [:])
  var topology: SpaceTopology?
  var table = RuleTable()
  var decisions = [UInt32: tiler_Decision]()
  var prior = [UInt32: UInt32]()
  var rows = [tiler_Assignment]()
  var manual = [UInt32: Bool]()
  var moving = Set<UInt32>()
  var unavailable = Set<UInt32>()
  var pending: UInt32 = 0
  var attempts = [TilingLayoutID: tiler_Attempt]()
  var contexts = [TilingLayoutID: DwindleContext]()
  var minima = [UInt32: CGSize]()
  var waiting: TilingSnapshot?
  var follow = [ReconcileFollowUp]()
  var previousFloating = Set<UInt32>()
  var output = TilingUpdate()

  init() {
    state.interval = 1
    state.countdown = 1
  }

  var keys = [TilingLayoutID]()
  func key(_ slot: UInt32) -> TilingLayoutID? { slot == 0 ? nil : keys[Int(slot) - 1] }

  // Visibility changes only when a snapshot is committed or suspended.
  var visible = [TilingLayoutID]()

  mutating func emit(_ effect: TilingEffect) { output.effects.append(effect) }

  mutating func send(
    _ signal: Signal, _ arg: UInt32 = 0, spaceID: UInt64 = 0, ids: Set<UInt32> = [],
    snapshot: TilingSnapshot? = nil, windowID: UInt32 = 0, specific: ReconcileFollowUp? = nil
  ) {
    var input = tiler_Event(kind: signal.rawValue, arg: arg, space: spaceID)
    var work = [UInt32](repeating: 0, count: 5)
    let status = swm_event(&state, 1, &input, 1, &work, 5)
    if status == 2 {
      output.result = .ignored
      return
    }
    requireParity(status == 1, "event ABI \(signal)")
    for tag in work {
      switch Work(rawValue: tag)! {
      case .end: return
      case .schedule: emit(.schedule(.reconcile, after: .zero))
      case .cancel: emit(.cancel(.reconcile))
      case .snapshot: emit(.readSnapshot(ruleTargets: .init(rawValue: Int(state.targets))))
      case .visible, .specific:
        let item: ReconcileFollowUp =
          tag == Work.visible.rawValue ? .reflowVisibleSpaces : specific!
        if !follow.contains(item) { follow.append(item) }
      case .membership: emit(.readMembership)
      case .poll: emit(.schedule(.membershipPoll, after: .milliseconds(250)))
      case .stop: emit(.cancel(.membershipPoll))
      case .changed:
        for id in ids.sorted() { emit(.logWindow("window space membership changed", id)) }
      case .facts: emit(.readFacts(unavailable))
      case .recovered:
        for id in ids.sorted() {
          emit(.log("window accessibility facts available id: \(id)", level: .debug))
        }
      case .suspend:
        topology = nil
        visible.removeAll()
        waiting = nil
        follow.removeAll()
        for id in decisions.keys { decisions[id]?.moved = 0 }
        cancelAll()
      case .begin:
        waiting = snapshot
        let count = begin(snapshot!)
        send(.placements, count)
      case .finish:
        finish(snapshot ?? waiting!)
        waiting = nil
      case .reconciled: emit(.reconciled(liveWindowIDs: Set(prior.keys)))
      case .follow:
        for item in follow {
          switch item {
          case .reflowVisibleSpaces: reflow(visible)
          case .reflowLayouts(let id, let origin):
            reflow(Set([origin, key(prior[id] ?? 0)].compactMap { $0 }).sorted())
          }
        }
        follow.removeAll()
      case .retry: retry(Array(layouts.keys))
      case .cancelAll: cancelAll()
      case .moved: moving.remove(arg)
      case .pending: pending = windowID
      case .focused: layouts[key(prior[windowID]!)!]?.focus = windowID
      case .invalidate:
        if let k = key(prior[windowID] ?? 0) { attempt(k, 4) }
      case .float, .tile:
        emit(.cancelAnimations([windowID]))
        let k = key(prior[windowID]!)!
        manual[windowID] = tag == Work.float.rawValue
        if manual[windowID] == true && layouts[k]?.focus == windowID { layouts[k]?.focus = 0 }
      }
    }
  }

  mutating func complete(
    _ p: WindowRulePlacement, _ id: UInt32, _ result: WindowRulePlacementResult
  ) {
    var d = decisions[id] ?? tiler_Decision()
    var placement = table.encodePlacement(p)
    requireParity(
      swm_complete(&d, 1, &placement, 1, flag(result == .deferred)) == 1, "placement ABI")
    decisions[id] = d
  }

  mutating func update(_ input: TilingInput) -> TilingUpdate {
    output = TilingUpdate()
    switch input {
    case .command(let command): perform(command)
    case .snapshot(let s):
      send(.snapshot, flag(s.topology != nil), spaceID: s.topology?.activeSpaceID ?? 0, snapshot: s)
    case .placementFinished(let p, let id, let result):
      complete(p, id, result)
      send(.reply, flag(result != .deferred))
    case .dwindleFramesDelivered(let k, let number, let results):
      attempt(k, 1, number: number, success: results.values.allSatisfy { $0 })
    case .frameRefused(let id, let target, let actual):
      attempt(key(prior[id] ?? 0), 2, id: id, target: target, actual: actual)
    case .interactionEnded: send(.interaction)
    case .windowFocused(let id):
      pending = 0
      send(
        .focus, decisions[id]?.floating == 1 ? 2 : flag(key(prior[id] ?? 0) != nil), windowID: id)
    case .windowFrameChanged(let id):
      send(.frame, decisions[id]?.floating ?? 0, windowID: id)
    case .windowTitleChanged(let id, let identity):
      if table.rules.contains(where: { $0.filtersTitle }) {
        var w = TilingWindowSnapshot(
          id: id, displayID: nil, subrole: nil, isMinimized: false, isMovable: false,
          isResizable: false, title: identity.title)
        w.app = identity.app
        w.bundleID = identity.bundleID
        let d = resolve(w, facts: tiler_Facts(), slots: [], spaces: [], targets: [])
        let changed =
          decisions[id]?.manage != d.manage
          || decisions[id].map({ table.decode($0.desired) }) != table.decode(d.desired)
        send(.title, 1 + 2 * flag(changed))
      }
    case .spaceMoveFinished(let id): send(.moved, id)
    case .timerFired(let timer): send(timer == .reconcile ? .reconcileTimer : .pollTimer)
    case .membershipRead(let membership):
      let old = topology?.spaceIDsByWindowID ?? [:]
      let delta = Set(old.keys).union(membership.keys).filter { old[$0] != membership[$0] }
      if topology == nil || !delta.isEmpty {
        send(.membership, ids: delta)
      } else {
        send(.unchanged, flag(!unavailable.isEmpty))
      }
    case .factsRead(let missing, let checked):
      let recovered = checked.subtracting(missing)
      send(.recovered, flag(!recovered.isEmpty), ids: recovered)
    case .activeSpaceChanged(let id): send(.activate, spaceID: id)
    case .activeSpaceUnavailable: send(.invalidate)
    }
    send(
      .syncPoll,
      flag(
        defaults.selection != .float || layouts.values.contains { $0.settings.selection != .float })
    )
    return output
  }

  mutating func cancelAll() {
    emit(.cancelAllAnimations)
    attempts.removeAll()
    contexts.removeAll()
  }

  mutating func retry(_ ids: [TilingLayoutID]) {
    for k in ids {
      contexts[k] = nil
      attempts[k] = nil
      emit(.cancelAnimations(Set(layouts[k]?.nodes.map(\.id).filter { $0 != 0 } ?? [])))
    }
  }
}
