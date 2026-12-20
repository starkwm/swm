# swm

macOS window manager (Swift 6, macOS 26+). One `swm` process runs as a daemon; other invocations send commands to it over IPC.

## Layout

- `Sources/Swm`: CLI executable (swift-argument-parser commands).
- `Sources/SwmCore`: pure tiling state and logic (`TilingModel`, layouts, geometry, rules). Imports only Foundation and CoreGraphics; `make lint` enforces this.
- `Sources/SwmLib`: daemon shell. `Platform` wraps macOS (Accessibility, SkyLight, AppKit) behind `WindowPlatform` and `SpacePlatform`; `Runtime` holds the `Tiling` shell, lifecycle handlers and `Events`; plus `Configuration`, `IPC` and `Support`. Links the private SkyLight framework.
- `Sources/CSkyLight`: C declarations of the private SkyLight functions that `SwmLib` calls.
- `Sources/CHIServices`: C declarations of the private Accessibility and Swift-unavailable Process Manager functions that `SwmLib` calls.
- `Tests/SwmCoreTests`, `Tests/SwmLibTests`, `Tests/SwmTests`: Swift Testing suites. Shell tests use `FakePlatform` from `Tests/SwmLibTests/Support`.
- `docs/`: user documentation. Update it when command behavior or syntax changes.

## Commands

- `make build`
- `make test` (filter with `make test TEST_ARGS='--filter SwmLibTests.TilingTests'`)
- `make format` / `make lint` (swift-format, 2-space indent)

Run `make lint` and the full `make test` before committing. Tests must not require a running daemon or Accessibility permission.

## Conventions

- Commit messages are plain imperative sentences, not conventional commits.
- To bump the version, edit the string in `Sources/Swm/Version.swift` (e.g. `v0.0.33`).
