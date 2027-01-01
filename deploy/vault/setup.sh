#!/bin/sh
# Runs inside the Vault pod, once: who may read TaskFlow's database password, and how they prove who they are.
set -eu
vault auth enable kubernetes 2>/dev/null || true
vault write auth/kubernetes/config kubernetes_host=https://kubernetes.default.svc >/dev/null
vault policy write taskflow - <<'POLICY'
path "secret/data/taskflow/*" { capabilities = ["read"] }
POLICY
# Only these two identities, in this one namespace, with a token that was made for Vault and nothing else.
vault write auth/kubernetes/role/taskflow policies=taskflow ttl=1h audience=vault \
  bound_service_account_names=taskflow,taskflow-migrate bound_service_account_namespaces=default >/dev/null
