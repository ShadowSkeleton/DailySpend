#!/usr/bin/env python3
"""Decide whether a change needs the app to be built and tested.

A change to text or website files can't alter the app, so CI doesn't use one of
GitHub's scarce Macs for it. The list below names what is safe to leave out.
Everything else needs the tests, and so does any doubt: a file nobody thought
of, an event without a comparison, or a Git command that fails.
"""

import os
import re
import subprocess
import sys


TEXT_FILES = {
    "README.md", "CHANGELOG.md", "AGENTS.md", "CLAUDE.md",
    ".github/pull_request_template.md",
}
# Agent instructions are compared by check_agent_config.py, which always runs.
TEXT_FOLDERS = ("docs/", ".github/ISSUE_TEMPLATE/", ".agents/", ".claude/", ".codex/")
# The app's tests read these pictures.
TESTED_FOLDERS = ("docs/test-receipts/",)


def needs_app_tests(paths: list[str]) -> bool:
    def is_text(path: str) -> bool:
        if path.startswith(TESTED_FOLDERS):
            return False
        return path in TEXT_FILES or path.startswith(TEXT_FOLDERS)

    return not paths or not all(is_text(path) for path in paths)


def git(*arguments: str) -> str:
    return subprocess.check_output(["git", *arguments], text=True)


def changed_paths(event: str, before: str) -> list[str]:
    """Every path the change adds, edits, or removes. Raises if that isn't certain."""
    if event == "pull_request":
        # GitHub checks out the proposed merge: its first parent is main.
        if len(git("rev-list", "--parents", "-n", "1", "HEAD").split()) != 3:
            raise ValueError("the checkout isn't the proposed merge")
        base = "HEAD^1"
    elif event == "push":
        if not re.fullmatch(r"[0-9a-f]{40}", before) or set(before) == {"0"}:
            raise ValueError("there is no earlier commit to compare with")
        git("fetch", "--quiet", "--no-tags", "--depth=1", "origin", before)
        base = before
    else:
        raise ValueError(f"{event or 'an unknown event'} always runs the tests")
    # A renamed file counts under both of its names.
    return [path for path in git("diff", "--name-only", "--no-renames", "-z", base, "HEAD").split("\0") if path]


def main() -> int:
    try:
        paths = changed_paths(os.environ.get("CHANGE_EVENT", ""), os.environ.get("CHANGE_BEFORE", ""))
        app = needs_app_tests(paths)
        print(f"{len(paths)} changed files; the app {'needs' if app else 'does not need'} its tests.")
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        app = True
        print(f"The app needs its tests: {error}")
    if destination := os.environ.get("GITHUB_OUTPUT"):
        with open(destination, "a", encoding="utf-8") as output:
            output.write(f"app={'true' if app else 'false'}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
