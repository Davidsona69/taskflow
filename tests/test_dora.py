import os
import subprocess

import pytest

from scripts import dora

MINUTE = 60


@pytest.fixture
def repositories(tmp_path):
    """Two small repositories with a history that is easy to check by hand."""
    now = int(subprocess.check_output(["date", "+%s"])) - 1000 * MINUTE

    def commit(folder, minute, message):
        when = f"{now + minute * MINUTE} +0000"
        env = os.environ | {"GIT_AUTHOR_DATE": when, "GIT_COMMITTER_DATE": when}
        who = ["-c", "user.name=t", "-c", "user.email=t@example.com"]
        subprocess.run(["git", "add", "-A"], cwd=folder, check=True)
        subprocess.run(
            ["git", *who, "commit", "-q", "--allow-empty", "-m", message],
            cwd=folder,
            check=True,
            env=env,
        )
        return dora.git(folder, "rev-parse", "HEAD")[0]

    app, config = tmp_path / "app", tmp_path / "config"
    for folder in (app, config):
        folder.mkdir()
        subprocess.run(["git", "init", "-q"], cwd=folder, check=True)
    (config / "apps").mkdir()

    def deploy(minute, version, message):
        (config / dora.PRODUCTION).write_text(f"targetRevision: {version}\n")
        return commit(config, minute, message)

    return str(app), str(config), commit, deploy


def test_the_four_numbers(repositories):
    app, config, commit, deploy = repositories
    first = commit(app, 0, "feat: one")
    deploy(10, first, "promote one")  # waited 10 minutes
    commit(app, 20, "feat: two")  # waited 40
    third = commit(app, 30, "feat: three")  # waited 30
    bad = deploy(60, third, "promote three")
    deploy(65, first, f'Revert "promote three"\n\nThis reverts commit {bad}.')
    assert dora.report(app, config, 7) == {
        "deployments": 2,
        "per_week": 2.0,
        "lead_time_minutes": 30,
        "failure_rate": 50,
        "restore_minutes": 5.0,
    }


def test_an_empty_history_is_no_data_and_not_zero(repositories):
    app, config, commit, _ = repositories
    commit(config, 0, "chore: nothing yet")
    numbers = dora.report(app, config, 7)
    assert numbers["deployments"] == 0
    assert numbers["lead_time_minutes"] is None
    assert numbers["failure_rate"] is None
