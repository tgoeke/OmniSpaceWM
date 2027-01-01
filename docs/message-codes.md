# Message Codes

`ERR` marks a problem, and `MSG` any other message. It is at the end of the message, behind a list on a line of its own. The names and numbers of windows here are examples.

## Before You Quit an Application

**Save your work. If you have used `parktest`, first run `parktest restore`.** Quitting the application or restarting the Mac loses the places that are still saved, and `parktest` can then return no window to them. If a window does not come back, see [If a Window Does Not Return](parktest-restore.md#if-a-window-does-not-return).

## `gather-windows`

| Code | Message | What It Means | What to Do |
| --- | --- | --- | --- |
| 1001 | `Terminal needs permission to control other applications. Allow it in System Settings > Privacy & Security > System & App Protection Override, then run the command again.` | macOS lets no program move windows without it. The message names your terminal application, if it is known, as System Settings does. If the list has opened, the message says what to click there. It also lists the applications to add, if macOS shows that they have a window to move | [Give the permission](../INSTALL.md#permissions). Set each application that it lists to **Always** |
| 1002 | `OmniSpaceWM is running. Quit it first, or use --force.` | This window manager would move the windows again. OmniWM is refused too | Quit it, then run the command again |
| 1003 | `No visible display was found.` | There is no display to move windows to, or all displays are asleep | Connect a display, or wake the displays and unlock the Mac. Then run the command again |
| 1004 | `macOS did not answer. Nothing was moved.` | macOS took too long | Wait a moment and run the command again |
| 1005 | `The displays may have changed. Run the command again.` | A display changed during the run, or macOS did not say. Only windows that were moved, or that were asked to move, are listed | Wait until all displays are awake and steady, then run the command again |
| 1006 | `Moved one window, but it's not fully visible or has the wrong size:` | The window is on the display, but a part of it is out of view, or it has the wrong size. That can also happen if Mission Control was opened just after the move, because the size is not corrected then. The end of the run counts, so it can also happen if you enlarged the window meanwhile and a part of it is out of view | Drag the window or change its size |
| 1007 | `Could not move one window:` | The application did not move its window, or moved it back. That can also happen if Mission Control was opened just after the first request, because the window is not asked again then | Run the command again. If that does not help, [quit the application and open it again](#before-you-quit-an-application) |
| 1008 | `One window may not have moved in time. Run this again:` | The application is slow, or a display changed after the window was asked to move. The window may have moved, or may still move | Wait a moment, then run the command again |
| 1009 | `One application did not answer (Notes).` | Its windows could not be checked. It is frozen or busy. It can also be so slow that only some of its windows were read. Those were still moved. The message also comes if the application stops answering before the end of the run, and does not answer a second time. `gather-windows` reports one that your terminal may not control as 1010 or 1001 instead. `parktest` reports it as 1009, so also check its [permission](../INSTALL.md#permissions). Two that run with the same name are listed once | Wait, then run the command again |
| 1010 | `No windows out of reach were found, but one application could not be checked.` | Your terminal may not control it. The start of the sentence is left out if windows were found. If Mission Control is open when the command looks at the windows for the last time, no application is listed, because its window can be back by then. If 1001 lists applications, 1010 is only in the log | If a window is missing, add its application to the [list of the permission](../INSTALL.md#permissions), set it to **Always**, and run the command again. Otherwise nothing |
| 1011 | `Could not move one application window (Notes). Quit and reopen the application.` | The window is out of reach, and the application does not tell other programs about it, or it cannot be added to the list of the permission. If `parktest` still has saved places, the message says `Run "parktest restore" first.` instead | [Do what it says](#before-you-quit-an-application) |
| 1012 | `One application window (Notes) is still out of reach. Quit and reopen the application.` | It may be a sheet, a dialog attached to another window. A sheet follows its window. The second sentence can be the other one of 1011 | Bring the other windows back first. If this one does not follow, [do what the message says](#before-you-quit-an-application) |
| 1013 | `Could not move one application dialog or panel (Notes).` | A dialog or panel is out of reach. The command does not move those | Nothing, if you put a panel there yourself. Otherwise, switch to the application and press Escape, which closes many dialogs. If that does not help, [quit the application and open it again](#before-you-quit-an-application) |
| 1014 | `One application window (Notes) is now out of reach. Run the command again.` | It went out of reach during the run | Do what it says |
| 1015 | `Some windows could not be checked. Run the command again.` | macOS gave no complete list of windows, or the two positions of a window could not be compared, for example because it was moving, because they came apart only during the run or changed during the last look, because they were more than 10 points apart at the end and one of them was out of reach, because the application and macOS reported different sizes for it and it was in reach with only one of them, because the application does not say which window of the list of macOS it is, because a moved window was no longer in view, or because Mission Control, App Exposé or Show Desktop was opened during the run. Windows that were not moved for that reason are not listed. The message also comes if a window of an application that you opened during the run, or a window partly behind the Dock or under the menu bar that came into view during the run, may be out of reach, if the place or size of a moved window could not be corrected because of Mission Control, or if most windows of several applications seem to have a wrong position at once, because that is probably a view of macOS. Those windows are named. A fullscreen window that is out of reach always causes this message. It is not named | Close Mission Control, App Exposé or Show Desktop if it is open, then run the command again. If the message stays, [report it](../INSTALL.md#support) |
| 1016 | `The log of this run is not complete: …` | The disk was full or slow. The windows are not affected | Nothing, unless you need the log |
| 1017 | `The log could not be written in …` | The folder cannot be used, or the disk is full or slow. The windows are not affected | Nothing, unless you need the log. Then check that folder |
| 1018 | `The defaults were used.` | The lines above name the mistakes in your settings file. The command ran without it | Correct the file or delete it. See [Settings](settings.md) |
| 1019 | `Unknown option --dryrun. Run "gather-windows --help".` | The command was typed wrongly, and nothing ran | Correct it and run it again |
| 1020 | `One application window (Notes) may have moved.` | The permission was taken back during the run, after the request to move the window. So its place is not known | Allow the application again, then run the command again |
| 1021 | `One application window (Notes) may still be invisible. Click Notes in the Dock, then choose Window > Center in the menu bar.` | At the end, the application and macOS still report different positions. It can also be a dialog or panel, which the command does not move | Do what it says. For several windows, repeat it for each one that you cannot see. If that does not help, or an application has no **Window > Center** or no Dock icon, such as a menu bar application, [quit the application and open it again](#before-you-quit-an-application). If it is a dialog, first switch to the application and press Escape |
| 1022 | `Mission Control is open. Close it, then run the command again.` | It was open when the command started or read the positions of the windows. While it is open, macOS reports other positions for the windows in view. The same is true for App Exposé and Show Desktop, for which this message comes too. Nothing was moved | Do what it says |
| 1101 | `No windows out of reach on the visible Spaces. [Skipped: 2 minimized, 0 fullscreen, 1 hidden]` | Only the desktops (Spaces) that you see now were checked. Minimized and fullscreen windows and those of hidden applications were left alone. If there are none, the message does not mention them | If a window is missing, switch to its Space and run the command again |
| 1102 | `Every standard window is already on the main display. [Skipped: 2 minimized, 0 fullscreen, 1 hidden]` | The same, with `--all`. Dialogs and panels are not moved, so one can still be on another display | Nothing |
| 1103 | `Would move one window to the main display:` | Nothing has moved yet | To move the window, repeat the command without `--dry-run` |
| 1104 | `Moved one window to the main display:` | The window is back | If you do not see it, look behind the others |
| 1105 | `One application window (Notes) may be invisible.` | The application and macOS report different positions for it, more than 10 points apart. With `--dry-run`, it is usually also in the list of 1103. Otherwise it can be in the list of 1104, 1006, 1007 or 1008. It is in none if it was not moved after all: both agreed again and it was within reach, it went to another Space, macOS did not say where it was (1015), most windows of several applications seemed to have a wrong position at once (1015), or the permission was taken back during the run. If both agree at the end, or the window went to another Space before the move, the message says `may have been invisible` | After `--dry-run`, run the command without it. If another message ends with `ERR`, do what that one says. Otherwise nothing |

## `parktest`

Its messages say only how a test ended. Every measurement is in the [log](parktest-logs.md), which `parktest log` prints. Messages that both commands have, such as 1001, 1003, 1004 and 1016 to 1019, keep their number from the table above.

**Do not quit an application or restart the Mac while one of its windows is missing.** Its [saved place](#before-you-quit-an-application) would be lost.

| Code | Message | What It Means | What to Do |
| --- | --- | --- | --- |
| 2001 | `Window positions of an earlier test are still saved. Run "parktest restore" first.` | Places are still saved, also after a test that ended normally, or they are from before a restart of the Mac. The [log](parktest-logs.md) says which | Do what it says |
| 2002 | `Another parktest is running. Wait until it ends.` | Only one can run at a time | Wait, or press Ctrl-C once in its terminal |
| 2003 | `It is not known whether another parktest is running, because the lock file could not be opened.` | Something is wrong with the temporary folder of macOS | Wait a moment and try again. If that does not help, [report it](../INSTALL.md#support) |
| 2004 | `OmniSpaceWM is running. Quit it first.` | This window manager would move the windows. OmniWM is refused too | Quit it, then run the command again |
| 2005 | `Correct the settings file first. "parktest settings" lists every setting.` | The lines above name the mistakes | Correct the file or delete it. See [Settings](settings.md) |
| 2006 | `gather-windows is missing. Put it in the folder of parktest.` | `parktest` starts no test without the rescue command | Install both, as the [README](../README.md#install) says |
| 2007 | `This version of macOS cannot create the parking display.` | A private function of macOS is missing. The log names it | Nothing helps on this macOS. [Report it](../INSTALL.md#support) |
| 2008 | `parktest cannot identify windows on this version of macOS.` | The same | The same |
| 2009 | `Ospark Test Fighter is missing. Run "make apps", then run parktest from the folder ".build/release".` | `fights-back` and `reopens` need [test applications](testing.md#test-applications) | Do what it says |
| 2010 | `Ospark Test Fighter is already running. Quit it first.` | An earlier test application is still open | Do what it says |
| 2011 | `The saved position of Ospark Test Reopener could not be deleted. Run this command: …` | The window could open in the wrong place | Do what it says |
| 2012 | `Notes is not open. Use the name in its menu bar.` | No open application has this name | Open it, or correct the name |
| 2013 | `Notes fits several applications. Use one of these: com.example.one, com.example.two.` | Several applications have this name | Do what it says |
| 2014 | `Notes is open 2 times. Quit all but one.` | `parktest` cannot tell which one you mean | Do what it says |
| 2015 | `Notes has no ordinary window in view.` | It has none, or only dialogs, minimized or fullscreen windows, or some on another Space | Open or show a window |
| 2016 | `The terminal application was not found, so no window was hidden.` | `parktest` leaves the windows of your terminal in view, and must know which it is | Run it in a terminal application on this Mac |
| 2017 | `There is no window to hide.` | No other application has an ordinary window in view | Open one |
| 2018 | `A parking display is already present (OmniSpaceWM Parking). Wait until it is gone, then try again.` | Another program has a display with the same numbers | Do what it says |
| 2019 | `macOS did not give the resolution of LG Ultra HD. Try again.` | The display is just waking or changing | Wait a moment, then do what it says |
| 2020 | `macOS did not say when the Mac started. Run the command again.` | Saved places are only valid until the next restart | Do what it says |
| 2021 | `The window positions could not be saved, so no window was moved.` | The disk is full, or the folder cannot be used | Check the disk and `~/Library/Application Support/omnispacewm/ospark` |
| 2022 | `The Mac slept, so the test stopped.` | Sleep makes this test worthless | Run the test again |
| 2023 | `The displays did not stabilize after the Mac slept, so the test stopped.` | They still changed after two minutes | Check the cables and displays, then run the test again |
| 2024 | `macOS rearranged the displays. Run the test again with --put-back.` | A display moved because of the parking display. No window was hidden | First correct any display that is named. [`--put-back`](parktest-behavior.md#if-macos-moves-a-display) then returns it during the test |
| 2025 | `A display was moved during the test so the test stopped.` | You used the mouse or the keyboard at that time, so `parktest` did not put the display back | Correct any display that is named. Run the test again without touching anything |
| 2026 | `A display could not be put back, so the test stopped.` | macOS refused | Correct any display that is named |
| 2027 | `A display was connected, disconnected or changed, so the test stopped.` | The displays were not the same any more | Run the test again when the displays are steady |
| 2028 | `The displays kept changing, so the test stopped.` | They never became steady | Run the test again when the displays are steady |
| 2029 | `macOS did not list the displays, so the test stopped.` | macOS took too long | Run the test again |
| 2030 | `macOS did not create the parking display, so the test stopped.` | No window was hidden | Wait a minute, then run the test again |
| 2031 | `The parking display did not appear, so the test stopped.` | No window was hidden | Wait a minute, then run the test again |
| 2032 | `macOS gave the parking display wrong numbers, so the test stopped.` | `parktest` could not tell it from others | Wait a minute, then run the test again |
| 2033 | `macOS did not put the parking display in its place, so the test stopped.` | No window was hidden | Wait a minute, then run the test again |
| 2034 | `macOS mirrored the parking display, so the test stopped.` | No window was hidden | Wait a minute, then run the test again |
| 2035 | `The parking display moved or disappeared, so the test stopped.` | macOS can remove it during sleep | Run the test again |
| 2036 | `No test window opened on LG Ultra HD, so the test stopped.` | macOS did not show it there in time | Run the test again |
| 2037 | `Notes did not answer, so the test stopped.` | The application is frozen or busy, or your terminal may not control it | Wait until it answers, or [allow it](../INSTALL.md#permissions). Then run the test again |
| 2038 | `Ospark Test Fighter did not open its window, so the test stopped.` | The test application is slow | Run the test again |
| 2039 | `The window of Ospark Test Fighter was closed, so the test stopped.` | Nothing more could be measured | Run the test again |
| 2040 | `The window of Ospark Test Reopener could not be hidden, so the test stopped.` | The window did not go to the parking display | Run the test again |
| 2041 | `Ospark Test Reopener did not quit normally, so the test stopped.` | It was ended by force | Run the test again |
| 2042 | `Ospark Test Reopener did not open again, so the test stopped.` | macOS did not start it in time | Run the test again |
| 2043 | `LG Ultra HD is not as before. Correct it in System Settings > Displays.` | Its place, resolution or refresh rate is different. The log has the old values | Do what it says before you run anything else |
| 2044 | `LG Ultra HD is no longer connected. Reconnect it, then run "parktest plan" to check the displays.` | macOS does not list it any more. It can be asleep | Do what it says |
| 2045 | `LG Ultra HD was connected during the test.` | It was not there at the start | Nothing |
| 2046 | `The displays could not be compared (LG Ultra HD). Run "parktest plan" to check them.` | macOS did not describe them completely | Do what it says |
| 2047 | `The parking display is still present. Run "parktest plan" to check the displays.` | macOS removes it when `parktest` ends, sometimes a little later | Do what it says |
| 2048 | `One application window did not return (Notes). Run "parktest restore", then "gather-windows" if it is still missing.` | Its place is still saved | Do what it says |
| 2049 | `One application window did not return (Notes). Wait until the application responds, then run "parktest restore" again.` | The application does not answer or does not move the window. Its place is still saved | Do what it says. Do not quit the application yet, because its [saved place](#before-you-quit-an-application) would be lost |
| 2050 | `One application window did not return, because it is minimized or hidden (Notes). Show it, then run "parktest restore".` | Its place is still saved | Do what it says |
| 2051 | `One application window did not return, because it is closed or on another Space (Notes). Switch to that Space, then run "parktest restore".` | macOS does not tell the two apart. Its place is still saved | Do what it says. If you closed the window yourself, see [If a Window Does Not Return](parktest-restore.md#if-a-window-does-not-return) |
| 2052 | `You may have moved one application window (Notes). Run "parktest restore" to return it.` | It was moved during a click or a key press, so it was left there. Its old place is still saved | Do what it says, even if you moved it yourself: no other test starts before that |
| 2053 | `One application window was closed (Notes).` | It no longer exists, or its application was quit | Nothing |
| 2054 | `One application window moved, changed or could not be measured during the test (Notes). Run "parktest log" to see how.` | It is back now. A click on the wallpaper, which shows the desktop, also moves the test windows for a moment | Nothing |
| 2055 | `One test window did not return.` | It was a window of `parktest`, which has closed it | Nothing |
| 2056 | `macOS gave the parking display the wrong name (LG Ultra HD).` | This is only of interest for the test | Nothing |
| 2057 | `Ospark Test Fighter is still running. Force-quit it.` | The test application did not end | Press Option-Command-Escape, select it and click **Force Quit** |
| 2058 | `The result could not be measured. Run the test again.` | The time was over, or macOS did not say where the window was | Do what it says |
| 2059 | `The displays changed or the Mac slept at the end. Run "parktest restore" to return every window.` | The windows may not be in their place. All places are still saved | Do what it says |
| 2060 | `The displays did not stabilize. Run "parktest restore" again.` | They still changed after two minutes, or macOS listed none. The places are still saved | Do what it says |
| 2061 | `OmniWM was opened, so restore stopped. Quit it, then run "parktest restore" again.` | A window manager moves windows itself. The places are still saved | Do what it says |
| 2062 | `The saved window positions file was changed or could not be checked. Run "parktest restore".` | The file was changed, replaced or moved, or `parktest` could not confirm that it is the same file. It was left as it is | Do what it says. If a window is still missing, run `gather-windows` |
| 2063 | `The saved window positions could not be deleted. Delete this file: …` | No window needs them any more, but the file would hold up the next test | Do what it says |
| 2064 | `The saved window positions could not be updated. The next "parktest restore" will return every window again.` | The disk is full, or the folder cannot be used | Run it, even if you have moved some windows meanwhile |
| 2065 | `A test window may still be open. Quit its application (parktest), then run "parktest restore".` | The saved places are needed until it is closed | Do what it says |
| 2066 | `The saved window positions cannot be used, because it is not an ordinary file. Correct that, then run "parktest restore": …` | No test starts before that | If you cannot correct it, put the windows back by hand and move the file to another folder |
| 2067 | `Another version of parktest saved the window positions. Run "parktest restore" with that version.` | This version cannot read them | Do it before the Mac restarts. Or put the windows back by hand and move [the file](parktest-restore.md#if-the-saved-file-cannot-be-used) to another folder |
| 2068 | `The saved window positions are damaged. Put the windows back by hand.` | What is in the file is not complete or not correct. A test says `Run "parktest restore" first.` instead, because no test starts while the file is there | Do what it says |
| 2069 | `The Mac has restarted, so the saved window positions cannot be used. Put the windows back by hand.` | After a restart, no program can tell which window is which | Do what it says |
| 2070 | `The saved window positions could not be set aside. Move this file to another folder: …` | The file would hold up the next test | Do what it says |
| 2071 | `Earlier window positions can still be used. When there is no "parktest-positions.json" in the folder, give this file that name and run "parktest restore": …` | An earlier version of `parktest` renamed a good file | Do it before the Mac restarts |
| 2072 | `Earlier window positions could not be checked. Run "parktest restore" again. If that does not help, put those windows back by hand and move this file to another folder: …` | An [earlier file](parktest-restore.md#if-the-saved-file-cannot-be-used) is damaged or cannot be read just now. Its windows were not returned | Do what it says |
| 2073 | `Earlier window positions were just moved or deleted. Run "parktest restore" again.` | The file went away while `restore` looked at it. The log names it | Do what it says |
| 2074 | `It is not known whether earlier window positions are left, because macOS gave error 5: …` | The folder could not be read | Check that your account can open this folder, then run `parktest restore` again |
| 2075 | `The parking display took longer than expected to disappear.` | It is gone now, but not within the time in `parking.displayDisappears` | Nothing |
| 2076 | `Windows of 2 other applications moved during the test (Google Chrome, Notes). Check where they are now.` | macOS can move windows when the parking display is added or removed. An application can also move its own window | Put them back by hand. If you cannot find one, look on the other Spaces of the main display. `parktest log` shows the old and new places |
| 2101 | `4 windows were hidden and returned. The displays are as before.` | The test passed. The measurements are in the [log](parktest-logs.md) | Nothing |
| 2102 | `4 windows returned.` | These windows are back | Nothing |
| 2103 | `There is nothing to restore.` | No places are saved | If a window is missing, run `gather-windows` |
| 2104 | `The test was stopped early.` | You pressed Ctrl-C, or closed the terminal window | Nothing |
| 2105 | `One application window kept moving itself and was left in view (Finder).` | It [moved away each time](parktest-restore.md#windows-that-keep-moving-themselves) after it was returned | Nothing |
| 2106 | `4 windows were hidden and returned. LG Ultra HD moved and was put back. Run "parktest plan" to check the displays.` | macOS moved the display because of the parking display. The put-back lasts only until `parktest` ends, and the display then normally goes back by itself | Do what it says |
| 2107 | `If a window is out of reach, run "gather-windows".` | It follows a message about windows that are not back | Do what it says only if a window is still missing |
| 2108 | `The test window moved itself back 10 times and ended on LG Ultra HD. The displays are as before.` | The measurement of `fights-back` | Nothing |
| 2109 | `The test application opened again and its window ended on LG Ultra HD. The displays are as before.` | The measurement of `reopens` | Nothing |
| 2110 | `One application window stays in view, because it is not ordinary or could not be identified (Notes).` | Dialogs and panels are not hidden, for example | Nothing |
| 2111 | `One application window is already out of reach (Notes). Run "gather-windows" after the test.` | It was lost before the test, which leaves it alone | Do what it says |
