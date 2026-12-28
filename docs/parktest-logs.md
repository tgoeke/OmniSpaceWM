# Read the Last Log and Identify a Known Case

Each run of `parktest` and `gather-windows` that can move a window writes a text file in `~/Library/Logs/omnispacewm/ospark`. The log is always on, because a rare problem cannot be repeated to order. If something looked wrong, print the last one:

```sh
parktest log
```

The first line is the path of the file, and older logs are beside it. The last one is the one that was made last, even if the clock was set back meanwhile. The name of a file has the start time in UTC, the command and its process number. The times inside are local.

**After a `parktest` that was killed and then `parktest restore`,** the last log is that of `restore`. The log of the killed run is the newest one before it in the folder, with `-parktest-` in its name: open that file itself.

- **What is in it:** everything that the run printed, its exit status and, for `parktest`, the measurements under "Details:". The command itself prints only the outcome. For each request to a window, it has the application, the number that macOS gives the window, the time, how long the application took, and the places before and after. It also has changes of the displays, sleep, and for `parktest` changes to another Space.
- **Known rare cases:** a line with `KNOWN CASE` and its number for each [case](#known-rare-cases) of `parktest` that happened. If the log cannot prove it, the line says "could have happened". The line `No known case was seen.` means that none was found.
- **What is never in it:** window titles, document names, which key you pressed and where you clicked. A log of `parktest` has only the time of a click or a key press, to the second, because `parktest` returns no window that you may have moved yourself. While an application takes long to answer a request, only the last one of that time gets a line. `gather-windows` does not read these times. The logs stay on this Mac, and only your account can read them.
- **No log:** `plan`, `settings`, `log` and `--dry-run` move nothing and leave none. Nor does a run that a bad option or, for `parktest`, a mistake in the settings file stops at once.

## When a Log Is Incomplete

- **After Ctrl-C** during `restore` or `gather-windows`, which ends them at once, the last line says that the run was interrupted. There is no result, and the saved positions stay as they were. If Ctrl-C comes when `restore` is already updating them, it comes too late: the run ends normally, with its result. The cases 1, 2 and 6 are only found at the end of a run, so such a log does not name them.
- **After `kill -9` or a crash,** the log ends without such a line and without `End of the log`, the last line of every complete log. The run hands each line to macOS without waiting before a request, and waits for the disk only after the answer. So the log has everything up to that moment, except perhaps the lines of the last instant. If the disk was slow or did not answer, more can be missing, also requests that did move a window. Only a second program could prevent that.
- **If a log cannot be written,** the run goes on as usual. One line after the result says so, and `parktest` prints the details before it, because they would be lost otherwise. That is also so if you made the folder read-only. A slow disk holds up a run only for the time in `parking.log` or `rescue.log`, and never between the last check and a request to move a window. From then on, nothing waits for the disk.

## Keep or Remove Logs

50 logs are kept. Each new one deletes the oldest beyond that. Every log starts with `ospark log 5e0c8a41:`. A file without that or with another name is never deleted, and `parktest log` does not print it. Other files in the folder are left alone.

To remove all logs:

```sh
rm -r ~/Library/Logs/omnispacewm/ospark
```

## Known Rare Cases

These were found in reviews and simulated, and have not been seen with real windows. No window is lost in any of them. The log has a line `KNOWN CASE` for each that happened or could have. Of the texts in the table, only those with an `ERR` code are printed too.

| # | What happens | How to recognize it |
| --- | --- | --- |
| 1 | Several windows of one application are stuck, and its healthy ones are not returned in time | `ERR: 2048`, or `ERR: 2049` from `restore`, names the application, and at least one of its windows has "The application did not answer" in the log. `parktest restore` returns the rest |
| 2 | An application moves its own window at about the time of a click or key press, so the window is left there | `ERR: 2052`, although you did not move the window |
| 3 | You drag a window less than a second before the Mac sleeps, a display changes or you minimize the window, and it is moved back | Only `KNOWN CASE 3`, with the place where you dragged it, and whether the window was then seen back in its place. It can miss a click or key press less than about 0.2 seconds before a sleep that macOS did not announce |
| 4 | A display is unplugged, or the Space changes, between two requests for one window, and the second is still sent | `KNOWN CASE 4`, but for a Space not with the windows of `parktest test-windows`, which need no other application. If a display is gone, `ERR: 2027` or `ERR: 2044` too |
| 5 | A window came back too small and does not take its size at the first request | `ERR: 2054` and "On the way back, its size was …" or, from `restore`, `ERR: 2049` and "It did not go back, and is at …" with the smaller size |
| 6 | With very many windows, the watch for late moves reads each one several times a second | Only `KNOWN CASE 6`, with the longest time in the whole run that one look at all windows took, if that was more than a tenth of `parking.windowsMoveLate` and more than `parking.pauseBetweenReturns`: 0.6 seconds by default |
