"""The four delivery numbers (DORA), read from the history of two repositories.

Usage: dora.py <taskflow folder> <taskflow-config folder> [days]

A deployment is a commit in taskflow-config that changes what production runs. A failure is a deployment that was
undone with "git revert". What can't be seen this way: a failure that was repaired with a new version instead of a
revert, and the minutes the cluster needs after the commit (docs/dora-metrics.md has those, measured).
"""

import re
import subprocess
import sys
from statistics import median

PRODUCTION = "apps/taskflow-prod.yaml"


def git(folder: str, *args: str) -> list[str]:
    done = subprocess.run(
        ["git", "-C", folder, *args], capture_output=True, text=True, check=True
    )
    return [line for line in done.stdout.splitlines() if line]


def deployments(config: str, days: int) -> list[dict]:
    """Every change of production, oldest first: when, which commit of TaskFlow, and what it undoes."""
    found = []
    for line in git(
        config,
        "log",
        "--reverse",
        f"--since={days}.days",
        "--format=%H %ct",
        "--",
        PRODUCTION,
    ):
        sha, when = line.split()
        file = "\n".join(git(config, "show", f"{sha}:{PRODUCTION}"))
        version = re.search(r"targetRevision: ([0-9a-f]{40})", file)
        if not version:
            continue  # production had no version yet
        message = "\n".join(git(config, "show", "-s", "--format=%B", sha))
        undoes = re.search(r"This reverts commit ([0-9a-f]{40})", message)
        found.append(
            {
                "sha": sha,
                "when": int(when),
                "version": version[1],
                "undoes": undoes and undoes[1],
            }
        )
    return found


def lead_times(app: str, releases: list[dict]) -> list[int]:
    """Seconds from the merge of each commit to the deployment that first brought it to production."""
    seconds, before = [], None
    for release in releases:
        if release["undoes"]:
            continue
        # A release can carry several commits. Each of them waited for its own time.
        new = f"{before}..{release['version']}" if before else release["version"]
        limit = [] if before else ["-1"]
        for line in git(app, "log", "--first-parent", "--format=%ct", *limit, new):
            seconds.append(release["when"] - int(line))
        before = release["version"]
    return seconds


def report(app: str, config: str, days: int) -> dict:
    every = deployments(config, days)
    started = {release["sha"]: release["when"] for release in every}
    undone = [r for r in every if r["undoes"] in started]
    releases = [r for r in every if not r["undoes"]]
    waits = lead_times(app, releases)
    repairs = [r["when"] - started[r["undoes"]] for r in undone]
    return {
        "deployments": len(releases),
        "per_week": round(len(releases) * 7 / days, 1),
        "lead_time_minutes": round(median(waits) / 60) if waits else None,
        "failure_rate": round(100 * len(undone) / len(releases)) if releases else None,
        "restore_minutes": round(median(repairs) / 60, 1) if repairs else None,
    }


def main() -> None:
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    days = int(sys.argv[3]) if len(sys.argv) > 3 else 30
    numbers = report(sys.argv[1], sys.argv[2], days)

    def show(name: str, unit: str) -> str:
        value = numbers[name]
        return "no data yet" if value is None else f"{value}{unit}"

    print(f"| The last {days} days | |\n|---|---|")
    print(
        f"| Deployments to production | {numbers['deployments']}, or {numbers['per_week']} a week |"
    )
    print(
        f"| Lead time, from merge to production (median) | {show('lead_time_minutes', ' minutes')} |"
    )
    print(f"| Change failure rate | {show('failure_rate', '%')} |")
    print(f"| Time to restore (median) | {show('restore_minutes', ' minutes')} |")


if __name__ == "__main__":
    main()
