#!/usr/bin/env bash
# Session 12, the game day. Each scenario breaks a fresh, working system, waits for an alert, repairs the fault the
# way the runbook says, and measures both. The repair starts as soon as the alert fires, so the repair times leave
# out the time a person needs to understand the problem. A real game day, with people in the roles, measures that.
# Usage: run.sh <database | release | memory | latency | config | neighbour | certificate | queue | preflight | chaos>
PART=${1:?say which scenario}
LAB=session-12
source "$(dirname "$0")/../lib.sh"
HOST=taskflow.localtest.me
INGRESS=ingress-nginx-controller.ingress-nginx.svc

variant() { # tag, line to put at the start of list_tasks: builds an image with a fault in it
  cp src/main.py "$OUT/main.py"; sed -i "/^def list_tasks/a\\    $2" src/main.py
  quiet docker build -t "taskflow:$1" .; cp "$OUT/main.py" src/main.py; FAULTY=taskflow:$1
}
arena() { # everything: cluster, ingress with HTTPS, monitoring, TaskFlow, load, and one user who never stops asking
  cluster_up; [ -z "${FAULTY:-}" ] || quiet kind load docker-image "$FAULTY" --name taskflow
  quiet kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.15.1/deploy/static/provider/kind/deploy.yaml
  quiet pip install -q cryptography; python labs/session-12/certificate.py "$OUT/good" -1 90
  quiet kubectl create secret tls taskflow-tls --cert="$OUT/good/tls.crt" --key="$OUT/good/tls.key"
  quiet kubectl create configmap good-certificate --from-file="$OUT/good/tls.crt"
  monitoring_up --set grafana.enabled=false
  quiet kubectl rollout status -n ingress-nginx deployment/ingress-nginx-controller --timeout=180s
  taskflow_up --set ingress.enabled=true --set ingress.tls.enabled=true --set autoscaling.enabled=false
  quiet kubectl apply -f deploy/monitoring/alerts.yaml; quiet kubectl apply -n monitoring -f deploy/monitoring/probe.yaml
  kubectl exec postgres-0 -- psql -qU taskflow -c "INSERT INTO tasks (name) SELECT 'x' FROM generate_series(1, 50)"
  load_start load 30 1500s "https://$INGRESS/tasks" HOST=$HOST
  quiet kubectl run user --image=curlimages/curl:8.17.0 --restart=Never --overrides='{"spec":{"nodeSelector":{"kubernetes.io/hostname":"taskflow-control-plane"},"tolerations":[{"operator":"Exists"}],"containers":[{"name":"user","image":"curlimages/curl:8.17.0","command":["sh","-c","while true; do echo \"$(date +%s) $(curl -s -m 5 -o /dev/null -w \"%{http_code} %{time_total}\" --cacert /ca/tls.crt --connect-to '$HOST':443:'$INGRESS':443 https://'$HOST'/tasks)\"; sleep 1; done"],"volumeMounts":[{"name":"ca","mountPath":"/ca"}]}],"volumes":[{"name":"ca","configMap":{"name":"good-certificate"}}]}}'
  targets_up 5; until [ "$(number 'count(job:slo_error_ratio:rate1h)')" = 1 ] && [ "$(number 'probe_success')" = 1 ]; do sleep 5; done
  sleep 90 # a quiet stretch, so there is something normal to compare with
}
firing() { ask 'ALERTS{alertstate="firing",team="taskflow"}' | grep -oE 'ErrorBudget[A-Za-z]+|TooManySlowRequests|NobodyIsServing|CertificateInvalid|NewCopiesDoNotStart|KilledForMemory|QueueTooDeep|DeadLettersGrowing|NodeCpuSaturated' | sort -u | paste -sd' ' || true; }
bad_seconds() { kubectl logs user | awk -v since="$1" '$1 >= since && ($2 != 200 || $3 > 1)'; } # since when

game() { # title, what was injected, how to recognise the cause, healthy again when this succeeds
  local title=$1 healthy=$2
  arena
  say "## $title"; say ""
  start=$(date +%s); inject
  until [ -n "$(firing)" ]; do sleep 5; [ $(($(date +%s) - start)) -lt 900 ] || { say "No alert within 15 minutes."; break; }; done
  found=$(date +%s); first=$(firing)
  say "What the investigation finds:"; code "$(clue 2>&1 | cut -c1-230)"
  sleep 20; also=$(firing); noise=$(kubectl get --raw "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/alerts" | jq -r '[.data.alerts[] | select(.state == "firing" and .labels.team != "taskflow") | "\(.labels.alertname) (\(.labels.severity))"] | unique | join(", ")')
  repair=$(date +%s); mitigate
  until $healthy; do sleep 1; [ $(($(date +%s) - repair)) -lt 300 ] || { say "Not healthy after 5 minutes."; break; }; done; sleep 12
  ended=$(date +%s); bad_seconds "$start" >"$OUT/bad.txt"; last=$(tail -1 "$OUT/bad.txt" | cut -d' ' -f1)
  say "| | |"; say "|---|---|"
  say "| First alert | **$first**, after **$((found - start)) s** |"
  say "| Also firing when the repair began | $also |"
  say "| From the repair to healthy | $((ended - 12 - repair)) s |"
  if [ -s "$OUT/bad.txt" ]; then say "| Users had trouble | $(wc -l <"$OUT/bad.txt") failed or slow checks, over $((last - $(head -1 "$OUT/bad.txt" | cut -d' ' -f1) + 1)) s. What they saw: $(awk '{print ($2 == 200 ? "slow" : $2)}' "$OUT/bad.txt" | sort | uniq -c | awk '{printf "%s%s x %s", s, $2, $1; s=", "}') |"
  else say "| Users had trouble | no |"; fi
  say "| Alerts that came with the monitoring chart | ${noise:-none} |"
}
serving() { kubectl rollout status deployment/taskflow --timeout=2s >/dev/null 2>&1 && [ "$(kubectl logs user --tail=3 | awk '$2 == 200 && $3 <= 1' | wc -l)" = 3 ]; }
undo() { quiet kubectl rollout undo deployment/taskflow; }

database() {
  inject() { quiet kubectl scale statefulset/postgres --replicas=0; }
  clue() { kubectl get statefulset postgres; kubectl get pods -l app=taskflow; kubectl logs deployment/taskflow --tail=200 | grep db_unavailable | tail -1; }
  mitigate() { quiet kubectl scale statefulset/postgres --replicas=1; }
  game "1. The database disappears" serving
}
release() {
  variant bad 'raise RuntimeError("bad release")'
  inject() { quiet kubectl set image deployment/taskflow api=taskflow:bad; }
  clue() { kubectl rollout history deployment/taskflow | tail -3; kubectl logs deployment/taskflow --tail=300 | grep -E 'RuntimeError|"status": 500' | tail -2; }
  mitigate() { undo; }
  game "2. A bad release" serving
}
memory() {
  inject() { quiet kubectl set resources deployment/taskflow --requests=memory=48Mi --limits=memory=48Mi; }
  clue() { kubectl get pods -l app=taskflow; kubectl get pods -l app=taskflow -o jsonpath='{range .items[*]}{.metadata.name}: {.status.containerStatuses[0].lastState.terminated.reason} {.status.containerStatuses[0].lastState.terminated.exitCode}{"\n"}{end}' | grep -E '[0-9]$'; }
  mitigate() { undo; }
  game "3. The memory limit is too low" serving
}
latency() {
  variant slow 'time.sleep(3)'
  inject() { quiet kubectl set image deployment/taskflow api=taskflow:slow; }
  clue() { echo "errors: $(number '100 * job:slo_error_ratio:rate5m' '%.2f')%"; echo "99% of requests answered within: $(number 'histogram_quantile(0.99, sum by (le) (rate(http_request_duration_seconds_bucket{route="/tasks"}[1m])))' '%.1f') s"; kubectl rollout history deployment/taskflow | tail -3; }
  mitigate() { undo; }
  game "4. Everything becomes slow" serving
}
config() {
  inject() { quiet kubectl set env deployment/taskflow DATABASE_URL=postgresql://taskflow@no-such-host:5432/taskflow; }
  clue() { kubectl get pods -l app=taskflow; kubectl logs "$(kubectl get pods -l app=taskflow --sort-by=.metadata.creationTimestamp -o name | tail -1)" | grep db_retry | tail -1; }
  mitigate() { undo; }
  game "5. A wrong database address" serving
}
neighbour() {
  # Twelve loops for each of the machine's 4 cores. Without a limit, nothing stops it from taking all it can get.
  inject() { quiet kubectl run hog --image=taskflow:1.0.0 --restart=Never --command -- sh -c 'for i in $(seq 48); do while :; do :; done & done; wait'; }
  clue() { echo "work that waited for the CPU: $(number '100 * max(rate(node_pressure_cpu_waiting_seconds_total[2m]))')% of the time"; ask 'topk(3, sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="default"}[2m])))'; kubectl get pod hog -o jsonpath='limits of hog: {.spec.containers[0].resources}'; }
  mitigate() { quiet kubectl delete pod hog --now; }
  game "6. A greedy neighbour" serving
}
certificate() {
  python labs/session-12/certificate.py "$OUT/expired" -90 -1 2>/dev/null || { quiet pip install -q cryptography; python labs/session-12/certificate.py "$OUT/expired" -90 -1; }
  secret() { kubectl create secret tls taskflow-tls --cert="$OUT/$1/tls.crt" --key="$OUT/$1/tls.key" --dry-run=client -o yaml | quiet kubectl apply -f -; }
  inject() { secret expired; }
  clue() { kubectl get deployment taskflow; kubectl get secret taskflow-tls -o jsonpath='{.data.tls\.crt}' | base64 -d | openssl x509 -noout -dates; kubectl logs user --tail=1; }
  mitigate() { secret good; }
  game "7. The certificate expires" serving
}
queue() {
  depth() { kubectl exec deployment/redis -- redis-cli LLEN tasks:complete | tr -d '\r'; }
  empty() { [ "$(depth)" = 0 ]; }
  inject() { quiet kubectl scale deployment/taskflow-worker --replicas=0; kubectl exec deployment/redis -- redis-cli EVAL "for i=1,20000 do redis.call('RPUSH','tasks:complete','{\"id\":'..(i % 50 + 1)..'}') end" 0 >/dev/null; }
  clue() { kubectl get deployment taskflow-worker; echo "messages waiting: $(depth)"; echo "plan: at about 100 a second for each worker, 4 workers need about $((20000 / 400)) s, more if they share one database"; }
  mitigate() { quiet kubectl scale deployment/taskflow-worker --replicas=4; }
  game "8. Nobody works through the queue" empty
}

preflight() { # the action from scenario 5, shown to work
  cluster_up; quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/datastores.yaml; quiet kubectl rollout status statefulset/postgres --timeout=180s
  install() { helm upgrade --install taskflow charts/taskflow --set image.repository=taskflow --set ingress.enabled=false --atomic --timeout 3m "$@"; }
  quiet install; before=$(kubectl get pods -l app=taskflow -o name | sort | sha256sum)
  say "## The action from scenario 5: refuse a release that can't reach its database"; say ""
  code "$(install --set database.host=no-such-host 2>&1 | grep -v '^W' | head -3)"
  say "- The pods are still the same ones: $([ "$before" = "$(kubectl get pods -l app=taskflow -o name | sort | sha256sum)" ] && echo yes || echo no)"
  say "- A correct release still goes through: $(install --set env.logLevel=debug >>"$OUT/commands.log" 2>&1 && echo yes || echo no)"
}

chaos() {
  quiet sudo apt-get install -y -qq "linux-modules-extra-$(uname -r)" || true; quiet sudo modprobe sch_netem || true
  cluster_up; monitoring_up --set grafana.enabled=false --set alertmanager.enabled=false; taskflow_up --set autoscaling.enabled=false; targets_up 5
  quiet helm install chaos-mesh chaos-mesh --repo https://charts.chaos-mesh.org -n chaos-mesh --create-namespace --set chaosDaemon.runtime=containerd --set chaosDaemon.socketPath=/run/containerd/containerd.sock --set dashboard.create=false --wait --timeout 4m
  say "## TC 12.3: the database answers 200 ms later"; say ""; say "$(sed -n '3,5s/^# *//p' deploy/chaos/slow-database.yaml | sed 's/$/<br>/')"; say ""
  say "| | Requests | Failed | 95% answered within (ms) |"; say "|---|---|---|---|"
  load_start calm 30 50s http://taskflow/tasks; calm=$(load_result calm); say "| Normal | $(jq .total <<<"$calm") | $(jq .not_200 <<<"$calm") | $(jq .p95_ms <<<"$calm") |"
  quiet kubectl apply -f deploy/chaos/slow-database.yaml
  until kubectl get networkchaos -o jsonpath='{.items[0].status.conditions[?(@.type=="AllInjected")].status}' 2>/dev/null | grep -q True; do sleep 1; [ $SECONDS -lt 1100 ] || { quiet kubectl get networkchaos,schedule -o yaml; say "The delay was never injected."; exit 1; }; done
  late_by=$(kubectl exec deployment/taskflow -- python -c 'import os, time, psycopg2; c = psycopg2.connect(os.environ["DATABASE_URL"]).cursor(); t = time.time(); c.execute("SELECT 1"); print(round((time.time() - t) * 1000))')
  say "| One question to the database now takes | $late_by ms | | |"; [ "$late_by" -ge 200 ] || { say ""; say "**The delay did not arrive, so this test proves nothing.**"; exit 1; }
  load_start late 30 45s http://taskflow/tasks; late=$(load_result late); say "| 200 ms late | $(jq .total <<<"$late") | $(jq .not_200 <<<"$late") | $(jq .p95_ms <<<"$late") |"
  say ""; [ "$(jq .not_200 <<<"$late")" = 0 ] && [ "$(jq .p95_ms <<<"$late")" -le 500 ] && say "**The hypothesis held.**" || say "**The hypothesis did not hold.**"
  quiet kubectl delete -f deploy/chaos/slow-database.yaml
}

"$PART"
