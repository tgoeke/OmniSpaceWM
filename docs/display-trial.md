# Virtual Displays on GitHub's Mac

A trial that asks whether GitHub's Mac can imitate a desk with four displays. If it can, tests with several displays could run there after every push.

**No run has been made yet.** The tables below are filled in after three runs.

- [What It Does](#what-it-does)
- [Results](#results)
- [Recommendation](#recommendation)
- [Run It](#run-it)
- [Read the Log](#read-the-log)

## What It Does

The program `ospark-display-trial` does this on GitHub's Mac:

1. It adds one virtual display. If macOS does not list it, the trial ends here.
2. It adds three more, and arranges all four as on the desk in [Tested Configurations](https://github.com/tgoeke/OmniSpaceWM/blob/docs/tested-configurations.md).
3. It removes the LG Ultra HD and adds it again. Then the two portrait displays change places.
4. It opens a test window on the main display and moves it to the three others, and then back.
5. It removes the displays.

The display that GitHub's Mac already has stays connected, below the four. If it disappears or ends up elsewhere, question 2 does not work.

**The program refuses to run on every other Mac,** also in our own [virtual Mac](virtual-mac.md). It never asks for a macOS permission. If the permission to control other applications is missing, the window is not moved, and the log says so.

**The trial does not cover** sleep, cables, hubs, or displays that are rotated in System Settings. The portrait displays are created in portrait.

## Results

For each run, write `works`, `does not work`, `not measured` or `not tried`.

| | Run 1 | Run 2 | Run 3 |
| --- | --- | --- | --- |
| Date | | | |
| Commit | | | |
| macOS | | | |
| 1. One virtual display | | | |
| 2. The four displays of the desk | | | |
| 3. Displays that come and go | | | |
| 4. A real window | | | |

For all three runs together, count only the runs that measured the question, and write `works every time`, `works sometimes` or `does not work`. If no run measured it, write `not measured` or `not tried`, with the reason.

| Question | Answer | Runs That Measured It | What macOS Reported |
| --- | --- | --- | --- |
| 1. One virtual display | Not known yet | | |
| 2. The four displays of the desk | Not known yet | | |
| 3. Displays that come and go | Not known yet | | |
| 4. A real window | Not known yet | | |

How long macOS took, in seconds:

| Change | Run 1 | Run 2 | Run 3 |
| --- | --- | --- | --- |
| The first display is listed | | | |
| All four are arranged | | | |
| The LG Ultra HD is gone | | | |
| The LG Ultra HD is listed again | | | |
| The portrait displays have changed places | | | |

## Recommendation

None yet.

## Run It

A push to the branch `virtual-display-trial` starts [`display-trial.yml`](../.github/workflows/display-trial.yml), unless it changes only files in `docs`. The run has a time limit of 15 minutes. Run the same commit three times, one after the other:

```sh
git push origin virtual-display-trial
gh run list --repo tgoeke/OmniSpaceWM --workflow display-trial.yml --limit 1
```

The list shows the number of the run. When the run has ended, start it again with that number, and once more after that:

```sh
gh run rerun NUMBER --repo tgoeke/OmniSpaceWM
```

GitHub keeps the log of each attempt. Every attempt gets a new Mac.

The waits are in `OSPARK_SETTINGS` at the top of the workflow. [Settings](settings.md) explains them.

## Read the Log

```sh
gh run view NUMBER --attempt 1 --log --repo tgoeke/OmniSpaceWM
```

The step **Test the program** runs first, against a stand-in for the Mac. If it fails, no display is added.

Look at the step **Try the displays**. It has a part for each question, and `Results` at the end. The summary of the run shows the results too.

A difference that question 2 already names, such as a wrong scale, does not count again in question 3.

| In the Log | Meaning |
| --- | --- |
| The run is green | The program finished. Some answers can still be `does not work` |
| The run is red | It gave no complete answer. The step that failed says why. Do not count it as one of the three runs |
| `not measured` | Nothing failed, but the log cannot show that macOS did it. For example, a display was already gone before it was to be removed |
| `not tried` | An earlier step failed, so the program did not get to this question |
| `macOS listed it after 0.8 s.` | The time from the request until macOS reported the display |
| `PA32QCV: at (0, 0), 3360 x 1890 points, 2x, main` | What macOS reported: position, size, scale, and whether it is the main display |
| `Differences:` | Everything that is not as wanted at that moment. After a removal, this is only information |
| `Done after 0.8 s.` after a change of places | The time until every display was in its place. A wrong size or scale is under `Differences:` |
| `The displays were still changing` | macOS kept changing something, so the trial went on without waiting longer |
| `CGError` and a number | The error that macOS gave |
| `Permission to control other applications: no` | GitHub's Mac did not allow the program to move windows |
