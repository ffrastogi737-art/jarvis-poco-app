#!/usr/bin/env bash
# Runs the migrations + RLS/quota regression tests against throw-away databases.
# Usage: PGHOST=... PGPORT=... PGUSER=postgres supabase/tests/run.sh      (needs psql and a Postgres 15+ server)
set -euo pipefail
cd "$(dirname "$0")"
export PGOPTIONS='-c client_min_messages=warning'   # hide the harmless "does not exist, skipping" notices
run() {  # run <db> <migrations...> -- <test>
  local db=$1; shift
  psql -q -v ON_ERROR_STOP=1 -d postgres -c "drop database if exists $db" -c "create database $db"
  psql -q -v ON_ERROR_STOP=1 -d "$db" -f 00_supabase_stubs.sql
  while [ "$1" != "--" ]; do
    psql -q -v ON_ERROR_STOP=1 -d "$db" -f "../migrations/$1"
    psql -q -v ON_ERROR_STOP=1 -d "$db" -f "../migrations/$1"   # every migration must be safe to run twice
    shift
  done
  psql -q -v ON_ERROR_STOP=1 -d "$db" -tA -f "$2"
  psql -q -d postgres -c "drop database if exists $db" >/dev/null
}
run sv_test1_$$ 001_init.sql -- 01_rls_and_quota_test.sql
run sv_test2_$$ 001_init.sql 002_retail.sql -- 02_retail_test.sql
run sv_test3_$$ 001_init.sql 002_retail.sql 003_style_refs.sql -- 03_style_refs_test.sql
run sv_test4_$$ 001_init.sql 002_retail.sql 005_jewellery_gender.sql -- 04_jewellery_gender_test.sql
run sv_test5_$$ 001_init.sql 002_retail.sql 005_jewellery_gender.sql 006_shop_featured.sql -- 05_shop_featured_test.sql
