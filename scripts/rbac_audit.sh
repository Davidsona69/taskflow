#!/usr/bin/env bash
# TC 6.4: list every ServiceAccount that is bound to cluster-admin or to a role with wildcard verbs.
set -euo pipefail
roles=$(kubectl get clusterroles,roles -A -o json | jq '[.items[]
  | select(.metadata.name == "cluster-admin" or any(.rules[]?; (.verbs // []) | index("*")))
  | {kind, name: .metadata.name, namespace: (.metadata.namespace // "")}]')
echo "| ServiceAccount | Role | Where it applies |"
echo "|---|---|---|"
kubectl get clusterrolebindings,rolebindings -A -o json | jq -r --argjson roles "$roles" '
  .items[] | . as $b
  | select(any($roles[]; .kind == $b.roleRef.kind and .name == $b.roleRef.name
      and (.kind == "ClusterRole" or .namespace == $b.metadata.namespace)))
  | .subjects[]? | select(.kind == "ServiceAccount")
  | "| \(.namespace)/\(.name) | \($b.roleRef.name) | \($b.metadata.namespace // "the whole cluster") |"' | sort -u
