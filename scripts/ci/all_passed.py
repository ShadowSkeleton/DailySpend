#!/usr/bin/env python3
"""Decide whether the required checks are green.

GitHub treats a skipped check like a passed one. So this runs after every other
job, whatever became of them, and only says yes when each did what it should.
"""

import os
import sys


def verdict(scope: str, app: str, repository: str, tests: str) -> tuple[bool, str]:
    """The results are GitHub's: success, failure, cancelled, or skipped."""
    if repository != "success":
        return False, f"The repository checks ended with: {repository or 'nothing'}."
    if tests == "success":
        return True, "Every part of the simulator tests passed."
    # Only a clear answer that no app file changed excuses missing tests.
    if scope == "success" and app == "false" and tests == "skipped":
        return True, "Only text or website files changed. The app was not built or tested; the repository checks ran."
    return False, f"The simulator tests ended with: {tests or 'nothing'}. If GitHub had no free Mac, run the failed jobs again."


def main() -> int:
    passed, reason = verdict(*(os.environ.get(name, "") for name in ("SCOPE_RESULT", "SCOPE_APP", "REPOSITORY_RESULT", "TESTS_RESULT")))
    print(reason)
    if destination := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(destination, "a", encoding="utf-8") as stream:
            stream.write(reason + "\n")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
