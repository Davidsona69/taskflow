#!/usr/bin/env bash
# Session 4 experiments on the Compose stack.  Usage: run.sh behaviour | run.sh load
# It uses its own project name and deletes that project's volume at the end.
set -euo pipefail
cd "$(dirname "$0")/../.."
PART=${1:?say which part: behaviour or load}
OUT=${OUT:-lab-results/session-04}
mkdir -p "$OUT"
export COMPOSE_PROJECT_NAME=taskflow-lab
API=http://localhost:8000
say() { echo "$*" | tee -a "$OUT/$PART.md"; }
up() { docker compose "$@" up -d --wait --wait-timeout 120 >>"$OUT/compose.log" 2>&1; }
down() {
  docker compose logs --no-color >>"$OUT/containers-$PART.log" 2>&1 || true
  docker compose down -v --remove-orphans >>"$OUT/compose.log" 2>&1 || true
}
rcli() { docker compose exec -T redis redis-cli "$@"; }
sql() { docker compose exec -T db psql -qtA -U taskflow -c "$1"; }
add() { curl -fsS -X POST "$API/tasks" -H 'content-type: application/json' -d "{\"title\":\"$1\"}"; }
wait_for_api() { until curl -fs -o /dev/null "$API/healthz"; do sleep 0.5; done; }
trap down EXIT
: >"$OUT/$PART.md"
docker compose build -q

behaviour() {
  up -f docker-compose.yml
  say "## Session 4: how the stack behaves"; say ""
  say "### Everything running"; say '```'
  say "$(docker compose ps --format '{{.Name}} {{.Status}}')"; say '```'

  say "### A task goes through the queue"
  id=$(add "finish me" | jq .id)
  curl -fsS -X POST "$API/tasks/$id/complete" >/dev/null; sleep 2
  say "Task $id, 2 seconds after it was queued: done = $(curl -fsS "$API/tasks" | jq ".[] | select(.id == $id) | .done")"; say ""

  say "### Step 4.5: what survives when the container is replaced"
  add survives >/dev/null
  docker compose exec -T api sh -c 'echo scratch > /tmp/note'
  say "- Before: the file says '$(docker compose exec -T api cat /tmp/note)', and there are $(curl -fsS "$API/tasks" | jq length) tasks"
  docker compose up -d --force-recreate --wait api >>"$OUT/compose.log" 2>&1
  say "- After: the file says '$(docker compose exec -T api cat /tmp/note 2>/dev/null || echo "(gone)")', and there are $(curl -fsS "$API/tasks" | jq length) tasks"; say ""

  say "### TC 4.1: poison messages"
  rcli RPUSH tasks:complete 'not json' '{"id": 999999}' >/dev/null; sleep 4
  say "Queue length $(rcli LLEN tasks:complete), dead letters $(rcli LLEN tasks:dead), workers running $(docker compose ps worker --status running -q | wc -l)"; say '```'
  say "$(docker compose logs --no-log-prefix worker | grep -E 'retried|dead')"; say '```'

  say "### TC 4.2: starting without waiting for healthy dependencies"
  cat >"$OUT/no-order.yml" <<'YML'
services:
  api: { depends_on: !override { db: { condition: service_started }, redis: { condition: service_started } } }
  worker: { depends_on: !override { db: { condition: service_started }, redis: { condition: service_started } } }
YML
  say "| Start | API tried before the database was ready | Failed attempts | Seconds until the API answered |"; say "|---|---|---|---|"
  for n in 1 2 3 4 5; do
    down; start=$(date +%s%N)
    docker compose -f docker-compose.yml -f "$OUT/no-order.yml" up -d >>"$OUT/compose.log" 2>&1
    wait_for_api
    took=$((($(date +%s%N) - start) / 100000000))
    retries=$(docker compose logs --no-log-prefix api | grep -c db_retry || true)
    say "| $n | $([ "$retries" -gt 0 ] && echo yes || echo no) | $retries | $((took / 10)).$((took % 10)) |"
  done
}

fill_queue() { # queue one message for each of the first N tasks
  rcli EVAL "for i=1,$1 do redis.call('RPUSH','tasks:complete','{\"id\":'..i..'}') end" 0 >/dev/null
}

drain() { # workers: time 10,000 messages and print the depth every 2 seconds
  docker compose up -d --no-recreate --scale "worker=$1" >>"$OUT/compose.log" 2>&1; sleep 3
  sql "UPDATE tasks SET done = false"
  fill_queue 10000
  local start=$SECONDS depths=""
  while depth=$(rcli LLEN tasks:complete | tr -d '\r') && [ "$depth" -gt 0 ]; do depths="$depths $depth"; sleep 2; done
  local took=$((SECONDS - start)); [ "$took" -gt 0 ] || took=1
  echo "$1 $took $((10000 / took))$depths"
}

load() {
  up -f docker-compose.yml
  say "## Session 4: load"; say ""
  sql "INSERT INTO tasks (title) SELECT 'task ' || n FROM generate_series(1, 10000) n"
  say "### TC 4.3: a backlog of 10,000 messages"
  say "| Workers | Seconds to clear | Messages a second | Each worker | Queue depth every 2 s |"; say "|---|---|---|---|---|"
  for workers in 1 2 4; do
    read -r w took rate depths <<<"$(drain "$workers")"
    say "| $w | $took | $rate | $((rate / w)) | $(echo "$depths" | cut -d' ' -f1-12) |"
    [ "$workers" = 1 ] && one=$rate
  done
  say ""; say "**Capacity:** clearing 100,000 messages in 15 minutes needs $((100000 / 900 + 1)) a second. One worker does $one a second, so $(((100000 / 900 + one) / one)) worker(s) are enough, before any spare capacity."
  say "Dead letters after all three runs: $(rcli LLEN tasks:dead)"; say ""

  say "### TC 4.4: the API with only 96 MB"
  printf 'services:\n  api: { mem_limit: 96m, memswap_limit: 96m }\n' >"$OUT/small.yml"
  docker compose -f docker-compose.yml -f "$OUT/small.yml" up -d --wait api >>"$OUT/compose.log" 2>&1
  box=$(docker compose ps -q api)
  say "- At rest it uses $(docker stats --no-stream --format '{{.MemUsage}}' "$box")"
  seq 400 | xargs -P 40 -I{} curl -s -o /dev/null -m 20 -w '%{http_code}\n' "$API/tasks" >"$OUT/codes.txt" || true
  say "- 400 requests, 40 at a time, each listing 10,000 tasks: $(sort "$OUT/codes.txt" | uniq -c | awk '{printf "%s%s with code %s", s, $1, $2; s=", "}') (000 means no answer)"
  say "- Container afterwards: $(docker inspect --format 'status {{.State.Status}}, exit code {{.State.ExitCode}}, killed for memory: {{.State.OOMKilled}}' "$box")"
}

"$PART"
