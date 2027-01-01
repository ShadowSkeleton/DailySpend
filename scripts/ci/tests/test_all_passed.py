"""The required checks are green only when everything ran and passed."""

import contextlib
import importlib.util
import io
import itertools
import os
from pathlib import Path
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("all_passed", Path(__file__).resolve().parents[1] / "all_passed.py")
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)

RESULTS = ("success", "failure", "cancelled", "skipped", "")


class AllPassedTests(unittest.TestCase):
    def test_only_two_ways_to_pass(self):
        passed = {
            combination for combination in itertools.product(RESULTS, ("true", "false", ""), RESULTS, RESULTS)
            if gate.verdict(*combination)[0]
        }
        with_tests = {(scope, app, "success", "success") for scope in RESULTS for app in ("true", "false", "")}
        text_only = {("success", "false", "success", "skipped")}
        self.assertEqual(passed, with_tests | text_only)

    def test_no_mac_says_what_to_do(self):
        self.assertIn("run the failed jobs again", gate.verdict("success", "true", "success", "cancelled")[1])

    def test_nothing_known_fails(self):
        with patch.dict(os.environ, {}, clear=True), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(gate.main(), 1)


class WorkflowTests(unittest.TestCase):
    """What main's protection relies on, in words that are easy to change by accident."""

    workflow = (Path(__file__).resolve().parents[3] / ".github/workflows/ci.yml").read_text()

    def test_required_names_and_order(self):
        last = self.workflow[self.workflow.index("  required:"):]
        self.assertIn("name: Simulator tests (${{ matrix.configuration }})", last)
        self.assertIn("configuration: [Debug, Release]", last)
        self.assertIn("needs: [scope, repository, parts]", last)
        self.assertIn("if: ${{ always() && ", last, "A skipped check would count as passed")
        self.assertIn("run: python3 scripts/ci/all_passed.py", last)

    def test_both_parts_of_both_configurations(self):
        parts = self.workflow[self.workflow.index("  parts:"):self.workflow.index("  required:")]
        self.assertIn("configuration: [Debug, Release]", parts)
        self.assertIn("part: [1, 2]", parts)
        self.assertNotIn("continue-on-error", self.workflow)

    def test_boundaries(self):
        self.assertIn("permissions:\n  contents: read\n", self.workflow)
        for word in ("pull_request_target", "secrets.", "upload-artifact", "actions/cache", "self-hosted", "write"):
            self.assertNotIn(word, self.workflow.replace("# ", ""))
        # Every action is pinned to a full commit, and every job refuses a private repository.
        uses = [line.split("uses:")[1].split()[0] for line in self.workflow.splitlines() if "uses:" in line]
        self.assertTrue(uses)
        for action in uses:
            self.assertRegex(action, r"^actions/checkout@[0-9a-f]{40}$")
        self.assertEqual(self.workflow.count("runs-on:"), self.workflow.count("github.event.repository.private == false && github.event.repository.visibility == 'public'"))


if __name__ == "__main__":
    unittest.main()
