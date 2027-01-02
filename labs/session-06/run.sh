#!/usr/bin/env bash
# Session 6 experiments.  Usage: run.sh scaling | disruption | access   (needs docker, kind, kubectl and jq)
PART=${1:?say which part: scaling, disruption or access}
LAB=session-06
source "$(dirname "$0")/../lib.sh"

scaling() {
  cluster_up; deploy_base
  quiet kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.2/components.yaml
  quiet kubectl -n kube-system patch deployment metrics-server --type=json -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
  quiet kubectl -n kube-system rollout status deployment/metrics-server --timeout=120s
  quiet kubectl apply -f deploy/base/hpa.yaml
  until [ -n "$(kubectl get hpa taskflow -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}')" ]; do sleep 5; done
  say "## Session 6: scaling on CPU"; say ""
  say "300 requests a second to /tasks for 3 minutes, then quiet."; say ""
  say "| Seconds | Load | CPU, percent of request (target 70) | Copies wanted | Copies ready |"; say "|---|---|---|---|---|"
  load_start load 300 180s http://taskflow/tasks
  local start=$SECONDS
  for t in 0 20 40 60 80 100 120 150 180 240 300 360 420 480 540 600; do
    while [ $((SECONDS - start)) -lt "$t" ]; do sleep 1; done
    say "| $t | $([ "$t" -lt 180 ] && echo on || echo off) | $(kubectl get hpa taskflow -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization} | {.status.desiredReplicas}') | $(ready_endpoints) |"
  done
  say ""; say "Load result: \`$(load_result load)\`"
}

drain_both() { # label: drains each worker node in turn under load and reports errors and the fewest ready pods
  load_start "load-$1" 50 240s http://taskflow/tasks REUSE=no
  (while kubectl get pod "load-$1" -o jsonpath='{.status.phase}' | grep -q Running; do ready_endpoints; sleep 1; done) >"$OUT/ready-$1.txt" &
  sleep 5
  for node in taskflow-worker taskflow-worker2; do
    quiet kubectl drain "$node" --ignore-daemonsets --delete-emptydir-data --force --timeout=150s || say "(draining $node did not finish)"
    sleep 5; quiet kubectl uncordon "$node"
    quiet kubectl rollout status deployment/taskflow --timeout=120s || true
  done
  result=$(load_result "load-$1"); wait
  say "| $2 | $(jq .total <<<"$result") | $(jq .not_200 <<<"$result") | $(jq -c .codes <<<"$result" | tr -d '"{}') | $(sort -n "$OUT/ready-$1.txt" | head -1) |"
}
disruption() {
  cluster_up; deploy_base; quiet kubectl apply -f deploy/base/pdb.yaml
  # The load generator and the cluster's DNS stay on the control-plane node, which is never drained.
  say "## Session 6: draining every worker node, one after the other"; say ""
  say "50 requests a second to /tasks for 4 minutes, a new connection each time."; say ""
  say "| Setup | Requests | Not 200 | Codes | Fewest API pods ready |"; say "|---|---|---|---|---|"
  kubectl taint nodes taskflow-control-plane node-role.kubernetes.io/control-plane:NoSchedule- >/dev/null 2>&1 || true
  drain_both first "PodDisruptionBudget only; the database moves with its node"
  pin='{"spec":{"template":{"spec":{"nodeSelector":{"kubernetes.io/hostname":"taskflow-control-plane"}}}}}'
  quiet kubectl delete statefulset/postgres pvc/data-postgres-0; quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/datastores.yaml
  quiet kubectl patch statefulset postgres -p "$pin"; quiet kubectl delete pod postgres-0 --ignore-not-found
  sleep 5; quiet kubectl delete pvc/data-postgres-0 --ignore-not-found --wait=false; quiet kubectl delete pod postgres-0 --ignore-not-found
  quiet kubectl patch deployment redis -p "$pin"
  quiet kubectl rollout status statefulset/postgres --timeout=180s; quiet kubectl rollout status deployment/redis --timeout=120s
  quiet kubectl rollout restart deployment/taskflow; quiet kubectl rollout status deployment/taskflow --timeout=180s
  drain_both second "The same, with the datastores on a node that is not drained"
}

reach() { # label: what a pod carrying this label can open a connection to
  quiet kubectl delete pod probe --ignore-not-found
  quiet kubectl run probe --image=postgres:16-alpine --labels="app=$1" --restart=Never --command -- sleep 300
  quiet kubectl wait --for=condition=Ready pod/probe --timeout=90s; sleep 3
  for target in postgres:5432 redis:6379 taskflow:80 kubernetes.default:443 github.com:443; do
    kubectl exec probe -- nc -z -w 3 "${target%:*}" "${target#*:}" >/dev/null 2>&1 && printf ' yes |' || printf ' no |'
  done
}
access() {
  cluster_up; deploy_base
  say "## Session 6: network policy"; say ""
  say "What a pod can connect to:"; say ""
  say "| Pod | Policies | PostgreSQL | Redis | TaskFlow API | Kubernetes API | Internet |"; say "|---|---|---|---|---|---|---|"
  say "| A stranger | none |$(reach attacker)"
  say "| A broken-into worker | none |$(reach taskflow-worker)"
  quiet kubectl apply -f deploy/base/networkpolicy.yaml; quiet kubectl delete networkpolicy worker-egress; sleep 5
  say "| A stranger | incoming rules |$(reach attacker)"
  say "| A broken-into worker | incoming rules |$(reach taskflow-worker)"
  quiet kubectl apply -f deploy/base/networkpolicy.yaml; sleep 5
  say "| A broken-into worker | incoming rules and worker-egress |$(reach taskflow-worker)"
  quiet kubectl delete pod probe
  say ""; say "The system still works with every policy on: a new task was completed by the worker ="
  kubectl run check --image=taskflow:1.0.0 --restart=Never --rm -i --quiet --command -- python - <<'PY' | tee -a "$REPORT"
import json, time, urllib.request
def call(path, data=None):
    request = urllib.request.Request("http://taskflow" + path, data=data, headers={"content-type": "application/json"})
    return json.load(urllib.request.urlopen(request, timeout=10))
task = call("/tasks", b'{"title": "policy check"}')["id"]
call(f"/tasks/{task}/complete", b"")
time.sleep(4)
print(next(t["done"] for t in call("/tasks") if t["id"] == task))
PY
  say ""; say "## Access control"; say ""
  can() { kubectl auth can-i "$@" --as=system:serviceaccount:default:taskflow 2>/dev/null || true; }
  say "| May the API's identity... | Answer |"; say "|---|---|"
  say "| read the configmap taskflow-config | $(can get configmaps/taskflow-config) |"
  say "| read any other configmap | $(can get configmaps/other) |"
  say "| read secrets | $(can get secrets) |"
  say "| delete pods | $(can delete pods) |"
  say ""; say "### TC 6.4: who has too much power"; say ""
  say "In the cluster as it was made: $(bash scripts/rbac_audit.sh | tail -n +3 | wc -l) accounts."; say ""
  quiet kubectl create serviceaccount old-deploy-bot; quiet kubectl create clusterrolebinding old-deploy-bot --clusterrole=cluster-admin --serviceaccount=default:old-deploy-bot
  quiet kubectl create serviceaccount wildcard-bot; quiet kubectl create role everything --verb='*' --resource=pods; quiet kubectl create rolebinding wildcard-bot --role=everything --serviceaccount=default:wildcard-bot
  say "After adding two accounts that should be found:"; say ""; say "$(bash scripts/rbac_audit.sh)"
  say ""; say "## Quotas"; quiet kubectl apply -f deploy/base/quota.yaml; sleep 5
  code "$(kubectl describe quota team-quota)"
  quiet kubectl run forgot-limits --image=taskflow:1.0.0 --command -- sleep 300
  say "- A pod with no limits is given: $(kubectl get pod forgot-limits -o jsonpath='{.spec.containers[0].resources}')"
  say "- A pod asking for 2 GB: $(kubectl run greedy --image=taskflow:1.0.0 --overrides='{"spec":{"containers":[{"name":"greedy","image":"taskflow:1.0.0","resources":{"limits":{"memory":"2Gi"}}}]}}' 2>&1 | tail -1 | cut -c1-200)"
}

"$PART"
