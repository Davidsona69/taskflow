# Shared by the cluster labs. Source it from a script that has set LAB, such as LAB=session-05.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
OUT=${OUT:-lab-results/$LAB}
mkdir -p "$OUT"
REPORT=$OUT/${PART:-report}.md
: >"$REPORT"
say() { echo "$*" | tee -a "$REPORT"; }
code() { say '```'; say "$*"; say '```'; }
quiet() { "$@" >>"$OUT/commands.log" 2>&1; }

cluster_up() { # creates the three-node cluster and loads two versions of the image
  # The labs talk to the cluster from inside, and port 443 is sometimes taken on GitHub's machines.
  if [ "${2:-}" = keep-ports ]; then cp "$1" "$OUT/kind.yaml"; else sed '/extraPortMappings/,/443/d' "${1:-kind-config.yaml}" >"$OUT/kind.yaml"; fi
  quiet kind create cluster --name taskflow --config "$OUT/kind.yaml" --wait 120s
  quiet docker build -t taskflow:1.0.0 .
  quiet docker tag taskflow:1.0.0 taskflow:1.1.0
  quiet kind load docker-image taskflow:1.0.0 taskflow:1.1.0 --name taskflow
}
deploy_base() {
  quiet kubectl apply -f deploy/base/rbac.yaml -f deploy/base/datastores.yaml -f deploy/base/taskflow.yaml
  quiet kubectl rollout status statefulset/postgres --timeout=180s
  quiet kubectl rollout status deployment/taskflow --timeout=180s
  quiet kubectl rollout status deployment/taskflow-worker --timeout=180s
}
ready_endpoints() { # how many API pods may receive traffic right now
  kubectl get endpointslices -l kubernetes.io/service-name=taskflow \
    -o jsonpath='{range .items[*].endpoints[?(@.conditions.ready==true)]}{.addresses[0]}{"\n"}{end}' | grep -c . || true
}
restarts() { # all restarts of the API pods added together
  kubectl get pods -l app=taskflow -o jsonpath='{range .items[*]}{.status.containerStatuses[0].restartCount}{"\n"}{end}' | awk '{s += $1} END {print s + 0}'
}
# The load generator runs on the control-plane node, so it never competes with the app and is never drained.
load_start() { # name, requests a second, duration, url, extra k6 settings as NAME=value
  local name=$1 rate=$2 duration=$3 url=$4; shift 4
  kubectl create configmap k6-script --from-file=labs/k6/steady.js --dry-run=client -o yaml | quiet kubectl apply -f -
  local env='{"name":"RATE","value":"'$rate'"},{"name":"DURATION","value":"'$duration'"},{"name":"URL","value":"'$url'"}'
  for pair in "$@"; do env="$env,{\"name\":\"${pair%%=*}\",\"value\":\"${pair#*=}\"}"; done
  quiet kubectl run "$name" --image=grafana/k6:2.4.0 --restart=Never --overrides='{"spec":{"nodeSelector":{"kubernetes.io/hostname":"taskflow-control-plane"},"tolerations":[{"operator":"Exists"}],"containers":[{"name":"'$name'","image":"grafana/k6:2.4.0","args":["run","--quiet","/scripts/steady.js"],"env":['$env'],"volumeMounts":[{"name":"s","mountPath":"/scripts"}]}],"volumes":[{"name":"s","configMap":{"name":"k6-script"}}]}}'
  quiet kubectl wait --for=condition=Ready "pod/$name" --timeout=90s
}
load_result() { # name: waits for the load to finish and prints its JSON line
  quiet kubectl wait --for=jsonpath='{.status.phase}'=Succeeded "pod/$1" --timeout=600s
  kubectl logs "$1" | grep '^{' | tail -1
}
