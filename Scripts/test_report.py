"""Name every Swift test that failed, was skipped or did not run, and say whether the whole suite counts as passed.

LISTED is the output of `swift test list`, and LOG that of `swift test`. STATUS is the exit status of `swift test`, empty if it
was stopped. KNOWN names the tests that may fail. Exit status 0 only if every listed test ran and no other one failed.
SOURCES is the folder of the tests. Its live tests, which were not built, are counted and named too.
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
# XCTest names the test in its errors, or only the suite if the fault was outside a test: "error: -[Module.Class test] : ...".
SUITE_ERROR = re.compile(r": error: ([^\s:\[\]]+(?: tests)?) : ")
PROCESS_ERROR = re.compile(r"error: (?:Process '.*' e|E)xited with .*")
CONDITION = re.compile(r"\s*#(if|elseif|else|endif)\b\s*(.*)")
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


def live_tests(directory):
    """The tests that are only built with OMNIWM_LIVE_CHECKS."""
    found = []
    for path in sorted(directory.rglob("*.swift")):
        live = []
        for line in path.read_text(encoding="utf-8").splitlines():
            if match := CONDITION.match(line):
                word, condition = match.groups()
                if word != "if" and live:
                    live.pop()
                if word != "endif":
                    live.append("||" not in condition and re.search(r"(?<!!)\bOMNIWM_LIVE_CHECKS\b", condition) is not None)
            elif any(live) and (match := re.match(r"\s*func (test\w+)\(", line)):
                found.append(f"{path.name}: {match[1]}")
    return found


def suites(log, ran):
    """The suites that never ended, and those that failed outside their tests."""
    open_suites, failed, named = collections.Counter(), set(), set()
    for line in log:
        named.update(SUITE_ERROR.findall(line))
        for suite, event in SUITE_EVENT.findall(line):
            open_suites[suite] += 1 if event == "started" else -1
            if event == "failed":
                failed.add(suite)
    classes = {test.split(".")[1].split("/")[0] for test in ran}
    explained = {test.split(".")[1].split("/")[0] for test, status in ran.items() if status == "failed"}
    outside = ((failed & classes) - explained) | (named & set(open_suites))
    return sorted(suite for suite, count in open_suites.items() if count > 0), sorted(outside)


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
        ("The test program crashed", [match[0] for line in log if (match := PROCESS_ERROR.search(line))]),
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
    for name in ("listed", "log", "known", "sources"):
        parser.add_argument(f"--{name}", type=Path, required=True)
    parser.add_argument("--status", required=True)
    parser.add_argument("--annotations", type=int, default=10, help="how many names GitHub shows at the top of the run")
    parser.add_argument("--names", type=int, default=500, help="how many names the summary shows, because GitHub refuses a long one")
    args = parser.parse_args()

    known = {line for line in lines(args.known) if not line.startswith("#")}
    total, problems, notes = report(lines(args.listed), lines(args.log), args.status, known)
    live = live_tests(args.sources)
    text = [f"**{'Failed' if problems else 'Passed'}.** {total}. Left out: {len(live)} live tests, which depend on the permissions, "
            "programs, displays or speed of a real Mac. The log of this step names them", ""]
    text += [f"- {label}: `{name}`" for label, names in problems + notes for name in names]
    print("\n".join(text + [f"- Left out: `{name}`" for name in live]))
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
