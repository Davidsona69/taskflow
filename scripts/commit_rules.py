"""Conventional Commit rules, shared by the commit hook, the CI check and the release job.

One file holds the rules so the three places can never disagree about what a commit means.

    python scripts/commit_rules.py check-file .git/COMMIT_EDITMSG   # the commit-msg hook
    git log -z --format=%B main..HEAD | python scripts/commit_rules.py check-stdin   # CI
    python scripts/commit_rules.py next-version   # the release job; prints nothing if none is due
"""

import argparse
import re
import subprocess
import sys
from collections.abc import Iterable
from pathlib import Path

# What each type does to the version MAJOR.MINOR.PATCH. Types in OTHER_TYPES release nothing.
RELEASE_BUMPS = {"feat": "minor", "fix": "patch", "perf": "patch", "revert": "patch"}
OTHER_TYPES = ("build", "chore", "ci", "docs", "refactor", "style", "test")
TYPES = (*RELEASE_BUMPS, *OTHER_TYPES)

HEADER = re.compile(
    rf"^(?P<type>{'|'.join(TYPES)})(?:\([a-z0-9._/-]+\))?(?P<breaking>!)?: \S.*$"
)
BREAKING_FOOTER = re.compile(r"^BREAKING[ -]CHANGE: \S", re.MULTILINE)
# Git writes these itself, for `git merge` and `git revert`.
GIT_MERGE = "Merge "
GIT_REVERT = 'Revert "'


def header_of(message: str) -> str:
    return message.strip().split("\n", 1)[0].strip()


def problem_with(message: str) -> str | None:
    """Return why a message breaks the rules, or None if it is fine."""
    header = header_of(message)
    if header.startswith((GIT_MERGE, GIT_REVERT)) or HEADER.match(header):
        return None
    return (
        f"Not a Conventional Commit: {header!r}\n"
        f"  Expected: type(optional-scope): what changed\n"
        f"  Types:    {', '.join(TYPES)}\n"
        f"  Example:  fix(tasks): return 404 for a missing task"
    )


def bump_for(message: str) -> str | None:
    """Return 'major', 'minor', 'patch', or None when the commit releases nothing."""
    header = header_of(message)
    if header.startswith(GIT_REVERT):
        return "patch"
    match = HEADER.match(header)
    if not match:
        return None
    if match["breaking"] or BREAKING_FOOTER.search(message):
        return "major"
    return RELEASE_BUMPS.get(match["type"])


def next_version(current: str, messages: Iterable[str]) -> str | None:
    """Apply the biggest bump among the messages once, however many commits there are."""
    major, minor, patch = (int(part) for part in current.removeprefix("v").split("."))
    bumps = {bump_for(message) for message in messages}
    if "major" in bumps:
        return f"{major + 1}.0.0"
    if "minor" in bumps:
        return f"{major}.{minor + 1}.0"
    if "patch" in bumps:
        return f"{major}.{minor}.{patch + 1}"
    return None


def git(*args: str) -> str:
    return subprocess.run(
        ["git", *args], check=True, capture_output=True, text=True, encoding="utf-8"
    ).stdout


def version_due() -> str | None:
    tags = git(
        "tag", "--merged", "HEAD", "--list", "v*", "--sort=-version:refname"
    ).split()
    last = tags[0] if tags else None
    commits = git("log", "-z", "--format=%B", f"{last}..HEAD" if last else "HEAD")
    return next_version(last or "0.0.0", commits.split("\0"))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Conventional Commit rules")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("check-file").add_argument("path", type=Path)
    commands.add_parser("check-stdin")
    commands.add_parser("next-version")
    args = parser.parse_args(argv)

    if args.command == "next-version":
        print(version_due() or "")
        return 0

    if args.command == "check-file":
        messages = [args.path.read_text(encoding="utf-8")]
    else:
        messages = [part for part in sys.stdin.read().split("\0") if part.strip()]
    problems = [problem for message in messages if (problem := problem_with(message))]
    for problem in problems:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
