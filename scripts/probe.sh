#!/bin/sh
# Asks for the task list ten times a second and writes down the time, the status code and how long it took.
# Usage: probe.sh <url> [host header] > rollout.log    Count the failures: awk '$2 != 200' rollout.log | wc -l
while true; do
  echo "$(date +%s) $(curl -sk -o /dev/null -m 5 -w '%{http_code} %{time_total}' ${2:+-H "Host: $2"} "$1")"
  sleep 0.1
done
