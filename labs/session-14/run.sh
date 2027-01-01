#!/usr/bin/env bash
# Session 14 experiments.  Usage: run.sh secrets | admission | cve
# Needs docker, kind, kubectl, helm, jq, and for "admission" also cosign and syft.
PART=${1:?say which part: secrets, admission or cve}
LAB=session-14
source "$(dirname "$0")/../lib.sh"

secrets() {
  cluster_up; quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/datastores.yaml; quiet kubectl rollout status statefulset/postgres --timeout=180s
  # Development mode keeps everything in memory and has a known key. For a lab only.
  quiet helm install vault vault --repo https://helm.releases.hashicorp.com --version 0.35.0 -n vault --create-namespace --set server.dev.enabled=true --wait --timeout 4m
  quiet kubectl cp deploy/vault/setup.sh vault/vault-0:/tmp/setup.sh; quiet kubectl exec -n vault vault-0 -- sh /tmp/setup.sh
  quiet scripts/rotate-db-password.sh planned # there is no old user yet, so this makes the first one
  quiet helm install taskflow charts/taskflow --set image.repository=taskflow --set vault.enabled=true --set ingress.enabled=false --set autoscaling.enabled=false --atomic --timeout 5m
  say "## Steps 14.2 and 14.3: no password where it doesn't belong"; say ""
  say "- The old practice password in deploy/ and charts/: $(grep -rn replace-in-session-14 deploy charts | wc -l) times"
  say "- In the history it stays, in $(git log --all --oneline -S replace-in-session-14 -- deploy charts | wc -l) commits. It was never used outside these labs, and it opens nothing any more."
  say "- Passwords in the settings of a running API pod: $(kubectl exec deployment/taskflow -c api -- env | grep -ciE 'password|postgresql://' || true)"
  say "- Kubernetes Secrets that TaskFlow's pods refer to: $(kubectl get deployment taskflow taskflow-worker -o json | grep -c secretKeyRef\\\|secretRef || true)"
  say "- What they have instead, with the values hidden:"; code "$(kubectl exec deployment/taskflow -c api -- sh -c 'ls -l /vault/secrets; sed -E "s#//[^@]+@#//(user):(password)@#" /vault/secrets/database-url')"
  say "- Another program in the cluster asks Vault for the same password: $(kubectl run nosy --image=hashicorp/vault:2.2.2 --restart=Never --rm -i --quiet --env=VAULT_ADDR=http://vault.vault:8200 --command -- sh -c 'vault write auth/kubernetes/login role=taskflow jwt="$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)"' 2>&1 | grep -oE 'permission denied|invalid audience[^*]*|not authorized' | head -1)"
  say "- TaskFlow may do everything in the database: $(kubectl exec deployment/taskflow -c api -- python -c 'import psycopg2; from src import database; c = database.connect().cursor(); c.execute("SELECT usesuper FROM pg_user WHERE usename = session_user"); print("yes" if c.fetchone()[0] else "no, only in its own tables")')"
  say ""; say "## TC 14.4: a new password while people work"; say ""; say "20 new tasks a second, each read back at once."; say ""
  say "| Rotation | Took | Requests that failed | Old password afterwards |"; say "|---|---|---|---|"
  for how in planned emergency; do
    old=$(kubectl exec -n vault vault-0 -- vault kv get -format=json secret/taskflow/db | jq -c .data.data)
    SCRIPT=writes.js load_start "rotate-$how" 20 110s http://taskflow; sleep 8
    start=$(date +%s); scripts/rotate-db-password.sh $how >"$OUT/rotate-$how.txt" 2>&1 || say "The $how rotation failed: $(tail -1 "$OUT/rotate-$how.txt")"; took=$(($(date +%s) - start))
    result=$(load_result "rotate-$how")
    say "| $how | $took s | **$(jq .failed <<<"$result")** of $(($(jq .failed <<<"$result") + $(jq .created <<<"$result"))) | $(jq -r '"postgresql://\(.username):\(.password)@postgres/taskflow"' <<<"$old" | kubectl exec -i postgres-0 -- sh -c 'psql "$(cat)" -c "SELECT 1"' 2>&1 | grep -oE 'not permitted to log in|password authentication failed|1 row' | head -1) |"
  done
  say ""; say "What happened, in order:"; for how in planned emergency; do say "- $how: $(paste -sd';' "$OUT/rotate-$how.txt" | sed 's/;/; /g')"; done
}

admission() {
  cluster_up; registry_up; registry=$REGISTRY
  OUT=$(realpath "$OUT") REPORT=$(realpath "$REPORT"); good=$(push taskflow:1.0.0 taskflow:good)
  printf 'FROM taskflow:1.0.0\nLABEL changed-by=an-attacker\n' | quiet docker build -t taskflow:evil -; evil=$(push taskflow:evil taskflow:evil)
  cd "$OUT"; export COSIGN_PASSWORD=""; for who in ours theirs; do quiet cosign generate-key-pair --output-key-prefix "$who"; done
  echo '{"mediaType":"application/vnd.dev.sigstore.signingconfig.v0.2+json","rekorTlogConfig":{},"tsaConfig":{}}' >offline.json # no public log: this registry exists for ten minutes
  sign() { quiet cosign sign --yes --allow-http-registry --allow-insecure-registry --signing-config "$OUT/offline.json" --key "$OUT/$1.key" "$registry/taskflow@$2"; }
  check() { cosign verify --allow-http-registry --allow-insecure-registry --insecure-ignore-tlog=true --key "$1.pub" "$registry/taskflow@$2" 2>&1; }
  sign ours "$good"; syft scan taskflow:1.0.0 -q -o cyclonedx-json=sbom.json
  quiet cosign attest --yes --allow-http-registry --allow-insecure-registry --signing-config offline.json --key ours.key --type cyclonedx --predicate sbom.json "$registry/taskflow@$good"
  say "## Step 14.4: sign, and check the signature"; say ""
  say "- Things listed in the SBOM: $(jq '.components | length' sbom.json)"
  say "- Our image: $(check ours "$good" | grep -oE 'The signatures were verified against the specified public key' || echo 'NOT verified')"
  say "- The changed image: $(check ours "$evil" | grep -ioE 'no (matching )?signatures[a-z ]*' | head -1)"; cd - >/dev/null
  quiet helm install kyverno oci://ghcr.io/kyverno/charts/kyverno --version 3.10.0 -n kyverno --create-namespace --set features.registryClient.allowInsecure=true --set features.policyExceptions.enabled=true --set features.policyExceptions.namespace=policy-exceptions --wait --timeout 5m
  for ns in policy-exceptions node-agents; do quiet kubectl create namespace $ns; done
  quiet kubectl apply -f deploy/policies/pod-baseline.yaml
  # The same policy as on main, but with our lab key, because the lab's images are not signed by the pipeline.
  sed -e "s#ghcr.io/davidsona69/taskflow\*#$registry/taskflow*#" -e '/keyless:/,/subject:/d' deploy/policies/signed-images.yaml | awk -v key="$OUT/ours.pub" '{print} /^      cosign:/ {print "        ctlog: { insecureIgnoreTlog: true, insecureIgnoreSCT: true }\n        key:\n          data: |"; while ((getline line < key) > 0) print "            " line}' >"$OUT/signed-images.yaml"
  quiet kubectl apply -f "$OUT/signed-images.yaml"
  for _ in $(seq 40); do kubectl run probe --image=nginx:latest --dry-run=server 2>&1 | grep -q pod-baseline && break; sleep 3; done
  say ""; say "## Step 14.5: what the cluster refuses"; say ""
  refused() { { kubectl "$@" 2>&1 || true; } | grep -vE '^(Warning|W[0-9])' | tr '\n' ' ' | fold -w 150 | head -6; }
  say "\`kubectl run bad --image=nginx:latest\`:"; code "$(refused run bad --image=nginx:latest --dry-run=server)"
  pod() { # name, image, extra JSON for the container
    echo '{"apiVersion":"v1","kind":"Pod","metadata":{"name":"'"$1"'","labels":{"app":"'"${APP:-$1}"'"}},"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":10001},"containers":[{"name":"c","image":"'"$2"'","command":["sleep","600"],"resources":{"limits":{"memory":"64Mi"}}'"${3:-}"'}]}}'
  }
  try() { pod "$@" >"$OUT/pod.json"; refused create -n "${NS:-default}" -f "$OUT/pod.json"; }
  say "It stops at the first rule that is broken. So here are pods that break only one:"; say ""
  say "An image called \`nginx:latest\`:"; code "$(try latest nginx:latest)"
  say "An image called \`nginx\`. Without a tag, that means the same:"; code "$(try no-tag nginx)"
  say "No memory limit:"; code "$(pod hungry nginx:1.29 | sed 's/,"resources":{[^}]*}}//' >"$OUT/pod.json"; refused create -f "$OUT/pod.json")"
  say "Our own image, signed:"; code "$(try signed "$registry/taskflow@$good")"
  say "The same image, changed by someone, unsigned:"; code "$(try unsigned "$registry/taskflow@$evil")"
  sign theirs "$evil"; say "The changed image, signed with somebody else's key:"; code "$(try stranger "$registry/taskflow@$evil")"
  quiet scripts/create-secrets.sh; quiet kubectl apply -f deploy/base/datastores.yaml; quiet kubectl rollout status statefulset/postgres --timeout=180s
  say "The whole of TaskFlow, with its datastores, under these rules: $(helm install taskflow charts/taskflow --set image.repository=$registry/taskflow --set image.digest="$good" --set ingress.enabled=false --atomic --timeout 4m >>"$OUT/commands.log" 2>&1 && echo "**accepted**, $(ready_endpoints) API copies ready" || echo '**REFUSED**, see the log')"
  say ""; say "## TC 14.5: one exception, as narrow as possible"; say ""
  file=deploy/policies/exception-node-agent.yaml; agent=$(grep -oE 'busybox@sha256:[0-9a-f]{64}' "$file"); privileged=',"securityContext":{"privileged":true}'
  agent() { NS=node-agents APP=disk-agent try "$1" "$agent" "$privileged"; }
  until_soon() { sed "s/2027-02-01T00:00:00Z/$(date -u -d '+80 seconds' +%FT%TZ)/; s/2027-02-01T000000Z/$(date -u -d '+80 seconds' +%FT%H%M%SZ)/" "$file"; }
  say "The privileged agent, before the exception:"; code "$(agent before)"
  # First without the label, to show why it is there.
  until_soon | sed '/cleanup.kyverno.io/d' | quiet kubectl apply -f -; sleep 12
  say "With an exception that ends in about a minute:"; code "$(agent during)"
  say "The same program in another namespace:"; code "$(APP=disk-agent try agent "$agent" "$privileged")"
  say "Another program in the same namespace:"; code "$(NS=node-agents APP=something-else try other "$agent" "$privileged")"
  say "Another image that calls itself the agent:"; code "$(NS=node-agents APP=disk-agent try fake busybox:1.37.0 "$privileged")"
  sleep 90; say "After the end, with only \`expiresAt\`. Kyverno 1.20.0 doesn't look at the date again:"; code "$(agent expired)"
  until_soon | quiet kubectl apply -f -; made=$SECONDS
  for _ in $(seq 60); do kubectl get policyexceptions.policies.kyverno.io -n policy-exceptions node-agent >/dev/null 2>&1 || break; sleep 5; done; sleep 5
  say "With the label too, the exception had been deleted $((SECONDS - made - 5)) seconds after it was made for 80. The agent then:"; code "$(agent deleted)"
  until_soon | sed 's/expiresAt: .*/expiresAt: "2027-01-01T00:00:00Z"/; /cleanup.kyverno.io/d' | quiet kubectl apply -f -; sleep 12
  say "If Argo CD brings the expired one back from Git:"; code "$(agent restored)"
}

cve() {
  export CONFIG=$OUT/config; mkdir -p "$CONFIG/apps"
  quiet docker build -t taskflow:today .
  # An image from "half a year ago": the same code, with the version of Starlette that people had then.
  printf 'FROM taskflow:today\nUSER 0\nRUN rm -rf /deps/starlette* && pip install -q --no-deps --target /deps starlette==1.2.1\nUSER 10001\n' | quiet docker build -t taskflow:older -
  mkdir -p "$OUT/sboms"
  for env in dev:today staging:today prod:older; do
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock:ro anchore/syft:v1.58.0 scan "docker:taskflow:${env#*:}" -q -o cyclonedx-json >"$OUT/sbom.json"
    digest=$(docker inspect "taskflow:${env#*:}" --format '{{.Id}}'); mv "$OUT/sbom.json" "$OUT/sboms/${digest#sha256:}.json"
    echo "image: { digest: $digest }" >"$CONFIG/apps/taskflow-${env%:*}.yaml"
  done
  say "## TC 14.2: a CVE is announced. Are we affected?"; say ""
  say "CVE-2026-54283, in Starlette, repaired in 1.3.1. Starlette is not in requirements.txt: FastAPI brings it along. Production runs an older image in this drill."; say ""
  start=$(date +%s%N); answer=$(python scripts/who_has.py starlette 1.3.1 "$OUT"/sboms/*.json || true); ms=$((($(date +%s%N) - start) / 1000000))
  code "$answer"; say "Answered in $ms ms, from the SBOMs alone."
  say ""; say "- Starlette in requirements.txt: $(grep -c starlette requirements.txt || true) times. Searching our own files would have said \"not affected\"."
  say "- After building production from today's code:"; digest=$(docker inspect taskflow:today --format '{{.Id}}'); echo "image: { digest: $digest }" >"$CONFIG/apps/taskflow-prod.yaml"
  code "$(python scripts/who_has.py starlette 1.3.1 "$OUT"/sboms/*.json || true)"
}

"$PART"
