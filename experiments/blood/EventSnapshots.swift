import CoreGraphics

extension EventMachine {
  func settings(_ id: UInt64) -> SpaceSettings { space.bySpaceID[id] ?? space.defaults }

  func slots(_ snap: Snapshot) -> [tiler_Slot] {
    zip(snap.keys, snap.flags()).map { k, bits in
      tiler_Slot(
        space: k.spaceID, display: snap.token(k.displayID), available: bits & 1,
        visible: (bits >> 1) & 1,
        floating: flag((layouts[k]?.settings.selection ?? defaults.selection) == .float))
    }
  }

  func resolve(
    _ w: TilingWindowSnapshot, facts: tiler_Facts, slots: [tiler_Slot],
    spaces: [tiler_Space], targets: [UInt32]
  ) -> tiler_Decision {
    var facts = facts
    var d = decisions[w.id] ?? tiler_Decision()
    let rules = table.encode(w)
    // Do not mark a placement applied until the callback arrives.
    requireParity(
      swm_rules(
        rules, rules.count, &facts, 1, slots, slots.count, spaces, spaces.count,
        targets, targets.count, 1, &d, 1) == 1, "rule ABI")
    return d
  }

  mutating func begin(_ s: TilingSnapshot) -> UInt32 {
    let snap = Snapshot(s.topology!)
    let available = slots(snap)
    let context = s.placementContext
    let spaces = context.spaceIDs.map { id in
      snap.spaces.first(where: { $0.id == id }) ?? tiler_Space()
    }
    let targets = table.targets(in: context.displayIDs).map { index in
      index == 0 ? 0 : snap.token(context.displayIDs[Int(index) - 1])
    }
    previousFloating = Set(decisions.filter { $0.value.floating != 0 }.keys)
    var next = [UInt32: tiler_Decision]()
    var count: UInt32 = 0
    let windows = s.windows.sorted { $0.id < $1.id }
    let records = snap.facts(
      windows, slots: available, previous: prior, moving: moving,
      interacting: context.interactingWindowIDs, manual: manual)
    for (w, facts) in zip(windows, records) {
      let id = w.id
      let d = resolve(w, facts: facts, slots: available, spaces: spaces, targets: targets)
      next[id] = d
      let p = table.decode(d.request)
      if !p.isEmpty { emit(.prepareForSynchronousMutation(id)) }
      if let index = p.space {
        moving.insert(id)
        emit(.moveToSpace(id, index: index))
      } else if let dest = (d.destination == 0 ? nil : snap.keys[Int(d.destination) - 1]) {
        count += 1
        emit(.placeWindow(p, id, destination: dest, settings: settings(dest.spaceID)))
      }
    }
    decisions = next
    return count
  }

  mutating func finish(_ s: TilingSnapshot) {
    let current = s.topology!
    let snap = Snapshot(current, retaining: Array(layouts.keys))
    let slotsByKey = Dictionary(
      uniqueKeysWithValues: snap.keys.enumerated().map { ($1, UInt32($0 + 1)) })
    prior = prior.mapValues { key($0).flatMap { slotsByKey[$0] } ?? 0 }
    keys = snap.keys
    let available = slots(snap)
    let n = keys.count
    let previous = keys.map { flag(layouts[$0] != nil) }
    var sources = Array(repeating: UInt32(0), count: n)
    requireParity(
      swm_layouts(available, n, snap.spaces, snap.spaces.count, previous, n, &sources, n) == 1,
      "layouts ABI")
    let live = s.windows
    let facts = snap.facts(
      live, slots: available, previous: prior, moving: moving, interacting: [], manual: manual)
    let resolved = live.map { decisions[$0.id] ?? tiler_Decision() }
    let count = live.count
    rows = Array(repeating: tiler_Assignment(), count: count)
    requireParity(
      swm_classify(facts, count, resolved, count, sources, n, &rows, count) == 1, "classify ABI")
    animationChanges(current, live)
    topology = current
    visible = zip(keys, available).compactMap { $1.visible != 0 ? $0 : nil }
    space = SpaceSettingsSnapshot(
      defaults: space.defaults,
      bySpaceID: space.bySpaceID.filter { current.spacesByID[$0.key] != nil })
    prior = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.layout) })
    manual = manual.filter { prior[$0.key] != nil }
    minima = minima.filter { prior[$0.key] != nil }
    decisions = decisions.filter { prior[$0.key] != nil }
    for id in decisions.keys { decisions[id]?.moved = 0 }
    var updated = [TilingLayoutID: Layout]()
    for (i, k) in keys.enumerated() where sources[i] != 0 {
      let source = Int(sources[i]) - 1
      let settings = source == n ? defaults : layouts[keys[source]]!.settings
      var layout = layouts[k] ?? Layout(settings: settings)
      layout.fit(rows, slot: UInt32(i + 1), pending: pending)
      updated[k] = layout
    }
    layouts = updated
    if prior[pending] != 0 || decisions[pending]?.floating == 1 { pending = 0 }
    for k in Array(attempts.keys) { attempt(k, 3) }
    let missing = Set(live.filter(\.hasUnavailableFacts).map(\.id))
    let changed = missing != unavailable
    unavailable = missing
    send(.reconciled, flag(changed))
  }

  mutating func animationChanges(_ topology: SpaceTopology, _ live: [TilingWindowSnapshot]) {
    let last = self.topology
    let ids = Array(
      Set(prior.compactMap { $0.value == 0 ? nil : $0.key }).union(live.map(\.id)).union(
        last?.spaceIDsByWindowID.keys.map { $0 } ?? [])
    ).sorted()
    let minimized = Set(live.filter(\.isMinimized).map(\.id))
    let changes = ids.map { id in
      tiler_Change(
        previous: prior[id] ?? 0, floating: flag(previousFloating.contains(id)),
        membership_changed: flag(last?.spaceIDsByWindowID[id] != topology.spaceIDsByWindowID[id]),
        minimized: flag(minimized.contains(id)), moved: decisions[id]?.moved ?? 0)
    }
    let allRows = ids.map { id in rows.first(where: { $0.id == id }) ?? tiler_Assignment() }
    let changed =
      last.map {
        $0.displaysByID != topology.displaysByID
          || $0.visibleSpaceIDByDisplayID != topology.visibleSpaceIDByDisplayID
          || $0.spacesByID != topology.spacesByID
      } ?? false
    var bits = Array(repeating: UInt32(0), count: ids.count)
    let status = swm_animations(
      changes, ids.count, allRows, ids.count, flag(changed), &bits, ids.count)
    requireParity(status == 1 || status == 2, "animations ABI")
    func marked(_ bit: UInt32) -> Set<UInt32> {
      Set(zip(ids, bits).compactMap { id, mask in mask & bit == 0 ? nil : id })
    }
    let cancel: TilingEffect = status == 2 ? .cancelAllAnimations : .cancelAnimations(marked(1))
    emit(cancel)
    emit(.retainAnimatedWindows(marked(2)))
  }
}
