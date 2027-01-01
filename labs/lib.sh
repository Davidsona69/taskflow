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
  quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/rbac.yaml -f deploy/base/datastores.yaml -f deploy/base/taskflow.yaml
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
load_start() { # name, requests a second, duration, url, extra k6 settings as NAME=value. SCRIPT picks another file
  local name=$1 rate=$2 duration=$3 url=$4; shift 4
  kubectl create configmap k6-script --from-file=labs/k6 --dry-run=client -o yaml | quiet kubectl apply -f -
  local env='{"name":"RATE","value":"'$rate'"},{"name":"DURATION","value":"'$duration'"},{"name":"URL","value":"'$url'"}'
  for pair in "$@"; do env="$env,{\"name\":\"${pair%%=*}\",\"value\":\"${pair#*=}\"}"; done
  quiet kubectl run "$name" --image=grafana/k6:2.4.0 --restart=Never --overrides='{"spec":{"nodeSelector":{"kubernetes.io/hostname":"taskflow-control-plane"},"tolerations":[{"operator":"Exists"}],"containers":[{"name":"'$name'","image":"grafana/k6:2.4.0","args":["run","--quiet","/scripts/'"${SCRIPT:-steady.js}"'"],"env":['$env'],"volumeMounts":[{"name":"s","mountPath":"/scripts"}]}],"volumes":[{"name":"s","configMap":{"name":"k6-script"}}]}}'
  quiet kubectl wait --for=condition=Ready "pod/$name" --timeout=90s
}
load_result() { # name, longest wait: waits for the load to finish and prints its JSON line
  quiet kubectl wait --for=jsonpath='{.status.phase}'=Succeeded "pod/$1" --timeout="${2:-600s}"
  kubectl logs "$1" | grep '^{' | tail -1
}

# ---- monitoring, from Session 11 on ----
monitoring_up() { # extra settings for the chart
  quiet kubectl create namespace monitoring || true
  quiet helm install monitoring oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack --version 97.3.1 \
    -n monitoring -f deploy/monitoring/values.yaml --wait --timeout 6m "$@"
}
taskflow_up() { # extra settings for the chart. Installs the datastores and TaskFlow, with monitoring
  quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/datastores.yaml
  quiet kubectl rollout status statefulset/postgres --timeout=180s
  quiet helm upgrade --install taskflow charts/taskflow --set image.repository=taskflow --set monitoring.enabled=true \
    --set ingress.enabled=false --atomic --timeout 4m "$@"
}
ask() { # PromQL: prints the values, one for each line, with their labels
  kubectl get --raw "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=$(jq -rn --arg q "$1" '$q | @uri')" |
    jq -r '.data.result[] | ((.metric | del(.__name__) | to_entries | map(.value) | join(" ")) + " " + .value[1]) | ltrimstr(" ")'
}
number() { ask "$1" | head -1 | awk -v f="${2:-%.0f}" '{printf f, $NF}'; } # PromQL, printf format: one number
targets_up() { # waits until Prometheus reads this many TaskFlow pods
  # pod!="": Kubernetes' own API server also counts as a target in the default namespace.
  for _ in $(seq 100); do [ "$(number 'count(up{namespace="default",pod!=""} == 1)')" != "$1" ] || return 0; sleep 3; done
  say "Prometheus did not find $1 pods within 5 minutes."; return 1
}

# ---- an image registry of our own, from Session 14 on ----
# The name ends in ".localhost" on purpose: then every program knows that it speaks plain HTTP. Kyverno 1.20 forgets the
# setting for that while it reads signatures, and would report a signed image as unsigned.
REGISTRY=registry.localhost:5000
registry_up() { # the machine, the nodes and the programs in the cluster all know it by one name
  echo "127.0.0.1 registry.localhost" | quiet sudo tee -a /etc/hosts
  quiet docker run -d --name registry.localhost --network kind -p 5000:5000 registry:3
  for node in $(kind get nodes --name taskflow); do docker exec "$node" sh -c "mkdir -p /etc/containerd/certs.d/$REGISTRY && printf '[host.\"http://$REGISTRY\"]\n' > /etc/containerd/certs.d/$REGISTRY/hosts.toml"; done
}
push() { # local image, name in the registry: prints the digest
  quiet docker tag "$1" "localhost:5000/$2"; docker push "localhost:5000/$2" 2>>"$OUT/commands.log" | grep -oE 'sha256:[0-9a-f]{64}' | tail -1
}
