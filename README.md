# osrec

> [!WARNING]
> **Experimental.** `osrec` has passed its own tests, but has never recorded a running OmniSpaceWM.

`osrec` records where the windows of OmniSpaceWM are, so that a layout problem can be examined after it happened. It never records window titles.
See [DESIGN.md](DESIGN.md) for how it works.

## Requirements

- macOS 27 or later, and stock Xcode Swift 6.2 or later to build.
- [OmniSpaceWM](https://github.com/tgoeke/OmniSpaceWM), an unofficial remix of OmniWM, with **Settings > Advanced > Enable IPC**
  turned on. It is off by default. While it is on, any program running under your account can control OmniSpaceWM and read window titles.
- The original OmniWM is not recorded, even if it is running.
- No macOS privacy permission. If macOS ever asks for one, decline it and report it.

## Install

If you changed the login item `~/Library/LaunchAgents/works.summitcode.omnispacewm.osrec.plist` yourself, first copy it to another
folder. `install` writes it anew, without your changes.

In this folder, run all of this at once. It stops at the first step that fails:

```sh
/usr/bin/swift build -c release &&
  mkdir -p ~/.local/bin &&
  cp "$(/usr/bin/swift build -c release --show-bin-path)/osrec" ~/.local/bin/osrec.new &&
  mv ~/.local/bin/osrec.new ~/.local/bin/osrec &&
  ~/.local/bin/osrec install
```

Check it. If `OSREC_LOG_DIR` is set, `unset` it first:

```sh
~/.local/bin/osrec status
```

It prints `Recording. MSG: 3103` if recording works, and otherwise what is wrong. That is no reason to roll back.
[Message Codes](docs/message-codes.md) explains the numbers.

`install` writes the login item and asks macOS to start the recorder, now and at each login. The agent runs the
executable from where it was then, so use the copy in `~/.local/bin`, not the build folder. It refuses to replace a login item that does not run `osrec`.

### If you used the recorder under its old name

`install` and `run` refuse while the old recorder is installed or running, and say what to do.

1. Keep the old program: only it can read the old recordings, which stay where they are. Run the command that `install` shows,
   then `install` again.
2. If our `init.luau` is already installed, change the program name in its `RECORDER_COMMAND` line to `osrec`. Otherwise the
   shortcut still runs the old recorder.

To go back, run `~/.local/bin/osrec uninstall`, then the old program with `install`, and undo step 2.

### Update

1. Keep the old program. This never replaces a file:

   ```sh
   cp -n ~/.local/bin/osrec ~/.local/bin/osrec.old; cmp ~/.local/bin/osrec ~/.local/bin/osrec.old
   ```

   If it prints anything, there is no good copy. Another version may have that name already: use a new name in place of `osrec.old`,
   and go on only when nothing is printed.
2. In the `osrec` folder that you cloned, run `git pull --ff-only`. If it reports an error, stop.
3. Do what [Install](#install) says again. If the build or the copying fails, the old program is
   still in place. Only if `osrec install` fails, [roll back](#roll-back). Copying to a new name and then moving it avoids
   changing the file that is running.

## Use

| Command | Behavior |
| --- | --- |
| `osrec mark [--source TEXT]` | Run this when something looks wrong. Adds a marker and, if any evidence is available, a snapshot |
| `osrec doctor [--hours N] [--json]` | Counts layout problems, by default for the last 24 hours. `N` can be from 0.05 (three minutes) to 87600. `--json` shows all details |
| `osrec status` | Shows whether recording works, or what to do |
| `osrec run` | Records in the foreground until Ctrl-C. Only one recorder can run at a time |

`mark` works when the recorder or OmniSpaceWM is stopped, and says what evidence is missing. `--source` text is stored in the journal
(up to 64 characters), so do not put anything private in it. Without an answer from OmniSpaceWM, the snapshot holds all ordinary
windows. Windows of the original OmniWM, and of programs without a known bundle ID, are never recorded.

If you start OmniSpaceWM with `OMNIWM_SOCKET`, set the same value for `osrec`. The LaunchAgent ignores that variable, so
recording at login works only without it.

| Exit status | Meaning |
| --- | --- |
| `doctor` | 0 no anomalies in the time that was checked, 1 anomalies, 2 insufficient data |
| `status` | 0 recording works, also with ERR 3039 or 3040. 1 it does not, or OmniSpaceWM is not running (MSG 3101) or did not answer |
| Any command | 3 usage or internal error |

The journal is `~/Library/Logs/omnispacewm/osrec/journal.jsonl`, plus one older file, `journal.1.jsonl`. Each is limited to about 4 MiB.
It holds bundle IDs, window numbers, positions, display names and workspace names (`rawName`), and is readable only by you.
Set `OSREC_LOG_DIR` to use another folder. The LaunchAgent ignores that variable, so `unset` it before you install. `osrec` does
not write into a folder that holds recordings of the old recorder. It also refuses the old recorder's own log folder and
`~/Library/Logs/omnispacewm` itself.

If `doctor --json` notes that lines are in another version of the recording format, another version of the recorder wrote
them. They are skipped and left as they are.

### When OmniSpaceWM IPC is unavailable

`gap` records and `status` use fixed codes, never text from OmniSpaceWM:

| Code | Meaning |
| --- | --- |
| `app_not_running` | OmniSpaceWM is not running |
| `transport_failure` | OmniSpaceWM is running but not answering. Check that IPC is on |
| `protocol_mismatch` | The CLI and the app are different builds. Restart OmniSpaceWM |
| `unauthorized` | OmniSpaceWM rejected the CLI's credentials. Restart OmniSpaceWM |
| `timed_out` | The CLI hung and was stopped |
| `cli_cannot_start` | The `osctl` in the app, or the program in `OSREC_OSCTL`, does not start |
| `invalid_arguments` | This OmniSpaceWM does not accept osrec's queries. This needs a change in osrec |

The recorder retries by itself, waiting 1 to 30 seconds between attempts.

## Roll back

This needs the old program that you kept in step 1 of [Update](#update). If you gave it another name, use that:

```sh
mv ~/.local/bin/osrec.old ~/.local/bin/osrec &&
  ~/.local/bin/osrec install
```

## Remove

```sh
~/.local/bin/osrec uninstall && rm ~/.local/bin/osrec
```

This stops recording and removes the LaunchAgent, then the program. It keeps the journal. If it reports an error, the program stays.

If you no longer need the journal: in Finder, choose **Go > Go to Folder**, enter `~/Library/Logs/omnispacewm`, and move the
folder `osrec` to the Trash. Leave `omnispacewm` itself, because our other tools can use it too.

## Test

```sh
/usr/bin/swift test
```

The tests use a synthetic `osctl`, temporary folders and a scripted `launchctl`. They do not touch OmniSpaceWM, the real journal or the
real LaunchAgents folder. One needs a Git clone, and is skipped without it. Some of them read the real window list to check that this works, and discard the result.

## License

MIT. See `LICENSE`.
