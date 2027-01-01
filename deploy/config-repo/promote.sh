#!/usr/bin/env bash
# Moves a version one step further. It only changes files. Committing them is what releases the version.
#   promote.sh dev <image digest> <commit>   what the pipeline does after every merge
#   promote.sh staging                       what runs in dev goes to staging
#   promote.sh prod                          what runs in staging goes to production
set -euo pipefail
cd "$(dirname "$0")"
to=${1:-}
case $to in
  dev) digest=${2:?which image digest} commit=${3:?which commit of taskflow} ;;
  staging) from=dev ;;
  prod) from=staging ;;
  *) sed -n '2,5p' "$0"; exit 1 ;;
esac
if [ -n "${from:-}" ]; then
  digest=$(yq '.spec.sources[0].helm.valuesObject.image.digest' "apps/taskflow-$from.yaml")
  commit=$(yq '.spec.sources[0].targetRevision' "apps/taskflow-$from.yaml")
fi
[[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "This is not an image digest: '$digest'"; exit 1; }
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "This is not a full commit ID: '$commit'"; exit 1; }
export digest commit tag=${commit:0:7}
yq -i '.spec.sources[0] |= (.targetRevision = strenv(commit) | .helm.valuesObject.image = {"digest": strenv(digest), "tag": strenv(tag)})' "apps/taskflow-$to.yaml"
echo "chore(deploy): promote $tag to $to"
