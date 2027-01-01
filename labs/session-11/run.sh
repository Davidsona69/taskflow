#!/usr/bin/env bash
# Session 11 experiments.  Usage: run.sh stack | cardinality | queue | scaling   (needs docker, kind, kubectl, helm, jq)
PART=${1:?say which part: stack, cardinality, queue or scaling}
LAB=session-11
source "$(dirname "$0")/../lib.sh"
LIGHT="--set grafana.enabled=false --set alertmanager.enabled=false --set nodeExporter.enabled=false"

stack() {
  cluster_up
  quiet kubectl create namespace monitoring; quiet kubectl apply -n monitoring -f deploy/monitoring/logs-and-traces.yaml
  quiet kubectl create configmap taskflow-dashboards -n monitoring --from-file=deploy/dashboards; quiet kubectl label configmap taskflow-dashboards -n monitoring grafana_dashboard=1
  # Anyone may look around in this lab's Grafana. It is reachable from this machine only.
  monitoring_up --set-string 'grafana.grafana\.ini.auth\.anonymous.enabled=true' --set 'grafana.grafana\.ini.auth\.anonymous.org_role=Editor'
  for name in loki tempo alloy; do quiet kubectl rollout status -n monitoring "deployment/$name" --timeout=180s; done
  taskflow_up --set monitoring.tracesTo=http://tempo.monitoring:4317
  targets_up 5
  say "## Session 11: what Prometheus reads"; say ""; code "$(ask 'up{namespace="default",pod!=""}' | awk '{print $NF, $0}' | cut -c1-120)"
  SCRIPT=mixed.js load_start load 0 120s http://taskflow; result=$(load_result load)
  say "Load: \`$result\`"; say ""
  say "## The four questions"; say ""; say "| Question | Answer |"; say "|---|---|"
  say "| Throughput, requests a second by route | $(ask 'sum by (route) (rate(http_requests_total[3m]))' | awk '{printf "%s %.1f<br>", $1, $2}') |"
  say "| Availability | $(number '1 - ((sum(rate(http_requests_total{status=~"5.."}[3m])) or vector(0)) / sum(rate(http_requests_total[3m])))' '%.4f') |"
  for p in 0.5 0.95 0.99; do say "| Time within which $(awk "BEGIN {print $p * 100}")% are answered | $(number "1000 * histogram_quantile($p, sum by (le) (rate(http_request_duration_seconds_bucket[3m])))") ms |"; done
  say "| Memory used, of the limit, fullest API pod | $(number '100 * max(container_memory_working_set_bytes{container="api"} / on (pod, container) kube_pod_container_resource_limits{container="api",resource="memory"})')% |"
  say "| The manual's availability query, when nothing fails | $(ask '1 - (sum(rate(http_requests_total{status=~"5.."}[3m])) / sum(rate(http_requests_total[3m])))' | wc -l) answers |"
  say ""; say "## TC 11.2: from a slow request to its log lines"; say ""
  kubectl exec postgres-0 -- psql -qU taskflow -c "ALTER TABLE tasks RENAME TO tasks_real; CREATE VIEW tasks AS WITH delay AS MATERIALIZED (SELECT pg_sleep(0.4)) SELECT t.id, t.name, t.done FROM tasks_real t, delay WHERE t.id < 10"
  since=$(date +%s)
  quiet kubectl run slow --image=taskflow:1.0.0 --restart=Never --command -- python -c 'import urllib.request as u; [u.urlopen("http://taskflow/tasks").read() for _ in range(5)]'
  sleep 20; tempo() { kubectl get --raw "/api/v1/namespaces/monitoring/services/tempo:3200/proxy$1"; }
  tempo "/api/search?limit=1&start=$since&end=$(date +%s)&q=$(jq -rn '"{ resource.service.name = \"taskflow-api\" && duration > 400ms }" | @uri')" >"$OUT/search.json"
  trace=$(jq -r '.traces[0].traceID' "$OUT/search.json"); trace=$(printf '%32s' "$trace" | tr ' ' 0)
  say "The database was made 400 ms slower. Tempo was asked for requests slower than that, and found \`$trace\`:"; say ""
  tempo "/api/traces/$trace" >"$OUT/trace.json"
  code "$(jq -r '[.. | .spans? // empty | .[]] | sort_by(.startTimeUnixNano)[] | "\((((.endTimeUnixNano | tonumber) - (.startTimeUnixNano | tonumber)) / 1000000) | round) ms  \(.name)"' "$OUT/trace.json")"
  say "Loki was asked for the log lines with the same trace_id:"
  kubectl get --raw "/api/v1/namespaces/monitoring/services/loki:3100/proxy/loki/api/v1/query_range?limit=10&query=$(jq -rn --arg t "$trace" '"{namespace=\"default\"} |= \"\($t)\"" | @uri')" >"$OUT/logs.json"
  code "$(jq -r '.data.result[].values[][1]' "$OUT/logs.json")"
  quiet pip install -q playwright
  kubectl port-forward -n monitoring service/monitoring-grafana 3000:80 >>"$OUT/commands.log" 2>&1 & sleep 4
  python labs/session-11/screenshots.py "$OUT" "$trace" >>"$OUT/commands.log" 2>&1 || say "The pictures could not be taken."
  kill %1
}

cardinality() {
  cluster_up
  sed -i 's/route = getattr(request.scope.get("route"), "path", "unmatched")/route = request.url.path/' src/telemetry.py; grep -q 'route = request.url.path' src/telemetry.py
  quiet docker build -t taskflow:raw-path .; quiet kind load docker-image taskflow:raw-path --name taskflow
  monitoring_up $LIGHT; taskflow_up --set autoscaling.enabled=false --set monitoring.sampleLimit=0; targets_up 5
  kubectl exec postgres-0 -- psql -qU taskflow -c "INSERT INTO tasks (name) SELECT 'x' FROM generate_series(1, 6000)"
  say "## TC 11.1: an id in a label"; say ""; say "6,000 requests to /tasks/1/complete, /tasks/2/complete and so on, twice."; say ""
  say "| Label used for the address | Request series | All series in Prometheus | Memory of Prometheus (MB) | Size of one /metrics answer (KB) |"; say "|---|---|---|---|---|"
  row() { sleep 35; say "| $1 | $(number 'count({__name__=~"http_request.*"})') | $(number 'prometheus_tsdb_head_series') | $(number 'process_resident_memory_bytes{job=~".*prometheus.*",container="prometheus"} / 1e6') | $(($(kubectl get --raw /api/v1/namespaces/default/services/taskflow:http/proxy/metrics | wc -c) / 1024)) |"; }
  row "before any load"
  SCRIPT=complete.js load_start good 100 60s http://taskflow; quiet load_result good; row "the template, /tasks/{task_id}/complete"
  quiet helm upgrade taskflow charts/taskflow --reuse-values --set image.tag=raw-path --atomic --timeout 3m; targets_up 5
  SCRIPT=complete.js load_start bad 100 60s http://taskflow; quiet load_result bad; row "the real path"
  say ""; say "The query that finds the culprit, \`topk(3, count by (__name__) ({__name__=~\".+\"}))\`:"; code "$(kubectl get --raw "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=$(jq -rn '"topk(3, count by (__name__) ({__name__=~\".+\"}))" | @uri')" | jq -r '.data.result[] | "\(.value[1])  \(.metric.__name__)"')"
  # The guardrail from the post-mortem. "up" is 0 for a copy whose answer was refused.
  quiet helm upgrade taskflow charts/taskflow --reuse-values --set monitoring.sampleLimit=5000 --atomic --timeout 3m; sleep 90
  SCRIPT=complete.js load_start limited 100 30s http://taskflow; quiet load_result limited; sleep 35
  say ""; say "With a limit of 5,000 for each copy: $(number 'count(up{service="taskflow"} == 0)') of $(number 'count(up{service="taskflow"})') copies are refused, and TaskFlow itself has $(number 'count(up{service="taskflow"})') copies serving users as before."
}

queue() {
  cluster_up; monitoring_up $LIGHT; taskflow_up --set autoscaling.enabled=false --set worker.replicaCount=1; targets_up 4
  kubectl exec postgres-0 -- psql -qU taskflow -c "INSERT INTO tasks (name) SELECT 'x' FROM generate_series(1, 20000)"
  workers() { quiet kubectl scale deployment/taskflow-worker --replicas="$1"; quiet kubectl rollout status deployment/taskflow-worker --timeout=90s; until [ "$(kubectl get pods -l app=taskflow-worker -o name | wc -l)" = "$1" ]; do sleep 1; done; }
  depth() { kubectl exec deployment/redis -- redis-cli LLEN tasks:complete | tr -d '\r'; }
  say "## TC 11.4: how deep may the queue get?"; say ""; say "All messages arrive at once. The last one waits longest."; say ""
  say "| Workers | Messages waiting | Seconds until the last one is done | Handled a second |"; say "|---|---|---|---|"
  for pair in 1:1000 1:2000 1:4000 2:4000 2:8000; do
    w=${pair%:*} n=${pair#*:}; workers "$w"
    start=$(date +%s%N)
    kubectl exec deployment/redis -- redis-cli EVAL "for i=1,$n do redis.call('RPUSH','tasks:complete','{\"id\":'..i..',\"queued_at\":'..redis.call('TIME')[1]..'}') end" 0 >/dev/null
    until [ "$(depth)" = 0 ]; do sleep 0.5; done
    ms=$((($(date +%s%N) - start) / 1000000)); rate=$((n * 1000 / ms)); [ "$w" = 1 ] && one=$rate
    say "| $w | $n | $((ms / 1000)) | $rate |"
  done
  say ""; say "One worker handles about $one a second, so a user waits more than 30 seconds once about **$((one * 30)) messages** are waiting."; say ""
  say "### Completions arriving steadily, for 90 seconds"; say ""
  say "| Arriving a second | Workers | Waiting at the end | 95% were done within (s) |"; say "|---|---|---|---|"
  arrive=$((one * 3 / 2)); enough=$(((arrive * 5 / 4 + one - 1) / one))
  for w in 1 "$enough" $((enough + 1)); do
    workers "$w"; SCRIPT=complete.js load_start "steady-$w" "$arrive" 90s http://taskflow; quiet load_result "steady-$w"; left=$(depth); sleep 16
    say "| $arrive | $w | $left | $(number 'histogram_quantile(0.95, sum by (le) (increase(taskflow_completion_seconds_bucket[75s])))' '%.1f') |"
    until [ "$(depth)" = 0 ]; do sleep 1; done; sleep 75
  done
}

scaling() {
  cluster_up; monitoring_up $LIGHT; taskflow_up --set autoscaling.enabled=false; targets_up 5
  quiet kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.2/components.yaml
  quiet kubectl -n kube-system patch deployment metrics-server --type=json -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
  quiet helm install adapter oci://ghcr.io/prometheus-community/charts/prometheus-adapter --version 5.5.0 -n monitoring -f deploy/monitoring/adapter.yaml --wait --timeout 3m
  say "## TC 6.1: scaling on CPU, or on requests"; say ""; say "120 requests a second for 150 seconds, starting from 3 copies. Limits: 70% CPU, or 20 requests a second for each copy, so 6 copies are right. Measured twice, in turn, because other programs on the machine also cost CPU time."; say ""
  say "| Scaled on | Copies wanted after 30 s | 60 s | 90 s | 120 s | 150 s | 95% answered within (ms) | Failed |"; say "|---|---|---|---|---|---|---|---|"
  n=0
  for metric in cpu requests requests cpu; do
    n=$((n + 1))
    if [ $metric = cpu ]; then m='{"type":"Resource","resource":{"name":"cpu","target":{"type":"Utilization","averageUtilization":70}}}'; else m='{"type":"Pods","pods":{"metric":{"name":"http_requests_per_second"},"target":{"type":"AverageValue","averageValue":"20"}}}'; fi
    quiet kubectl scale deployment/taskflow --replicas=3; quiet kubectl rollout status deployment/taskflow --timeout=90s; sleep 75 # until the last minute holds no old load
    echo '{"apiVersion":"autoscaling/v2","kind":"HorizontalPodAutoscaler","metadata":{"name":"taskflow"},"spec":{"scaleTargetRef":{"apiVersion":"apps/v1","kind":"Deployment","name":"taskflow"},"minReplicas":3,"maxReplicas":12,"metrics":['$m'],"behavior":{"scaleUp":{"stabilizationWindowSeconds":0}}}}' | quiet kubectl apply -f -
    until kubectl get hpa taskflow -o jsonpath='{.status.conditions[?(@.type=="ScalingActive")].status}' | grep -q True; do sleep 3; done
    load_start "load-$n" 120 150s http://taskflow/tasks; start=$SECONDS; copies=""
    for t in 30 60 90 120 148; do while [ $((SECONDS - start)) -lt $t ]; do sleep 1; done; copies="$copies $(kubectl get hpa taskflow -o jsonpath='{.status.desiredReplicas}') |"; done
    result=$(load_result "load-$n"); say "| $metric |$copies $(jq .p95_ms <<<"$result") | $(jq .not_200 <<<"$result") |"
    quiet kubectl delete hpa taskflow
  done
}

"$PART"
