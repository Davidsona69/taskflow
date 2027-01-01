#!/usr/bin/env bash
# Session 5 experiments.  Usage: run.sh probes | failures | rollout   (needs docker, kind, kubectl and jq)
PART=${1:?say which part: probes, failures or rollout}
LAB=session-05
source "$(dirname "$0")/../lib.sh"

watch_outage() { # takes the database away for 3 minutes and writes down what the API pods do
  quiet kubectl scale statefulset/postgres --replicas=0
  say ""; say "| Seconds without a database | Restarts so far | Pods receiving traffic |"; say "|---|---|---|"
  for t in 0 30 60 90 120 150 180; do
    say "| $t | $(restarts) | $(ready_endpoints) |"
    [ "$t" = 180 ] || sleep 30
  done
  quiet kubectl scale statefulset/postgres --replicas=1
  quiet kubectl rollout status statefulset/postgres --timeout=120s
  local start=$SECONDS
  until [ "$(ready_endpoints)" = 3 ]; do sleep 1; [ $((SECONDS - start)) -lt 300 ] || break; done
  say ""; say "Seconds from the database returning to all three pods serving: $((SECONDS - start))"
}
liveness() {
  quiet kubectl patch deployment taskflow --type=json -p "[{\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/livenessProbe/httpGet/path\",\"value\":\"$1\"}]"
  quiet kubectl rollout status deployment/taskflow --timeout=180s
}

probes() {
  cluster_up; deploy_base
  say "## Session 5: the cluster, a rollout and the probes"; say ""
  code "$(kubectl get nodes)"
  code "$(kubectl get pods -o wide | cut -c1-110)"
  say "Version reported by the API: $(kubectl get --raw /api/v1/namespaces/default/services/taskflow:http/proxy/healthz | jq -r .version)"
  say ""; say "### Step 5.4: forward, then back"
  quiet kubectl set image deployment/taskflow api=taskflow:1.1.0; quiet kubectl rollout status deployment/taskflow --timeout=180s
  say "- After the update: $(kubectl get deployment taskflow -o jsonpath='{.spec.template.spec.containers[0].image}')"
  quiet kubectl rollout undo deployment/taskflow; quiet kubectl rollout status deployment/taskflow --timeout=180s
  say "- After the undo: $(kubectl get deployment taskflow -o jsonpath='{.spec.template.spec.containers[0].image}')"
  code "$(kubectl rollout history deployment/taskflow)"
  say "### Step 5.5: liveness wrongly pointed at /readyz"; liveness /readyz; watch_outage
  say ""; say "### Step 5.6: liveness correctly on /healthz, same fault"; liveness /healthz; watch_outage
  say ""; say "### Deleting every API pod"
  quiet kubectl delete pod -l app=taskflow --wait=false; quiet kubectl rollout status deployment/taskflow --timeout=180s
  code "$(kubectl get pods -l app=taskflow)"
}

failures() {
  cluster_up
  say "## TC 5.1: the five failure states"; say ""
  quiet kubectl create namespace broken; quiet kubectl config set-context --current --namespace=broken
  quiet kubectl run image-pull --image=taskflow:no-such-tag
  quiet kubectl run crash-loop --image=taskflow:1.0.0 --command -- python -c 'raise SystemExit("DATABASE_URL is not set")'
  quiet kubectl run out-of-memory --image=taskflow:1.0.0 --overrides='{"spec":{"containers":[{"name":"out-of-memory","image":"taskflow:1.0.0","command":["python","-c","x = bytearray(300_000_000); import time; time.sleep(60)"],"resources":{"limits":{"memory":"64Mi"}}}]}}'
  quiet kubectl run unschedulable --image=taskflow:1.0.0 --overrides='{"spec":{"containers":[{"name":"unschedulable","image":"taskflow:1.0.0","resources":{"requests":{"cpu":"64"}}}]}}'
  quiet kubectl run healthy --image=taskflow:1.0.0 --labels=app=taskflow --command -- sleep 600
  quiet kubectl create service clusterip wrong-selector --tcp=80:8000
  sleep 75
  code "$(kubectl get pods)"
  events() { kubectl get events --field-selector "involvedObject.name=$1,type=Warning" -o jsonpath='{range .items[*]}{.reason}: {.message}{"\n"}{end}' | sort -u | cut -c1-230 | tail -3; }
  say "### 1. ImagePullBackOff: \`kubectl describe pod\`"; code "$(events image-pull)"
  say "### 2. CrashLoopBackOff: \`kubectl logs --previous\`"; code "$( (kubectl logs crash-loop --previous 2>/dev/null || kubectl logs crash-loop) | tail -3)"
  say "### 3. OOMKilled: \`kubectl describe pod\`"; code "$(kubectl get pod out-of-memory -o jsonpath='last state: {.status.containerStatuses[0].lastState.terminated.reason}, exit code {.status.containerStatuses[0].lastState.terminated.exitCode}, restarts {.status.containerStatuses[0].restartCount}')"
  say "### 4. Pending: \`kubectl describe pod\`"; code "$(events unschedulable)"
  say "### 5. A Service with no endpoints: compare the selector with the labels"
  code "$(kubectl get endpointslices -l kubernetes.io/service-name=wrong-selector; echo; echo "selector: $(kubectl get service wrong-selector -o jsonpath='{.spec.selector}')"; echo "pod labels: $(kubectl get pod healthy -o jsonpath='{.metadata.labels}')")"
}

count_errors() { # label: restarts every API pod under load and counts the failures
  load_start "load-$1" 100 70s http://taskflow/healthz REUSE=no
  sleep 5; quiet kubectl rollout restart deployment/taskflow; quiet kubectl rollout status deployment/taskflow --timeout=180s
  load_result "load-$1"
}
rollout() {
  cluster_up; deploy_base
  say "## TC 5.2: errors while every API pod is replaced"; say ""
  say "100 requests a second for 70 seconds, a new connection each time."; say ""
  with=$(count_errors graceful)
  quiet kubectl patch deployment taskflow --type=json -p '[{"op":"remove","path":"/spec/template/spec/containers/0/lifecycle"},{"op":"remove","path":"/spec/template/spec/terminationGracePeriodSeconds"}]'
  quiet kubectl rollout status deployment/taskflow --timeout=180s
  without=$(count_errors abrupt)
  say "| Configuration | Requests | Not 200 | Codes | p95 (ms) |"; say "|---|---|---|---|---|"
  row() { say "| $1 | $(jq -r .total <<<"$2") | $(jq -r .not_200 <<<"$2") | $(jq -c .codes <<<"$2" | tr -d '"{}') | $(jq -r .p95_ms <<<"$2") |"; }
  row "With the 5-second preStop pause" "$with"; row "Without it" "$without"
  quiet kubectl apply -f deploy/base/taskflow.yaml; quiet kubectl rollout status deployment/taskflow --timeout=180s
  nodes() { kubectl get pods -l app=taskflow --field-selector=status.phase=Running -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | sort | uniq -c | awk '{printf "%s%s on %s", s, $1, $2; s=", "}'; }
  say ""; say "## TC 5.3: where the three copies run"; say ""
  say "- With the spread rule: $(nodes)"
  quiet kubectl cordon taskflow-worker; quiet kubectl rollout restart deployment/taskflow; quiet kubectl rollout status deployment/taskflow --timeout=180s; sleep 8
  say "- With taskflow-worker closed to new pods: $(nodes)"
  quiet kubectl uncordon taskflow-worker
  say ""; say "## TC 5.4: an init container that waits for PostgreSQL"; say ""
  quiet kubectl scale statefulset/postgres --replicas=0; quiet kubectl scale deployment/taskflow --replicas=0; sleep 10
  quiet kubectl patch deployment taskflow -p '{"spec":{"template":{"spec":{"initContainers":[{"name":"wait-for-postgres","image":"postgres:16-alpine","command":["sh","-c","until pg_isready -h postgres -U taskflow; do sleep 2; done"]}]}}}}'
  quiet kubectl scale deployment/taskflow --replicas=3; sleep 45
  say "Database down for 45 seconds:"; code "$(kubectl get pods -l app=taskflow)"
  quiet kubectl scale statefulset/postgres --replicas=1; quiet kubectl rollout status deployment/taskflow --timeout=180s
  say "Database back:"; code "$(kubectl get pods -l app=taskflow)"
}

"$PART"
