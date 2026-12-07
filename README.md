# mac-pomodoro

A small timer in the macOS menu bar, next to the notch. It reads `🍅 25:00` while waiting, counts down while you
work, shows `☕` during a break and `⏸` while paused.

Click it for Start / Pause / Resume, Reset, Skip, the work time, the break time and Quit. Pick a listed time or choose
Custom and type 1 to 240 minutes. Times are remembered. Defaults: 25 minutes of work, 5 of break.

When work is over it plays a sound and the break starts by itself. When the break is over it plays a sound and waits for
Start. A new time shows at once on a waiting round; a round already running or paused keeps its length.

The button takes clicks, so an app menu underneath it cannot be reached while it runs.

All commands below are run from this folder. Needs `swiftc`.

## Start

```sh
sh build.sh pomodoro    # once, and again after changing the Swift files
build/pomodoro          # runs in the foreground
```

It does not start at login. Starting it twice puts two buttons on top of each other.

## Stop

Choose Quit in the menu, press Ctrl-C in that terminal, or run `pkill -x pomodoro`. A round in progress is not kept.

## Tests

```sh
sh build.sh core-tests && build/core-tests
```

## Placement

The button sits left of the notch and leaves a gap on its right for my
[context-overlay](https://github.com/freshlasagna/context-overlay) button. Change the `context…` constants in `main.swift` to move it.
