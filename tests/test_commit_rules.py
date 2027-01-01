import pytest

from scripts.commit_rules import bump_for, main, next_version, problem_with


@pytest.mark.parametrize(
    "message",
    [
        "feat: add due dates",
        "fix(tasks): return 404 for a missing task",
        "feat!: rename the tasks endpoint",
        "docs: add leaked secret rule (#1)",
        'Revert "feat: add due dates"\n\nThis reverts commit abc1234.',
        "Merge branch 'main' into feature",
    ],
)
def test_accepts_conventional_messages(message):
    assert problem_with(message) is None


@pytest.mark.parametrize(
    "message",
    [
        "fixed stuff",
        "feature: add due dates",
        "feat:add due dates",
        "feat: ",
        "Fix: typo",
        "",
    ],
)
def test_rejects_everything_else(message):
    assert "Not a Conventional Commit" in problem_with(message)


@pytest.mark.parametrize(
    ("message", "bump"),
    [
        ("feat: add due dates", "minor"),
        ("fix: handle an empty title", "patch"),
        ("perf: index tasks.done", "patch"),
        ("docs: explain the release job", None),
        ("feat(api)!: rename the tasks endpoint", "major"),
        ("fix: drop v1\n\nBREAKING CHANGE: v1 clients must upgrade", "major"),
        ('Revert "feat: add due dates"', "patch"),
    ],
)
def test_each_type_maps_to_a_bump(message, bump):
    assert bump_for(message) == bump


@pytest.mark.parametrize(
    ("messages", "expected"),
    [
        (["feat: a"], "1.3.0"),
        (["fix: a"], "1.2.4"),
        (["fix: a", "feat: b", "docs: c"], "1.3.0"),
        (["feat: a", "feat: b"], "1.3.0"),
        (["fix: a", "feat!: b"], "2.0.0"),
        (["docs: a", "chore: b"], None),
        ([], None),
    ],
)
def test_next_version_applies_the_biggest_bump_once(messages, expected):
    assert next_version("v1.2.3", messages) == expected


def test_the_hook_fails_on_a_bad_message_file(tmp_path, capsys):
    message = tmp_path / "COMMIT_EDITMSG"
    message.write_text("fixed stuff\n", encoding="utf-8")
    assert main(["check-file", str(message)]) == 1
    assert "fixed stuff" in capsys.readouterr().err

    message.write_text("fix: handle an empty title\n", encoding="utf-8")
    assert main(["check-file", str(message)]) == 0
