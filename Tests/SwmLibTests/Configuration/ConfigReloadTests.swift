import Foundation
import SwmCore
import Testing

@testable import SwmLib

@MainActor
@Suite("ConfigReload")
struct ConfigReloadTests {
  @Test("commit: swaps staged rules in at once, leaving live ones until then")
  func commitSwapsStagedRulesInAtOnceLeavingLiveOnesUntilThen() async throws {
    let fixture = ReloadFixture()
    try fixture.tiling.addRule(WindowRule.parse(arguments: ["label=old", "manage=off"]))
    let token = try await fixture.begin()

    #expect(await fixture.send(.rule(.clear), token: token).ok)
    #expect(await fixture.send(.rule(.add(["label=new", "manage=off"])), token: token).ok)
    #expect(!(await fixture.send(.rule(.add(["label=new", "manage=on"])), token: token).ok))

    #expect(fixture.tiling.rules.map(\.label) == ["old"])
    #expect(try await fixture.labels(.rule(.list), token: token) == ["new"])
    #expect(try await fixture.labels(.rule(.list)) == ["old"])

    #expect(await fixture.send(.reload(.commit(token: token))).ok)
    #expect(fixture.tiling.rules.map(\.label) == ["new"])
    #expect(fixture.stoppedWatching)
  }

  @Test("commit: an identical rule set does not place matching windows again")
  func commitAnIdenticalRuleSetDoesNotPlaceMatchingWindowsAgain() async throws {
    var placements = 0
    let fixture = ReloadFixture(
      tiling: makeTiling(rulePlacement: { _, _, _ in
        placements += 1
        return .applied
      })
    )
    let rule = ["label=grid", "grid=2:1:1:0:1:1"]
    #expect(await fixture.send(.rule(.add(rule))).ok)
    #expect(placements == 1)

    let token = try await fixture.begin()
    #expect(await fixture.send(.rule(.clear), token: token).ok)
    #expect(await fixture.send(.rule(.add(rule)), token: token).ok)
    #expect(await fixture.send(.reload(.commit(token: token))).ok)
    #expect(placements == 1)

    #expect(await fixture.send(.rule(.clear)).ok)
    #expect(await fixture.send(.rule(.add(rule))).ok)
    #expect(placements == 2)
  }

  @Test("rollback: discards staged changes and accepts a new reload")
  func rollbackDiscardsStagedChangesAndAcceptsANewReload() async throws {
    let fixture = ReloadFixture()
    try fixture.tiling.addRule(WindowRule.parse(arguments: ["label=old", "manage=off"]))
    let token = try await fixture.begin()
    #expect(await fixture.send(.rule(.clear), token: token).ok)
    #expect(!(await fixture.send(.reload(.begin(processID: 42))).ok))
    #expect(!(await fixture.send(.reload(.commit(token: "other"))).ok))

    #expect(await fixture.send(.reload(.rollback(token: token))).ok)
    #expect(fixture.tiling.rules.map(\.label) == ["old"])
    #expect(fixture.stoppedWatching)
    #expect(!(await fixture.send(.reload(.commit(token: token))).ok))
    _ = try await fixture.begin()
  }

  @Test(
    "rollback: restores settings the reload changed, and commit keeps them",
    arguments: [false, true]
  )
  func rollbackRestoresSettingsTheReloadChangedAndCommitKeepsThem(commit: Bool) async throws {
    let tiling = makeTiling(
      windows: [window(id: 1), window(id: 2)],
      memberships: [1: [10], 2: [10]]
    )
    tiling.initialize()
    let fixture = ReloadFixture(tiling: tiling)
    #expect(await fixture.send(.config(.gap(scope: .global, .absolute(4)))).ok)
    tiling.spaces.activeSpaceDidChange(to: 10)
    let before = try await fixture.settings()
    let token = try await fixture.begin()

    let commands: [IPCCommand.Config] = [
      .layout(scope: .global, .dwindle),
      .masterRatio(scope: .global, .absolute(0.6)),
      .masterPlacement(scope: .global, .set(.top)),
      .splitRatio(scope: .global, .absolute(0.7)),
      .preserveSplit(scope: .global, true),
      .gap(scope: .global, .absolute(12)),
      .padding(scope: .global, [PaddingSideChange(side: .top, change: .absolute(8))]),
      .gap(scope: .currentSpace, .absolute(30)),
      .focusFollowsMouse(.autofocus),
    ]
    for command in commands {
      #expect(await fixture.send(.config(command), token: token).ok)
    }
    let updated = [
      "dwindle", "0.6", "top", "0.7", "on", "12",
      "--top 8 --bottom 0 --left 0 --right 0", "30", "autofocus",
    ]
    #expect(try await fixture.settings() == updated)

    #expect(
      await fixture.send(.reload(commit ? .commit(token: token) : .rollback(token: token))).ok
    )
    #expect(try await fixture.settings() == (commit ? updated : before))
    let plan = tiling.layoutPlan(for: layoutID(10))
    if commit {
      #expect(plan?[1] == CGRect(x: 0, y: 8, width: 679, height: 792))
      #expect(plan?[2] == CGRect(x: 709, y: 8, width: 291, height: 792))
    } else {
      #expect(plan == nil)
    }
  }

  @Test("begin: rolls back when the reload process exits before finishing")
  func beginRollsBackWhenTheReloadProcessExitsBeforeFinishing() async throws {
    let fixture = ReloadFixture()
    let token = try await fixture.begin()
    #expect(await fixture.send(.rule(.add(["label=new", "manage=off"])), token: token).ok)

    fixture.exitProcess()
    #expect(fixture.tiling.rules.isEmpty)
    #expect(!(await fixture.send(.reload(.commit(token: token))).ok))
    _ = try await fixture.begin()
  }

  @Test("begin: rejects a process that is not running and non-positive process IDs")
  func beginRejectsAProcessThatIsNotRunningAndNonPositiveProcessIDs() async {
    let fixture = ReloadFixture(runningProcessIDs: [])
    for processID: pid_t in [42, 0, -1] {
      #expect(!(await fixture.send(.reload(.begin(processID: processID))).ok))
    }
  }

  @Test("staging: applies requests with an unknown or closed token live")
  func stagingAppliesRequestsWithAnUnknownOrClosedTokenLive() async throws {
    let fixture = ReloadFixture()
    #expect(await fixture.send(.rule(.add(["label=a", "manage=off"])), token: "unknown").ok)
    let token = try await fixture.begin()
    #expect(await fixture.send(.rule(.add(["label=b", "manage=off"])), token: "unknown").ok)
    #expect(await fixture.send(.reload(.commit(token: token))).ok)
    #expect(await fixture.send(.rule(.add(["label=c", "manage=off"])), token: token).ok)
    #expect(fixture.tiling.rules.map(\.label) == ["c"])
  }

  @Test("watchExit: reports a process exit and rejects a process that is not running")
  func watchExitReportsAProcessExitAndRejectsAProcessThatIsNotRunning() async throws {
    let input = Pipe()
    let process = Foundation.Process()
    process.executableURL = URL(fileURLWithPath: "/bin/cat")
    process.standardInput = input
    process.standardOutput = FileHandle.nullDevice
    try process.run()

    var stop: (() -> Void)?
    let exited = await withCheckedContinuation { continuation in
      stop = ConfigReload.watchExit(of: process.processIdentifier) {
        continuation.resume(returning: true)
      }
      try? input.fileHandleForWriting.close()
    }
    #expect(stop != nil)
    #expect(exited)
    process.waitUntilExit()
    #expect(ConfigReload.watchExit(of: process.processIdentifier) {} == nil)
  }
}

@MainActor
private final class ReloadFixture {
  let tiling: Tiling
  let windows = Windows(workspace: Workspace(), focusedWindowID: nil)
  var stoppedWatching: Bool { process.stopped }

  private let process = WatchedProcess()
  private let dispatcher: IPCCommandDispatcher

  init(
    tiling: Tiling = makeTiling(),
    runningProcessIDs: Set<pid_t> = [42]
  ) {
    self.tiling = tiling
    let spaces = tiling.spaces
    let reload = ConfigReload(
      tiling: tiling,
      spaces: spaces,
      windows: windows,
      watchProcess: { [process] processID, onExit in
        guard runningProcessIDs.contains(processID) else { return nil }
        process.onExit = onExit
        process.stopped = false
        return { process.stopped = true }
      }
    )
    dispatcher = IPCCommandDispatcher(
      windows: windows,
      spaces: spaces,
      displays: Displays(),
      tiling: tiling,
      reload: reload
    )
  }

  func begin() async throws -> String {
    let response = await send(.reload(.begin(processID: 42)))
    try #require(response.ok)
    return response.message
  }

  func exitProcess() {
    process.onExit?()
  }

  func send(_ command: IPCCommand, token: String? = nil) async -> IPCResponse {
    await dispatcher.dispatch(IPCRequest(command: command, transaction: token))
  }

  func settings() async throws -> [String] {
    let queries: [IPCCommand.Config] = [
      .layout(scope: .global, nil), .masterRatio(scope: .global, nil),
      .masterPlacement(scope: .global, nil), .splitRatio(scope: .global, nil),
      .preserveSplit(scope: .global, nil), .gap(scope: .global, nil),
      .padding(scope: .global, []), .gap(scope: .currentSpace, nil), .focusFollowsMouse(nil),
    ]
    var values = [String]()
    for query in queries {
      let response = await send(.config(query))
      try #require(response.ok)
      values.append(response.message)
    }
    return values
  }

  func labels(_ command: IPCCommand, token: String? = nil) async throws -> [String?] {
    let response = await send(command, token: token)
    let entries = try #require(
      JSONSerialization.jsonObject(with: Data(response.message.utf8)) as? [[String: Any]]
    )
    return entries.map {
      ($0["label"] as? String) ?? (($0["rule"] as? [String: String])?["label"])
    }
  }
}

@MainActor
private final class WatchedProcess {
  var onExit: (@MainActor @Sendable () -> Void)?
  var stopped = false
}
