# `parktest` Reference

A window manager that hides windows at the edge of a display can leave a strip of them visible. `parktest` tests another place: a parking display, which exists only in software. It hides windows there for 20 seconds, returns them and reports whether everything is as before. It is a test program, not a tool for daily use.

> [!WARNING]
> **This is experimental software without support or warranty.** Your Mac may become unstable or crash. `parktest` has been tested on one Mac only.

## Installation

`parktest` is not part of the `gather-windows` package. Build both tools as described under [Install](../README.md#install). They must be in the same folder.

All commands that move windows of other applications need the same [permission](../INSTALL.md#permissions) as `gather-windows`. `plan` and `test-windows` work without it.

## Usage

```sh
parktest plan
parktest test-windows [--hold MINUTES] [--put-back]
parktest apps --apps "NAME,NAME" [--hold MINUTES] [--put-back]
parktest apps --all [--hold MINUTES] [--put-back]
parktest restore
```

Example:

```sh
parktest test-windows
```

```text
Adding the parking display. The screens may blink.
Hiding 4 windows for 20 seconds. Press Ctrl-C to stop.
4 windows were hidden and returned. The displays are as before. MSG: 2101
```

Each result has a number, which is explained in [Message Codes](message-codes.md#parktest).

## Commands

| Command | Description |
| --- | --- |
| `plan` | Show your displays and where the parking display would go. Nothing is changed |
| `test-windows` | Try the parking display without touching your applications: open a small test window on each display, hide them for 20 seconds, return them and close them. Run this first |
| `apps --apps "Notes,Finder"` | Hide the front window of each named application. Use the name in its menu bar or its bundle ID |
| `apps --all` | Hide all ordinary windows in view, except those of your terminal application |
| `restore` | Return windows that `apps` left hidden, for example because it was killed |
| `fights-back`, `reopens` | Test a window that moves itself back, or an application that is quit and reopened while hidden |
| `settings` | List all [settings](settings.md#parking-parktest) |
| `log` | Show the [log](parktest-logs.md) of the last run, with all measurements |

`fights-back` and `reopens` need test applications. Run `make apps` in the source folder, then start `.build/release/parktest` there.

Tests and `restore` do not start while OmniSpaceWM or OmniWM is running.

## Options

| Option | Description |
| --- | --- |
| `--hold MINUTES` | Keep the windows hidden for 1 to 60 minutes instead of 20 seconds, or until you press Ctrl-C |
| `--put-back` | Move a display back if macOS moves it because of the parking display. Without this option, the test stops before it hides a window |
| `--help`, `-h` | Display all commands and options |

If you use the mouse or keyboard while the parking display is added or removed, a display is not moved back, because you may have moved it yourself.

## Effects on Your Windows and Displays

- **Other windows can move.** When the parking display is added or removed, macOS can move windows of other applications, also from another Space. `parktest` returns only the windows that it hid or was about to hide. It reports others that it saw move with `ERR: 2076`, and you have to put them back by hand.
- **A display change ends the test.** If you connect, disconnect or rearrange a display, or macOS removes the parking display during sleep, the windows return and the test ends.
- **Many tests in a short time may crash macOS.** With another program, macOS 27.0.1 crashed after many virtual displays were created within minutes.

To stop a test, press Ctrl-C once. The windows return before the command ends.

## Restoring Windows

If `parktest apps` is killed or crashes, its windows do not return to their places. In tests, macOS then moved them onto the physical displays. To return them to their places:

```sh
parktest restore
```

If you quit an application first, the saved positions of its windows are lost. If you restart the Mac, all of them are.

| Problem | Solution |
| --- | --- |
| The application does not respond | Wait until it responds, then run the command again |
| The window is minimized, hidden or on another Space | Show it or switch to that Space, then run the command again |
| Another version of `parktest` saved the positions | Run the command with that version |
| The Mac has restarted, or the saved positions are damaged | Put the windows back by hand |
| A window is still out of reach | Run [`gather-windows`](gather-windows.md), which moves it to the main display |

No new test starts while positions are saved. To discard them, delete `~/Library/Application Support/omnispacewm/ospark/parktest-positions.json`.

Run `parktest restore` before you update or remove `parktest`, because another version may not be able to use the saved positions.

## Exit Codes

| Code | Test | `parktest restore` |
| --- | --- | --- |
| `0` | The test finished, and all windows and displays are as before | All windows are back, or there was nothing to restore |
| `1` | A window or display changed, even if it was put back | A window is not back or was closed, a display is not where it was, or an older file with positions is left |
| `2` | The test did not start or ended early, for example with Ctrl-C | Nothing was moved, for example because the saved positions cannot be used |

## Troubleshooting

| Problem | Solution |
| --- | --- |
| `Window positions of an earlier test are still saved.` | Run `parktest restore` |
| `macOS rearranged the displays.` | Correct any display that the output names in System Settings, then use `--put-back` |
| `One application did not answer (Notes).` | Wait until it responds. From macOS 27.3, also check that it is [set to **Always**](../INSTALL.md#permissions) |

For other problems, [open an issue on GitHub](https://github.com/tgoeke/OmniSpaceWM/issues) with your macOS version, the command and its output. Issues are public.

## Privacy

Logs and saved positions contain application and display names, but no window titles. No data leaves your Mac.
