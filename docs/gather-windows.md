# `gather-windows` Reference

`gather-windows` moves windows that no display shows any more, for example after you disconnected a display, back to the main display. To install it, see the [Installation Guide](../INSTALL.md).

## Usage

```sh
gather-windows [--all] [--dry-run] [--force]
gather-windows --version
gather-windows --help
```

Example:

```sh
gather-windows --dry-run
```

```text
Would move 3 windows to the main display:
  Notes: 1
  Safari: 2
[Skipped: 2 minimized, 0 fullscreen, 1 hidden]
MSG: 1103
```

Each message has a number, which is explained in [Message Codes](message-codes.md).

## Options

| Option | Description |
| --- | --- |
| None | Move only the lost windows to the main display |
| `--all` | Move all windows to the main display. With many windows, some may end up behind others |
| `--dry-run` | List what would be moved, without moving anything |
| `--force` | Run while OmniSpaceWM or OmniWM is running. The window manager may move the windows again |
| `--version` | Display the version |
| `--help`, `-h` | Display the usage |

## Exit Codes

| Code | Description |
| --- | --- |
| `0` | No windows are lost, or all of them were moved. `--dry-run --all` can still list windows on other displays |
| `1` | A lost window was found with `--dry-run`, a window could not be moved completely into view or may still be invisible, a display changed, or some windows could not be checked |
| `2` | The command could not run, for example because of an unknown option or a missing permission, or because a window manager is running or Mission Control is open |

A problem with the settings file or the log does not change the exit code.

## Permissions

Your terminal application needs permission to control other applications. If your terminal application has no permission yet, running `gather-windows` opens the correct list in System Settings. See [Permissions](../INSTALL.md#permissions) in the Installation Guide.

Windows of applications that you have not allowed are not moved. If macOS shows that one of them has a window to move, the command names the application.

## Which Windows Are Moved

A window is lost if none of your displays shows at least 100x100 points of it. Extended displays such as Sidecar or AirPlay count too. For a window that is narrower or shorter than that, its full width or height must be visible. Areas behind the menu bar and the Dock do not count as visible. If the positions from macOS and the application differ by up to 10 points, it is enough that one of them is within reach. The same applies to the width and the height. If a width or height differs by more, the one from the application counts.

A window can also be invisible although macOS lists it within reach. Then macOS and the application can report different positions for it. A window on a visible Space is treated as lost if the two are more than 10 points apart, and still the same half a second later. The command names its application:

```text
Would move one window to the main display:
  Notes: 1
MSG: 1103
One application window (Notes) may be invisible. MSG: 1105
```

After the move, both positions are compared again. If they still differ, the message ends with `ERR: 1021`. Click the application in the Dock, then choose **Window > Center** in the menu bar. For several windows, repeat this for each one that you cannot see. If that does not help, or the application has no **Window > Center** or no Dock icon, [quit it and open it again](message-codes.md#before-you-quit-an-application).

While Mission Control, App Exposé or Show Desktop is open, macOS reports other positions for the windows in view. If one of them is open when you run the command, it moves nothing and ends with `ERR: 1022`. If you open one later, see [While the Command Is Running](#while-the-command-is-running).

If at least three windows of several applications, and more than half of all that can be compared, seem to have a wrong position at once, that is probably another view of macOS. They are then named, but not moved for that reason, and there is also a message with `ERR: 1015`. If you cannot see one of them, click its application in the Dock, then choose **Window > Center** in the menu bar.

The following windows are not moved:

| Window | Behavior |
| --- | --- |
| Minimized or hidden | Skipped and counted |
| Fullscreen | Skipped and counted. If one is lost, or only one of its two positions is out of reach, the command ends with `ERR: 1015` |
| Out of reach only with the size that macOS reports, if its application reports another one | Not moved without `--all`. The command ends with `ERR: 1015` |
| Dialogs and panels | Reported if they are lost, or if their two positions differ |
| Of an application that you open during the run | If an ordinary one may be lost, the command ends with `ERR: 1015`. Run it again |
| Partly behind the Dock or under the menu bar, and opened or shown only during the run | If it is lost, or the application does not say in time what it is, the command ends with `ERR: 1015`. Run it again |
| On a Space that is not visible | Not checked. Switch to that Space and run the command again |

## Window Placement

- **Size:** windows keep their size, unless they are larger than the main display. Some applications, such as terminals, round the size by a few points.
- **Position:** windows are offset from each other so that the title bars stay visible, as long as there is enough room.
- **Order:** windows are not brought to the front, so a moved window can be behind another one.

## While the Command Is Running

A run usually takes a few seconds, and up to about 40 if an application with many windows is slow. Changes that you make during this time have the following effect:

| Change | Effect |
| --- | --- |
| You move a window | It normally stays where you put it |
| You resize a window | Its size may be changed again |
| You minimize or hide a window | It may be skipped |
| You open an application | Its windows are not moved. If one may be lost, the command ends with `ERR: 1015`. Run it again |
| You open Mission Control, App Exposé or Show Desktop | No further window is moved until you close it, unless macOS is too slow to report it. If a window could then not be checked, moved or corrected in time, the command ends with `ERR: 1022` or `ERR: 1015`. Run it again |
| You connect, disconnect or rearrange a display | The command stops moving windows, and names only those that it has already moved or tried to move. Run it again |

## Troubleshooting

"Application" here means the one that the lost window belongs to, such as Notes.

| Problem | Solution |
| --- | --- |
| The application does not respond | Wait until it responds, then run the command again. If it stays frozen, [force it to quit and reopen it](message-codes.md#before-you-quit-an-application). Work that is not saved is lost |
| Not all windows were moved in time | Run the command again. If the application is slow every time, raise `rescue.extraTime` in the [settings](settings.md#which-limits-must-i-change-together). If there is also a message with `ERR: 1009`, raise `rescue.request` too |
| The application moves its window away again | [Quit and reopen the application](message-codes.md#before-you-quit-an-application) |
| A lost window is not found | Click the application in the Dock, then choose **Window > Center** in the menu bar. If that does not help, [quit and reopen the application](message-codes.md#before-you-quit-an-application) |

## Limitations

`gather-windows` relies on what macOS and each application report about their windows. If this information is wrong or missing, a lost window may not be found.

A window that goes out of reach after the last look is not found by that run. The same applies to a dialog, a panel or an always-on-top window that is opened during the run, and to any window that is opened during the run if only its application reports that it is out of reach. Run the command again.

An invisible window with two different positions was seen once. Moving such a window has been tested only with simulated windows, so it is not known whether that makes a real one visible again. The comparison of the two positions has not been tested with Stage Manager.

Some applications keep a window out of view on purpose. `gather-windows` cannot detect this and may move such a window. A panel that is mostly past the edge of a display, such as a small floating video that you pushed there, is not moved, but every run reports it with `ERR: 1013`.

A display that is connected but dark counts as visible. A lost dialog, or a lost window that its application does not report, is not named if it is transparent or smaller than 40x20 points. Neither is one partly behind the Dock or under the menu bar that was there when the run started, or that belongs to an application that you open during the run, because many applications keep a helper window there.

These cases are known in version 0.1.6, and corrections are planned for the next version. All are rare or uncommon.

A lost window can be missed without a message if:

- it is partly under the menu bar, and its application gives no window number and reports another height than macOS. Running the command again does not help
- it opens during the run, and its size and position are those of a menu bar or of the toolbar of a fullscreen window
- it opens behind the Dock during the run, after macOS took more than a second to list the windows
- it was moved, and then appears and leaves again within a fraction of a second
- it opens behind the Dock with an application that you open during the run, and the application gives no window numbers and has a helper window of the same size on another Space
- its application has a fullscreen window and gives no window numbers, or is too slow to give them in time, and macOS reports the lost window or panel where the toolbar of that fullscreen window would be hidden

Other cases:

- A lost window that comes back by itself within about a second of its first move can be moved again, to the main display.
- `ERR: 1011` can advise you to quit and reopen an application although running the command again is enough. This happens if a window opens out of reach in the first seconds of the run.
- `ERR: 1001` can leave out an application that you show while the command starts.
- If a display drops out for a moment while macOS does not respond, the command may not notice it.
- `ERR: 1013`, `ERR: 1015` or `ERR: 1021` can appear because of the toolbar of a fullscreen window, although nothing is lost. This happens if its application and macOS report places or sizes of the toolbar, or of the fullscreen window, that differ by a few points. It can also happen if you open the application during the run, while its toolbar appears or disappears.
- `ERR: 1015` can appear although nothing is lost, if you open an application during the run and macOS is slow to respond.
- If you switch to another Space during the run, a window on the Space that you left can still be moved or resized.
- `gather-windows --dry-run --all` can list a window of an application that you hide during the run.
- A window at the limit of reach can be moved without `--all`, if its application gives no window numbers.
- A run takes several seconds longer if an application has thousands of windows without numbers.

## Related Pages

- [Settings](settings.md#rescue-gather-windows): time limits and defaults
- [Log Files](parktest-logs.md): what each run records
- [Message Codes](message-codes.md): all messages with their solutions
