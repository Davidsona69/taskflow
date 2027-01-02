import subprocess
import sys
from datetime import date, timedelta
from pathlib import Path


def run(folder: Path, days: int) -> subprocess.CompletedProcess:
    """Runs a test that always fails, in quarantine for so many days from now."""
    until = date.today() + timedelta(days=days)
    (folder / "conftest.py").write_text(
        Path(__file__).with_name("conftest.py").read_text()
    )
    (folder / "test_it.py").write_text(
        "import pytest\n"
        f"@pytest.mark.quarantine(until='{until}', owner='me', reason='clock')\n"
        "def test_it():\n    assert False\n"
    )
    return subprocess.run(
        [sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider", str(folder)],
        capture_output=True,
        text=True,
        check=False,
    )


def test_a_test_in_quarantine_does_not_block(tmp_path):
    assert run(tmp_path, days=3).returncode == 0


def test_it_blocks_again_after_the_date(tmp_path):
    assert run(tmp_path, days=-1).returncode == 1


def test_nobody_can_hide_a_test_for_long(tmp_path):
    result = run(tmp_path, days=60)
    assert result.returncode != 0
    assert "14 days at most" in result.stdout + result.stderr
