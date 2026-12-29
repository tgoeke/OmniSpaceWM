import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
KNOWN = ["OmniWMTests.FloatingCloseFocusTests/testCloseAndFocusNotificationsInEitherOrderKeepThePreviousTile",
         "OmniWMTests.FloatingCloseFocusTests/testFocusDuringReplacementHoldKeepsThePreviousTile"]
OTHER = ["OmniWMTests.OneTests/testFirst", "OmniWMTests.OneTests/testSecond", "OmniWMCatalogTests.TwoTests/testThird"]


def case(test, result, before=""):
    suite, name = test.split("/")
    start = f"Test Case '-[{suite} {name}]' started.\n"
    if result == "failed":
        before += f"/a/b.swift:3: error: -[{suite} {name}] : XCTAssertTrue failed\n"
    return start if result is None else f"{start}{before}Test Case '-[{suite} {name}]' {result} (0.001 seconds).\n"


def bundle(cases, failures, name="All tests", executed=5, end="failed"):
    time = "at 2026-12-28 12:00:00.000"
    total = f"\t Executed {executed} tests, with {failures} failure{'' if failures == 1 else 's'} (0 unexpected) in 0.1 (0.1) seconds\n"
    return (f"Test Suite '{name}' started {time}.\nTest Suite 'Some.xctest' started {time}.\n{cases}"
            f"Test Suite 'Some.xctest' {end} {time}.\n{total}Test Suite '{name}' {end} {time}.\n{total}")


# Two live tests, and three that are always built.
SOURCE = """#if DEBUG || OMNIWM_LIVE_CHECKS
    func testDebug() {}
#endif
#if OMNIWM_LIVE_CHECKS && OTHER
    #if DEBUG
    func testLive() async throws {}
    #endif
    func testToo() {}
#else
    func testElse() {}
#endif
    func testAlways() {}
"""


class ReportTests(unittest.TestCase):
    def report(self, results, status, listed=None, inside="", more=0, extra="", known=None, environment=None):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            (directory / "listed").write_text("\n".join(KNOWN + OTHER if listed is None else listed) + "\n")
            if results is not None:
                # As XCTest counts them, except for the failures in `extra`.
                failures = sum(result[1] == "failed" for result in results)
                cases = "".join(case(*result) for result in results)
                (directory / "log").write_text("Build complete!\n" + bundle(cases + inside, failures + more, end="failed" if failures else "passed") + extra)
            names = directory / "known"
            names.write_text("# A comment\n" + "\n".join(KNOWN if known is None else known) + "\n")
            (directory / "sources").mkdir()
            (directory / "sources/SomeTests.swift").write_text(SOURCE)
            summary = directory / "summary"
            result = subprocess.run(
                [sys.executable, ROOT / "Scripts/test_report.py", "--listed", directory / "listed", "--log", directory / "log",
                 "--status", status, "--known", names, "--sources", directory / "sources"],
                capture_output=True, text=True,
                env={**{key: value for key, value in os.environ.items() if not key.startswith("GITHUB_")},
                     "GITHUB_STEP_SUMMARY": str(summary), **(environment or {})},
            )
            self.assertEqual(result.stderr, "")
            self.summary = summary.read_text()
            self.assertIn("Left out: 2 live tests, which depend on", self.summary)
            self.assertNotIn("- Left out: ", self.summary)
            return result.returncode, result.stdout

    def results(self, **changes):
        return [(test, changes.get(test.split("/")[1], "passed")) for test in KNOWN + OTHER]

    def test_all_passed_names_the_known_failures_that_did_not_fail(self):
        code, text = self.report(self.results(), "0")
        self.assertEqual(code, 0, text)
        self.assertIn("**Passed.** 5 of 5 tests ran: 5 passed, 0 skipped, 0 failed", text)
        self.assertEqual(text, self.summary + "- Left out: `SomeTests.swift: testLive`\n- Left out: `SomeTests.swift: testToo`\n")
        for test in KNOWN:
            self.assertIn(f"- Known failure that passed this time: `{test}`", text)

    def test_known_failures_count_as_passed_and_are_named(self):
        changes = {test.split("/")[1]: "failed" for test in KNOWN}
        code, text = self.report(self.results(**changes), "1")
        self.assertEqual(code, 0, text)
        self.assertIn("**Passed.** 5 of 5 tests ran: 3 passed, 0 skipped, 2 failed", text)
        for test in KNOWN:
            self.assertIn(f"- Known failure: `{test}`", text)

    def test_any_other_result_fails_and_is_named(self):
        first = OTHER[0]
        name = first.split("/")[1]
        cases = [
            (self.results(**{name: "failed"}), "1", f"- Failed: `{first}`"),
            (self.results(**{name: "skipped"}), "0", f"- Skipped: `{first}`"),
            (self.results(**{name: None}), "1", f"- Started, but never ended: `{first}`"),
            ([result for result in self.results() if result[0] != first], "0", f"- Did not run: `{first}`"),
            (self.results() + [(first, "failed")], "1", f"- Failed: `{first}`"),
            (self.results() + [("OmniWMTests.OneTests/testNew", "passed")], "0",
             "- Ran, but is not in the list of tests: `OmniWMTests.OneTests/testNew`"),
        ]
        for results, status, expected in cases:
            with self.subTest(expected=expected, status=status):
                code, text = self.report(results, status)
                self.assertEqual(code, 1, text)
                self.assertIn("**Failed.**", text)
                self.assertIn(expected, text)

    def test_the_exit_status_must_fit_the_results(self):
        known = {KNOWN[0].split("/")[1]: "failed"}
        for changes, status in (({}, "1"), ({}, ""), ({}, "139"), (known, "0"), (known, "139"), (known, "")):
            with self.subTest(changes=changes, status=status):
                code, text = self.report(self.results(**changes), status)
                self.assertEqual(code, 1, text)
                self.assertIn(f"exit status {status or 'missing'}", text)

    def test_without_known_failures_only_exit_status_0_passes(self):
        self.assertEqual(self.report(self.results(), "0", known=[])[0], 0)
        name = OTHER[0].split("/")[1]
        for changes in ({}, {name: "failed"}, {name: "skipped"}, {name: None}):
            for status in ("1", "2", "139", ""):
                with self.subTest(changes=changes, status=status):
                    code, text = self.report(self.results(**changes), status, known=[])
                    self.assertEqual(code, 1, text)
                    self.assertIn(f"- The test run did not end with exit status 0: `exit status {status or 'missing'}`", text)

    def test_a_known_failure_hides_no_failure_outside_it(self):
        results = self.results(**{KNOWN[0].split("/")[1]: "failed"})
        self.assertEqual(self.report(results, "1")[0], 0)
        other = "/a/b.swift:3: error: {} : failed - outside\n"
        cases = [
            # Outside a test: in the same class, in another one, and in a way that names neither.
            *(dict(inside=other.format(name), more=1) for name in ("FloatingCloseFocusTests", "+[FloatingCloseFocusTests tearDown]", "OneTests")),
            dict(more=1),
            # XCTest names a test that passed, or did not even run.
            *(dict(inside=other.format(f"-[{name}]"), more=1) for name in (OTHER[0].replace("/", " "), "OmniWMTests.Unknown testIt")),
            # In another bundle, also without a test.
            dict(extra=bundle("", 1, executed=0)),
            dict(extra=bundle(other.format("OneTests"), 1, name="Selected tests")),
            # More errors than XCTest counted.
            dict(more=-1),
        ]
        for changes in cases:
            with self.subTest(**changes):
                code, text = self.report(results, "1", **changes)
                self.assertEqual(code, 1, text)
                counted = 1 + changes.get("more", 1)
                self.assertIn(f"- Failure outside the tests that failed: `XCTest counted {counted} failures, and the failed tests explain 1`", text)
                for line in changes.get("inside", "").splitlines():
                    self.assertIn(f"- Failure outside the tests that failed: `{line}`", text)

    def test_each_failure_of_a_known_test_counts(self):
        again = f"/a/b.swift:9: error: -[{KNOWN[0].replace('/', ' ')}] : XCTAssertNil failed\nwith a second line\n"
        results = self.results()
        results[0] = (KNOWN[0], "failed", again)
        self.assertEqual(self.report(results, "1", more=1)[0], 0)
        self.assertEqual(self.report(results, "1", more=2)[0], 1)

    def test_every_suite_ends_with_a_total(self):
        started, ended = (f"Test Suite 'All tests' {event} at 2026-12-28 12:00:00.000.\n" for event in ("started", "passed"))
        for extra, expected in ((started, "Suite that never ended"), (started + ended, "Suite that ended without a total"),
                                (started + ended + bundle("", 0, end="passed"), "Suite that ended without a total")):
            code, text = self.report(self.results(), "0", extra=extra)
            self.assertEqual(code, 1, text)
            self.assertIn(f"- {expected}: `All tests`", text)
        # Other output can come between the two lines, and XCTest also counts skipped tests there.
        total = "Executed 1 test, with 1 test skipped and 0 failures (0 unexpected) in 0.000 (0.001) seconds\n"
        self.assertEqual(self.report(self.results(), "0", extra=f"{started}{ended}other output\n{total}")[0], 0)

    def test_a_known_failure_hides_no_crash_after_the_last_test(self):
        results = self.results(**{KNOWN[0].split("/")[1]: "failed"})
        for crash in ("error: Process '/a/xctest /b/OmniWMTests.xctest' exited with unexpected signal code 6",
                      "error: Exited with unexpected signal code 11"):
            code, text = self.report(results, "1", extra=crash + "\n")
            self.assertEqual(code, 1, text)
            self.assertIn(f"- The test program crashed: `{crash}`", text)

    def test_without_tests_it_fails(self):
        for results in (None, [], self.results()):
            code, text = self.report(results, "0", listed=[])
            self.assertEqual(code, 1, text)
            self.assertIn("The list of tests is empty", text)
        code, text = self.report(None, "")
        self.assertEqual(code, 1, text)
        self.assertEqual(text.count("- Did not run: "), 5)

    def test_unreadable_and_outdated_names_fail(self):
        code, text = self.report(self.results(), "0", listed=KNOWN + OTHER + ["OmniWMTests.NewStyle/works()"])
        self.assertEqual(code, 1, text)
        self.assertIn("cannot be read: `OmniWMTests.NewStyle/works()`", text)
        code, text = self.report(self.results(), "0", known=["OmniWMTests.OneTests/testRenamed"])
        self.assertEqual(code, 1, text)
        self.assertIn("there is no such test: `OmniWMTests.OneTests/testRenamed`", text)

    def test_a_result_after_other_output_in_the_same_line_counts(self):
        results = [(test, "passed", "output without an end of line") for test in KNOWN + OTHER]
        self.assertEqual(self.report(results, "0")[0], 0)

    def test_github_shows_only_the_first_names_at_the_top(self):
        tests = [f"OmniWMTests.ManyTests/test{number:02}" for number in range(12)]
        code, text = self.report([(test, "failed") for test in tests], "1", listed=tests, known=[],
                                 environment={"GITHUB_ACTIONS": "true"})
        self.assertEqual(code, 1)
        self.assertEqual(text.count("::error::Failed: "), 10)
        self.assertEqual(text.count("- Failed: `"), 12)

    def test_the_summary_stays_short_enough_for_github(self):
        tests = [f"OmniWMTests.ManyTests/test{number:05}" for number in range(12000)]
        code, text = self.report([], "139", listed=tests, known=[])
        self.assertEqual(code, 1)
        self.assertEqual(text.count("- Did not run: "), 12000)
        self.assertLess(len(self.summary), 1_000_000)
        self.assertEqual(self.summary.count("- Did not run: "), 500)
        self.assertTrue(self.summary.endswith("- And 11501 more, which the log of this step names\n"), self.summary[-200:])

    def test_no_test_may_fail_at_present(self):
        lines = (ROOT / "Scripts/known-test-failures.txt").read_text().splitlines()
        self.assertEqual([line for line in lines if not line.startswith("#")], [])


class PythonReportTests(unittest.TestCase):
    def report(self, *folders):
        with tempfile.TemporaryDirectory() as tmp:
            for number, body in enumerate(folders):
                folder = Path(tmp) / f"folder{number}"
                folder.mkdir()
                if body is not None:
                    (folder / f"test_{number}.py").write_text(f"import unittest\nclass Tests(unittest.TestCase):\n    {body}\n")
            summary = Path(tmp) / "summary"
            result = subprocess.run(
                [sys.executable, ROOT / "Scripts/python_test_report.py", *(f"folder{number}" for number in range(len(folders)))],
                capture_output=True, text=True, cwd=tmp, env={**os.environ, "GITHUB_STEP_SUMMARY": str(summary)},
            )
            self.assertEqual(result.stdout, summary.read_text())
            return result.returncode, result.stdout

    def test_only_a_run_of_every_test_passes(self):
        good = "def test_good(self): pass"
        self.assertEqual(self.report(good, good)[0], 0)
        cases = [
            ("def test_bad(self): self.fail()", "- Failed: `test_1.Tests.test_bad`"),
            ("def test_bad(self): raise OSError", "- Failed: `test_1.Tests.test_bad`"),
            ("def test_bad(self): self.skipTest('no reason')", "- Skipped: `test_1.Tests.test_bad`: no reason"),
            ("test_bad = unittest.expectedFailure(lambda self: self.fail())", "- Failed, as was expected: `test_1.Tests"),
            ("test_bad = unittest.expectedFailure(lambda self: None)", "- Passed, but was expected to fail: `test_1.Tests"),
            ("def test_bad(self) pass", "- Failed: `unittest.loader._FailedTest.test_1`"),
            (None, "- No tests: `folder1`"),
        ]
        for body, expected in cases:
            with self.subTest(expected=expected):
                code, text = self.report(good, body)
                self.assertEqual(code, 1, text)
                self.assertIn(expected, text)
                self.assertIn("**Passed.** 1 Python tests ran in `folder0`", text)


class ResourceTests(unittest.TestCase):
    SCRIPT = ROOT / "Scripts/watch-resources.sh"

    def test_report_gives_the_extremes(self):
        with tempfile.TemporaryDirectory() as tmp:
            file = Path(tmp) / "resources"
            missing = subprocess.run([self.SCRIPT, "report", file], check=True, capture_output=True, text=True).stdout
            self.assertEqual(missing, "Memory and storage were not measured.\n")
            file.write_text("2048  10240\n")
            unreadable = subprocess.run([self.SCRIPT, "report", file], check=True, capture_output=True, text=True).stdout
            self.assertIn("Memory and storage could not be read.\n", unreadable)
            file.write_text("2048 0 10240\n4096 512 5120\n1024 0 7168\n10")
            said = subprocess.run([self.SCRIPT, "report", file], check=True, capture_output=True, text=True).stdout
        self.assertIn("At most 4.0 GB of memory and 0.5 GB of swap were used. "
                      "10.0 GB of storage were free at first, and at least 5.0 GB later.\n", said)

    def test_other_words_are_refused(self):
        for arguments in ([], ["watch"], ["other", "file"]):
            self.assertEqual(subprocess.run([self.SCRIPT, *arguments], capture_output=True).returncode, 64)


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.text = (ROOT / ".github/workflows/app-check.yml").read_text()
        self.code = "\n".join(line for line in self.text.splitlines() if not line.lstrip().startswith("#"))

    def run_step(self, name, directory=None, **environment):
        script = self.code.split(f"- name: {name}", 1)[1].split("run: |\n", 1)[1].split("\n      - ", 1)[0]
        return subprocess.run(["bash", "-e", "-o", "pipefail", "-c", script], capture_output=True, text=True, cwd=directory,
                              env={"PATH": os.environ["PATH"], **environment})

    def test_only_pushes_to_branches_start_it(self):
        triggers = self.code.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertEqual(triggers.strip("\n"), "  push:\n    branches: ['**']")
        self.assertNotIn("pull_request", self.code)

    def test_it_runs_only_in_the_virtual_mac_and_fails_when_turned_off(self):
        self.assertEqual(re.findall(r"runs-on: (.+)", self.code),
                         ["${{ vars.APP_CHECK_RUNNER == 'omnispacewm-virtual-mac' && 'omnispacewm-virtual-mac' || 'ubuntu-latest' }}"])
        # GitHub counts a skipped job as passed.
        self.assertNotRegex(self.code, r"(?m)^    if:")
        for machine, message in (("github-hosted", "Set the repository variable APP_CHECK_RUNNER"),
                                 ("", "This is not our virtual Mac"), ("other", "This is not our virtual Mac")):
            result = self.run_step("Is this a machine", MACHINE=machine)
            self.assertEqual(result.returncode, 1)
            self.assertIn(f"::error::{'Nothing was checked. ' if 'Set' in message else ''}{message}", result.stdout)
        for path in (ROOT / ".github/workflows").iterdir():
            if path.name != "app-check.yml":
                self.assertNotRegex(path.read_text(), "virtual-mac|APP_CHECK_RUNNER|self-hosted", path.name)

    def test_it_can_only_read_and_knows_no_secret(self):
        self.assertIn("\npermissions:\n  contents: read\n", self.code)
        self.assertEqual(self.code.count("permissions:"), 1)
        self.assertNotRegex(self.code, r"secrets|write|github\.token|environment:")
        self.assertIn("persist-credentials: false", self.code)

    def test_actions_are_pinned_to_a_commit(self):
        actions = re.findall(r"uses: (\S+)", self.code)
        self.assertTrue(actions)
        for action in actions:
            self.assertRegex(action, r"^actions/[a-z-]+@[0-9a-f]{40}$")

    def test_the_machine_is_asked_first_and_the_commit_before_any_code_runs(self):
        order = ["Is this a machine that is thrown away?", "actions/checkout@", "Is this the commit that was pushed?", "./Scripts/",
                 "make setup", "make format-check lint", "python_test_report.py Tests/DevToolingTests Tests/KittyControlTests",
                 "make build", "--build-tests", "test list", " test --skip-build", "Scripts/test_report.py"]
        places = [self.code.index(text) for text in order]
        self.assertEqual(places, sorted(places))
        self.assertIn('[[ "$virtual" == 1 && "$MACHINE" == self-hosted && -f "$mark" ]] ||', self.code)

    def test_no_failure_is_hidden(self):
        self.assertIn("        shell: bash\n", self.code)
        self.assertNotIn("continue-on-error", self.code)
        self.assertEqual(self.code.count("if: always()"), 2)

    def test_nothing_runs_from_a_folder_that_was_not_checked(self):
        checked = self.code.split("- name: Is this the commit that was pushed?\n", 1)[1]
        self.assertTrue(checked.startswith("        id: commit\n"))
        self.assertEqual(re.findall(r" if: (.+)", self.code), ["always() && steps.commit.outcome == 'success'"] * 2)

    def test_only_the_commit_that_was_pushed_is_checked(self):
        with tempfile.TemporaryDirectory() as tmp:
            git = ["git", "-C", tmp, "-c", "user.name=x", "-c", "user.email=x@example.com", "-c", "commit.gpgsign=false"]
            subprocess.run([*git, "init", "-q"], check=True)
            subprocess.run([*git, "commit", "-q", "--allow-empty", "-m", "x"], check=True)
            commit = subprocess.run([*git, "rev-parse", "HEAD"], check=True, capture_output=True, text=True).stdout.strip()
            name = "Is this the commit that was pushed?"
            self.assertEqual(self.run_step(name, tmp, GITHUB_SHA=commit).returncode, 0)
            result = self.run_step(name, tmp, GITHUB_SHA="0" * 40)
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"::error::This run is for commit 000000000, but {commit[:9]} was checked out.", result.stdout)

    def test_no_command_hides_its_failure(self):
        self.assertEqual(re.findall(r"\|\| (?!\{|status=\$\?|virtual=.no answer.|'ubuntu-latest' )(.+)", self.code), [])


if __name__ == "__main__":
    unittest.main()
