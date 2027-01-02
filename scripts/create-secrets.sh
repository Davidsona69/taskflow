#!/usr/bin/env bash
# Makes the database's own password, once. It is random, and it exists only in the cluster, never in Git.
# Usage: create-secrets.sh [namespace]
set -euo pipefail
namespace=${1:-default}
kubectl get secret db-credentials -n "$namespace" >/dev/null 2>&1 && exit 0
# Through a pipe, because the arguments of a command are visible to every user of the machine.
printf 'POSTGRES_USER=taskflow\nPOSTGRES_DB=taskflow\nPOSTGRES_PASSWORD=%s\n' "$(openssl rand -hex 24)" |
  kubectl create secret generic db-credentials -n "$namespace" --from-env-file=/dev/stdin
