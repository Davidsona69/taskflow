#!/usr/bin/env bash
# Starts an image the way production does, with a database and a queue, and uses it once: start_image.sh IMAGE
# The other tests run the code in this folder. Only this one notices a file that is missing in the image.
set -euo pipefail
image=${1:?which image}; net=start-image-$$
trap 'docker rm -f $net-db $net-queue $net-api >/dev/null 2>&1 || true; docker network rm $net >/dev/null 2>&1 || true' EXIT
fail() { echo "The image doesn't work: $1"; docker logs --tail 15 $net-api 2>&1 || true; exit 1; }
docker network create $net >/dev/null
docker run -d --name $net-db --network $net --network-alias db -e POSTGRES_PASSWORD=test -e POSTGRES_DB=taskflow postgres:16.11-alpine >/dev/null
docker run -d --name $net-queue --network $net --network-alias queue redis:7-alpine >/dev/null
for _ in $(seq 30); do docker exec $net-db pg_isready -q -h 127.0.0.1 -U postgres -d taskflow && break; sleep 1; done
settings=(-e DATABASE_URL=postgresql://postgres:test@db:5432/taskflow -e REDIS_URL=redis://queue:6379/0)
# As in every release: first the database, then the program.
docker run --rm --network $net "${settings[@]}" "$image" python -m src.migrate before || { echo "The image doesn't work: it can't update the database"; exit 1; }
# Read-only and without rights, as in the cluster.
docker run -d --name $net-api --network $net --read-only --tmpfs /tmp --cap-drop ALL -p 127.0.0.1::8000 \
  "${settings[@]}" "$image" >/dev/null
at=http://$(docker port $net-api 8000/tcp | head -1)
for _ in $(seq 30); do curl -sf -o /dev/null "$at/readyz" && break; sleep 1; done
curl -sf -o /dev/null "$at/readyz" || fail "it never said that it is ready"
curl -sf "$at/tasks" -H 'Content-Type: application/json' -d '{"title":"from the start test"}' >/dev/null || fail "a task can't be added"
curl -sf "$at/tasks" | grep -q "from the start test" || fail "the new task isn't in the list"
echo "The image works: it started, added a task and read it back."
