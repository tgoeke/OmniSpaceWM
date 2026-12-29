"""Name every Swift test that failed, was skipped or did not run, and say whether the whole suite counts as passed.

LISTED is the output of `swift test list`, and LOG that of `swift test`. STATUS is the exit status of `swift test`, empty if it
was stopped. KNOWN names the tests that may fail. Exit status 0 only if every listed test ran and no other one failed.
"""

import argparse
import collections
import os
import re
import sys
from pathlib import Path

TEST_ID = re.compile(r"\w+\.\w+/\w+")
EVENT = re.compile(r"Test Case '-\[(\w+\.\w+) (\w+)\]' (started|passed|failed|skipped)")
SUITE_EVENT = re.compile(r"Test Suite '([^']+)' (started|passed|failed)")
WORST = ("failed", "skipped", "passed")


def lines(path):
    text = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""
    return [line.strip() for line in text.splitlines() if line.strip()]


def results(log):
    found = collections.defaultdict(set)
    for line in log:
        for suite, test, event in EVENT.findall(line):
            found[f"{suite}/{test}"].add(event)
    return {test: next((status for status in WORST if status in events), "started") for test, events in found.items()}


def suites(log, ran):
    """The suites that never ended, and those that failed although none of their tests did."""
    open_suites, failed = collections.Counter(), set()
    for line in log:
        for suite, event in SUITE_EVENT.findall(line):
            open_suites[suite] += 1 if event == "started" else -1
            if event == "failed":
                failed.add(suite)
    classes = {test.split(".")[1].split("/")[0] for test in ran}
    explained = {test.split(".")[1].split("/")[0] for test, status in ran.items() if status == "failed"}
    return sorted(suite for suite, count in open_suites.items() if count > 0), sorted((failed & classes) - explained)


def report(listed, log, status, known):
    ran = results(log)
    unfinished, unexplained = suites(log, ran)
    tests = {line for line in listed if TEST_ID.fullmatch(line)}
    names = collections.defaultdict(list)
    for test in sorted(tests | set(ran)):
        names[ran.get(test, "missing")].append(test)
    counts = {name: len(names[name]) for name in WORST}
    problems = [
        ("Failed", [test for test in names["failed"] if test not in known]),
        ("Skipped", names["skipped"]),
        ("Started, but never ended", names["started"]),
        ("Did not run", names["missing"]),
        ("Suite that never ended", unfinished),
        ("Suite that failed outside its tests", unexplained),
        ("Ran, but is not in the list of tests", sorted(set(ran) - tests)),
        ("In the list of tests, but cannot be read", sorted(set(listed) - tests)),
        ("In the list of known failures, but there is no such test", sorted(known - tests) if tests else []),
    ]
    if not tests:
        problems.append(("The list of tests is empty", ["the tests could not be built or listed"]))
    if status != ("1" if names["failed"] else "0"):
        problems.append(("The test run ended in another way than its results say", [f"exit status {status or 'missing'}"]))
    notes = [
        ("Known failure", [test for test in names["failed"] if test in known]),
        ("Known failure that passed this time", [test for test in names["passed"] if test in known]),
    ]
    total = f"{sum(counts.values())} of {len(tests)} tests ran: " + ", ".join(f"{counts[name]} {name}" for name in reversed(WORST))
    return total, [problem for problem in problems if problem[1]], [note for note in notes if note[1]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("listed", "log", "known"):
        parser.add_argument(f"--{name}", type=Path, required=True)
    parser.add_argument("--status", required=True)
    parser.add_argument("--annotations", type=int, default=10, help="how many names GitHub shows at the top of the run")
    parser.add_argument("--names", type=int, default=500, help="how many names the summary shows, because GitHub refuses a long one")
    args = parser.parse_args()

    known = {line for line in lines(args.known) if not line.startswith("#")}
    total, problems, notes = report(lines(args.listed), lines(args.log), args.status, known)
    text = [f"**{'Failed' if problems else 'Passed'}.** {total}", ""]
    text += [f"- {label}: `{name}`" for label, names in problems + notes for name in names]
    print("\n".join(text))
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a", encoding="utf-8") as file:
            file.write("\n".join(text[:args.names + 2]) + "\n")
            if len(text) > args.names + 2:
                file.write(f"- And {len(text) - args.names - 2} more, which the log of this step names\n")
    if os.environ.get("GITHUB_ACTIONS"):
        shown = [f"::error::{label}: {name}" for label, names in problems for name in names]
        print("\n".join(shown[:args.annotations] + [f"::notice::{label}: {name}" for label, names in notes for name in names]))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
