#!/usr/bin/env bash
# Session 9 experiments.  Usage: run.sh tls | retries   (needs docker, kind, kubectl, helm, openssl and jq)
PART=${1:?say which part: tls or retries}
LAB=session-09
source "$(dirname "$0")/../lib.sh"
HOST=taskflow.localtest.me
CONTROLLER=https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.15.1/deploy/static/provider/kind/deploy.yaml

ingress_cluster() { # a cluster whose doors are 8080 and 8443, because 80 and 443 may be taken on this machine
  sed 's/hostPort: 80,/hostPort: 8080,/; s/hostPort: 443,/hostPort: 8443,/' kind-config.yaml >"$OUT/kind-ingress.yaml"
  cluster_up "$OUT/kind-ingress.yaml" keep-ports
  quiet kubectl apply -f "$CONTROLLER"
  # Only the control-plane node has the open doors, and the current manifest no longer asks to run there.
  quiet kubectl patch deployment -n ingress-nginx ingress-nginx-controller -p '{"spec":{"template":{"spec":{"nodeSelector":{"ingress-ready":"true"},"tolerations":[{"operator":"Exists"}]}}}}'
  quiet kubectl rollout status -n ingress-nginx deployment/ingress-nginx-controller --timeout=180s
  until curl -s -o /dev/null http://127.0.0.1:8080/; do sleep 1; done
}
ask() { curl -s -m 30 --resolve "$HOST:8080:127.0.0.1" --resolve "$HOST:8443:127.0.0.1" "$@"; }
backend() { # name, delay in seconds, copies, label
  kubectl get configmap backend >/dev/null 2>&1 || quiet kubectl create configmap backend --from-file=labs/session-09/backend.py
  kubectl apply -f - >>"$OUT/commands.log" <<YML
apiVersion: apps/v1
kind: Deployment
metadata: { name: $1 }
spec:
  replicas: $3
  selector: { matchLabels: { pod: $1 } }
  template:
    metadata: { labels: { pod: $1, app: $4 } }
    spec:
      terminationGracePeriodSeconds: 1
      containers:
        - name: web
          image: taskflow:1.0.0
          command: ["python", "/lab/backend.py"]
          env: [{ name: NAME, value: $1 }, { name: DELAY, value: "$2" }]
          ports: [{ containerPort: 8000 }]
          readinessProbe: { httpGet: { path: /count, port: 8000 }, periodSeconds: 2 }
          volumeMounts: [{ name: lab, mountPath: /lab }]
      volumes: [{ name: lab, configMap: { name: backend } }]
YML
  quiet kubectl rollout status "deployment/$1" --timeout=90s
}
rule() { # ingress name, path, service, extra annotations as JSON members
  kubectl apply -f - >>"$OUT/commands.log" <<YML
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata: { name: $1, annotations: { ${4:-} } }
spec:
  ingressClassName: nginx
  rules:
    - host: $HOST
      http: { paths: [{ path: $2, pathType: Prefix, backend: { service: { name: $3, port: { number: 80 } } } }] }
YML
}

tls() {
  ingress_cluster
  quiet helm install cert-manager oci://quay.io/jetstack/charts/cert-manager --version v1.22.0 -n cert-manager --create-namespace --set crds.enabled=true --wait --timeout 3m
  quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/issuer.yaml -f deploy/base/datastores.yaml
  quiet kubectl rollout status statefulset/postgres --timeout=180s
  quiet helm upgrade --install taskflow charts/taskflow --set image.repository=taskflow --set ingress.tls.enabled=true --atomic --timeout 3m
  quiet kubectl wait --for=condition=Ready certificate/taskflow-tls --timeout=90s
  say "## Session 9: HTTPS"; say ""
  code "$(kubectl get ingress taskflow; echo; kubectl get certificate,certificaterequest)"
  kubectl get secret taskflow-tls -o jsonpath='{.data.tls\.crt}' | base64 -d >"$OUT/tls.crt"
  say "### What was issued"; code "$(openssl x509 -in "$OUT/tls.crt" -noout -issuer -dates -ext subjectAltName)"
  say "- HTTPS, trusting this certificate: $(ask --cacert "$OUT/tls.crt" "https://$HOST:8443/healthz")"
  say "- HTTPS, as a browser would see it: $(ask -S -o /dev/null "https://$HOST:8443/healthz" 2>&1 | head -1)"
  say "- Plain HTTP is sent to HTTPS: $(ask -o /dev/null -w '%{http_code}' "http://$HOST:8080/healthz")"
  say "- A hostname we don't serve: $(curl -s -o /dev/null -w '%{http_code}' -H 'Host: other.example' http://127.0.0.1:8080/)"; say ""
  say "### TC 9.1: the number the alert watches"
  kubectl get --raw "/api/v1/namespaces/cert-manager/services/cert-manager:9402/proxy/metrics" | grep '^certmanager_certificate_expiration' | tee "$OUT/metric.txt" >/dev/null
  code "$(cat "$OUT/metric.txt")"
  say "That is $((($(awk '{printf "%.0f", $2}' "$OUT/metric.txt" | head -1) - $(date +%s)) / 86400)) days from now."
  mkdir -p "$OUT/rules"; yq .spec deploy/monitoring/certificates.yaml >"$OUT/rules/rules.yaml"
  cp deploy/monitoring/certificates.test.yaml "$OUT/rules/"
  say ""; say "The alert rule, tested with 20 and 22 days left:"; code "$(docker run -q --rm -v "$OUT_ABS/rules:/r" -w /r --entrypoint promtool prom/prometheus:v3.5.0 test rules certificates.test.yaml 2>&1)"
  say "### Step 9.5: finding a fault, one hop at a time"
  quiet kubectl patch service taskflow --type=merge -p '{"spec":{"selector":{"app":"taskflwo"}}}'; sleep 4
  say "The Service's selector was misspelled on purpose. Users see: $(ask -k -o /dev/null -w '%{http_code}' "https://$HOST:8443/healthz")"; say ""
  say "| Hop | Question | Answer |"; say "|---|---|---|"
  say "| 1 | Is there a rule for this hostname? | $(kubectl get ingress taskflow -o jsonpath='{.spec.rules[0].host} to service {.spec.rules[0].http.paths[0].backend.service.name}') |"
  say "| 2 | Is the certificate valid? | $(kubectl get certificate taskflow-tls -o jsonpath='{.status.conditions[0].type} = {.status.conditions[0].status}') |"
  say "| 3 | Are the pods ready? | $(kubectl get deployment taskflow -o jsonpath='{.status.readyReplicas} of {.status.replicas}') |"
  say "| 4 | Does the Service find them? | $(ready_taskflow) endpoints, **so the fault is here** |"
  say "| 5 | What is the Service looking for? | $(kubectl get service taskflow -o jsonpath='{.spec.selector}') |"
  quiet kubectl patch service taskflow --type=merge -p '{"spec":{"selector":{"app":"taskflow"}}}'; sleep 4
  say ""; say "After the repair: $(ask -k -o /dev/null -w '%{http_code}' "https://$HOST:8443/healthz")"
}
ready_taskflow() { kubectl get endpointslices -l kubernetes.io/service-name=taskflow -o jsonpath='{range .items[*].endpoints[*]}{.addresses[0]}{"\n"}{end}' | grep -c . || true; }

calls() { kubectl get pods -l "app=$1" -o name | while read -r pod; do kubectl exec "$pod" -- python -c 'import urllib.request as u; print(u.urlopen("http://localhost:8000/count").read().decode())'; done | awk '{s += $1} END {print s + 0}'; }
storm() { # label, attempts, slow copies, good copies
  # Pods of the previous round answer "how often were you called" too, so they must be gone first.
  quiet kubectl delete deployment slow good --ignore-not-found --cascade=foreground --timeout=90s
  until [ -z "$(kubectl get pods -l app=storm -o name)" ]; do sleep 1; done
  [ "$4" = 0 ] || backend good 0 "$4" storm; backend slow 5 "$3" storm
  rule storm / storm "\"nginx.ingress.kubernetes.io/proxy-read-timeout\": \"1\", \"nginx.ingress.kubernetes.io/proxy-next-upstream\": \"error timeout\", \"nginx.ingress.kubernetes.io/proxy-next-upstream-tries\": \"$2\""
  sleep 5
  seq 60 | xargs -P 20 -I{} curl -s -m 30 -o /dev/null -w '%{http_code} %{time_total}\n' -H "Host: $HOST" http://127.0.0.1:8080/ >"$OUT/storm.txt"
  received=$(calls storm)
  [ "$received" -ge 60 ] && [ "$received" -le $((60 * $2)) ] || { say "Impossible count: 60 requests with $2 attempts cannot arrive $received times."; exit 1; }
  say "| $1 | $2 | 60 | $received | $(grep -c '^200' "$OUT/storm.txt" || true) | $(awk '{print $2}' "$OUT/storm.txt" | sort -n | tail -1) |"
}
retries() {
  ingress_cluster
  quiet kubectl create service clusterip storm --tcp=80:8000
  say "## TC 9.2: retries, when the pods are slow"; say ""
  say "60 requests. The slow pods take 5 seconds, and the ingress waits 1 second before it tries the next pod."; say ""
  say "| Pods | Attempts allowed | Requests from users | Requests the pods received | Answered | Slowest answer (s) |"; say "|---|---|---|---|---|---|"
  storm "1 slow, 2 good" 1 1 2; storm "1 slow, 2 good" 2 1 2; storm "1 slow, 2 good" 10 1 2
  storm "all 3 slow" 1 3 0; storm "all 3 slow" 2 3 0; storm "all 3 slow" 10 3 0
  quiet kubectl delete ingress storm
  say ""; say "## TC 9.3: a canary chosen by a header"; say ""
  for name in stable canary; do quiet kubectl create service clusterip "$name" --tcp=80:8000; backend "$name" 0 1 "$name"; done
  rule stable / stable
  rule canary / canary '"nginx.ingress.kubernetes.io/canary": "true", "nginx.ingress.kubernetes.io/canary-by-header": "X-Canary"'
  sleep 5; web() { curl -s -H "Host: $HOST" "$@"; }
  say "- Without the header, 20 requests: $(for _ in $(seq 20); do web http://127.0.0.1:8080/; done | sort | uniq -c | awk '{$1=$1; print}')"
  say "- With \`X-Canary: always\`, 20 requests: $(for _ in $(seq 20); do web -H 'X-Canary: always' http://127.0.0.1:8080/; done | sort | uniq -c | awk '{$1=$1; print}')"
  quiet kubectl delete ingress stable canary
  say ""; say "## TC 9.4: two services behind one hostname, with their own time limits"; say ""
  for name in api admin; do quiet kubectl create service clusterip "$name" --tcp=80:8000; backend "$name" 3 1 "$name"; done
  rule api /api api '"nginx.ingress.kubernetes.io/proxy-read-timeout": "2", "nginx.ingress.kubernetes.io/proxy-next-upstream-tries": "1"'
  rule admin /admin admin '"nginx.ingress.kubernetes.io/proxy-read-timeout": "30"'
  sleep 5
  say "Both take 3 seconds to answer."; say ""
  say "- /api, limit 2 seconds: $(web -o /dev/null -w '%{http_code} after %{time_total} s' http://127.0.0.1:8080/api/tasks)"
  say "- /admin, limit 30 seconds: $(web -o /dev/null -w '%{http_code} after %{time_total} s' http://127.0.0.1:8080/admin/report)"
}

OUT_ABS=$PWD/$OUT
"$PART"
