# `gather-windows` Installation Guide

Sometimes an application is open, but its window is nowhere to be seen. This can happen when you disconnect a display or change the arrangement of your displays: the window stays at a position that no display shows, so you cannot drag it back.

`gather-windows` is a command-line tool that moves all of these windows to the main display at once.

> [!WARNING]
> **This is experimental software without support or warranty.** Your Mac may become unstable or crash.

## System Requirements

- Mac with Apple silicon
- macOS 27.3 or later
- Administrator account

## Installation

This section is for the installer package. To build the tool yourself, see [Building from source](README.md#install), then continue with [Permissions](#permissions).

### 1. Download the Package

Download the latest `gather-windows-….pkg` from the [Releases page](https://github.com/tgoeke/OmniSpaceWM/releases). The page belongs to the larger OmniSpaceWM project, which you do not need for this tool.

### 2. Verify the Package

Add the path of the package to each command and run it in your terminal application:

| Check | Command | Expected Result |
| --- | --- | --- |
| Apple has notarized the package | `spctl --assess --verbose --type install` | `accepted` and `source=Notarized Developer ID` |
| The download is complete and unchanged | `shasum -a 256` | The checksum on the Releases page |

If a result is different, do not install the package. [Open an issue on GitHub](https://github.com/tgoeke/OmniSpaceWM/issues).

### 3. Install the Package

Double-click the package and follow the steps. The following items are installed:

| Item | Location |
| --- | --- |
| Command | `/usr/local/bin/gather-windows` |
| Instructions and license | `/usr/local/share/doc/gather-windows` |

## Permissions

`gather-windows` needs permission to move the windows of other applications. You give this permission to your terminal application. If your terminal application has no permission yet, running `gather-windows` opens the correct list in System Settings.

1. Open **System Settings > Privacy & Security > System & App Protection Override**.
2. Click **+** and add your terminal application.
3. Click **Choose Apps**.
4. Click **ⓘ** beside your terminal application, then click **+** and add the applications whose windows you want to move. You can select several at once.
5. Set each application to **Always**. With **Ask First**, macOS asks about each application, and `gather-windows` ends before you can answer.

To add more applications later, click **ⓘ** beside your terminal application. To allow all applications at once, choose **Override System Protections** instead of **Choose Apps**. This gives your terminal application full control of your Mac. See [Apple's description of this permission](https://support.apple.com/en-us/149699).

Then run the command again.

## Usage

List the windows that would be moved:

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

Move the windows to the main display:

```sh
gather-windows
```

The command usually takes a few seconds. A window that is larger than the main display is made smaller.

By default, only lost windows are moved. To gather all of your windows on the main display:

```sh
gather-windows --all
```

With many windows, some may end up behind others.

**Notes:**

- Only visible Spaces are checked. To find a window on another Space, press **Control–Up Arrow**, switch to that Space and run the command again.
- Minimized, hidden and fullscreen windows are skipped. Dialogs and panels are reported, but not moved.

For all options, see the [`gather-windows` Reference](docs/gather-windows.md).

## Troubleshooting

| Problem | Solution |
| --- | --- |
| A message ends with a number, such as `ERR: 1007` | Look it up in [Message Codes](docs/message-codes.md) |
| `command not found: gather-windows` | Make sure `/usr/local/bin` is in your `PATH` |
| A window is still missing | Press **Control–Up Arrow** to see all Spaces. Switch to the Space with the window and run the command again |
| A window is still missing on the current Space | Click its application in the Dock, then choose **Window > Center** in the menu bar. If that does not help, save your work, then [quit and reopen the application](docs/message-codes.md#before-you-quit-an-application) |
| The permission has no effect | Quit your terminal application and open it again |
| Installer reports that `gather-windows` already exists | Another file in `/usr/local/bin` has the same name. Move or delete it, then open the package again |
| `--version` shows an older version after an update | Another copy is installed. Run `which -a gather-windows` to find it |

## Updating

1. Display the installed version:

   ```sh
   gather-windows --version
   ```

2. Compare it with the latest version on the [Releases page](https://github.com/tgoeke/OmniSpaceWM/releases).
3. If there is a newer version, download and install it as described under [Installation](#installation). Your settings are kept.

## Uninstalling

Delete the following file and folder:

- `/usr/local/bin/gather-windows`
- `/usr/local/share/doc/gather-windows`

If your terminal application needs the permission only for this tool, remove it in **System Settings > Privacy & Security > System & App Protection Override**. Otherwise it can still control the applications that you allowed.

To delete the log files too, delete the files with `gather-windows` in their names from `~/Library/Logs/omnispacewm/ospark`. If you made a settings file, it is `~/.config/omnispacewm/ospark.json`.

If you built the tool yourself, see [Uninstalling](README.md#remove).

## Privacy

`gather-windows` writes a log file on your Mac for each run that can move windows. The log contains application names and window positions, but no window titles. No data leaves your Mac. For details, see [Log Files](docs/parktest-logs.md).

## Support

[Open an issue on GitHub](https://github.com/tgoeke/OmniSpaceWM/issues) and include:

- The version of `gather-windows` and macOS
- The command and its complete output

Issues are public. If you attach a log file, check first that it contains nothing private.
