import ArgumentParser
import SwmCore
import Testing

@testable import Swm
@testable import SwmLib

@Suite("WindowGridCommand")
struct WindowGridCommandTests {
  @Test("parseAsRoot: translates cells and window selection to IPC")
  func parseAsRootTranslatesCellsAndWindowSelectionToIPC() throws {
    let cases: [([String], WindowSelection, String)] = [
      (["2", "1", "0", "0", "1", "1"], .focused, "2:1:0:0:1:1"),
      (["3", "2", "1", "0", "2", "2"], .focused, "3:2:1:0:2:2"),
      (["--window", "recent", "2", "1", "1", "0", "1", "1"], .recent, "2:1:1:0:1:1"),
      (["2", "1", "--window=42", "1", "0", "1", "1"], .id(42), "2:1:1:0:1:1"),
      (["2", "1", "0", "0", "1", "1", "--window", "42"], .id(42), "2:1:0:0:1:1"),
      (["3", "2", "-1", "99", "0", "-2"], .focused, "3:2:-1:99:0:-2"),
      (["3", "2", "-1", "--window", "recent", "-2", "99", "99"], .recent, "3:2:-1:-2:99:99"),
      (["--window=recent", "--", "3", "2", "-1", "-2", "1", "1"], .recent, "3:2:-1:-2:1:1"),
    ]
    for (values, selection, gridSpec) in cases {
      let command = try #require(
        Arguments.parseAsRoot(Arguments.resolve(["window", "grid"] + values)) as? WindowCommand.Grid
      )
      let grid = try #require(WindowGrid(argument: gridSpec))
      #expect(command.ipcCommand == .window(.grid(selection, grid)))
    }
  }

  @Test("parseAsRoot: rejects non-integers and missing or extra cells")
  func parseAsRootRejectsNonIntegersAndMissingOrExtraCells() {
    let valid = ["2", "1", "0", "0", "1", "1"]
    var cases = (0..<6).map { Array(valid.prefix($0)) }
    cases += [
      valid + ["1"], valid + ["--unknown"], valid + ["--window"],
    ]
    for index in valid.indices {
      for invalid in ["cell", "1.5", "999999999999999999999999999999"] {
        var values = valid
        values[index] = invalid
        cases.append(values)
      }
    }
    for values in cases {
      #expect(throws: (any Error).self) {
        try Arguments.parseAsRoot(Arguments.resolve(["window", "grid"] + values))
      }
    }
  }

  @Test("parseAsRoot: rejects nonpositive row and column counts before IPC")
  func parseAsRootRejectsNonpositiveRowAndColumnCountsBeforeIPC() {
    for counts in [["0", "1"], ["2", "0"], ["-2", "1"], ["2", "-1"]] {
      #expect(throws: (any Error).self) {
        try Arguments.parseAsRoot(
          Arguments.resolve(["window", "grid"] + counts + ["0", "0", "1", "1"])
        )
      }
    }
  }

  @Test("helpMessage: lists grid arguments and examples")
  func helpMessageListsGridArgumentsAndExamples() {
    let help = WindowCommand.Grid.helpMessage()
    #expect(help.contains("<columns> <rows> <x> <y> <width> <height>"))
    #expect(help.contains("swm window grid 2 1 0 0 1 1"))
    #expect(help.contains("--window"))
  }
}
