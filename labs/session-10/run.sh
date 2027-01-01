#!/usr/bin/env bash
# Session 10 experiments.  Usage: run.sh hosts | images | role   (needs docker, ansible, molecule and packer)
PART=${1:?say which part: hosts, images or role}
LAB=session-10
OUT=$(cd "$(dirname "$0")/../.." && pwd)/lab-results/$LAB
source "$(dirname "$0")/../lib.sh"
ROOT=$PWD LOG=$OUT/commands.log
export ANSIBLE_NOCOLOR=1 ANSIBLE_CONFIG=$ROOT/ansible/ansible.cfg

backend_up() { # something for the proxy to talk to, under the name "taskflow"
  docker network create labnet >/dev/null
  docker run -d --name taskflow --network labnet -e NAME=taskflow -v "$ROOT/labs/session-09:/lab:ro" python:3.12-slim python /lab/backend.py >/dev/null
}
hosts_up() { # two fresh servers that only offer SSH
  mkdir -p ~/.ssh; ssh-keygen -q -t ed25519 -N '' -f ~/.ssh/taskflow_lab
  cp ~/.ssh/taskflow_lab.pub labs/session-10/key.pub
  docker build -q -t lab-host -f labs/session-10/target.Dockerfile labs/session-10 >/dev/null; rm labs/session-10/key.pub
  for n in 1 2; do docker run -d --name "web$n" --hostname "web$n" --network labnet -p "808$n:80" -p "222$n:22" lab-host >/dev/null; done
  sleep 2
}
play() { (cd "$ROOT/ansible" && ansible-playbook site.yml "$@" 2>&1 | tee -a "$LOG" "$OUT/last.txt" >/dev/null; exit "${PIPESTATUS[0]}"); }
recap() { : >"$OUT/last.txt"; play "$@" || true; grep 'changed=' "$OUT/last.txt" | awk '{print $1, $3, $4, $6}'; }
page() { curl -s -m 5 "http://127.0.0.1:$1$2"; }
took() { local start; start=$(date +%s%N); "$@" >>"$LOG" 2>&1; echo $((($(date +%s%N) - start) / 1000000000)); }

hosts() {
  backend_up; hosts_up
  say "## Session 10: configuring hosts with Ansible"; say ""
  say "### First run"; code "$(recap)"
  say "### Second run, nothing changed in between"; code "$(recap)"
  say "- Health of web1 and web2: $(page 8081 /healthz), $(page 8082 /healthz)"
  say "- Through the proxy to TaskFlow: $(page 8081 /tasks)"; say ""
  say "### A broken template"
  cp ansible/roles/edge/templates/proxy.conf.j2 /tmp/good.j2; sed -i 's/keepalive 32;/keepalive 32/' ansible/roles/edge/templates/proxy.conf.j2
  recap >/dev/null; code "$(grep -oE 'invalid|unexpected "}"[^\\"]*|failed to validate|nginx: configuration file [^ ]+ test failed' "$OUT/last.txt" | sort -u; grep 'changed=' "$OUT/last.txt" | awk '{print $1, $4, $6}')"
  say "The host still serves the last good configuration: $(page 8081 /healthz)"; cp /tmp/good.j2 ansible/roles/edge/templates/proxy.conf.j2
  say ""; say "### TC 10.3: someone edits web1 by hand"
  docker exec web1 sed -i 's/proxy_read_timeout 10s/proxy_read_timeout 300s/' /etc/nginx/conf.d/taskflow.conf
  recap --check --diff >/dev/null; code "$(grep -E '^[-+] |^(changed|ok): .*web' "$OUT/last.txt" | grep -E '^[-+] |changed: ' ; grep 'changed=' "$OUT/last.txt" | awk '{print $1, $4}')"
  say "Nothing was changed by looking: $(docker exec web1 grep -o 'proxy_read_timeout.*' /etc/nginx/conf.d/taskflow.conf)"
  recap >/dev/null; say "After a real run: $(docker exec web1 grep -o 'proxy_read_timeout.*' /etc/nginx/conf.d/taskflow.conf)"; say ""
  say "### TC 10.4: a secret in the configuration"
  cd ansible; ANSIBLE_VAULT_PASSWORD=$(openssl rand -hex 24); export ANSIBLE_VAULT_PASSWORD; mkdir -p group_vars/web
  printf 'edge_practice_secret: not-a-real-secret\n' | ansible-vault encrypt --vault-password-file ./vault-password.sh --output group_vars/web/vault.yml >>"$LOG" 2>&1
  code "$(head -3 group_vars/web/vault.yml)"
  show='msg="{{ edge_practice_secret | length }} characters"'
  say "- With the password from the environment: $(ansible web1 --vault-password-file ./vault-password.sh -m debug -a "$show" 2>&1 | tee -a "$LOG" | grep -oE '[0-9]+ characters' | head -1)"
  say "- With a wrong password: $(ANSIBLE_VAULT_PASSWORD=wrong ansible web1 --vault-password-file ./vault-password.sh -m debug -a "$show" 2>&1 | grep -oiE 'decryption failed' | head -1)"
  say "- Files on disk that contain the password: $(grep -rlF "$ANSIBLE_VAULT_PASSWORD" . ~/.ansible 2>/dev/null | wc -l)"
}

replace() { # version: swap both hosts for new ones, one at a time, and wait until each is healthy
  for n in 1 2; do
    docker rm -f "edge$n" >/dev/null 2>&1 || true
    docker run -d --name "edge$n" --network labnet -p "809$n:80" "taskflow-edge:$1" >/dev/null
    for try in $(seq 150); do [ "$(page "809$n" /healthz)" != ok ] || break; sleep 0.2; done
    [ "$try" -lt 150 ] || { echo "edge$n never became healthy"; docker logs --tail 5 "edge$n"; return 1; }
  done
}
bake() { (cd packer && packer build -color=false -var "version=$1" -var "read_timeout=$2" edge.pkr.hcl); }
images() {
  backend_up; hosts_up; (cd packer && packer init . >>"$LOG" 2>&1)
  first=$(took bake 1.0.0 10s); replace 1.0.0
  say "## Session 10: the same role, baked into an image"; say ""
  say "- Image: $(docker images taskflow-edge:1.0.0 --format '{{.Repository}}:{{.Tag}}, {{.Size}}'), built in $first seconds"
  say "- Health: $(page 8091 /healthz). Through the proxy: $(page 8091 /tasks)"; say ""
  say "## TC 10.1: the same change, made in two ways"; say ""
  play >/dev/null
  change=$(took play -e edge_read_timeout=5s); back=$(took play -e edge_read_timeout=10s)
  built=$(took bake 1.1.0 5s); swap=$(took replace 1.1.0); undo=$(took replace 1.0.0)
  say "Change the read timeout from 10 to 5 seconds on two hosts."; say ""
  say "| | Change the live hosts (Ansible) | Replace the hosts (image) |"; say "|---|---|---|"
  say "| Prepare | 0 s | $built s to build the image |"; say "| Roll out | $change s | $swap s |"; say "| Undo | $back s, by running the old version of the code | $undo s, by starting the old image |"
}

role() {
  say "## TC 10.2: the role's own test"; say ""
  ansible-lint --version >>"$LOG" 2>&1; (cd ansible && ansible-lint --offline -q roles/edge site.yml) >>"$LOG" 2>&1 && say "- ansible-lint: no findings" || say "- ansible-lint found something, see the log"
  (cd ansible/roles/edge && molecule test) >"$OUT/molecule.txt" 2>&1 && verdict=passed || verdict=FAILED
  say "- molecule test: $verdict"; code "$(grep -E 'PLAY RECAP|changed=|[Ii]dempotence' "$OUT/molecule.txt" | head -20 | cut -c1-120)"
  [ "$verdict" = passed ]
}

"$PART"
