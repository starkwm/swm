"""Assemble a disposable SwiftPM package with a checked event backend."""
from pathlib import Path
import shutil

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
for stem in ("Backend", "Bridge", "BridgeLayouts", "BridgeRules", "Events",
             "EventCommands", "EventSnapshots", "EventPlans"):
    source = (here / f"{stem}.swift").read_text()
    (core / f"{stem}.swift").write_text("import CTiler\n" + source)

shell = stage / "Sources/SwmLib/Runtime/Tiling/Tiling.swift"
source = "import Foundation\n" + shell.read_text()
for anchor, replacement in [
    ("private(set) var model: TilingModel", """private(set) var model: TilingModel
  private(set) var backend: CheckedBackend"""),
    ("model = TilingModel(activeSpaceID: platform.spaces.activeSpaceID())", """let active = platform.spaces.activeSpaceID()
    model = TilingModel(activeSpaceID: active)
    backend = CheckedBackend(activeSpaceID: active,
      enabled: ProcessInfo.processInfo.environment["SWM_EXPERIMENTAL_BACKEND"] == "blood")"""),
    ("let update = model.update(input)", """let reference = model.update(input)
    let update = backend.update(input, reference: reference)
    #if CHECK_BLOOD
    precondition(backend.accepted > 0 && !backend.fellBack, "Blood must handle every test input")
    #endif"""),
]:
    if source.count(anchor) != 1:
        raise SystemExit(f"Tiling.swift changed, review the experiment hook for {anchor}")
    source = source.replace(anchor, replacement)
shell.write_text(source)

shutil.copy2(here / "integration/BackendTests.swift", stage / "Tests/SwmCoreTests")
shutil.copy2(here / "integration/DeliveryBenchmark.swift", stage / "Tests/SwmLibTests")
