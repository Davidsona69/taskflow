#!/usr/bin/env bash
# Session 15 experiments.  Usage: run.sh selfheal | promotion | canary | waiting
# Needs docker, kind, kubectl, helm, jq, yq and git.
PART=${1:?say which part: selfheal, promotion, canary or waiting}
LAB=session-15
source "$(dirname "$0")/../lib.sh"
OUT=$(realpath "$OUT") REPORT=$(realpath "$REPORT")
GIT=http://gitea.git:3000/ci
CONFIG=$OUT/config

version() { # name, line to put at the start of list_tasks: builds and pushes it, sets digest_<name> and commit_<name>
  local dir; dir=$(mktemp -d); cp -r Dockerfile requirements.txt src migrations "$dir"
  [ -z "${2:-}" ] || sed -i "/^def list_tasks/,/^):/{s/^):/):\n    $2/}" "$dir/src/main.py"
  [ -z "${3:-}" ] || echo "$3" >"$dir/migrations/005_contract_demo.sql"
  echo "LABEL release=$1" >>"$dir/Dockerfile"; quiet docker build -t "taskflow:$1" "$dir"
  declare -g "digest_$1=$(push "taskflow:$1" taskflow)"
  git -C "$OUT/app" commit -q --allow-empty -m "feat: $1"; quiet git -C "$OUT/app" push "$LOCAL/taskflow.git" HEAD:refs/heads/main
  declare -g "commit_$1=$(git -C "$OUT/app" rev-parse HEAD)"
}
deliver() { # message: commits what changed in the configuration repository. The cluster is never touched
  git -C "$CONFIG" add -A; quiet git -C "$CONFIG" commit --allow-empty -m "$1"; quiet git -C "$CONFIG" push "$LOCAL/taskflow-config.git" HEAD:refs/heads/main
}
release() { # environment, version: writes that version down for the environment, and commits it
  local digest=digest_$2 commit=commit_$2
  yq -i ".spec.sources[0] |= (.targetRevision = \"${!commit}\" | .helm.valuesObject.image = {\"digest\": \"${!digest}\", \"tag\": \"$2\"})" "$CONFIG/apps/taskflow-$1.yaml"; deliver "chore(deploy): promote $2 to $1"
}
state() { kubectl get application "$1" -n argocd -o jsonpath='{.status.sync.status} {.status.health.status} {.status.operationState.phase}' 2>/dev/null || true; }
settled() { local since; for app in "$@"; do since=$(date +%s); until [ "$(state "$app")" = "Synced Healthy Succeeded" ]; do sleep 1; limit "$app is $(state "$app")"; done; done; }
limit() { # stops when one step takes more than 15 minutes, or at once when Argo CD says that something is not allowed
  local wrong; wrong=$(kubectl get applications -n argocd -o json 2>/dev/null | jq -r '[.items[].status.conditions[]? | select(.message | test("not permitted")) | .message][0] // empty')
  [ -z "$wrong" ] || { say "Argo CD refuses it: $wrong"; exit 1; }
  [ $(($(date +%s) - ${since:-$(date +%s)})) -lt 900 ] || { say "Gave up after 15 minutes: $1"; quiet kubectl get applications -n argocd -o yaml; quiet kubectl get pods -A; exit 1; }
}
runs() { # environment, version: every API pod is that version and ready, and no other one is left
  kubectl get pods -n "$1" -l app=taskflow -o json | jq -e --arg d "$(v=digest_$2; echo "${!v}")" '(.items | length > 0) and all(.items[]; (.spec.containers[0].image | endswith($d)) and (.status.containerStatuses[0].ready // false) and (.metadata.deletionTimestamp | not))' >/dev/null
}
again() { local since; since=$(date +%s); until "$@"; do sleep 0.5; limit "$*"; done; } # keeps asking until it is true
wait_runs() { local since; since=$(date +%s); until runs "$1" "$2"; do sleep 1; limit "$1 does not run $2"; done; }
took() { since=$(date +%s); "$@"; echo $(($(date +%s) - since)); }
heard() { kubectl logs -n argocd deployment/argocd-server --tail=-1 | grep -c "Received push event" || true; }
webhook() { # Git tells Argo CD about every commit, instead of waiting until it looks. Creating the hook proves nothing: once, none of its messages arrived
  local id since before; before=$(heard)
  id=$(curl -sf -u "ci:$PASSWORD" -H 'Content-Type: application/json' "$LOCAL_API/repos/ci/taskflow-config/hooks" -d '{"type":"gogs","active":true,"events":["push"],"config":{"url":"https://argocd-server.argocd/api/webhook","content_type":"json"}}' | jq .id)
  quiet curl -sf -u "ci:$PASSWORD" -X POST "$LOCAL_API/repos/ci/taskflow-config/hooks/$id/tests"
  since=$(date +%s); until [ "$(heard)" -gt "$before" ]; do sleep 1; [ $(($(date +%s) - since)) -lt 60 ] || { say "Argo CD never heard from the Git server"; quiet kubectl logs -n git deployment/gitea --tail=40; exit 1; }; done
}

argocd_up() { # Argo CD, a Git server with both repositories, and the one command a person runs
  cluster_up; registry_up
  quiet kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.2/components.yaml
  quiet kubectl -n kube-system patch deployment metrics-server --type=json -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
  quiet kubectl create namespace argocd
  quiet kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml
  quiet kubectl scale -n argocd deployment/argocd-dex-server deployment/argocd-notifications-controller --replicas=0
  quiet helm install external-secrets external-secrets --repo https://charts.external-secrets.io --version 3.0.0 -n external-secrets --create-namespace --wait --timeout 4m
  sed "s/ARGOCD_ADDRESS/$(kubectl get service argocd-server -n argocd -o jsonpath='{.spec.clusterIP}')/" labs/session-15/gitea.yaml >"$OUT/gitea.yaml"; quiet kubectl apply -f "$OUT/gitea.yaml"; quiet kubectl rollout status -n git deployment/gitea --timeout=180s
  PASSWORD=$(openssl rand -hex 16); kubectl exec -n git deployment/gitea -- gitea admin user create --admin --username ci --email ci@example.com --password "$PASSWORD" --must-change-password=false >/dev/null
  kubectl port-forward -n git service/gitea 3000:3000 >/dev/null 2>&1 & trap 'kill %1 2>/dev/null' EXIT
  LOCAL=http://ci:$PASSWORD@127.0.0.1:3000/ci LOCAL_API=http://127.0.0.1:3000/api/v1
  until curl -sf -o /dev/null http://127.0.0.1:3000/api/healthz; do sleep 1; done
  git config --global user.name lab; git config --global user.email lab@example.com
  # The same files as in the real repositories. Only the addresses are different.
  git worktree add -q --detach "$OUT/app" HEAD; cp -r deploy/config-repo "$CONFIG"; git -C "$CONFIG" init -q -b main
  sed -i "s#https://github.com/Davidsona69#$GIT#g" "$CONFIG"/bootstrap.yaml "$CONFIG"/apps/*.yaml
  for env in dev staging prod; do yq -i ".image.repository = \"$REGISTRY/taskflow\" | .ingress.enabled = ${INGRESS:-false} | .canary.enabled = ${CANARY:-false} | .monitoring.enabled = ${CANARY:-false}" "$CONFIG/environments/$env/values.yaml"; done
  version one "${ONE:-}"; for env in ${ENVS:-dev staging prod}; do release "$env" one; done
  for env in dev staging prod; do [[ " ${ENVS:-dev staging prod} " = *" $env "* ]] || { rm "$CONFIG/apps/taskflow-$env.yaml"; sed -i "s/, *{ env: $env }//; s/{ env: $env }, *//" "$CONFIG/apps/datastores.yaml"; }; done; deliver "chore: only the environments this lab needs"
  for what in deployment/argocd-server deployment/argocd-repo-server statefulset/argocd-application-controller deployment/argocd-applicationset-controller; do quiet kubectl rollout status -n argocd "$what" --timeout=180s; done
  since=$(date +%s); quiet kubectl apply -f "$CONFIG/bootstrap.yaml"
  settled apps; for env in ${ENVS:-dev staging prod}; do settled "datastores-$env" "taskflow-$env"; done; first=$(($(date +%s) - since)); webhook
}

copies() { kubectl get "${3:-deployment}/taskflow" -n "$1" -o jsonpath="{.$2.replicas}"; }
selfheal() {
  ENVS="dev prod" argocd_up
  say "## Steps 15.2 and 15.3: a cluster that reads Git"; say ""
  say "One \`kubectl apply -f bootstrap.yaml\`, and $first s later development and production were running, with their databases and passwords."; say ""
  code "$(kubectl get applications -n argocd)"
  say "## Step 15.5: someone changes the cluster by hand"; say ""; say "| By hand | Back to what Git says |"; say "|---|---|"
  back() { [ "$(copies dev spec)" = 1 ]; }
  quiet kubectl scale deployment/taskflow -n dev --replicas=10; say "| Development, no autoscaler: 10 copies instead of 1 | after $(took again back) s |"
  sleep 20; log_level() { kubectl get deployment/taskflow -n prod -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="LOG_LEVEL")].value}'; }
  back() { [ "$(log_level)" = info ]; }
  quiet kubectl set env deployment/taskflow -n prod LOG_LEVEL=debug; say "| Production: another log level | after $(took again back) s |"
  sleep 20; back() { kubectl get service/taskflow -n prod >/dev/null 2>&1; }
  quiet kubectl delete service/taskflow -n prod; say "| Production: the Service deleted | after $(took again back) s |"
  settled taskflow-prod; quiet kubectl scale deployment/taskflow -n prod --replicas=10; sleep 90
  say "| Production, with an autoscaler: 10 copies instead of 4 | after 90 s there are still $(copies prod spec). Argo CD leaves this number alone, and the autoscaler waits 5 minutes before it removes copies |"
  say ""; say "## Step 15.6: undo a release with git revert"; say ""; version two
  say "| | Seconds from the commit until every copy runs it |"; say "|---|---|"
  release prod two; say "| Release, Git tells Argo CD at once | $(took wait_runs prod two) |"; settled taskflow-prod
  quiet git -C "$CONFIG" revert --no-edit HEAD; quiet git -C "$CONFIG" push "$LOCAL/taskflow-config.git" HEAD:refs/heads/main; say "| **Revert**, Git tells Argo CD at once | $(took wait_runs prod one) |"; settled taskflow-prod
  quiet curl -sf -u "ci:$PASSWORD" -X DELETE "$LOCAL_API/repos/ci/taskflow-config/hooks/1"
  release prod two; say "| Release, Argo CD has to come and look | $(took wait_runs prod two) |"; settled taskflow-prod
  quiet git -C "$CONFIG" revert --no-edit HEAD; quiet git -C "$CONFIG" push "$LOCAL/taskflow-config.git" HEAD:refs/heads/main; say "| **Revert**, Argo CD has to come and look | $(took wait_runs prod one) |"; settled taskflow-prod; webhook

  say ""; say "## TC 15.2: two controllers, one number"; say ""
  say "The chart is changed to what most charts do: Git says 2 copies, while the autoscaler wants at least 4. Watched for 3 minutes."; say ""
  say "| | Changes of direction | What the number was |"; say "|---|---|---|"
  watch_copies() { # name
    : >"$OUT/copies-$1.txt"; local end=$(($(date +%s) + 180)); while [ "$(date +%s)" -lt $end ]; do copies prod spec >>"$OUT/copies-$1.txt"; echo >>"$OUT/copies-$1.txt"; sleep 0.5; done
    say "| $2 | **$(grep . "$OUT/copies-$1.txt" | uniq | awk 'NR > 1' | wc -l)** | $(grep . "$OUT/copies-$1.txt" | uniq | head -16 | paste -sd' ') |"
  }
  sed -i -e '/if not .Values.autoscaling.enabled/,/end }}/c\  replicas: 2' "$OUT/app/charts/taskflow/templates/deployment.yaml"; git -C "$OUT/app" commit -qam "feat: write the number of copies down as well"; version fight
  release prod fight; wait_runs prod fight; watch_copies fight "As in most charts"
  yq -i '.spec.ignoreDifferences = [{"group": "apps", "kind": "Deployment", "jsonPointers": ["/spec/replicas"]}]' "$CONFIG/apps/taskflow-prod.yaml"; deliver "fix: leave the number of copies to the autoscaler"; sleep 45
  watch_copies ignore "With the manual's ignoreDifferences"
  watch_release() { yq -i ".env.logLevel = \"$1\"" "$CONFIG/environments/prod/values.yaml"; deliver "chore: log level $1"; watch_copies "$1" "$2"; }
  watch_release debug "The same, during the next release"
  yq -i '.spec.syncPolicy.syncOptions += ["RespectIgnoreDifferences=true"]' "$CONFIG/apps/taskflow-prod.yaml"; deliver "fix: leave it alone during a release too"; sleep 45
  watch_release info "+ RespectIgnoreDifferences, during the next release"
}

promotion() {
  argocd_up
  say "## TC 15.3: from a commit to each environment"; say ""; version two
  say "Git tells Argo CD about every commit. The machines' part only: a person still has to read and approve."; say ""
  say "| Environment | Argo CD has seen it | Every copy runs it | Jobs after the release are done |"; say "|---|---|---|---|"
  for env in dev staging prod; do
    (cd "$CONFIG"; [ $env = dev ] && ./promote.sh dev "$digest_two" "$commit_two" || ./promote.sh $env) >"$OUT/message.txt"
    since=$(date +%s); deliver "$(cat "$OUT/message.txt")"
    until [ "$(kubectl get application "taskflow-$env" -n argocd -o jsonpath='{.spec.sources[0].helm.valuesObject.image.digest}')" = "$digest_two" ]; do sleep 0.5; limit "$env never saw the commit"; done; seen=$(($(date +%s) - since))
    wait_runs $env two; all=$(($(date +%s) - since)); settled "taskflow-$env"; say "| $env | $seen s | $all s | $(($(date +%s) - since)) s |"
  done
  say ""; say "Skipping a step: \`promote.sh prod\` can only take what staging runs. The history of production:"; code "$(git -C "$CONFIG" log --format='%h %s' -- apps/taskflow-prod.yaml | head -5)"

  say "## TC 15.5: production is deleted"; say ""
  sql() { kubectl exec -n prod postgres-0 -- psql -qAtU taskflow -c "$1"; }
  sql "INSERT INTO tasks (name) SELECT 'before the backup' FROM generate_series(1, 500)"; kubectl exec -n prod postgres-0 -- pg_dump -U taskflow --data-only -t tasks taskflow >"$OUT/backup.sql"
  sql "INSERT INTO tasks (name) SELECT 'after the backup' FROM generate_series(1, 20)"; before=$(sql "SELECT count(*) FROM tasks")
  fingerprint() { kubectl get secret db-credentials -n prod -o jsonpath='{.data.POSTGRES_PASSWORD}' | sha256sum; }; old=$(fingerprint); digest=$digest_two
  since=$(date +%s); quiet kubectl delete namespace prod; gone=$(($(date +%s) - since))
  until kubectl get pods -n prod -l app=taskflow --no-headers 2>/dev/null | grep -q .; do sleep 1; limit "production did not come back"; done; exists=$(($(date +%s) - since))
  # "Ready" is what the cluster believes. Whether users get their tasks is another question, so ask as a user would.
  until [ "$(kubectl exec -n prod deployment/taskflow -- python -c 'import urllib.request as u; print(u.urlopen("http://taskflow/tasks", timeout=3).status)' 2>/dev/null)" = 200 ]; do sleep 1; limit "nobody gets an answer"; done; answers=$(($(date +%s) - since))
  wait_runs prod two; until [ "$(kubectl get pods -n prod -l app=taskflow --no-headers | grep -c 1/1)" -ge 4 ]; do sleep 1; limit "not all copies came back"; done; ready=$(($(date +%s) - since))
  say "| | |"; say "|---|---|"
  say "| The namespace was gone after | $gone s |"; say "| New pods existed after | $exists s |"; say "| **The first user got an answer after** | **$answers s**, and nobody typed a command |"; say "| All four copies were ready after | $ready s |"
  say "| Same version as before | $([ "$(kubectl get deployment/taskflow -n prod -o jsonpath='{.spec.template.spec.containers[0].image}' | grep -c "$digest")" = 1 ] && echo yes || echo NO) |"
  say "| Same database password | $([ "$(fingerprint)" = "$old" ] && echo yes || echo "no, a new one was made") |"
  say "| Tasks before, and after | $before, and **$(sql "SELECT count(*) FROM tasks")** |"
  kubectl exec -i -n prod postgres-0 -- psql -qU taskflow <"$OUT/backup.sql" >>"$OUT/commands.log" 2>&1
  say "| After putting the backup back | $(sql "SELECT count(*) FROM tasks"). The $((before - $(sql "SELECT count(*) FROM tasks"))) tasks made after the backup are lost |"
}

canary_up() { # a cluster in which production is released to a few users first
  HOST=taskflow.localtest.me
  prepare() { # everything a canary needs, before Argo CD starts
    quiet kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.15.1/deploy/static/provider/kind/deploy.yaml
    monitoring_up --set grafana.enabled=false --set alertmanager.enabled=false
    quiet kubectl create namespace argo-rollouts; quiet kubectl apply -n argo-rollouts --server-side -f https://raw.githubusercontent.com/argoproj/argo-rollouts/v1.11.0/manifests/install.yaml
    quiet kubectl apply -f deploy/monitoring/alerts.yaml -f deploy/monitoring/rollouts.yaml
    quiet kubectl rollout status -n ingress-nginx deployment/ingress-nginx-controller --timeout=180s; quiet kubectl rollout status -n argo-rollouts deployment/argo-rollouts --timeout=180s
  }
  eval "$(declare -f cluster_up | sed '1s/cluster_up/bare_cluster/')"; cluster_up() { bare_cluster "$@"; prepare; }
  # Shorter steps than in production, so that a whole release fits into a few minutes.
  yq -i '.canary += {"pause": "60s", "interval": "20s", "window": "1m"} | .ingress.host = "'$HOST'" | .ingress.tls.enabled = false' deploy/config-repo/environments/prod/values.yaml
  ENVS=prod INGRESS=true CANARY=true argocd_up; git checkout -q deploy/config-repo
  rollout() { kubectl get rollout/taskflow -n prod -o json; }
  begun() { hash=$(rollout | jq -r .status.stableRS); since=$(date +%s); until [ "$(rollout | jq -r .status.currentPodHash)" != "$hash" ]; do sleep 1; limit "the release did not start"; done; since=$(date +%s); }
}
follow() { # watches until the release is finished or stopped
  top=0
  while :; do
    now=$(rollout); phase=$(jq -r .status.phase <<<"$now"); weight=$(jq -r '.status.canary.weights.canary.weight // 0' <<<"$now"); [ "$weight" -le $top ] || { top=$weight; path="$path $weight% at $(($(date +%s) - since)) s,"; }
    [ "$phase" = Degraded ] && break; [ "$phase" = Healthy ] && [ "$(jq -r .status.stableRS <<<"$now")" != "$hash" ] && break; sleep 1; limit "the release never ended"
  done; ended=$(($(date +%s) - since))
}
canary() {
  canary_up
  attempt() { # version, what is in it
    # The users come when the release begins, however long the commit took to get there. Without users there is
    # nothing to judge, and then the release waits for a person.
    path=""; settled taskflow-prod; release prod "$1"; begun; SCRIPT=steady.js load_start "load-$1" 30 "${3}s" http://ingress-nginx-controller.ingress-nginx.svc/tasks HOST=$HOST
    follow; [ -z "${4:-}" ] || $4; result=$(load_result "load-$1")
    why=$(kubectl get analysisrun -n prod --sort-by=.metadata.creationTimestamp -o json | jq -r '.items[-1].status | "\(.phase). " + ([.metricResults[] | "\(.name): \([.measurements[].value] | join(" "))"] | join("; "))')
    say "### $2"; say ""; say "| | |"; say "|---|---|"
    say "| The release ended | **$phase** after $ended s |"; say "| Share of users on the new version |$path highest $top% |"
    say "| Requests during all of it | $(jq .total <<<"$result"), failed: **$(jq .not_200 <<<"$result")** ($(jq -r '100 * .not_200 / .total * 100 | round / 100' <<<"$result")%), 95% answered within $(jq .p95_ms <<<"$result") ms |"; say "| The checks | $why |"; say "| What Argo CD says | $(state taskflow-prod) |"; say ""
  }
  say "## Step 15.7: a few users first"; say ""; say "30 requests a second through the ingress. Steps of 60 seconds at 10, 30 and 60%, with a check every 20 seconds."; say ""
  version good "" "SELECT 1;"; attempt good "A good release" 330
  sql() { kubectl exec -n prod postgres-0 -- psql -qAtU taskflow -c "$1"; }; settled taskflow-prod
  say "The job that removes old database columns waited for the last user: it ran $(sql "SELECT round(extract(epoch FROM applied_at) - $((since + ended))) FROM schema_migrations WHERE name = '005_contract_demo.sql'") s after the release was complete."; say ""
  version broken "if __import__('random').random() < 0.3: raise RuntimeError('a bug')"
  tree() { code "$(docker run --rm --network host -v "$HOME/.kube:/k:ro" -e KUBECONFIG=/k/config -u 0 quay.io/argoproj/kubectl-argo-rollouts:v1.11.0 get rollout taskflow -n prod --no-color 2>&1 | cut -c1-150 | head -45)"; }
  attempt broken "A release in which 30% of the answers are errors" 260 tree
  say "Alert for the team: $(for _ in $(seq 30); do a=$(ask 'ALERTS{alertname="ReleaseStopped",alertstate="firing"}'); [ -z "$a" ] || break; sleep 5; done; echo "${a:-none}")"; say ""
  repair; settled taskflow-prod
  version slow "__import__('time').sleep(0.8)"; attempt slow "TC 15.4: a release without any error, but 0.8 seconds slower" 260
  say "The error check alone would have let this one through to every user."
}

repair() { quiet git -C "$CONFIG" revert --no-edit HEAD; quiet git -C "$CONFIG" push "$LOCAL/taskflow-config.git" HEAD:refs/heads/main; }
# How long does the repair of a bad release wait? Argo CD first finishes what it has begun, with all its retries.
waits() { # version, seconds until somebody undoes it, what to call it
  path=""; settled taskflow-prod; release prod "$1"; begun; load_start "wait-$1-$2" 30 150s http://ingress-nginx-controller.ingress-nginx.svc/tasks HOST=$HOST
  follow; say "| $3 | $phase after $ended s | $(kubectl get application taskflow-prod -n argocd -o jsonpath='{.status.operationState.retryCount}') |"
  sleep "$2"; before=$(kubectl get application taskflow-prod -n argocd -o json | jq -r '.status.operationState | "\(.phase), retry \(.retryCount // 0)"')
  repair; since=$(date +%s)
  until [ "$(kubectl get application taskflow-prod -n argocd -o json | jq -r '.status.operationState.operation.sync.sources[0].targetRevision == .spec.sources[0].targetRevision and .spec.sources[0].targetRevision == "'"$commit_one"'"')" = true ]; do sleep 1; limit "the repair never began"; done; began=$(($(date +%s) - since))
  settled taskflow-prod; say "| …repaired $2 s later. Argo CD then: $before | the repair began after **$began s** | all is well after **$(($(date +%s) - since)) s** |"
  quiet kubectl delete pod "wait-$1-$2" --wait=false
}
waiting() {
  canary_up; settled taskflow-prod; say "## How long does a repair wait?"; say ""
  say "Retries allowed: $(yq .spec.syncPolicy.retry.limit "$CONFIG/apps/taskflow-prod.yaml"). The very first installation was complete after $first s, and needed $(kubectl get application taskflow-prod -n argocd -o jsonpath='{.status.operationState.retryCount}') retries."; say ""
  say "| | | |"; say "|---|---|---|"
  version broken "if __import__('random').random() < 0.3: raise RuntimeError('a bug')"
  waits broken 0 "A bad release"; waits broken 120 "The same again"
}

"$PART"
