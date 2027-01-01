#!/usr/bin/env bash
# Session 13 experiments.  Usage: run.sh rollout | rename | wrong | bluegreen | drill | million
# Needs docker, kind, kubectl, helm and jq.
PART=${1:?say which part: rollout, rename, wrong, bluegreen, drill or million}
LAB=session-13
source "$(dirname "$0")/../lib.sh"
sql() { kubectl exec postgres-0 -- psql -qAtU taskflow -c "$1"; }

version() { # 1.2.0 to 1.5.0, or bad: builds that release of TaskFlow out of today's code, with only its own migrations
  local dir; dir=$(mktemp -d); cp -r Dockerfile requirements.txt src migrations "$dir"
  local both='"INSERT INTO tasks (title, name, done) VALUES (%s, %s, %s) RETURNING id",\n            (task.title, task.title, task.done),'
  local new='"INSERT INTO tasks (name, done) VALUES (%s, %s) RETURNING id",\n            (task.title, task.done),'
  python - "$dir/src/main.py" "$1" "$new" "$both" <<'PY'
import sys
path, version, new, both = sys.argv[1:]
new, both = new.replace("\\n", "\n"), both.replace("\\n", "\n")
code = open(path).read()
def swap(old, other):
    global code
    assert code.count(old) == 1, old
    code = code.replace(old, other)
if version == "1.2.0": swap("INSERT INTO tasks (name, done)", "INSERT INTO tasks (title, done)")
if version in ("1.3.0", "1.4.0"): swap(new, both)
if version in ("1.2.0", "1.3.0"): swap("SELECT id, name, done", "SELECT id, title, done")
if version == "bad": swap('"SELECT id, name, done FROM tasks"', '"SELECT id, no_such_column, done FROM tasks"')
open(path, "w").write(code)
PY
  case $1 in
    1.2.0) rm "$dir"/migrations/00[34]* ;;
    1.3.0) rm "$dir"/migrations/{003b,004}* ;;
    1.4.0) rm "$dir"/migrations/004* ;;
  esac
  quiet docker build -t "taskflow:$1" "$dir"; quiet kind load docker-image "taskflow:$1" --name taskflow
}
datastores() { quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/datastores.yaml; quiet kubectl rollout status statefulset/postgres --timeout=180s; quiet kubectl rollout status deployment/redis --timeout=90s; }
release() { helm upgrade --install taskflow charts/taskflow --set image.repository=taskflow --set image.tag="$1" --set ingress.enabled=false --set autoscaling.enabled=false --atomic --timeout 4m "${@:2}"; }
probe_start() { # one user who asks ten times a second and never stops
  quiet kubectl create configmap probe --from-file=scripts/probe.sh
  quiet kubectl run probe --image=curlimages/curl:8.17.0 --restart=Never --overrides='{"spec":{"nodeSelector":{"kubernetes.io/hostname":"taskflow-control-plane"},"tolerations":[{"operator":"Exists"}],"containers":[{"name":"probe","image":"curlimages/curl:8.17.0","command":["sh","/probe/probe.sh","http://taskflow/tasks?limit=5"],"volumeMounts":[{"name":"p","mountPath":"/probe"}]}],"volumes":[{"name":"p","configMap":{"name":"probe"}}]}}'
  quiet kubectl wait --for=condition=Ready pod/probe --timeout=90s
}
not_200() { kubectl logs probe | awk -v since="$1" '$1 >= since && $2 != 200' | wc -l; } # since when
answering() { [ "$(kubectl logs probe --tail=10 | awk '$2 == 200' | wc -l)" = 10 ]; }

rollout() {
  cluster_up; deploy_base
  # Every list takes 0.3 seconds, so there is always work in progress when a copy is told to stop.
  sql "ALTER TABLE tasks RENAME TO tasks_real; CREATE VIEW tasks AS WITH wait AS MATERIALIZED (SELECT pg_sleep(0.3)) SELECT t.* FROM tasks_real t, wait WHERE t.id < 10; INSERT INTO tasks_real (name) VALUES ('x')"
  change() { quiet kubectl patch deployment taskflow --type="$1" -p "$2"; quiet kubectl rollout status deployment/taskflow --timeout=180s; sleep 8; }
  api() { echo '{"spec":{"template":{"spec":{"containers":[{"name":"api",'"$1"'}]}}}}'; }
  measure() { # name: two rollouts under load
    load_start "load-$n" 25 110s 'http://taskflow/tasks' REUSE=no; sleep 5
    local start=$SECONDS; for _ in 1 2; do quiet kubectl rollout restart deployment/taskflow; quiet kubectl rollout status deployment/taskflow --timeout=180s; done; local took=$((SECONDS - start))
    result=$(load_result "load-$n"); n=$((n + 1)); say "| $1 | $(jq .total <<<"$result") | **$(jq .not_200 <<<"$result")** | $((took / 2)) s |"
  }
  n=1; say "## Step 13.2: removing the causes, one at a time"; say ""; say "25 requests a second, a new connection each time, while all copies are replaced twice. Sent straight to the Service, because the ingress repeats failed requests and would hide some of these."; say ""
  say "| Situation | Requests | Failed | One rollout took |"; say "|---|---|---|---|"
  change json '[{"op":"replace","path":"/spec/strategy/rollingUpdate","value":{"maxSurge":0,"maxUnavailable":1}},{"op":"remove","path":"/spec/template/spec/containers/0/readinessProbe"},{"op":"remove","path":"/spec/template/spec/containers/0/startupProbe"},{"op":"remove","path":"/spec/template/spec/containers/0/lifecycle"},{"op":"replace","path":"/spec/template/spec/terminationGracePeriodSeconds","value":1},{"op":"add","path":"/spec/template/spec/containers/0/command","value":["sh","-c","python -m uvicorn src.main:app --host 0.0.0.0 --port 8000; true"]}]'
  measure "Everything wrong"
  change strategic '{"spec":{"strategy":{"rollingUpdate":{"maxSurge":1,"maxUnavailable":0}}}}'; measure "+ start a new copy before stopping an old one"
  change strategic "$(api '"readinessProbe":{"httpGet":{"path":"/readyz","port":"http"},"periodSeconds":2,"failureThreshold":2}')"; measure "+ no traffic before a copy is ready"
  change strategic "$(api '"lifecycle":{"preStop":{"exec":{"command":["sh","-c","sleep 5"]}}}')"; measure "+ keep serving for 5 seconds after the stop signal"
  change strategic '{"spec":{"template":{"spec":{"terminationGracePeriodSeconds":30}}}}'; measure "+ 30 seconds to finish, instead of 1"
  change json '[{"op":"remove","path":"/spec/template/spec/containers/0/command"}]'; measure "+ the app itself receives the stop signal"
  quiet kubectl get deployment taskflow -o yaml
}

rename() {
  cluster_up; for v in 1.2.0 1.3.0 1.4.0 1.5.0; do version $v; done; datastores; quiet release 1.2.0
  sql "INSERT INTO tasks (title) SELECT 'old task ' || n FROM generate_series(1, 20000) n"
  probe_start; begin=$(date +%s); SCRIPT=writes.js load_start writes 20 240s http://taskflow; sleep 5
  say "## Step 13.3: title becomes name, in three releases, under load"; say ""
  say "| Release | Took | Columns afterwards | Rows without a name | Failed checks (10 a second) |"; say "|---|---|---|---|---|"
  row() { local have; have=$(sql "SELECT string_agg(column_name, ', ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_name = 'tasks'"); say "| $1 | $2 s | $have | $([[ $have == *name* ]] && sql "SELECT count(*) FROM tasks WHERE name IS NULL" || echo -) | $(not_200 "$3") |"; }
  row "1.2.0, where we start" 0 "$begin"
  for v in 1.3.0 1.4.0 1.5.0; do at=$(date +%s); quiet release $v; took=$(($(date +%s) - at)); sleep 7; row "$v" $took "$at"; sleep 5; done
  result=$(load_result writes); say ""
  say "- Written and read back during all this: $(jq .created <<<"$result") tasks. Failed: **$(jq .failed <<<"$result")**. Lost or changed: **$(jq .lost <<<"$result")**."
  say "- Checks from the probe: $(kubectl logs probe | wc -l), of which not 200: **$(not_200 "$begin")**."
  say "- Tasks in the table: $(sql 'SELECT count(*) FROM tasks'), expected $((20000 + $(jq .created <<<"$result")))."
  say ""; say "What \`\\d tasks\` says now:"; code "$(kubectl exec postgres-0 -- psql -U taskflow -c '\d tasks')"
  say "Migrations that ran:"; code "$(sql 'SELECT name, applied_at::time(0) FROM schema_migrations ORDER BY applied_at')"
}

wrong() {
  cluster_up; for v in 1.2.0 1.3.0 1.4.0 1.5.0; do version $v; done; datastores; quiet release 1.2.0; quiet release 1.3.0
  sql "INSERT INTO tasks (title, name) SELECT 'task ' || n, 'task ' || n FROM generate_series(1, 50) n"
  probe_start; sleep 5
  say "## Step 13.4: contract too early"; say ""; say "Version 1.3.0 is running. It still reads \`title\`. Someone drops the column:"; say ""
  dropped=$(date +%s); sql "ALTER TABLE tasks DROP COLUMN title"; sleep 8
  say "- What users see: $(kubectl logs probe --tail=1 | awk '{print $2}'). Failed checks in 8 seconds: $(not_200 "$dropped")"
  say "- What the log says:"; code "$(kubectl logs deployment/taskflow --tail=400 | grep -A3 UndefinedColumn | head -4)"
  quiet helm rollback taskflow 1 --wait --timeout 2m || true; sleep 3
  say "- After going back to version 1.2.0: still $(kubectl logs probe --tail=1 | awk '{print $2}'). That version needs the column too."
  repair=$(date +%s); sql "ALTER TABLE tasks ADD COLUMN title TEXT; UPDATE tasks SET title = name"; until answering; do sleep 0.5; done
  say "- After putting the column back, filled from \`name\`: working again in $(($(date +%s) - repair)) s."
  say ""; say "## The manual's own files, followed to the letter"; say ""
  quiet release 1.4.0; sql "UPDATE tasks SET name = title WHERE name IS NULL; ALTER TABLE tasks ALTER COLUMN title SET NOT NULL" # as in the manual: nobody made it optional
  SCRIPT=writes.js load_start literal 20 90s http://taskflow; sleep 5
  quiet kubectl set image deployment/taskflow api=taskflow:1.5.0; quiet kubectl rollout status deployment/taskflow --timeout=120s; sleep 10
  say "Version 1.5.0 arrives while \`title\` still has to be filled in:"; code "$(kubectl logs deployment/taskflow --tail=400 | grep -A1 NotNullViolation | head -2)"
  sql "ALTER TABLE tasks DROP COLUMN title"; result=$(load_result literal)
  say "New tasks refused until the column was dropped: **$(jq .failed <<<"$result")**, of $(($(jq .failed <<<"$result") + $(jq .created <<<"$result")))."
}

bluegreen() {
  cluster_up; deploy_base; quiet kubectl scale deployment/taskflow-worker --replicas=1
  seen() { # asks /healthz as fast as it can, so the log shows which version answered when
    quiet kubectl run "$1" --image=curlimages/curl:8.17.0 --restart=Never -- sh -c 'while true; do curl -s -m 2 http://taskflow/healthz; echo; done'; quiet kubectl wait --for=condition=Ready "pod/$1" --timeout=60s; sleep 3
  }
  both() { # pod, old version, new version: seconds between the first answer of the new one and the last of the old one
    kubectl logs --timestamps "$1" | jq -Rn --arg old "$2" --arg new "$3" '[inputs | capture("^(?<d>[^.]+)[.](?<f>[0-9]+)Z (?<r>[{].*)$") | {t: ((.d + "Z" | fromdate) + ("0." + .f | tonumber)), v: (.r | fromjson | .version)}] | (map(select(.v == $old)) | last | .t) - (map(select(.v == $new)) | first | .t) | if . < 0 then 0 else (. * 100 | round / 100) end'
  }
  say "## Step 13.5: rolling update or blue/green"; say ""; say "| | Time in which both versions answered | The whole change | Copies at the busiest moment | Failed |"; say "|---|---|---|---|---|"
  load_start roll 50 70s http://taskflow/tasks REUSE=no; seen watch1; start=$(date +%s)
  quiet kubectl set env deployment/taskflow APP_VERSION=1.1.0; quiet kubectl rollout status deployment/taskflow --timeout=120s; took=$(($(date +%s) - start)); sleep 8
  say "| Rolling update | $(both watch1 1.0.0 1.1.0) s | $took s | 4 | $(load_result roll | jq .not_200) |"; quiet kubectl delete pod watch1 --now
  for pair in blue:1.0.0 green:1.1.0; do # the same Deployment twice, told apart by a label
    kubectl get deployment taskflow -o json | jq --arg c "${pair%:*}" --arg v "${pair#*:}" '{apiVersion, kind, metadata: {name: ("taskflow-" + $c), labels: {app: "taskflow"}}, spec: (.spec | .selector.matchLabels.version = $c | .template.metadata.labels.version = $c | (.template.spec.containers[0].env[] | select(.name == "APP_VERSION")).value = $v)}' | quiet kubectl apply -f -
  done
  for c in blue green; do quiet kubectl rollout status "deployment/taskflow-$c" --timeout=120s; done
  point() { quiet kubectl patch service taskflow -p '{"spec":{"selector":{"app":"taskflow","version":"'"$1"'"}}}'; }
  point blue; quiet kubectl delete deployment taskflow; sleep 5
  load_start bg 50 50s http://taskflow/tasks REUSE=no; seen watch2; sleep 3; start=$(date +%s%N); point green; ms=$((($(date +%s%N) - start) / 1000000)); sleep 8
  say "| Blue/green | $(both watch2 1.0.0 1.1.0) s | $ms ms, after green was ready | 6 | $(load_result bg | jq .not_200) |"
  quiet kubectl delete pod watch2 --now; seen watch3; point blue; sleep 5
  say "| Going back to blue | $(both watch3 1.1.0 1.0.0) s | one command | 6 | - |"
}

drill() {
  cluster_up; version 1.5.0; version bad; datastores; quiet release 1.5.0; sql "INSERT INTO tasks (name) VALUES ('x')"; probe_start; sleep 5
  say "## TC 13.1: rollback drill, $(date -u +%F)"; say ""; say "The bad version starts normally and passes every probe, but its task list fails."; say ""
  say "| Round | Bad release complete | From \`helm rollback\` to working for everyone | Failed checks |"; say "|---|---|---|---|"
  for round in 1 2 3; do
    at=$(date +%s); quiet release bad; done=$(($(date +%s) - at)); sleep 5
    back=$(date +%s); quiet helm rollback taskflow --wait --timeout 3m; until answering; do sleep 0.5; done
    say "| $round | $done s | **$(($(date +%s) - back)) s** | $(not_200 "$at") |"; sleep 5
  done
}

million() {
  cluster_up; version 1.2.0; datastores; quiet release 1.2.0
  sql "INSERT INTO tasks (title) SELECT 'task ' || n FROM generate_series(1, 1000000) n"; sql "VACUUM ANALYZE tasks"
  quiet kubectl exec postgres-0 -- sh -c 'cat >/tmp/waits.sh <<"S"
while true; do psql -qAtU taskflow -c "SELECT coalesce(round(max(extract(epoch FROM now() - query_start)) * 1000), 0) FROM pg_stat_activity WHERE wait_event_type = '"'Lock'"'"; sleep 0.1; done
S'
  say "## TC 13.2: adding a column to a million rows, under load"; say ""
  say "20 new tasks a second, each read back at once."; say ""
  say "| How | Took | Longest wait for a lock | 99% within | Slowest | Failed |"; say "|---|---|---|---|---|---|"
  try() { # name, file with the SQL
    kubectl exec postgres-0 -- sh /tmp/waits.sh >"$OUT/waits.txt" 2>/dev/null & local sampler=$!
    SCRIPT=writes.js load_start "m$n" 20 100s http://taskflow; sleep 10
    local start=$SECONDS; kubectl exec -i postgres-0 -- psql -v ON_ERROR_STOP=1 -U taskflow >>"$OUT/commands.log" 2>&1 <"$2"; local took=$((SECONDS - start))
    result=$(load_result "m$n"); kill $sampler || true; kubectl exec postgres-0 -- pkill -f waits.sh || true; n=$((n + 1))
    say "| $1 | $took s | $(sort -n "$OUT/waits.txt" | tail -1) ms | $(jq .p99_ms <<<"$result") ms | $(jq .max_ms <<<"$result") ms | $(jq .failed <<<"$result") |"
    sql "DROP INDEX IF EXISTS tasks_name"; sql "ALTER TABLE tasks DROP COLUMN IF EXISTS name"; sql "VACUUM FULL ANALYZE tasks"
  }
  n=1; : >"$OUT/nothing.sql"; try "No migration, for comparison" "$OUT/nothing.sql"
  printf '%s\n' 'BEGIN;' 'ALTER TABLE tasks ADD COLUMN name TEXT;' 'UPDATE tasks SET name = title WHERE name IS NULL;' 'CREATE INDEX tasks_name ON tasks (name);' 'COMMIT;' >"$OUT/one.sql"
  try "Everything in one transaction, as most migration tools do" "$OUT/one.sql"
  printf '%s\n' 'ALTER TABLE tasks ADD COLUMN IF NOT EXISTS name TEXT;' 'UPDATE tasks SET name = title WHERE name IS NULL;' 'CREATE INDEX tasks_name ON tasks (name);' >"$OUT/manual.sql"
  try "The manual's two statements, and an ordinary index" "$OUT/manual.sql"
  { cat migrations/003_expand_name.sql; echo 'CREATE INDEX CONCURRENTLY tasks_name ON tasks (name);'; } >"$OUT/ours.sql"
  try "Ours: portions of 5,000, and CREATE INDEX CONCURRENTLY" "$OUT/ours.sql"
}

"$PART"
