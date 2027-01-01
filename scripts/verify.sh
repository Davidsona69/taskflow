#!/usr/bin/env bash
# Uses TaskFlow as a person would. Stops at the first answer that is wrong.
set -euo pipefail
http=${HTTP_PORT:-8080} https=${HTTPS_PORT:-8443}
host=taskflow.localtest.me
ask() { curl -sS -k -m 15 --resolve "$host:$https:127.0.0.1" --resolve "$host:$http:127.0.0.1" -H 'Content-Type: application/json' "$@"; }
check() { # what, what we expect, what we got
  if [[ $3 == *"$2"* ]]; then echo "ok     $1"; else echo "WRONG  $1: expected '$2', got '$3'"; exit 1; fi
}
site=https://$host:$https
check "the API is alive" '"status":"ok"' "$(ask "$site/healthz")"
check "the API reaches its database" ready "$(ask "$site/readyz")"
check "plain HTTP is sent to HTTPS" 308 "$(ask -o /dev/null -w '%{http_code}' "http://$host:$http/healthz")"
task=$(ask "$site/tasks" -d '{"title": "made by make verify"}')
check "a task can be added" '"title":"made by make verify"' "$task"
id=$(sed -E 's/.*"id":([0-9]+).*/\1/' <<<"$task")
check "completing it is accepted at once" 202 "$(ask -o /dev/null -w '%{http_code}' -X POST "$site/tasks/$id/complete")"
for _ in $(seq 15); do
  done=$(ask "$site/tasks?limit=1&before=$((id + 1))"); [[ $done == *'"done":true'* ]] && break; sleep 1
done
check "the worker finished it" '"done":true' "$done"
check "no copy has crashed" 0 "$(kubectl get pods -o jsonpath='{range .items[*]}{.status.containerStatuses[0].restartCount}{"\n"}{end}' | awk '{s += $1} END {print s + 0}')"
echo "Everything works."
