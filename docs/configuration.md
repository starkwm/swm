# Configuration

[Documentation index](index.md)

## Configuration file

At startup, the daemon executes `~/.config/swm/swmrc` if it exists. Use `--config <path>` to select another file; an explicitly selected file must exist. `swm` makes the file owner-executable when needed and stops if it exits unsuccessfully.

The daemon runs the file at startup as its own child process, so macOS checks its privacy permissions against the same app as the daemon. The file and every program it starts can use swm's Accessibility access, and read and control the windows of any app just as swm can. `swm reload` runs the file from the `swm reload` process instead, with the permissions of whatever ran that command. See [reload the configuration](cli.md#reload-the-configuration) for what a reload replaces and restores. Keep the file writable only by your user.

The file can be any executable script. A shell script is the simplest option:

```sh
#!/bin/sh

swm config layout dwindle
swm config focus-follows-mouse autofocus
swm config animation-duration 0.18
swm config gap 8
swm config padding 8
```

## Global defaults

Config commands change settings in the running daemon. Without `--space`, layout, master-ratio, master-placement, split-ratio, preserve-split, padding, and gap update every current Space and the defaults for future Spaces:

```sh
swm config layout <float|master|monocle|dwindle>
swm config focus-follows-mouse <off|autofocus|autoraise>
swm config master-ratio <ratio>
swm config master-placement <left|right|top|bottom|next|prev>
swm config split-ratio <ratio>
swm config preserve-split <on|off>
swm config animation-duration <seconds>
swm config animation-easing <linear|ease-out-quad|ease-out-cubic|ease-out-circ|ease-in-out-quad>
swm config gap <points>
swm config padding [<points>] [--top <points>] [--bottom <points>] [--left <points>] [--right <points>]
```

Built-in defaults are floating layout, focus-follows-mouse off, `0.5` master ratio, master on the left, `0.5` split ratio, split preservation off, animation disabled, and zero padding and gaps. Master and split ratios must be between `0.1` and `0.9`. Negative padding or gap values are clamped to zero.

For `master-ratio`, `split-ratio`, `gap`, and `padding`, a plain number sets a value and a signed number adjusts it. This also applies to [Space settings](spaces.md#configure-a-space). `swm config gap +2` adds 2 to the global gap and applies the result to every Space, replacing any Space's own gap.

`swm config padding 8` sets all sides to 8. Side flags take precedence over the positional value, in either argument order. For example, `swm config padding 8 --top +2` adds 2 to the current global top padding and sets the other sides to 8.

With side flags alone, omitted sides keep their padding. Changed sides apply to every Space, replacing its padding on those sides.

Run a config command without a value to print the current global value, in the form the command accepts:

```sh
swm config gap        # 8
swm config padding    # --top 8 --bottom 8 --left 8 --right 8
```

## Select a Space

The seven shared settings above accept `--space current` or `--space <positive-index>`.
The index comes from `swm query spaces`. A selected Space changes independently of
other Spaces and future defaults. Omitting a value queries the selected scope:

```sh
swm config gap --space current 8
swm config gap --space 2 +2
swm config gap --space current
swm config padding --space 2 --top +4
```

Signed adjustments and `master-placement next` or `prev` use the selected Space's
current value. Without `--space`, they use the global value and apply the result
to all Spaces. Padding keeps per-side overrides and leaves omitted sides unchanged.
Animation duration, animation easing, and focus-follows-mouse are global only and
reject `--space`.

## Window animation

Window animation is disabled by default. Run
`swm config animation-duration 0.18` to animate swaps, automatic layout reflows, and `move`, `resize`, and `grid` commands,
or set it to `0` to finish active animations and return to instant movement.
The duration is always an absolute value from 0 through 1 second. macOS Reduce Motion overrides this setting.
Repeated relative moves and resizes accumulate against the pending destination.
Display transfers remain instant. With animation enabled, geometry commands return
once the movement is queued.

Use `swm config animation-easing ease-out-circ` for a circular ease-out curve like
yabai's default. Available curves are `linear`, `ease-out-quad` (the default),
`ease-out-cubic`, `ease-out-circ`, and `ease-in-out-quad`. Changes apply to newly
started or retargeted animations; active animations retain their curve.

Each active display schedules animation updates at up to 60 Hz. Without a display,
swm uses a 60 Hz timer. Each update calculates the window's position and size for the
next display frame.

Animation reads and writes use Accessibility, one call at a time per app.
A slow app does not block animation updates in other apps. New pending frames replace
older ones, and swm checks the final position and size even after display updates stop.

Add the commands to `swmrc` to apply them at startup. Animation smoothness depends on
the app. Moving a window to another display cancels its animation.

When you drag or resize a window, swm stops sending animation updates to it until you
release the mouse, then recalculates the layout. A drag counts once the window starts
to move or change size, so clicking, or dragging inside a window to select text, leaves
the animation running. Geometry commands return an error during a drag. Placement rules
wait until you release the mouse.

An Accessibility call already in progress can finish after swm cancels an animation.
swm discards queued updates and ignores results from the cancelled animation.
Synchronous geometry commands wait for calls in progress to finish before moving or
resizing the window.

Use [window rules](rules.md) to keep selected applications floating or place their windows.

See [space commands](spaces.md) for per-space settings and [keyboard shortcuts](keyboard-shortcuts.md) for hotkey bindings.
