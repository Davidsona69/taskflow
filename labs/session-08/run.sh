#!/usr/bin/env bash
# Session 8 experiments.  Usage: run.sh drift | state | module   (needs docker, terraform, aws and jq)
PART=${1:?say which part: drift, state or module}
LAB=session-08
OUT=$(cd "$(dirname "$0")/../.." && pwd)/lab-results/$LAB
source "$(dirname "$0")/../lib.sh"
ROOT=$PWD
export TF_IN_AUTOMATION=1 TF_CLI_ARGS="-no-color"
source infra/localstack.sh
cd infra/environments/dev
BUCKET=taskflow-artifacts-dev ADDRESS=module.artifacts.aws_s3_bucket.this

changes() { # what the plan wants to do, one line for each resource; or "No changes"
  terraform plan -out=tfplan >"$OUT/plan.txt" 2>&1 || { tail -5 "$OUT/plan.txt"; return; }
  terraform show -json tfplan | jq -r '[.resource_changes[] | select(.change.actions != ["no-op"]) | "\(.change.actions | join(" and ")): \(.address)"] | if length == 0 then "No changes" else join("\n") end'
}
start() { quiet terraform init; quiet terraform validate; }

drift() {
  start
  say "## Session 8: plan, apply, drift and import"; say ""
  say "### The first plan"; code "$(changes)"
  quiet terraform apply tfplan
  say "### The same plan again, after applying it"; code "$(changes)"
  say "### What Terraform now keeps track of"; code "$(terraform state list)"
  say "State is ignored by Git: \`$(git check-ignore -v terraform.tfstate)\`"; say ""
  say "### Step 8.4: someone changes the bucket by hand"
  aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging 'TagSet=[{Key=Owner,Value=someone-else}]'
  code "$(changes; grep -E '^ +[-+~] ' "$OUT/plan.txt")"
  quiet terraform apply -auto-approve; say "After applying the code again: $(changes)"; say ""
  say "### Step 8.5: adopt a bucket that was made by hand"
  aws s3 mb s3://taskflow-legacy-lab >/dev/null
  printf 'resource "aws_s3_bucket" "legacy" { bucket = "taskflow-legacy-lab" }\n' >legacy.tf
  say "Before the import, the plan would: $(changes)"
  quiet terraform import aws_s3_bucket.legacy taskflow-legacy-lab
  say ""; say "After it: $(changes)"; say ""
  say "### Wrong input is refused"; code "$(cd "$ROOT/infra/modules/artifact-store/examples/basic"; sed -i 's/"dev"/"test"/' main.tf; terraform init >/dev/null; terraform plan 2>&1 | grep -A12 Error)"
  quiet terraform destroy -auto-approve; say "Left in the state after destroy: $(terraform state list | wc -l)"
}

state() {
  start; quiet terraform apply -auto-approve
  say "## TC 8.1: when the state goes wrong"; say ""
  terraform state pull >"$OUT/backup.json"
  say "### A resource is removed from the state, but still exists"
  quiet terraform state rm "$ADDRESS"
  code "$(changes)"
  say "What applying that plan does:"; code "$(terraform apply -auto-approve tfplan 2>&1 | grep -E 'Error|already|Apply complete' | head -4)"
  quiet terraform state rm "$ADDRESS" || true
  quiet terraform import "$ADDRESS" "$BUCKET"
  say "After \`terraform import\` the bucket is known again. But the failed apply had already removed its settings, so the plan puts them back:"; code "$(changes)"
  quiet terraform apply -auto-approve; say "After applying that: $(changes)"; say ""
  say "### A lock left behind by a killed process"
  sed -i 's/= 7$/= 8/' main.tf
  (sleep 60 | terraform apply >"$OUT/waiting.txt" 2>&1) & sleep 12
  pkill -9 -x terraform || true; sleep 1
  code "$( (terraform plan 2>&1 || true) | grep -vE '^\s*$|^╷|^╵' | cut -c1-120 | head -14)"
  id=$(terraform plan 2>&1 | grep -oE '  ID: +[0-9a-f-]+' | awk '{print $2}' || true)
  code "$(terraform force-unlock -force "$id" 2>&1 | head -2)"
  say "Afterwards the plan works again and would: $(changes)"; say ""
  say "### The state file is lost"
  aws s3 rm s3://taskflow-tfstate/taskflow/dev/terraform.tfstate >/dev/null
  say "Terraform now believes it must make $(changes | grep -c create) resources that already exist."
  quiet terraform state push "$OUT/backup.json"
  quiet terraform state rm "$ADDRESS"; quiet terraform import "$ADDRESS" "$BUCKET"; sed -i 's/= 8$/= 7/' main.tf
  say ""; say "After \`terraform state push\` of the backup: $(changes)"
  rm -f "$OUT/backup.json"
}

module() {
  say "## TC 8.2: pinning a module protects the people who use it"; say ""
  copy=$(mktemp -d); git clone -q "$ROOT" "$copy/repo"; cd "$copy/repo"; git config user.name lab; git config user.email lab@example.com
  git tag artifact-store-v1.0.0
  for who in pinned unpinned; do
    ref=$([ $who = pinned ] && echo '?ref=artifact-store-v1.0.0' || true); mkdir -p "$copy/$who"
    printf 'provider "aws" { region = "eu-west-1" }\nmodule "artifacts" {\n  source      = "git::file://%s//infra/modules/artifact-store%s"\n  environment = "%s"\n}\n' "$copy/repo" "$ref" "$([ $who = pinned ] && echo prod || echo staging)" >"$copy/$who/main.tf"
    (cd "$copy/$who"; quiet terraform init; quiet terraform apply -auto-approve)
  done
  sed -i 's/default     = 30/default     = 1/' infra/modules/artifact-store/variables.tf; git commit -q -am "keep old versions for one day only"
  say "The module's default changes from 30 days to 1. What each user's next plan would do:"; say ""
  say "| Who | Next plan |"; say "|---|---|"
  for who in pinned unpinned; do cd "$copy/$who"; quiet terraform init -upgrade; say "| $who | $(changes | paste -sd' ') |"; done
  # The provider's fingerprints for both of our systems, to commit next to the code
  cd "$ROOT/infra/environments/dev"; quiet terraform init; quiet terraform providers lock -platform=linux_amd64 -platform=windows_amd64; cp .terraform.lock.hcl "$OUT/terraform.lock.hcl"
  docker run --rm --user "$(id -u)" -v "$ROOT/infra/modules/artifact-store:/m" quay.io/terraform-docs/terraform-docs:0.20.0 markdown table --output-file README.md --output-mode inject /m >>"$OUT/commands.log" 2>&1; cp "$ROOT/infra/modules/artifact-store/README.md" "$OUT/README.module.md"
}

"$PART"
