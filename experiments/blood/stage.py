"""Assemble a disposable SwiftPM package with a checked event backend."""
from pathlib import Path
import shutil
import sys

here = Path(__file__).resolve().parent
root = here.parents[1]
stage = here / ".build" / "daemon"
stage.mkdir(exist_ok=True)
for name in ("Package.swift", "Package.resolved"):
    shutil.copy2(root / name, stage / name)
for tree in ("Sources", "Tests"):
    dest = stage / tree
    if dest.exists():
        shutil.rmtree(dest)
    shutil.copytree(root / tree, dest)

core = stage / "Sources/SwmCore/Blood"
core.mkdir()
for stem in ("NativeMachine", "ShellBackend", "Backend", "Bridge", "BridgeLayouts", "BridgeRules", "Events",
             "EventCommands", "EventSnapshots", "EventPlans"):
    source = (here / f"{stem}.swift").read_text()
    (core / f"{stem}.swift").write_text("import CTiler\n" + source)

shell = stage / "Sources/SwmLib/Runtime/Tiling/Tiling.swift"

def patch(path, replacements):
    source = path.read_text()
    for anchor, replacement in replacements:
        if source.count(anchor) != 1:
            raise SystemExit(f"{path.name} changed, review the experiment hook for {anchor}")
        source = source.replace(anchor, replacement)
    path.write_text(source)


patch(shell, [
    ("import SwmCore", "import Foundation\nimport SwmCore"),
    ("private(set) var model: TilingModel", "private(set) var model: ShellBackend"),
    ("model = TilingModel(activeSpaceID: platform.spaces.activeSpaceID())",
     """model = ShellBackend(activeSpaceID: platform.spaces.activeSpaceID(),
      mode: ProcessInfo.processInfo.environment["SWM_EXPERIMENTAL_BACKEND"])"""),
])
patch(shell.with_name("Tiling+Invariants.swift"), [
    ("(windowID, record) in model.windows", "(windowID, assignment) in model.windowLayouts"),
    ("if let layoutID = record.layoutID", "if let layoutID = assignment"),
    ("model.dwindleAttempts.keys", "model.attemptIDs"),
])

shutil.copy2(here / "integration/BackendTests.swift", stage / "Tests/SwmCoreTests")
shutil.copy2(here / "integration/DeliveryBenchmark.swift", stage / "Tests/SwmLibTests")

if sys.argv[1:] == ["live"]:
    patch(stage / "Sources/SwmLib/Platform/Animation/AnimationFrameDelivery.swift", [
        ("private final class AnimationAXHandles", "final class AnimationAXHandles"),
    ])
    shutil.copy2(here / "integration/LiveBenchmark.swift", stage / "Tests/SwmLibTests")
