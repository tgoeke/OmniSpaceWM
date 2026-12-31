# gather-windows {{VERSION}}

A small command that brings Mac windows that are out of reach back to the main display.

**You need a Mac with Apple silicon and macOS 27.3 or later.**

See the [Installation Guide](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/INSTALL.md). It also explains the macOS permission that your terminal application needs.

This is experimental software, without warranty. Your Mac may become unstable or crash.

## What Is New

- `gather-windows` now also finds a window that may be invisible although macOS lists it within reach, and moves it to the main display. This has been tested only with simulated windows. It has not been tested with Stage Manager. If you use that, run `gather-windows --dry-run` first.
- If you still cannot see the window, click its application in the Dock, then choose **Window > Center** in the menu bar. If that does not help, save your work, then [quit and reopen the application](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/docs/message-codes.md#before-you-quit-an-application).
- Close Mission Control, App Exposé and Show Desktop before you run the command. If one of them is open, it moves nothing and ends with `ERR: 1022`.

## Checksum

SHA-256 of `gather-windows-{{VERSION}}.pkg`:

```text
{{CHECKSUM}}
```

## Source

Built by GitHub from commit [{{COMMIT}}](https://github.com/tgoeke/OmniSpaceWM/tree/{{COMMIT}}).
