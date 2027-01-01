"""Quarantine for tests that sometimes fail without a reason. The rules are in docs/ci-policy.md.

@pytest.mark.quarantine(until="2027-01-15", owner="David", reason="waits for a real clock")
"""

from datetime import date, timedelta

import pytest

LONGEST = timedelta(days=14)


def pytest_configure(config):
    config.addinivalue_line(
        "markers", "quarantine(until, owner, reason): reported, but doesn't block"
    )


def pytest_collection_modifyitems(items):
    for item in items:
        if not (mark := item.get_closest_marker("quarantine")):
            continue
        until = date.fromisoformat(mark.kwargs["until"])
        if until - date.today() > LONGEST:
            raise pytest.UsageError(f"{item.name}: a quarantine lasts 14 days at most")
        if date.today() <= until:
            why = f"{mark.kwargs['reason']} (until {until}, {mark.kwargs['owner']})"
            item.add_marker(pytest.mark.xfail(reason=why, strict=False))
        # After that date, nothing happens here, so the test blocks again.
