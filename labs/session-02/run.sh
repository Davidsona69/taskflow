#!/usr/bin/env bash
# Session 2 experiments.  Usage: run.sh flaky | paths
PART=${1:?say which part: flaky or paths}
LAB=session-02
source "$(dirname "$0")/../lib.sh"

flaky() {
  cat >tests/test_flaky.py <<'PY'
import time


def test_the_clock():
    """Right three times out of four. That is how a test feels that depends on real time."""
    assert time.time_ns() // 1_000_000 % 4 != 0
PY
  say "## TC 2.2: a test that fails one time in four"; say ""
  once() { python -m pytest -q -p no:cacheprovider "$@" tests/test_flaky.py >/dev/null 2>&1; }
  results="" failed=0
  for _ in $(seq 40); do if once; then results+="."; else results+="F"; failed=$((failed + 1)); fi; done
  say "40 runs of the same code, one after another. \`F\` is a failed pipeline:"; code "$results"
  say "- **$failed of 40** pipelines failed, and not one of them because of the code."
  streak=$(grep -oE 'F+' <<<"$results" | awk '{if (length > m) m = length} END {print m + 0}'); say "- Longest row of failures: $streak. Somebody searched their own change for a mistake that isn't there."
  hidden=0; for _ in $(seq 40); do once || once || hidden=$((hidden + 1)); done; say "- With one automatic repeat: $hidden of 40 failed. It looks repaired, but a real mistake that appears only sometimes would be hidden in the same way."
  sed -i "s/^def test_the_clock/import pytest\n\n\n@pytest.mark.quarantine(until=\"$(date -d '+7 days' +%F)\", owner=\"David\", reason=\"reads the real clock\")\ndef test_the_clock/" tests/test_flaky.py
  blocked=0; for _ in $(seq 40); do once || blocked=$((blocked + 1)); done; say "- In quarantine: $blocked of 40 blocked. The result is still shown:"; code "$(python -m pytest -q -rxX -p no:cacheprovider tests/test_flaky.py 2>&1 | grep -E 'XFAIL|XPASS|passed|failed' | cut -c1-160)"
  sed -i 's/until="[0-9-]*"/until="2026-12-31"/' tests/test_flaky.py
  blocked=0; for _ in $(seq 40); do once || blocked=$((blocked + 1)); done; say "- After the end of the quarantine: $blocked of 40 blocked. It can't be forgotten."
}

paths() {
  repo=$(mktemp -d); mkdir -p "$repo"/{api,worker,shared,contracts}; cp src/main.py "$repo/api/"; cp src/worker.py "$repo/worker/"; cp src/database.py src/telemetry.py "$repo/shared/"; cp requirements.txt Dockerfile "$repo/"
  echo '{"task_id": 1, "attempts": 0}' >"$repo/contracts/completion-message.json"; git() { command git -C "$repo" -c user.name=lab -c user.email=lab@example.com "$@"; }
  quiet git init -b main; git add -A; quiet git commit -m start
  # A component is tested when its own folder changed, or anything that it uses.
  to_test() { local changed; changed=$(git diff --name-only main...HEAD); for c in api worker; do grep -qE "^($c/|shared/|contracts/|requirements|Dockerfile|\.github/)" <<<"$changed" && printf '%s ' "$c"; done; }
  say "## TC 2.3: test only what changed"; say ""; say "| A change in | Tested |"; say "|---|---|"
  for file in api/main.py worker/worker.py shared/database.py contracts/completion-message.json requirements.txt README.md; do
    quiet git switch -C change main; echo "# a change" >>"$repo/$file"; git add -A; quiet git commit -m "change $file"; say "| \`$file\` | $(to_test || true) |"
  done
}

"$PART"
