"""Synthetic regression tests for the rule that skips the app's tests."""

import contextlib
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


HELPERS = Path(__file__).resolve().parents[1]
REPOSITORY = HELPERS.parents[1]


def load_helper(name):
    spec = importlib.util.spec_from_file_location(name, HELPERS / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


scope = load_helper("change_scope")


class PathRuleTests(unittest.TestCase):
    def test_text_and_website_changes_need_no_tests(self):
        for path in ["README.md", "CHANGELOG.md", "docs/index.html", "docs/zh/privacy/index.html",
                     "docs/images/readme/header.jpg", "docs/releases/2.1-20-QUALITY.md",
                     ".github/ISSUE_TEMPLATE/bug_report.yml", ".agents/skills/dailyspend-quality/SKILL.md"]:
            with self.subTest(path=path):
                self.assertFalse(scope.needs_app_tests([path]))

    def test_everything_else_needs_tests(self):
        for path in ["DailySpend/Expense.swift", "DailySpend.xcodeproj/project.pbxproj", "DailySpendTests/README.md",
                     "DailySpendWidget/Info.plist", "DailySpendWidgetExtension.entitlements", ".gitignore",
                     ".github/workflows/ci.yml", "scripts/ci/change_scope.py", "scripts/ci/run_tests.py",
                     "docs/test-receipts/05-cafe-tip.jpg", "docs", "docs.swift", "Docs/index.html", "NewFolder/README.md"]:
            with self.subTest(path=path):
                self.assertTrue(scope.needs_app_tests([path]))

    def test_one_app_file_among_many_texts_needs_tests(self):
        self.assertTrue(scope.needs_app_tests(["README.md", "docs/index.html", "DailySpend/Money.swift"]))

    def test_an_empty_change_needs_tests(self):
        self.assertTrue(scope.needs_app_tests([]))


class GitComparisonTests(unittest.TestCase):
    """Uses throwaway repositories, one of them as `origin`."""

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.origin = Path(self.directory.name) / "origin"
        self.origin.mkdir()
        self.git("init", "--quiet", "--initial-branch=main")
        self.git("config", "uploadpack.allowAnySHA1InWant", "true")
        self.before = self.commit({"README.md": "one", "DailySpend/App.swift": "one", "docs/old name.md": "text"})

    def git(self, *arguments, at=None):
        identity = ["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false"]
        return subprocess.check_output(["git", *identity, *arguments], cwd=at or self.origin, text=True,
                                       stderr=subprocess.DEVNULL).strip()

    def commit(self, files, removed=()):
        for name, text in files.items():
            path = self.origin / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        for name in removed:
            (self.origin / name).unlink()
        self.git("add", "--all")
        self.git("commit", "--quiet", "--message", "fixture")
        return self.git("rev-parse", "HEAD")

    def result(self, event, before="", depth=2):
        """What the workflow would read, from a shallow copy like GitHub's."""
        checkout = Path(self.directory.name) / "checkout"
        self.git("clone", "--quiet", f"--depth={depth}", f"file://{self.origin}", str(checkout), at=self.directory.name)
        output = Path(self.directory.name) / "output"
        environment = {"CHANGE_EVENT": event, "CHANGE_BEFORE": before, "GITHUB_OUTPUT": str(output)}
        previous = os.getcwd()
        os.chdir(checkout)
        try:
            with patch.dict(os.environ, environment), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(scope.main(), 0)
        finally:
            os.chdir(previous)
        return output.read_text()

    def merge(self, files, removed=()):
        self.git("checkout", "--quiet", "-b", "topic")
        self.commit(files, removed)
        self.git("checkout", "--quiet", "main")
        self.git("merge", "--quiet", "--no-ff", "--message", "merge", "topic")

    def test_a_pull_request_with_text_only(self):
        self.merge({"README.md": "two", "docs/index.html": "new"})
        self.assertEqual(self.result("pull_request"), "app=false\n")

    def test_a_pull_request_with_app_code(self):
        self.merge({"README.md": "two", "DailySpend/App.swift": "two"})
        self.assertEqual(self.result("pull_request"), "app=true\n")

    def test_removing_app_code_counts(self):
        self.merge({"README.md": "two"}, removed=["DailySpend/App.swift"])
        self.assertEqual(self.result("pull_request"), "app=true\n")

    def test_moving_app_code_into_the_documents_counts(self):
        self.merge({"docs/App.swift": "one"}, removed=["DailySpend/App.swift"])
        self.assertEqual(self.result("pull_request"), "app=true\n")

    def test_a_pull_request_that_is_not_a_merge_runs_the_tests(self):
        self.commit({"README.md": "two"})
        self.assertEqual(self.result("pull_request"), "app=true\n")

    def test_a_push_covers_all_of_its_commits(self):
        self.commit({"DailySpend/App.swift": "two"})
        self.commit({"README.md": "two"})
        self.assertEqual(self.result("push", self.before, depth=1), "app=true\n")

    def test_a_push_with_text_only(self):
        self.commit({"README.md": "two"})
        self.commit({"docs/new name.md": "text"}, removed=["docs/old name.md"])
        self.assertEqual(self.result("push", self.before, depth=1), "app=false\n")

    def test_doubt_runs_the_tests(self):
        self.commit({"README.md": "two"})
        for event, before in [("push", "0" * 40), ("push", "a" * 40), ("push", ""), ("push", "--upload-pack=x"),
                              ("workflow_dispatch", ""), ("", "")]:
            with self.subTest(event=event, before=before):
                subprocess.run(["rm", "-rf", str(Path(self.directory.name) / "checkout"),
                                str(Path(self.directory.name) / "output")], check=True)
                self.assertEqual(self.result(event, before), "app=true\n")


class WorkflowTests(unittest.TestCase):
    """The names and conditions branch protection and this rule depend on."""

    workflow = (REPOSITORY / ".github/workflows/ci.yml").read_text()

    def test_only_a_clear_no_leaves_out_the_mac(self):
        self.assertIn("if: ${{ !cancelled() && needs.repository.result == 'success' && needs.scope.outputs.app != 'false' && ", self.workflow)
        self.assertEqual(self.workflow.count("runs-on: macos-26\n"), 1)
        self.assertNotIn("app == 'true'", self.workflow)

    def test_required_check_names_stay(self):
        self.assertIn("name: Simulator tests (${{ matrix.configuration }})", self.workflow)
        self.assertIn("configuration: [Debug, Release]", self.workflow)

    def test_every_job_is_for_a_public_repository_only(self):
        self.assertEqual(self.workflow.count("runs-on:"), self.workflow.count("github.event.repository.private == false"))


if __name__ == "__main__":
    unittest.main()
