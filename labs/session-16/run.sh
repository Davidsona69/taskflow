#!/usr/bin/env bash
# Session 16 experiments.  Usage: run.sh cost | bootstrap | prices | template
PART=${1:?say which part: cost, bootstrap, prices or template}
LAB=session-16
source "$(dirname "$0")/../lib.sh"

containers='namespace="default",container=~"api|worker|postgres|redis"'
measure() { # name: writes what each container used at most, in $OUT/<name>.txt: container, CPU in cores, memory in bytes
  # The 95th percentile of one-minute averages for the CPU: a short peak may wait a moment. The maximum for memory: a
  # container that needs more than it may have is killed.
  ask "max by (container) (quantile_over_time(0.95, rate(container_cpu_usage_seconds_total{$containers}[1m])[$2:30s]))" | sort >"$OUT/cpu.txt"
  ask "max by (container) (max_over_time(container_memory_working_set_bytes{$containers}[$2]))" | sort >"$OUT/memory.txt"
  join "$OUT/cpu.txt" "$OUT/memory.txt" >"$OUT/$1.txt"
}
asked() { ask "max by (container) (kube_pod_container_resource_requests{$containers,resource=\"$1\"})" | sort; }
health() { # since how long: killed for memory, restarts
  echo "killed for memory: $(number "sum(kube_pod_container_status_last_terminated_reason{$containers,reason=\"OOMKilled\"}) or vector(0)"), restarts: $(number "sum(increase(kube_pod_container_status_restarts_total{$containers}[$1])) or vector(0)")"
}
cost() {
  cluster_up; monitoring_up --set grafana.enabled=false --set alertmanager.enabled=false
  taskflow_up --set autoscaling.enabled=false; targets_up 5
  quiet helm install opencost opencost --repo https://opencost.github.io/opencost-helm-chart --version 2.5.37 -n opencost --create-namespace \
    --set opencost.prometheus.internal.enabled=false --set opencost.prometheus.external.enabled=true --set opencost.prometheus.external.url=http://monitoring-kube-prometheus-prometheus.monitoring:9090 \
    --set opencost.metrics.serviceMonitor.enabled=true --set opencost.metrics.serviceMonitor.additionalLabels.release=monitoring --set opencost.ui.enabled=false --wait --timeout 4m
  say "## Steps 16.1 and 16.2: what does it cost, and where is the waste?"; say ""; say "A day of work squeezed into 16 minutes, with 3 API copies and 2 workers."; say ""
  SCRIPT=day.js load_start before 1 1s http://taskflow; before=$(load_result before 1200s); sleep 20; measure before 16m
  say "### OpenCost, the last 20 minutes, in US dollars with its own example prices"; say ""
  say "| Namespace | CPU | Memory | Together | CPU used of what was asked for | Memory used |"; say "|---|---|---|---|---|---|"
  kubectl get --raw "/api/v1/namespaces/opencost/services/opencost:9003/proxy/allocation/compute?window=20m&aggregate=namespace" >"$OUT/opencost.json"
  jq -r '.data[0] | to_entries | sort_by(-.value.totalCost)[] | .value | "| \(.name) | \(.cpuCost * 1e5 | round / 1e5) | \(.ramCost * 1e5 | round / 1e5) | \(.totalCost * 1e5 | round / 1e5) | \(.cpuEfficiency * 100 | round)% | \(.ramEfficiency * 100 | round)% |"' "$OUT/opencost.json" | tee -a "$REPORT" >/dev/null
  say ""; say "### The manual's two questions: asked for, minus used"; say ""
  say "CPU, in cores:"; code "$(ask 'topk(8, sum by (namespace, pod) (kube_pod_container_resource_requests{resource="cpu"}) - sum by (namespace, pod) (rate(container_cpu_usage_seconds_total{container!=""}[15m])))')"
  say "Memory, in MB:"; code "$(ask 'topk(8, (sum by (namespace, pod) (kube_pod_container_resource_requests{resource="memory"}) - sum by (namespace, pod) (container_memory_working_set_bytes{container!=""})) / 1e6)')"

  say "## TC 16.1: ask for what is needed"; say ""
  say "CPU: what 95% of the minutes needed, plus 20%. Memory: the most that was ever used, plus 25%. Memory limit: twice the most."; say ""
  say "| Container | CPU asked for | CPU used | New request | Memory asked for | Memory used | New request | New limit |"; say "|---|---|---|---|---|---|---|---|"
  asked cpu >"$OUT/asked-cpu.txt"; asked memory >"$OUT/asked-memory.txt"; : >"$OUT/new.txt"
  while read -r name cpu memory; do
    new_cpu=$(awk -v u="$cpu" 'BEGIN {v = u * 1200; v = int(v / 5 + 0.999) * 5; print (v < 10 ? 10 : v)}'); new_memory=$(awk -v u="$memory" 'BEGIN {print int(u * 1.25 / 1048576 / 8 + 0.999) * 8}'); limit=$(awk -v u="$memory" 'BEGIN {print int(u * 2 / 1048576 / 8 + 0.999) * 8}')
    echo "$name $new_cpu $new_memory $limit" >>"$OUT/new.txt"
    say "| $name | $(awk -v n="$name" '$1 == n {printf "%.0fm", $2 * 1000}' "$OUT/asked-cpu.txt") | $(awk -v u="$cpu" 'BEGIN {printf "%.0fm", u * 1000}') | **${new_cpu}m** | $(awk -v n="$name" '$1 == n {printf "%.0f MB", $2 / 1048576}' "$OUT/asked-memory.txt") | $(awk -v u="$memory" 'BEGIN {printf "%.0f MB", u / 1048576}') | **$new_memory MB** | $limit MB |"
  done <"$OUT/before.txt"
  total() { ask "sum(kube_pod_container_resource_requests{$containers,resource=\"$1\"})"; }; cpu_before=$(total cpu) memory_before=$(total memory)
  resources() { awk -v n="$1" '$1 == n {printf "{\"requests\":{\"cpu\":\"%sm\",\"memory\":\"%sMi\"},\"limits\":{\"memory\":\"%sMi\"}}", $2, $3, $4}' "$OUT/new.txt"; }
  for pair in statefulset/postgres:postgres deployment/redis:redis; do quiet kubectl patch "${pair%:*}" -p '{"spec":{"template":{"spec":{"containers":[{"name":"'"${pair#*:}"'","resources":'"$(resources "${pair#*:}")"'}]}}}}'; quiet kubectl rollout status "${pair%:*}" --timeout=180s; done
  taskflow_up --set autoscaling.enabled=false --set-json "resources=$(resources api)" --set-json "worker.resources=$(resources worker)"; targets_up 5; sleep 60
  SCRIPT=day.js load_start after 1 1s http://taskflow; after=$(load_result after 1200s); sleep 20
  say ""; say "| The same day again | Before | After |"; say "|---|---|---|"
  say "| CPU asked for by all copies | $cpu_before cores | $(total cpu) cores |"; say "| Memory asked for | $(awk -v b="$memory_before" 'BEGIN {printf "%.0f", b / 1048576}') MB | $(total memory | awk '{printf "%.0f", $1 / 1048576}') MB |"
  say "| Requests | $(jq .total <<<"$before") | $(jq .total <<<"$after") |"; say "| Failed | $(jq .failed <<<"$before") | $(jq .failed <<<"$after") |"
  say "| 95% and 99% answered within | $(jq -r '"\(.p95_ms) and \(.p99_ms)"' <<<"$before") ms | $(jq -r '"\(.p95_ms) and \(.p99_ms)"' <<<"$after") ms |"
  say "| Trouble | | $(health 18m) |"; say "| Work that waited for the CPU | | $(number 'max(rate(node_pressure_cpu_waiting_seconds_total[16m])) * 100' %.1f)% of the time |"
}

bootstrap() {
  # A clean copy, as a partner gets it: only what is in Git, on a machine that has never seen the project.
  copy=$(mktemp -d); quiet git clone --no-local . "$copy"; cd "$copy"
  timed() { local start=$SECONDS; "$@" >"$OLDPWD/$OUT/$1-$2.txt" 2>&1 || { say "\`$*\` FAILED:"; code "$(tail -20 "$OLDPWD/$OUT/$1-$2.txt")"; exit 1; }; say "| \`$*\` | $((SECONDS - start)) s |"; }
  REPORT=$OLDPWD/$REPORT; say "## Step 16.5: from a clean copy to a working system"; say ""; say "| Command | Took |"; say "|---|---|"
  timed make bootstrap; timed make verify; timed make bootstrap; timed make verify
  say ""; say "What \`make verify\` checks:"; code "$(cat "$OLDPWD/$OUT/make-verify.txt")"
  say "| Command | Took |"; say "|---|---|"; timed make destroy; say ""; say "Clusters left: $(kind get clusters 2>/dev/null | wc -l)"
}

prices() { say "## What AWS asks in Ireland"; say ""; python labs/session-16/prices.py | tee -a "$REPORT"; }

template() {
  start=$SECONDS; new=$(mktemp -d); cp -r template/. "$new"; cd "$new"
  since() { echo "$((SECONDS - start)) s"; }; log=$OLDPWD/$OUT; REPORT=$OLDPWD/$REPORT
  say "## Step 16.3: a new service from the template"; say ""; say "| Step | Done after |"; say "|---|---|"
  ./init.sh parcels some-team >"$log/init.txt" 2>&1; say "| \`./init.sh parcels some-team\` | $(since) |"
  say "| No trace of the old name | $(grep -rIl 'myservice\|OWNER' . | wc -l) files left |"
  git init -q; make test >"$log/test.txt" 2>&1; say "| \`make test\` | $(since) |"
  make up >"$log/up.txt" 2>&1; say "| \`make up\`: a cluster with the service in it | $(since) |"
  say "| The service answers | $(kubectl run ask --image=curlimages/curl:8.17.0 --restart=Never --rm -i --quiet -- -s http://parcels/healthz) |"
  OUT=$log; cd "$OLDPWD"; monitoring_up --set alertmanager.enabled=false; cd "$new"
  quiet helm upgrade parcels chart --reuse-values --set monitoring.enabled=true --wait
  for _ in $(seq 60); do [ "$(number 'count(up{service="parcels"} == 1)')" = "$(kubectl get pods -l app=parcels --no-headers | wc -l)" ] && break; sleep 3; done
  say "| With monitoring: copies that Prometheus reads | $(number 'count(up{service="parcels"} == 1)'), after $(since) |"
  say "| Alert rules that are loaded | $(kubectl get --raw "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/rules" | jq '[.data.groups[] | select(.name == "parcels") | .rules[]] | length') |"
  say "| The dashboard is in Grafana | $(kubectl get configmap -l grafana_dashboard=1 --no-headers | wc -l) |"
  kubectl run break --image=curlimages/curl:8.17.0 --restart=Never --command -- sh -c 'while true; do curl -s -o /dev/null http://parcels/broken; sleep 0.1; done' >/dev/null
  broke=$SECONDS; until [ -n "$(ask 'ALERTS{alertname="TooManyErrors",alertstate="firing"}')" ]; do sleep 5; [ $((SECONDS - broke)) -lt 600 ] || break; done
  say "| An alert about a fault we caused | $(ask 'ALERTS{alertname="TooManyErrors",alertstate="firing"}' | grep -q . && echo "fired after $((SECONDS - broke)) s" || echo "did NOT fire") |"
}

"$PART"
