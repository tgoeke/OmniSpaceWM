# `gather-windows` Reference

`gather-windows` moves windows that no display shows any more, for example after you disconnected a display, back to the main display. To install it, see the [Installation Guide](../INSTALL.md).

## Usage

```sh
gather-windows [--all] [--dry-run] [--force]
gather-windows --version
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

## Exit Codes

| Code | Description |
| --- | --- |
| `0` | No windows are lost, or all of them were moved |
| `1` | A window is lost or could not be moved completely into view, a display changed, or some windows could not be checked |
| `2` | The command could not run, for example because of an unknown option, a missing permission or a running window manager |

## Permissions

Your terminal application needs permission to control other applications. When you run `gather-windows` for the first time, macOS asks for it. See [Permissions](../INSTALL.md#permissions) in the Installation Guide.

Windows of applications that you have not allowed are not moved. The command lists the applications that you need to add.

## Which Windows Are Moved

A window is lost if less than 100x100 points of it are visible on your displays, including extended displays such as Sidecar or AirPlay. For a window that is narrower or shorter than that, its full width or height must be visible. Areas behind the menu bar and the Dock do not count as visible.

The following windows are not moved:

| Window | Behavior |
| --- | --- |
| Minimized, fullscreen or hidden | Skipped and counted |
| Dialogs and panels | Reported if they are lost |
| On a Space that is not visible | Not checked. Switch to that Space and run the command again |
| Transparent, or smaller than 40x20 points | Ignored |

## Window Placement

- **Size:** windows keep their size, unless they are larger than the main display. Some applications, such as terminals, round the size by a few points.
- **Position:** windows are offset from each other so that the title bars stay visible, as long as there is enough room.
- **Order:** windows are not brought to the front, so a moved window can be behind another one.

## While the Command Is Running

A run usually takes a few seconds. Changes that you make during this time have the following effect:

| Change | Effect |
| --- | --- |
| You move a window | It stays where you put it |
| You resize a window | Its size may be changed again |
| You minimize or hide a window | It may be skipped |
| You open an application | Its windows are not checked. Run the command again |
| You connect, disconnect or rearrange a display | The command stops moving windows. Run it again |

## Troubleshooting

"Application" here means the one that the lost window belongs to, such as Notes.

| Problem | Solution |
| --- | --- |
| The application does not respond | Wait until it responds, then run the command again. If it stays frozen, force it to quit and reopen it |
| Not all windows were moved in time | Run the command again. To allow more time, see [Settings](settings.md#which-limits-must-i-change-together) |
| The application moves its window away again | Quit and reopen the application |
| `ERR: 1011` | The application does not report this window to other programs, so it cannot be moved. Quit and reopen the application |
| `ERR: 1012` | The window may be a dialog that is attached to another window. Move the other window first. If the dialog does not follow, quit and reopen the application |
| A lost window is not found | Choose **Window > Center** in the menu bar of the application. If that does not help, quit and reopen the application |

## Limitations

`gather-windows` relies on what macOS and each application report about their windows. If this information is wrong or missing, a lost window may not be found.

Some applications keep a window out of view on purpose. `gather-windows` cannot detect this and may move such a window.

## Related Pages

- [Settings](settings.md#rescue-gather-windows): time limits and defaults
- [Log Files](parktest-logs.md): what each run records
- [Message Codes](message-codes.md): all messages with their solutions
