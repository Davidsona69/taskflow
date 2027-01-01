#!/usr/bin/env bash
# Gives the new service its name. Usage: ./init.sh <service-name> <github-owner>
set -euo pipefail
name=${1:-} owner=${2:-}
[[ $name =~ ^[a-z][a-z0-9-]{1,30}$ ]] || { echo "The name needs small letters, digits and dashes, such as parcel-tracker."; exit 1; }
[[ $owner =~ ^[A-Za-z0-9-]+$ ]] || { sed -n 2p "$0"; exit 1; }
cd "$(dirname "$0")"
grep -rlI --exclude-dir=.git -e myservice -e OWNER . | grep -v '^./init.sh$' | while read -r file; do
  sed -i "s/myservice/$name/g; s/OWNER/$owner/g" "$file"
done
# Names of images must be in small letters.
sed -i "s#ghcr.io/$owner/#ghcr.io/${owner,,}/#g" chart/values.yaml deploy/application.yaml
rm -- "$(basename "$0")"
echo "This is $name now. Next: make test"
