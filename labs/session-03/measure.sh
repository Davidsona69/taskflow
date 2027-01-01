#!/usr/bin/env bash
# Session 3: build the naive, production and small images on one machine and compare them.
# Needs docker, trivy, syft and jq. Works on copies, so your working folder is never changed.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${OUT:-$REPO/lab-results/session-03}
WORK=$(mktemp -d)
mkdir -p "$OUT"
cleanup() {
  docker rm -f lab3-app lab3-db >/dev/null 2>&1 || true
  docker network rm lab3 >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# The naive copy keeps .git and has no .dockerignore. The clean copy is the repository as it is.
git clone -q "$REPO" "$WORK/naive" && rm "$WORK/naive/.dockerignore"
git clone -q "$REPO" "$WORK/clean"

build() { # name, dockerfile, context: prints the seconds it took
  local start=$SECONDS
  docker build --progress=plain -f "$2" -t "taskflow:$1" "$3" >"$OUT/build-$1.log" 2>&1 \
    || { tail -20 "$OUT/build-$1.log" >&2; exit 1; }
  echo $((SECONDS - start))
}

healthy() { # image: starts it beside a database and prints its health
  docker rm -f lab3-app >/dev/null 2>&1 || true
  docker run -d --name lab3-app --network lab3 \
    -e DATABASE_URL=postgresql://taskflow:taskflow@lab3-db:5432/taskflow "$1" >/dev/null
  for _ in $(seq 30); do
    [ "$(docker inspect --format '{{.State.Health.Status}}' lab3-app)" = healthy ] && break
    sleep 2
  done
  docker inspect --format '{{.State.Health.Status}}' lab3-app
}

docker network create lab3 >/dev/null
docker run -d --name lab3-db --network lab3 -e POSTGRES_USER=taskflow -e POSTGRES_PASSWORD=taskflow \
  -e POSTGRES_DB=taskflow postgres:16-alpine >/dev/null

{
  echo "## Session 3: three images of the same commit"
  echo
  echo "| Image | Unpacked (MB) | Compressed (MB) | First build (s) | Rebuild after a source change (s) | HIGH/CRITICAL | of which fixable | Runs as | Health |"
  echo "|---|---|---|---|---|---|---|---|---|"
} >"$OUT/summary.md"

for name in naive production small; do
  context=$WORK/clean
  case $name in
    naive) file=labs/session-03/Dockerfile.naive context=$WORK/naive ;;
    production) file=Dockerfile ;;
    small) file=labs/session-03/Dockerfile.small ;;
  esac
  first=$(build "$name" "$context/$file" "$context")
  # A real edit. `touch` alone changes nothing, because BuildKit compares content, not dates.
  echo "# changed by the lab" >>"$context/src/main.py"
  again=$(build "$name" "$context/$file" "$context")
  # Two sizes: what a node stores on disk, and what travels over the network.
  box=$(docker create "taskflow:$name")
  unpacked=$(($(docker export "$box" | wc -c) / 1000000))
  docker rm "$box" >/dev/null
  compressed=$(($(docker save "taskflow:$name" | gzip -1 | wc -c) / 1000000))
  trivy image --quiet --scanners vuln --severity HIGH,CRITICAL --format json -o "$OUT/trivy-$name.json" "taskflow:$name"
  found=$(jq '[.Results[]?.Vulnerabilities[]?] | length' "$OUT/trivy-$name.json")
  fixable=$(jq '[.Results[]?.Vulnerabilities[]? | select(.FixedVersion // "" != "")] | length' "$OUT/trivy-$name.json")
  user=$(docker run --rm "taskflow:$name" id -u)
  # The naive image has no HEALTHCHECK, so there is nothing for Docker to report.
  state=$([ "$name" = naive ] && echo "no check" || healthy "taskflow:$name")
  echo "| $name | $unpacked | $compressed | $first | $again | $found | $fixable | $user | $state |" >>"$OUT/summary.md"
done

syft -q taskflow:production -o cyclonedx-json >"$OUT/sbom.json"

secret_in_image() { # image: says where the word hunter2 can still be found
  local dir=$WORK/save-$1 where=""
  mkdir -p "$dir" && docker save "$1" | tar -x -C "$dir"
  while read -r blob; do
    if zcat -f "$blob" 2>/dev/null | grep -qa hunter2; then
      case $(head -c1 "$blob") in "{") where="$where build-history" ;; *) where="$where layer" ;; esac
    fi
  done < <(find "$dir" -type f)
  echo "${where:- nowhere}"
}
mkdir "$WORK/leak" && echo "SECRET=hunter2" >"$WORK/leak/secret.txt"
printf '%s\n' "FROM alpine:3.19" "RUN echo SECRET=hunter2 > /tmp/secret && cat /tmp/secret && rm /tmp/secret" >"$WORK/leak/one"
printf '%s\n' "FROM alpine:3.19" "COPY secret.txt /tmp/secret" "RUN rm /tmp/secret" >"$WORK/leak/two"
printf '%s\n' "FROM alpine:3.19" "RUN --mount=type=secret,id=s cat /run/secrets/s >/dev/null" >"$WORK/leak/safe"
docker build -q -f "$WORK/leak/one" -t leak-one "$WORK/leak" >/dev/null
docker build -q -f "$WORK/leak/two" -t leak-two "$WORK/leak" >/dev/null
docker build -q --secret id=s,src="$WORK/leak/secret.txt" -f "$WORK/leak/safe" -t leak-safe "$WORK/leak" >/dev/null

{
  echo
  echo "**SBOM of the production image:** $(jq '[.components[] | select(.type == "library")] | length' "$OUT/sbom.json") packages"
  echo
  echo "### Is a deleted secret still in the image?"
  echo
  echo "| How it was used | Found in |"
  echo "|---|---|"
  echo "| Created and deleted in one RUN (the manual's example) |$(secret_in_image leak-one) |"
  echo "| Copied in one layer, deleted in the next |$(secret_in_image leak-two) |"
  echo "| Mounted with \`--mount=type=secret\` |$(secret_in_image leak-safe) |"
  echo
  echo "**Without a .dockerignore,** the naive image holds the Git history: the fake key from Session 1 is in"
  echo "$(docker run --rm taskflow:naive git -C /app log --all -S sk-live --oneline | wc -l) commits inside it."
} >>"$OUT/summary.md"
cat "$OUT/summary.md"
