# OmniSpaceRecorder (`osrec`)

When a window disappears or lands on the wrong display, the cause is hard to find once you have fixed it. OmniSpaceRecorder, called `osrec` on the command line, records in the background where the windows of OmniSpaceWM are, so that you can examine the problem later. It never moves a window.

> [!WARNING]
> **This is experimental software without support or warranty.** `osrec` has passed its automated tests, but has not been used with the running app yet.

## System Requirements

- macOS 27 or later
- Xcode, to build `osrec`
- OmniSpaceWM (the original OmniWM is not recorded)

## Installation

1. In OmniSpaceWM, turn on **Settings > Advanced > Enable IPC**. While it is on, any program that runs under your account can control OmniSpaceWM and read window titles.
2. Download the source:

   ```sh
   git clone --branch osrec --single-branch https://github.com/tgoeke/OmniSpaceWM.git osrec
   cd osrec
   ```

3. Build and install `osrec`:

   ```sh
   /usr/bin/swift build -c release &&
     mkdir -p ~/.local/bin &&
     cp "$(/usr/bin/swift build -c release --show-bin-path)/osrec" ~/.local/bin/osrec.new &&
     mv ~/.local/bin/osrec.new ~/.local/bin/osrec &&
     ~/.local/bin/osrec install
   ```

The installation asks macOS to start the recorder now and at each login. It needs no macOS permission. To update it, see [Update](https://github.com/tgoeke/OmniSpaceWM/blob/osrec/README.md#update).

If your terminal application reports `command not found`, use `~/.local/bin/osrec` in the commands below.

## Usage

Check that the recorder works:

```sh
osrec status
```

```text
Recording. MSG: 3103
```

### Record a Layout Problem

When something looks wrong, mark the moment before you fix it:

```sh
osrec mark
```

With the [app group script](app-groups.md) installed, you can press **Control + Option + Shift + W** in OmniSpaceWM instead.

### Show the Problems

```sh
osrec doctor
```

```text
3 layout problems in the last 24 hours: 2 lost windows, 1 on the wrong display. ERR: 3002
```

| Problem | Description |
| --- | --- |
| Hidden window in view | A window that should be hidden is on a display |
| Lost window | A window that should be visible is on no display |
| Missing window | OmniSpaceWM shows a window that macOS does not know |
| Window on the wrong display | Most of a tiled window is on another display than its workspace |
| Display without a workspace | A display shows no workspace |

A problem must last three seconds to count. Nothing is judged while the screen is locked or off, during Mission Control, or just after displays or Spaces change. A window in the wrong place on the right display is not detected. If no problem was found, but only part of the period could be checked, `osrec` says `No layout problems in the time that was checked.`

## Options

| Option | Description |
| --- | --- |
| `mark --source TEXT` | Add a label of up to 64 characters. It is stored in the recording |
| `doctor --hours N` | Check the last `N` hours instead of 24 |
| `doctor --json` | Show all details, such as the time, display and application |

## Exit Codes

| Command | Codes |
| --- | --- |
| `doctor` | `0` no problems found, `1` problems found, `2` not enough data |
| `status` | `0` recording works, `1` it does not, or OmniSpaceWM is not running or does not answer |
| `mark` | `0` marked, even if some data is missing |
| All | `3` wrong usage or another error |

## Troubleshooting

Each message has a number, which is explained in [Message Codes](https://github.com/tgoeke/OmniSpaceWM/blob/osrec/docs/message-codes.md).

| Message | Solution |
| --- | --- |
| `OmniSpaceWM does not answer.` | Turn on **Enable IPC**. If it is on, quit and reopen OmniSpaceWM |
| `The recorder is not installed.` | Run `osrec install` |
| `Not enough data.` | The message gives the reason. It does not mean that there were no problems |

For other problems, [open an issue on GitHub](https://github.com/tgoeke/OmniSpaceWM/issues). Issues are public.

## Uninstalling

```sh
~/.local/bin/osrec uninstall && rm ~/.local/bin/osrec
```

The recordings are kept. To delete them, delete the folder `~/Library/Logs/omnispacewm/osrec`. Turn IPC off if nothing else uses it.

## Privacy

`osrec` records application identifiers, window positions, display and workspace names, and times. It does not record window titles, document names or what you type, except labels that you add with `--source`. At most two files of about 4 MB each are kept on your Mac, and the older one is replaced. No data leaves your Mac.

---

**Related:** [Open a Group of Apps](app-groups.md), [Record a Problem](record-a-problem.md), [Control OmniSpaceWM from Terminal](command-line.md) · [All pages](README.md)
