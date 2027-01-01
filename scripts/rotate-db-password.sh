#!/usr/bin/env bash
# Gives TaskFlow a new database user and password. Usage: rotate-db-password.sh planned | emergency
#
# planned:   new one first, old one last. Nobody notices, but the old password works until the end.
# emergency: someone else has the password. Old one first, so they are locked out at once. Users see errors
#            until every copy has the new one.
set -euo pipefail
how=${1:-}; [[ $how == planned || $how == emergency ]] || { sed -n '2,7p' "$0"; exit 1; }
sql() { kubectl exec -i statefulset/postgres -- psql -v ON_ERROR_STOP=1 -qAtU taskflow; } # reads SQL from a pipe
vault() { kubectl exec -i -n vault vault-0 -- vault "$@"; }

old=$(vault kv get -field=username secret/taskflow/db 2>/dev/null || true)
[ "$old" = taskflow_a ] && new=taskflow_b || new=taskflow_a
password=$(openssl rand -hex 24)

lock_out_old() {
  [ -n "$old" ] || return 0
  echo "ALTER ROLE $old NOLOGIN PASSWORD NULL; SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE usename = '$old';" | sql >/dev/null
  echo "$(date +%T) $old is locked out"
}
[ "$how" = planned ] || lock_out_old

# The two users take turns. Both act as "taskflow_app", so it doesn't matter which of them made a table. That role
# owns TaskFlow's tables and nothing else. The user "taskflow" made the database and may do everything in it, which
# is more than an application should have.
sql <<SQL
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'taskflow_app') THEN
    CREATE ROLE taskflow_app NOLOGIN;
    GRANT USAGE, CREATE ON SCHEMA public TO taskflow_app;
    ALTER TABLE IF EXISTS tasks OWNER TO taskflow_app;
    ALTER TABLE IF EXISTS schema_migrations OWNER TO taskflow_app;
  END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$new') THEN CREATE ROLE $new IN ROLE taskflow_app; END IF;
END \$\$;
ALTER ROLE $new LOGIN PASSWORD '$password';
ALTER ROLE $new SET role = 'taskflow_app';
SQL
printf '{"username": "%s", "password": "%s"}' "$new" "$password" | vault kv put secret/taskflow/db - >/dev/null
echo "$(date +%T) $new is in Vault"

if [ "$how" = planned ] && [ -n "$old" ]; then
  for _ in $(seq 150); do
    left=$(echo "SELECT count(*) FROM pg_stat_activity WHERE usename = '$old';" | sql)
    [ "$left" != 0 ] || break; sleep 2
  done
  [ "$left" = 0 ] || { echo "$left connections still use $old. It keeps working. Find out which pod is behind."; exit 1; }
  sleep 15 # a worker connects for each message, so "no connection right now" has to hold for a while
  lock_out_old
fi
