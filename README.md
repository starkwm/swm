<p align="center">
    <img src="docs/swm-banner.png" alt="swm" width="600">
</p>

# swm

Tiling window manager for macOS.

`swm` is a command-line window manager with optional automatic tiling. One `swm` process runs as a daemon and tracks applications, displays, spaces, and windows. Other invocations send commands to that daemon.

It is inspired by [yabai](https://github.com/asmvik/yabai) and replaces the JavaScript configuration used by its predecessor, [Stark](https://github.com/starkwm/stark), with a small shell-based command interface.

## Requirements

- macOS 26 or later
- Apple silicon for Homebrew installs
- Swift 6.4 or later when building from source
- Accessibility permission for `swm`

`swm` uses private macOS frameworks. A macOS update may change behaviour that it relies on.

## Quick start

```sh
brew tap starkwm/formulae
brew install starkwm/formulae/swm
brew services start swm
```

Grant Accessibility permission when prompted. On macOS 27.3 and later, there is no prompt: add the `swm` binary in System Settings > Privacy & Security > System & App Protection Override, as described in [getting started](docs/getting-started.md#grant-accessibility-permission).

`swm` starts with a floating layout. Create `~/.config/swm/swmrc` to enable tiling and apply settings at startup. See [getting started](docs/getting-started.md) for source builds, or the [configuration guide](docs/configuration.md) for an example startup script.

## Documentation

Read the docs on [stark.software/swm](https://stark.software/swm/) or browse the [documentation index](docs/index.md).

Guides:

- [Getting started](docs/getting-started.md): requirements, installation, and source builds.
- [Configuration](docs/configuration.md): startup scripts, global defaults, and window animation.
- [Command line](docs/cli.md): daemon startup, command syntax, help, and shell completions.
- [Keyboard shortcuts](docs/keyboard-shortcuts.md): invoke `swm` commands from a hotkey daemon.
- [Testing](docs/testing.md): run focused suites and benchmark the edit-build-test cycle.

Command reference:

- [Query state](docs/query.md): inspect displays, spaces, and windows as JSON.
- [Manage windows](docs/windows.md): focus, minimise, move, resize, and control tiling.
- [Configure spaces](docs/spaces.md): activation, layouts, padding, gaps, and display behaviour.
- [Manage displays](docs/displays.md): focus displays by index, order, recency, or direction.
- [Window rules](docs/rules.md): keep windows floating or place them on a display.

## License

BSD 3-Clause. See [LICENSE](LICENSE).
