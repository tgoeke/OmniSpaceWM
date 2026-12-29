import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "Scripts" / "open-pull-request.sh"
ADDRESS = "git@github.com:tgoeke/OmniSpaceWM.git"
URL = "https://github.com/tgoeke/OmniSpaceWM/pull/1"
STAND_IN = f"""#!{sys.executable}
import json, os, subprocess, sys
if sys.argv[1] == "api":
    place = "repos/tgoeke/OmniSpaceWM/git/ref/"
    if (os.environ.get("GH_HOST"), os.environ.get("GH_REPO")) != ("github.com", None) or sys.argv[3] != "--jq":
        sys.exit("wrong question")
    if not sys.argv[2].startswith(place):
        sys.exit("wrong repository")
    ref = "refs/" + sys.argv[2].removeprefix(place)
    found = subprocess.run(
        ["git", "-C", os.environ["GITHUB"], "show-ref", "--verify", "--hash", ref], text=True, capture_output=True,
    )
    if found.returncode:
        sys.exit("gh: Not Found (HTTP 404)")
    answer = {{"ref": ref, "node_id": "a node", "object": {{"sha": found.stdout.strip(), "type": "commit"}}}}
    for name in sys.argv[4].removeprefix(".").split("."):
        answer = answer[name]
    print(answer)
    sys.exit()
with open(os.environ["GH_CALLS"], "a") as calls:
    calls.write(json.dumps({{
        "arguments": sys.argv[1:],
        "text": sys.stdin.read(),
        "host": os.environ.get("GH_HOST"),
        "repository": os.environ.get("GH_REPO"),
    }}) + "\\n")
print("{URL}")
sys.exit(int(os.environ.get("GH_STATUS", "0")))
"""


class OpenPullRequestTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="open-pull-request-tests-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        programs = self.root / "programs"
        programs.mkdir()
        (programs / "gh").write_text(STAND_IN)
        (programs / "gh").chmod(0o755)
        self.calls = self.root / "calls"
        self.environment = {
            name: value for name, value in os.environ.items() if not name.startswith(("GIT_", "GH_"))
        }
        self.environment.update(
            HOME=str(self.root),
            PATH=f"{programs}:{os.environ['PATH']}",
            GH_CALLS=str(self.calls),
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="Test",
            GIT_AUTHOR_EMAIL="test@example.invalid",
            GIT_COMMITTER_NAME="Test",
            GIT_COMMITTER_EMAIL="test@example.invalid",
        )
        self.github = self.root / "github"
        self.environment["GITHUB"] = str(self.github)
        self.git(self.root, "init", "--quiet", "--bare", str(self.github))
        self.app = self.repository("app", ["dev", "main"])
        self.git(self.app, "switch", "--quiet", "--create", "a-change", "dev")
        self.commit(self.app)
        self.push(self.app, "a-change")
        self.text = self.root / "text.md"
        self.text.write_text("## What Changed\n\nA script.\n")

    def git(self, folder, *arguments):
        return subprocess.run(
            ["git", "-c", "maintenance.auto=false", "-c", "gc.auto=0", "-C", str(folder), *arguments],
            env=self.environment, text=True, capture_output=True, check=True,
        ).stdout.strip()

    def repository(self, name, branches, local=None):
        folder = self.root / name
        self.git(self.root, "init", "--quiet", f"--initial-branch={local or branches[0]}", str(folder))
        self.git(folder, "remote", "add", "origin", ADDRESS)
        # Git asks the local copy, while the address stays the one of GitHub.
        self.git(folder, "config", f"url.{self.github}.insteadOf", ADDRESS)
        self.commit(folder)
        for branch in branches:
            name_here = local or branch
            if not local and branch != branches[0]:
                self.git(folder, "branch", branch)
            self.git(folder, "push", "--quiet", "--set-upstream", "origin", f"{name_here}:refs/heads/{branch}")
        return folder

    def commit(self, folder):
        with (folder / "file.txt").open("a") as file:
            file.write(f"{folder.name}\n")
        self.git(folder, "add", "--all")
        self.git(folder, "commit", "--quiet", "--message", "Change a file")

    def push(self, folder, branch):
        self.git(folder, "push", "--quiet", "origin", f"HEAD:refs/heads/{branch}")

    def run_script(self, *extra, folder=None, base="dev", head="a-change", title="Add a script", **environment):
        return subprocess.run(
            ["/bin/bash", str(SCRIPT), "--base", base, "--head", head, "--title", title,
             "--body-file", str(self.text), *extra],
            cwd=folder or self.app, env={**self.environment, **environment}, text=True, capture_output=True,
        )

    def opened(self):
        return [json.loads(line) for line in self.calls.read_text().splitlines()] if self.calls.exists() else []

    def assert_opened(self, result, base, head, title="Add a script"):
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), URL)
        self.assertEqual(self.opened(), [{
            "arguments": [
                "pr", "create", "--repo", "tgoeke/OmniSpaceWM", "--base", base, "--head", head,
                "--title", title, "--body-file", "-",
            ],
            "text": self.text.read_text(),
            "host": "github.com",
            "repository": None,
        }])

    def assert_refused(self, result, message, status=1):
        self.assertEqual(result.returncode, status, result.stderr)
        self.assertIn(message, result.stderr)
        self.assertEqual(self.opened(), [])

    def test_opens_in_our_repository(self):
        self.assert_opened(self.run_script(), "dev", "a-change")

    def test_the_environment_cannot_change_the_target(self):
        result = self.run_script(GH_REPO="OmniNull/OmniWM", GH_HOST="example.invalid")
        self.assert_opened(result, "dev", "a-change")

    def test_accepts_our_repository_by_name(self):
        self.assert_opened(self.run_script("--repo", "tgoeke/OmniSpaceWM"), "dev", "a-change")

    def test_refuses_another_target(self):
        for target in ("OmniNull/OmniWM", "someone/OmniSpaceWM", "example.invalid/tgoeke/OmniSpaceWM", ""):
            with self.subTest(target=target):
                self.assert_refused(self.run_script("--repo", target), "the target must be tgoeke/OmniSpaceWM")

    def test_refuses_a_clone_of_another_repository(self):
        self.git(self.app, "remote", "set-url", "origin", "https://github.com/OmniNull/OmniWM.git")
        self.assert_refused(self.run_script(), "origin of this repository is not tgoeke/OmniSpaceWM")

    def test_refuses_a_folder_without_a_repository(self):
        self.assert_refused(self.run_script(folder=self.root), "not in a Git repository")

    def test_refuses_another_base(self):
        for base in ("orig", "a-change", "other", "Main"):
            with self.subTest(base=base):
                self.assert_refused(self.run_script(base=base), "is not a branch that takes pull requests")

    def test_only_dev_goes_into_main(self):
        self.assert_refused(self.run_script(base="main"), "only dev goes into main")
        self.assert_refused(self.run_script(base="docs", head="dev"), "dev goes only into main")
        self.git(self.app, "switch", "--quiet", "dev")
        self.commit(self.app)
        self.push(self.app, "dev")
        self.assertEqual(self.git(self.app, "rev-list", "--count", "origin/main..origin/dev"), "1")
        self.assert_opened(self.run_script(base="main", head="dev"), "main", "dev")

    def test_dev_goes_from_the_folder_that_has_it(self):
        self.git(self.app, "switch", "--quiet", "dev")
        self.commit(self.app)
        self.push(self.app, "dev")
        self.assertEqual(self.git(self.app, "rev-list", "--count", "origin/main..origin/dev"), "1")
        other = self.root / "a worktree"
        self.git(self.app, "worktree", "add", "--quiet", "--track", "-b", "release-prep", str(other), "origin/dev")
        self.commit(other)
        self.assert_refused(self.run_script(folder=other, base="main", head="dev"), "Push or pull first")
        self.assert_opened(self.run_script(base="main", head="dev"), "main", "dev")

    def test_refuses_the_other_main_branches_as_head(self):
        for head in ("main", "orig", "ospark", "osrec", "config", "docs"):
            with self.subTest(head=head):
                self.assert_refused(self.run_script(head=head), "is not a branch for a change")

    def test_refuses_a_head_of_someone_else_or_an_option(self):
        for head in ("someone:a-change", "--web", "a..b", "a-change#2", "fix/someone@example.org"):
            with self.subTest(head=head):
                result = self.run_script(head=head)
                self.assert_refused(result, "the name of the branch is not valid")
                self.assertNotIn(head, result.stdout + result.stderr)

    def test_other_repositories_with_other_local_names(self):
        for base in ("ospark", "osrec", "config", "docs"):
            with self.subTest(base=base):
                self.calls.unlink(missing_ok=True)
                folder = self.repository(base, [base], local="main")
                self.git(folder, "switch", "--quiet", "--create", "local-name")
                self.commit(folder)
                self.git(folder, "push", "--quiet", "--set-upstream", "origin", f"HEAD:refs/heads/{base}-change")
                self.assert_opened(self.run_script(folder=folder, base=base, head=f"{base}-change"), base, f"{base}-change")

    def test_refuses_a_base_of_another_local_repository(self):
        self.repository("ospark", ["ospark"], local="main")
        self.assert_refused(self.run_script(base="ospark"), "no local branch here follows ospark")

    def test_refuses_a_head_that_is_not_pushed(self):
        self.git(self.app, "switch", "--quiet", "--create", "local-only")
        self.assert_refused(self.run_script(head="local-only"), "GitHub did not give the newest commit of local-only")
        self.git(self.app, "switch", "--quiet", "a-change")
        self.commit(self.app)
        self.assert_refused(self.run_script(), "Push or pull first")

    def test_refuses_a_head_that_is_not_checked_out_here(self):
        self.git(self.app, "switch", "--quiet", "dev")
        self.assert_refused(self.run_script(), "run it in the folder of a-change")

    def test_asks_github_and_not_a_mirror(self):
        mirror = self.root / "mirror"
        self.git(self.root, "clone", "--quiet", "--bare", str(self.github), str(mirror))
        self.git(self.app, "config", "--unset", f"url.{self.github}.insteadOf")
        self.git(self.app, "config", f"url.{mirror}.insteadOf", ADDRESS)
        self.commit(self.app)
        self.push(self.app, "a-change")
        self.assert_refused(self.run_script(), "Push or pull first")

    def during_the_status(self, *arguments):
        git = shutil.which("git", path=self.environment["PATH"])
        wrapper = self.root / "programs" / "git"
        wrapper.write_text(
            f'#!/bin/bash\ncase " $* " in *" status "*) {shlex.join([git, *arguments])} ;; esac\nexec "{git}" "$@"\n'
        )
        wrapper.chmod(0o755)

    def test_refuses_a_commit_made_during_the_checks(self):
        self.during_the_status("-C", str(self.app), "commit", "--quiet", "--allow-empty", "-m", "New")
        self.assert_refused(self.run_script(), "Push or pull first")

    def test_refuses_a_commit_pushed_by_someone_else_during_the_checks(self):
        self.commit(self.app)
        self.push(self.app, "elsewhere")
        commit = self.git(self.app, "rev-parse", "HEAD")
        self.git(self.app, "reset", "--quiet", "--hard", "HEAD~1")
        self.during_the_status("-C", str(self.github), "update-ref", "refs/heads/a-change", commit)
        self.assert_refused(self.run_script(), "Push or pull first")

    def test_refuses_an_unfinished_rebase(self):
        self.git(self.app, "switch", "--quiet", "dev")
        (self.app / "file.txt").write_text("another line\n")
        self.git(self.app, "commit", "--quiet", "--all", "--message", "Conflict")
        other = self.root / "a worktree"
        self.git(self.app, "worktree", "add", "--quiet", str(other), "a-change")
        for kind in ("--merge", "--apply"):
            with self.subTest(kind=kind):
                with self.assertRaises(subprocess.CalledProcessError):
                    self.git(other, "rebase", kind, "dev")
                # The commit is the one on GitHub, and nothing is changed.
                self.git(other, "checkout", "--quiet", "--force", "--detach", "a-change")
                self.assert_refused(self.run_script(folder=other), "no branch is checked out")
                for record in (self.app / ".git/worktrees").glob("*/rebase-*/head-name"):
                    record.chmod(0)
                self.assert_refused(self.run_script(folder=other), "no branch is checked out")
                self.assert_refused(self.run_script(), "run it in the folder of a-change")
                for record in (self.app / ".git/worktrees").glob("*/rebase-*/head-name"):
                    record.chmod(0o644)
                self.git(other, "rebase", "--abort")
        self.assert_opened(self.run_script(folder=other), "dev", "a-change")

    def test_refuses_when_github_does_not_answer(self):
        self.github.rename(self.root / "gone")
        self.assert_refused(self.run_script(), "GitHub did not give the newest commit")

    def test_refuses_uncommitted_changes(self):
        (self.app / "new.txt").write_text("new\n")
        self.assert_refused(self.run_script(), "there are uncommitted changes")
        self.git(self.app, "config", "status.showUntrackedFiles", "no")
        self.assert_refused(self.run_script(), "there are uncommitted changes")
        (self.app / "new.txt").unlink()
        (self.app / "file.txt").write_text("changed\n")
        self.assert_refused(self.run_script(), "there are uncommitted changes")

    def test_refuses_private_details_without_repeating_them(self):
        private = {
            "a home folder path": ["/Users/someone/file", "file:///Users/someone", "/home/someone/x", "-Users-someone-x",
                                   "~someone/Library/Logs", r"C:\Users\someone\file", r"C:\\Users\\someone"],
            "a planning number": ["S98.76", "S9Z.87", "s98.76", "(S9Z.87)", "_S98.76_"],
            "an e-mail address": ["someone@example.com", "<a.b+c@mail.example.org>"],
            "a home network address": [
                "10.0.0.1", "192.168.1.20:8080", "172.16.0.1", "172.31.255.1", "100.64.0.1", "169.254.1.1.",
                "fe80::1", "fd12:3456::1", "a0:b1:c2:d3:e4:f5",
                "02-00-5E-10-00-01", "MAC:02-00-5E-10-00-01", "MAC:a0:b1:c2:d3:e4:f5",
                "EUI-48:02-00-5E-10-00-01", "EUI-48:02:00:5E:10:00:01",
                "IPv6:fd12:3456::1", "printer.local", "http://nas.lan/", "wiki.home.example.org",
            ],
        }
        for kind, examples in private.items():
            for example in examples:
                with self.subTest(example=example):
                    self.text.write_text(f"First line\nSee {example} there\n")
                    result = self.run_script()
                    self.assert_refused(result, f"{kind} in the text, line 2")
                    self.assertNotIn(example, result.stdout + result.stderr)

    def test_refuses_private_details_in_the_title_and_the_branch(self):
        self.assert_refused(self.run_script(title="Finish S98.76"), "a planning number in the title, line 1")
        for head in ("s9z.87", "s9z87-a-change", "app-s987", "fix/s9-87"):
            with self.subTest(head=head):
                self.assert_refused(self.run_script(head=head), "a planning number in the name of the branch")

    def test_allows_numbers_in_the_name_of_the_branch(self):
        for head in ("macos-27", "ranks-4-to-8", "fix-1a-tools", "docs1234"):
            with self.subTest(head=head):
                self.assert_refused(self.run_script(head=head), f"GitHub did not give the newest commit of {head}")

    def test_refuses_when_the_search_for_private_details_fails(self):
        script = self.root / "script.sh"
        text = SCRIPT.read_text()
        search = 'WHERE="$1" /usr/bin/perl'
        self.assertEqual(text.count(search), 1)
        # Only the search in the text fails, not the last one.
        script.write_text(text.replace(search, 'WHERE="$1" "$fake"').replace(
            "private_details() {", 'private_details() {\n  local fake=/usr/bin/perl\n  [ "$1" != "the text" ] || fake=/usr/bin/false', 1))
        result = subprocess.run(
            ["/bin/bash", str(script), "--base", "dev", "--head", "a-change", "--title", "A", "--body-file", str(self.text)],
            cwd=self.app, env=self.environment, text=True, capture_output=True,
        )
        self.assert_refused(result, "the search for private details failed")

    def test_allows_what_only_looks_private(self):
        self.text.write_text(
            "OmniWM 0.9.7, macOS 27.3.1, 10.5 s, IOS98.76 and 1.10.0.0.1\n"
            f"SHA-256 {':'.join(['AB', '0C'] * 16)}\n"
            'email.endsWith("@example.org")\n'
            "~/.config/omnispacewm, ~/.local/bin, .env.local and settings.local.json\n"
            "actions/checkout@v7.0.1, @someone, 172.32.0.1, 8.8.8.8 and 12:30:15\n"
            "~~old/new~~, HEAD~2/file, ~10ms/frame, 2026-12-28-10-30-15, \"a name\" @someone and C:\\Windows\\file\n"
            "`$(touch nothing)` \"quotes\" and \\backslashes\\\n"
        )
        self.assert_opened(self.run_script(title="Fix \"this\" $HOME"), "dev", "a-change", "Fix \"this\" $HOME")

    def test_refuses_an_empty_or_missing_text(self):
        self.text.write_text(" \n\n")
        self.assert_refused(self.run_script(), "is empty")
        self.text.unlink()
        self.assert_refused(self.run_script(), "cannot be read")

    def test_tells_headings_from_text(self):
        for text in ("   ## Tests That Ran\n", "#\n", "## A\n###### B\n", "#\tA\n", "## A\r\n##\r\n"):
            with self.subTest(text=text):
                self.text.write_text(text)
                self.assert_refused(self.run_script(), "has only headings and comments")
        for text in ("#123 fixes a crash\n", "####### seven\n", "All passed.\n\n---\n", "- All tests passed.\n---\n"):
            with self.subTest(text=text):
                self.calls.unlink(missing_ok=True)
                self.text.write_text(text)
                self.assert_opened(self.run_script(), "dev", "a-change")

    def test_wrong_arguments(self):
        self.assert_refused(self.run_script("--merge"), "Unknown argument: --merge", 2)
        self.assert_refused(self.run_script("--repo"), "--repo needs a value", 2)
        self.assert_refused(self.run_script(title=" "), "--title is missing", 2)
        self.assert_refused(self.run_script(title="two\nlines"), "must be one line", 2)
        self.assert_refused(self.run_script(base=""), "--base is missing", 2)

    def test_reports_a_failure_of_gh(self):
        result = self.run_script(GH_STATUS="4")
        self.assertEqual(result.returncode, 1)
        self.assertIn("gh failed", result.stderr)
        self.assertIn("may be open anyway", result.stderr)
        self.assertNotIn("No pull request was opened", result.stderr)

    def test_never_merges(self):
        self.assertEqual(re.findall(r"\bgh (?:api|pr|repo) .*", SCRIPT.read_text()), [
            'gh api "repos/$repository/git/ref/heads/$head" --jq .object.sha)" ||',
            'gh pr create --repo "$repository" --base "$base" --head "$head" --title "$title" --body-file - || {',
        ])

    def test_the_template_asks_for_the_tests(self):
        template = (ROOT / ".github" / "pull_request_template.md").read_text()
        self.assertEqual(re.findall(r"^## (.*)$", template, re.M), ["What Changed", "Tests That Ran", "Tests That Did Not Run"])
        self.text.write_text(template)
        self.assert_refused(self.run_script(), "has only headings and comments")
        self.text.write_text(template.replace("## Tests That Ran\n", "## Tests That Ran\n\nAll passed.\n"))
        self.assert_opened(self.run_script(), "dev", "a-change")


if __name__ == "__main__":
    unittest.main()
