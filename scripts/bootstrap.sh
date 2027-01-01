#!/usr/bin/env bash
# Builds the whole system on this machine. Safe to run again: it repairs or updates what is there.
# The site opens on port 8443. Another one: HTTPS_PORT=9443 make bootstrap
set -euo pipefail
cd "$(dirname "$0")/.."
http=${HTTP_PORT:-8080} https=${HTTPS_PORT:-8443}
for tool in docker kind kubectl helm curl openssl; do
  command -v "$tool" >/dev/null || { echo "Please install $tool first."; exit 1; }
done
docker info >/dev/null 2>&1 || { echo "Docker is installed but not running. Please start it."; exit 1; }
step() { echo; echo "== $*"; }

step "1 of 6: the cluster"
if ! kind get clusters 2>/dev/null | grep -qx taskflow; then
  sed "s/hostPort: 80,/hostPort: $http,/; s/hostPort: 443,/hostPort: $https,/" kind-config.yaml | kind create cluster --name taskflow --config - --wait 180s
fi
kubectl config use-context kind-taskflow

step "2 of 6: our image"
docker build -q -t taskflow:local .
kind load docker-image taskflow:local --name taskflow

step "3 of 6: the front door (ingress-nginx)"
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.15.1/deploy/static/provider/kind/deploy.yaml >/dev/null
# Only the control-plane node has the open ports, and the manifest doesn't ask to run there.
kubectl patch deployment -n ingress-nginx ingress-nginx-controller -p '{"spec":{"template":{"spec":{"nodeSelector":{"ingress-ready":"true"},"tolerations":[{"operator":"Exists"}]}}}}' >/dev/null
kubectl rollout status -n ingress-nginx deployment/ingress-nginx-controller --timeout=300s

step "4 of 6: certificates (cert-manager)"
helm upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager --version v1.22.0 -n cert-manager --create-namespace --set crds.enabled=true --wait --timeout 5m >/dev/null
kubectl apply -f deploy/base/issuer.yaml

step "5 of 6: PostgreSQL and Redis"
scripts/create-secrets.sh
kubectl apply -f deploy/base/datastores.yaml
kubectl rollout status statefulset/postgres --timeout=300s
kubectl rollout status deployment/redis --timeout=300s

step "6 of 6: TaskFlow"
helm upgrade --install taskflow charts/taskflow --set image.repository=taskflow --set image.tag=local \
  --set autoscaling.enabled=false --set ingress.tls.enabled=true --atomic --timeout 5m >/dev/null
kubectl wait --for=condition=Ready certificate/taskflow-tls --timeout=120s

echo
echo "Ready: https://taskflow.localtest.me:$https/docs"
echo "Your browser will warn you, because this machine signed its own certificate."
echo "Next: make verify"
