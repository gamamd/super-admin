#!/usr/bin/env bash
# Construiește o bază de test PG 17 cu toate migrările (inclusiv reparația 9), apoi se rulează suitele din tests/.
# Folosire: ./run.sh <dbname> [norls:0|1]   (mediu: PG 17 local fără Supabase, vezi harness-local.sql; PSQL_HOST/PORT/USER se pot seta)
# Suitele (în baza construită): psql ... -d <dbname> -f tests/pas-2-reparatie-9-atacuri.sql  (toate se termină cu un RAISE „REZULTAT: n teste, k cazute”)
HERE="$(cd "$(dirname "$0")" && pwd)"; S="$(dirname "$HERE")"
H=${PSQL_HOST:-/tmp/pg17}; PT=${PSQL_PORT:-5547}; U=${PSQL_USER:-postgres}
P="psql -h $H -p $PT -U $U -X -q"
db=$1; norls=${2:-0}
$P -d postgres -c "drop database if exists $db" -c "create database $db" >/dev/null 2>&1
Q="$P -d $db -v ON_ERROR_STOP=1"
for f in tests/harness-local.sql 2026-11-22-pas-1-workspace-domains.sql 2026-11-25-fix-rls-orders-user-roles.sql 2026-11-25-orders-insert-limite.sql 2026-11-25-pas-2-schema-gama.sql \
 2026-11-28-pas-2-reparatie-1-R1-R7.sql 2026-11-28-pas-2-reparatie-2-N8-N14.sql 2026-11-28-pas-2-reparatie-3-N15.sql 2026-11-28-pas-2-reparatie-4-N16.sql 2026-11-28-pas-2-reparatie-5-N17.sql 2026-11-28-pas-2-reparatie-6-N19.sql 2026-12-01-pas-2-reparatie-7-N20.sql 2026-12-01-pas-2-reparatie-8-N21.sql \
 2026-12-02-pas-2-reparatie-9-changed-by.sql 2026-12-02-pas-2-reparatie-11-tranzitii-status.sql; do
  out=$($Q -f "$S/$f" 2>&1 >/dev/null) || { echo "MIGRATION FAIL: $f"; echo "$out" | head -5; exit 1; }
done
[ "$norls" = 1 ] && $P -d $db -c "alter table orders disable row level security" >/dev/null
echo "built $db"
