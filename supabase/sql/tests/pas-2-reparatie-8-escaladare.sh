#!/usr/bin/env bash
# B (runda 02.12.2026): escaladare de rol dintr-o sesiune NON-superuser, ca authenticator din Supabase (membru NOINHERIT în anon/authenticated/service_role).
# Folosire: PGHOST=/tmp/pg17 PGPORT=5547 DB=t8 ADMIN=postgres ./pas-2-reparatie-8-escaladare.sh  (DB cu schema + toate migrările)
set -u
DB=${DB:?}; ADMIN=${ADMIN:-postgres}; fail=0
A="psql -X -At -U $ADMIN -d $DB"; U="psql -X -At -U authn -d $DB"
$A -c "do \$\$ begin create role authn login noinherit; exception when duplicate_object then null; end \$\$" -c "grant anon, authenticated, service_role to authn with inherit false, set true" >/dev/null 2>&1
must_fail() { # rol, eticheta, sql
  out=$($U -c "set role $1" -c "$3" 2>&1 >/dev/null | grep -c "ERROR")
  if [ "$out" -ge 1 ]; then echo "OK   B $1 $2 refuzat"; else echo "FAIL B $1 $2 a trecut"; fail=1; fi; }
for r in anon authenticated service_role; do
  must_fail $r "SET ROLE postgres" "set role postgres"
  must_fail $r "SET ROLE supabase_admin/postgres alt" "set role pg_database_owner"
  must_fail $r "SET SESSION AUTHORIZATION postgres" "set session authorization postgres"
  must_fail $r "session_replication_role=replica" "set session_replication_role = replica"
  must_fail $r "ALTER SYSTEM" "alter system set work_mem='1MB'"
  must_fail $r "CREATE EXTENSION" "create extension if not exists pgcrypto"
  must_fail $r "CREATE SCHEMA" "create schema atac_sch"
  must_fail $r "CREATE TABLE in public" "create table public.atac_t(i int)"
  must_fail $r "CREATE FUNCTION in public" "create function public.atac_f() returns int language sql as 'select 1'"
  must_fail $r "ALTER ROLE postgres SET" "alter role postgres set search_path=pg_temp"
done
for r in anon authenticated; do
  must_fail $r "ALTER ROLE service_role SET search_path (alt rol)" "alter role service_role set search_path = pg_temp"
  must_fail $r "TRUNCATE orders" "truncate public.orders"
  must_fail $r "LOCK orders ACCESS EXCLUSIVE" "begin; lock table public.orders in access exclusive mode; commit"
done
# D1 (cunoscut): un rol își poate seta singur search_path. Verificăm doar că monitorizarea vede și curățarea funcționează.
$U -c "set role service_role" -c "alter role service_role set search_path = pg_temp" >/dev/null 2>&1
n=$($A -c "select count(*) from pg_db_role_setting s join pg_roles r on r.oid=s.setrole where r.rolname='service_role' and exists (select 1 from unnest(s.setconfig) c where c like 'search_path=%')")
[ "$n" = "1" ] && echo "INFO D1 service_role își poate seta singur search_path (cunoscut); monitorizarea îl vede" || echo "INFO D1 nu s-a putut seta ($n)"
$A -c "alter role service_role reset all" >/dev/null
n=$($A -c "select count(*) from pg_db_role_setting s join pg_roles r on r.oid=s.setrole where r.rolname='service_role'")
[ "$n" = "0" ] && echo "OK   D1 curățat cu alter role service_role reset all" || { echo "FAIL D1 nu s-a curățat"; fail=1; }
exit $fail
