# Message Codes

`ERR` marks a problem, and `MSG` any other message. The names and numbers of windows here are examples. **Save your work before you quit an application.**

## `gather-windows`

| Code | Message | What It Means | What to Do |
| --- | --- | --- | --- |
| 1001 | `Terminal needs permission to control other applications. Allow it in System Settings > Privacy & Security.` | macOS lets no program move windows without it. The list is **System & App Protection Override**, or **Device Control and Data Access** on macOS 27.0 to 27.2 | [Give the permission](../INSTALL.md#4-give-the-permission) |
| 1002 | `OmniSpaceWM is running. Quit it first, or use --force.` | This window manager would move the windows again. OmniWM is refused too | Quit it, then run the command again |
| 1003 | `No visible display was found.` | There is no display to move windows to | Wake or connect a display, then run the command again |
| 1004 | `macOS did not answer. Nothing was moved.` | macOS took too long | Wait a moment and run the command again. If that does not help, restart the Mac |
| 1005 | `The displays may have changed. Run the command again.` | A display changed during the run, or macOS did not say. The other lines may be out of date | Wait until the displays are steady, then run the command again |
| 1006 | `Moved one window, but it's not fully visible:` | The window is on the display, but a part of it is out of view, or it has the wrong size | Drag the window or change its size |
| 1007 | `Could not move one window:` | The application did not move its window, or moved it back | Run the command again. If that does not help, quit the application and open it again |
| 1008 | `One window did not move in time. Run this again:` | The application is slow. The window may have moved, or may still move | Wait a moment, then run the command again |
| 1009 | `One application did not answer (Notes).` | Its windows could not be checked. It is frozen or busy, or macOS waits for your permission. Two that run with the same name are listed once | If you used **Choose Apps**, select **Always** for it in the [list of the permission](../INSTALL.md#4-give-the-permission). Otherwise wait, or quit it and open it again. Then run the command again |
| 1010 | `Terminal may not control one application (Notes).` | Its windows could not be checked | If the missing window could belong to it, [add the application](../INSTALL.md#4-give-the-permission). Otherwise nothing |
| 1011 | `Could not move one application window (Notes). Quit and reopen the application.` | The window is out of reach, and the application does not tell other programs about it | Do what it says |
| 1012 | `One application window (Notes) is still out of reach. Quit and reopen the application.` | It may be a sheet, a dialog attached to another window. A sheet follows its window | Bring the other windows back first. If this one does not follow, do what the message says |
| 1013 | `Could not move one application dialog (Notes).` | A dialog or panel is out of reach. The command does not move those | Switch to the application and press Escape, which closes many dialogs. Or quit it and open it again |
| 1014 | `One application window (Notes) is now out of reach. Run the command again.` | It went out of reach during the run | Do what it says |
| 1015 | `Some windows could not be checked. Run the command again.` | macOS gave no complete list of windows | Do what it says. If the message stays, [report it](../INSTALL.md#report-a-problem) |
| 1016 | `The log of this run is not complete: …` | The disk was full or slow. The windows are not affected | Nothing, unless you need the log |
| 1017 | `There is no log of this run, because it could not be written in …` | The folder cannot be used, or the disk is full or slow. The windows are not affected | Nothing, unless you need the log. Then check that folder |
| 1018 | `The defaults were used.` | The lines above name the mistakes in your settings file. The command ran without it | Correct the file or delete it. See [Settings](settings.md) |
| 1019 | `gather-windows: unknown option --dryrun` | The command was typed wrongly, and nothing ran. The usage follows | Correct it and run it again |
| 1101 | `No windows out of reach on the visible Spaces. [Skipped: 2 minimized, 0 fullscreen, 1 hidden]` | Only the desktops (Spaces) that you see now were checked. Minimized and fullscreen windows and those of hidden applications were left alone | If a window is missing, switch to its Space and run the command again |
| 1102 | `Every window is already on the main display. [Skipped: 2 minimized, 0 fullscreen, 1 hidden]` | The same, with `--all`. Dialogs and panels are not moved, so one can still be on another display | Nothing |
| 1103 | `Would move one window to the main display:` | Nothing has moved yet | To move the window, repeat the command without `--dry-run` |
| 1104 | `Moved one window to the main display:` | The window is back | If you do not see it, look behind the others |
