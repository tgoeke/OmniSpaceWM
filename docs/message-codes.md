# Message Codes

`ERR` marks a problem, and `MSG` any other message. The numbers and names inside the messages are examples. The recordings are in `~/Library/Logs/omnispacewm/osrec`. Nothing here deletes them.

| Code | Message | What It Means | What to Do |
| --- | --- | --- | --- |
| 3001 | `Not enough data. OmniSpaceWM was not running.` | `doctor` had nothing to judge. The second sentence gives the reason. [The others](#not-enough-data) are below | Start what was not running, wait a few minutes, then run `osrec doctor` again |
| 3002 | `3 layout problems in the last 24 hours: 2 lost windows, 1 on the wrong display.` | Each lasted at least 3 seconds. [Layout Problems](#layout-problems) explains the kinds | `osrec doctor --json` shows when, on which display and in which application |
| 3003 | `The recorder is not installed. Run "osrec install" to record now and at each login.` | There is no login item, and no recorder uses the usual log folder | Do what it says, with the `osrec` that you want to keep. If you started `osrec run` with `OSREC_LOG_DIR`, set the same value in this terminal and run `osrec status` again |
| 3004 | `The login item (~/Library/LaunchAgents/works.summitcode.omnispacewm.osrec.plist) is not from osrec. Move that file to another folder, then run "osrec install".` | No recorder uses the usual log folder, and something else wrote or changed this file. `osrec` never replaces it | Look at the file, then do what the message says |
| 3005 | `The recorder saved no window layout in the last 3 minutes. Wait a minute, then run "osrec status" again.` | The recorder runs, but has just started, the Mac has just woken up, or it cannot write. A layout saved by `osrec mark` does not count. `no readable window layout` means that some lines are unreadable, perhaps because another version of `osrec` writes them | If the message stays, check for free disk space, then log out and in again |
| 3006 | `OmniSpaceWM does not answer. Turn on Settings > Advanced > Enable IPC.` | The last recording has nothing from OmniSpaceWM, and `status` got no answer either. The setting is in OmniSpaceWM, and off by default. While it is on, any program under your account can control OmniSpaceWM and read window titles | Turn it on. The recorder connects by itself within 30 seconds. If it is on already, quit OmniSpaceWM and open it again |
| 3007 | `OmniSpaceWM refused the connection. Quit and reopen it.` | The last recording has nothing from OmniSpaceWM either. It was probably updated while it was running | Do what it says |
| 3008 | `OmniSpaceWM gave no usable answer (timed_out). Quit and reopen it.` | The last recording has nothing from OmniSpaceWM either. The [code](../README.md#when-omnispacewm-ipc-is-unavailable) says what failed | Do what it says. If you set `OSREC_OSCTL`, check it |
| 3009 | `osrec does not work with this version of OmniSpaceWM. Update osrec.` | OmniSpaceWM does not accept the questions of `osrec` | [Update](../README.md#update) `osrec` |
| 3010 | `Some data was missing in the last recording (windows, displays). Wait a minute, then run "osrec status" again.` | OmniSpaceWM, or macOS for the window positions, gave no answer that time. It may have just started, or not be running. `other data` was named by another version of `osrec` | Do what it says. If the message stays, quit OmniSpaceWM and open it again |
| 3011 | `Marked, but some data is missing (windows, displays, workspaces).` | The marker was saved. Everything that is not named was saved too. `windows`, `displays` and `workspaces` come from OmniSpaceWM, which did not answer or was not running. Then the windows that macOS knows were saved instead. `window positions` come from macOS. If all four are missing, only the marker was saved | Run `osrec status` to see why |
| 3012 | `Could not write the recording. osrec keeps trying.` | The disk may be full, or another program holds the file | Check for free disk space |
| 3013 | `osrec is already recording.` | Only one recorder can run at a time, and it is probably the one that starts at login | Nothing. To record in a terminal instead, run `osrec uninstall` first |
| 3014 | `osrec works only with OmniSpaceWM, not with OmniWM.` | `OSREC_OSCTL` leads to `omniwmctl`, the command of the original OmniWM | Remove `OSREC_OSCTL`, or set it to an `osctl` of OmniSpaceWM |
| 3015 | `Could not use the log folder (osrec).` | It is a symbolic link, not a folder, or belongs to another user, so it is not safe to use. `OSREC_LOG_DIR` stands for the folder that you set there. The message can also name a file in the folder | Move what has this name to another folder, then run the command again |
| 3016 | `Other tools use this log folder too. Use another folder.` | `OSREC_LOG_DIR` leads to `~/Library/Logs/omnispacewm` itself. Nothing was changed | Remove `OSREC_LOG_DIR`, or set it to another folder |
| 3017 | `This is the log folder of the old recorder. Use another folder.` | `OSREC_LOG_DIR` leads to it. Nothing was changed | Remove `OSREC_LOG_DIR`, or set it to another folder |
| 3018 | `The log folder holds recordings of the old recorder, which could be lost. Move them to another folder.` | New recordings would replace them in time. Nothing in the folder was changed | Move `journal.jsonl` and `journal.1.jsonl`, then run the command again |
| 3019 | `Another osrec is using the log folder. Run the command again.` | It did not finish within 5 seconds | Do what it says |
| 3020 | `Could not read or write the recordings: No space left on device.` | macOS gave this reason | Solve it, for example by freeing disk space, then run the command again |
| 3021 | `The login item (~/Library/LaunchAgents/works.summitcode.omnispacewm.osrec.plist) is not from osrec. Move that file to another folder, then run the command again.` | Something else wrote or changed this file. Nothing was changed | Look at the file, then do what the message says |
| 3022 | `The loaded login item does not run osrec, so it was left alone. Look at it with "launchctl print gui/501/works.summitcode.omnispacewm.osrec".` | Another program has a login item with the name of ours. Nothing was changed | Find out what it is. If you do not need it, remove it, then run the command again |
| 3023 | `This program is not an executable file named "osrec". Rename it, then run the command again.` | Only such a file can start at login. Nothing was changed | Do what it says |
| 3024 | `Could not write the login item (~/Library/LaunchAgents/works.summitcode.omnispacewm.osrec.plist).` | The folder is not writable, or the disk is full. A recorder that ran at login was stopped before | Check the folder and the disk space, then run `osrec install` again |
| 3025 | `Could not remove the login item (~/Library/LaunchAgents/works.summitcode.omnispacewm.osrec.plist).` | The recorder was stopped, but starts again at the next login | Move this file to the Trash |
| 3026 | `Could not start the recorder (launchctl status 5). Run the command again.` | macOS refused. `osrec` tried to put an earlier login item back, or to remove the new one | Do what it says. If the message stays, look at `~/Library/LaunchAgents/works.summitcode.omnispacewm.osrec.plist`, then log out and in again |
| 3027 | `Could not stop the recorder (launchctl status 5). Run the command again.` | macOS refused. The login item was not changed | Do what it says. If the message stays, log out and in again first |
| 3028 | `Could not check whether osrec is running. Run the command again.` | macOS gave no clear answer. The login item was not changed | Do what it says |
| 3029 | `The old recorder is still installed. Remove it with this command, then try again. Its recordings are kept:` | Two recorders must not run at once. The command follows the message. Nothing was started | Do what it says. Keep the old program, because only it can read the old recordings |
| 3030 | `The login item of the old recorder was changed (~/Library/LaunchAgents/old.plist). Move that file to another folder, run "launchctl bootout gui/501/old", then try again.` | The old recorder did not write this file. The part about `launchctl` is there only if the login item is loaded. Nothing was started | Look at the file, then do what the message says |
| 3031 | `The old recorder is running (process 42). Stop it, then run the command again.` | Two recorders must not run at once. Nothing was started | If you started it in a terminal, press Control-C there. If it starts at login, `osrec install` shows how to remove it |
| 3032 | `Could not check whether the old recorder is running. Run the command again.` | macOS gave no clear answer. Nothing was started | Do what it says |
| 3033 | `Recording at login does not use OSREC_LOG_DIR.` | You have set this variable, but the login item ignores it and records into the usual folder | Nothing, unless you need the variable. Then run `osrec uninstall`, and `osrec run`, which records until Control-C |
| 3034 | `Could not find where osrec is. Run it with its full path.` | macOS did not say where the program is, and the login item needs that | Do what it says |
| 3035 | `An unexpected error occurred. Run the command again.` | This is a mistake in `osrec` | Do what it says. If the message stays, report it |
| 3036 | `No recorder uses the usual log folder. If the login item has no folder of its own, log out and in again.` | There is a login item. If you have just installed it or logged in, the recorder may still be starting. If you set `OSREC_LOG_DIR` in the login item, it may be recording there | Do what it says, or set the same `OSREC_LOG_DIR` in the terminal and run `osrec status` again. If the message stays, `osrec run` in a terminal shows what is wrong. `osrec install` starts the recorder too, but writes the login item anew, so copy it first if you changed it |
| 3037 | `No recorder uses the folder in OSREC_LOG_DIR. Run "osrec run" to record there, or unset it to check the usual folder.` | The recorder that starts at login ignores this variable, and may be running | Do what it says. `unset OSREC_LOG_DIR` removes it in this terminal |
| 3038 | `Recording, but OmniSpaceWM did not answer this check (timed_out). Run "osrec status" again.` | The recorder did reach OmniSpaceWM the last time, but `status` did not. The [code](../README.md#when-omnispacewm-ipc-is-unavailable) says why | Do what it says. If you set `OSREC_OSCTL`, check it |
| 3039 | `Recording, but the connection to OmniSpaceWM was interrupted.` | An interruption was recorded, but not its end. While it lasts, the recorder is not told of changes, but still looks at least once a minute. If the disk was full, the end may only be missing | Wait a minute, then run `osrec status` again. If the message stays, quit OmniSpaceWM and open it again. If only the end is missing, the message goes away at the next start of the recorder |
| 3040 | `Recording, but 2 lines of the recordings are unreadable.` | They are damaged, or another version of `osrec` wrote them. They are skipped and left as they are. If OmniSpaceWM is not running, the message says that too | Nothing. The message goes away when these lines are old enough to be replaced |
| 3041 | `Unknown command. Run "osrec --help".` | The command was typed wrongly, and nothing was done. The first sentence can also be `The command is missing.`, `Unknown argument for "status".` or `"--hours" needs a number above 0 and at most 87600.` | Do what it says |
| 3042 | `Could not start "osctl" in OmniSpaceWM. Install OmniSpaceWM again.` | `status` needs this program to ask OmniSpaceWM. If you set `OSREC_OSCTL`, the text is `Could not start the program in OSREC_OSCTL. Correct or unset this variable.` This text says nothing about OmniSpaceWM, which may be closed. The recorder that starts at login ignores this variable | Do what it says. `unset OSREC_OSCTL` removes the variable in this terminal |
| 3101 | `Recording. OmniSpaceWM is not running.` | The recorder waits. It connects by itself within 30 seconds after OmniSpaceWM starts | Start OmniSpaceWM |
| 3102 | `No layout problems in the last 24 hours.` | The whole period was checked. If only part of it was, the text is `No layout problems in the time that was checked.` It also appears if a line of the recordings in or just before the period is unreadable. Nothing is checked while the recorder or OmniSpaceWM is not running, while the screen is locked or off or Mission Control is open, or just after the displays change | Nothing. `osrec doctor --json` shows how much time was checked, as `evaluatedMs` |
| 3103 | `Recording.` | Everything works. A recorder that you started with `osrec run` counts too | Nothing |
| 3104 | `Marked.` | The marker and the window layout were saved | Nothing |
| 3105 | `The login item was installed. Run "osrec status" to check the recording.` | macOS was asked to start the recorder now and at each login. It needs the program where it is, so moving or deleting that stops it | Do what it says. If `OSREC_LOG_DIR` is set, run `unset OSREC_LOG_DIR` first, because `status` looks into that folder |
| 3106 | `Recording no longer starts at login. The recordings were kept.` | It has also stopped now | Nothing. To delete the recordings, see [Remove](../README.md#remove) |
| 3107 | `osrec was not installed. The recordings were kept.` | There was no login item to remove | Nothing |

## Layout Problems

| Text | What It Means | Name in `--json` |
| --- | --- | --- |
| `1 hidden window in view` | A window that should be hidden is on a display | `leaked` |
| `1 lost window` | A window that should be visible is on no display | `stranded` |
| `1 missing window` | OmniSpaceWM shows a window that macOS does not know | `missing` |
| `1 window on the wrong display` | Most of a tiled window is on another display than its workspace | `wrong_display` |
| `1 display without a workspace` | A display shows no workspace | `uncovered_display` |

Each time counts as one problem. If a window number appears more than once, the text is, for example, `2 cases of a lost window`, because it can have been the same window or another one.

## Not Enough Data

| Reason | What It Means |
| --- | --- |
| `OmniSpaceWM was not running.` | The recorder had nothing to record |
| `Some layout data was missing.` | At least part of the time, OmniSpaceWM did not answer, or not to every question. It may also have been closed. Run `osrec status` to see whether it answers now |
| `The screen was locked or off.` | Nothing is judged then |
| `The displays or Spaces were changing.` | Nothing is judged until they are steady |
| `Mission Control was open.` | Nothing is judged then |
| `The windows could not be read.` | macOS gave no list of windows |
| `OmniSpaceWM reported no display.` | It answered, but without any display |
| `The recording could not be read.` | It is damaged, or another version of `osrec` wrote it. It was left as it is |
| `The log folder has no window layout from the recorder for that time.` | The recorder was not running, has just started, or records into another folder, for example because `OSREC_LOG_DIR` is set in this terminal. The period can also be very short. A layout saved by `osrec mark` shows one moment only. Run `osrec status` to see whether it records now |
| `The recorder using this log folder was stopped.` | Another one may use another folder. Run `osrec status` to see whether one records now |
