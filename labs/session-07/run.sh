#!/usr/bin/env bash
# Session 7 experiments.  Usage: run.sh promote | rebuild   (needs docker, kind, kubectl, helm and jq)
PART=${1:?say which part: promote or rebuild}
LAB=session-07
source "$(dirname "$0")/../lib.sh"
CHART=charts/taskflow

registry_up() { # a small registry next to the cluster, known to both sides as localhost:5001
  quiet docker run -d --name registry --network kind -p 127.0.0.1:5001:5000 registry:2
  for node in $(kind get nodes --name taskflow); do
    docker exec "$node" mkdir -p /etc/containerd/certs.d/localhost:5001
    echo '[host."http://registry:5000"]' | docker exec -i "$node" cp /dev/stdin /etc/containerd/certs.d/localhost:5001/hosts.toml
  done
}
release() { # environment, extra helm settings
  local env=$1; shift
  helm upgrade --install "taskflow-$env" "$CHART" -n "$env" -f "$CHART/values-$env.yaml" \
    --set image.repository=localhost:5001/taskflow "$@"
}
running_image() { # environment: the image the API pods are really running
  kubectl get pods -n "$1" -l app=taskflow -o jsonpath='{range .items[*]}{.status.containerStatuses[0].imageID}{"\n"}{end}' | sort -u | sed 's/.*@sha256:\(.\{12\}\).*/\1/' | paste -sd' '
}

promote() {
  cluster_up; registry_up
  quiet docker tag taskflow:1.0.0 localhost:5001/taskflow:1.0.0; quiet docker push localhost:5001/taskflow:1.0.0
  digest=$(docker inspect --format '{{index .RepoDigests 0}}' localhost:5001/taskflow:1.0.0 | cut -d@ -f2)
  say "## Session 7: one image, three environments"; say ""; say "Built once. Digest: \`$digest\`"; say ""
  for env in dev staging prod; do
    quiet kubectl create namespace "$env"; quiet scripts/create-secrets.sh "$env"; quiet kubectl apply -n "$env" -f deploy/base/datastores.yaml
    quiet kubectl rollout status -n "$env" statefulset/postgres --timeout=180s
    quiet release "$env" --set image.digest="$digest" --atomic --timeout 3m
  done
  code "$(helm list -A | cut -f1,2,3,5,6)"
  say "| Environment | Copies | Autoscaler | Image really running | Health test |"; say "|---|---|---|---|---|"
  for env in dev staging prod; do
    helm test "taskflow-$env" -n "$env" >>"$OUT/commands.log" 2>&1 && verdict=passed || verdict=FAILED
    say "| $env | $(kubectl get deployment -n "$env" "taskflow-$env" -o jsonpath='{.status.readyReplicas}') | $(kubectl get hpa -n "$env" -o jsonpath='{range .items[*]}{.spec.minReplicas} to {.spec.maxReplicas}{end}' | grep . || echo none) | $(running_image "$env") | $verdict |"
  done
  say ""; say "### What the installer prints (NOTES.txt)"; code "$(helm get notes taskflow-dev -n dev)"
  say "### Reviewing a change before it happens: \`helm diff upgrade\`"
  quiet helm plugin install https://github.com/databus23/helm-diff --version v3.15.16
  code "$(helm diff upgrade taskflow-staging $CHART -n staging -f $CHART/values-staging.yaml --set image.repository=localhost:5001/taskflow --set image.digest="$digest" --set env.logLevel=debug --no-color -C 2)"
  say "### A release that cannot work, with \`--atomic\`"
  start=$SECONDS
  quiet release prod --set image.digest=sha256:$(printf '0%.0s' {1..64}) --atomic --timeout 45s && say "It succeeded, which is wrong." || say "The upgrade failed and was undone by itself after $((SECONDS - start)) seconds."
  code "$(helm history taskflow-prod -n prod | cut -f1,3,6)"
  say "Production still runs \`$(running_image prod)\`, with $(kubectl get deployment -n prod taskflow-prod -o jsonpath='{.status.readyReplicas}') copies ready."
  quiet helm rollback taskflow-prod 1 -n prod --wait --timeout 2m
  say ""; say "After \`helm rollback taskflow-prod 1\`:"; code "$(helm history taskflow-prod -n prod | tail -1 | cut -f1,3,6)"
}

rebuild() {
  say "## TC 7.3: what happens when staging builds its own image"; say ""
  say "| Environment | Built on | Version of the unpinned package | Image |"; say "|---|---|---|---|"
  for pair in dev:2026-06-01 staging:2026-12-31; do
    env=${pair%%:*} day=${pair#*:}
    quiet docker build --build-arg BUILD_DAY="$day" -t "unpinned:$env" -f labs/session-07/Dockerfile.unpinned labs/session-07
    say "| $env | $day | $(docker run --rm "unpinned:$env") | $(docker inspect --format '{{.Id}}' "unpinned:$env" | cut -c8-19) |"
  done
  say ""; say "Same commit, same Dockerfile, different software. The tests passed on an image that staging never ran."
}

"$PART"
