"""Run the Python tests in each FOLDER, and name every one that failed or was skipped.

Exit status 0 only if every folder has tests, and all of them ran and passed.
"""

import argparse
import os
import sys
import unittest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", nargs="+")
    text, problems = [], []
    for folder in parser.parse_args().folder:
        result = unittest.TextTestRunner().run(unittest.TestLoader().discover(folder))
        found = [f"Failed: `{test.id()}`" for test, _ in result.failures + result.errors]
        found += [f"Skipped: `{test.id()}`: {reason}" for test, reason in result.skipped]
        found += [f"Passed, but was expected to fail: `{test.id()}`" for test in result.unexpectedSuccesses]
        found += [f"Failed, as was expected: `{test.id()}`" for test, _ in result.expectedFailures]
        if not result.testsRun:
            found.append(f"No tests: `{folder}`")
        text += [f"**{'Failed' if found else 'Passed'}.** {result.testsRun} Python tests ran in `{folder}`", ""]
        text += [f"- {line}" for line in found] + [""]
        problems += found
    print("\n".join(text))
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a", encoding="utf-8") as file:
            file.write("\n".join(text) + "\n")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
