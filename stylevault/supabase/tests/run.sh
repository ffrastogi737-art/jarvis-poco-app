#!/usr/bin/env bash
# Runs the migration + RLS/quota regression test against a throw-away database.
# Usage: PGHOST=... PGPORT=... PGUSER=postgres supabase/tests/run.sh      (needs psql and a Postgres 15+ server)
set -euo pipefail
cd "$(dirname "$0")"
DB=sv_test_$$
psql -q -v ON_ERROR_STOP=1 -d postgres -c "drop database if exists $DB" -c "create database $DB"
trap 'psql -q -d postgres -c "drop database if exists $DB" >/dev/null' EXIT
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f 00_supabase_stubs.sql
export PGOPTIONS='-c client_min_messages=warning'   # hide the harmless "does not exist, skipping" notices
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f ../migrations/001_init.sql
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f ../migrations/001_init.sql   # the migration must be safe to run twice
psql -q -v ON_ERROR_STOP=1 -d "$DB" -tA -f 01_rls_and_quota_test.sql
