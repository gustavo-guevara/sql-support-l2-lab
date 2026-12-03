#!/usr/bin/env bash
# psql on claimsdb.
#   bash scripts/sql.sh                         as support (you)
#   bash scripts/sql.sh -f sql/reports/paid_by_plan.sql
#   ROLE=batch_job bash scripts/sql.sh          as another role
R="${ROLE:-support}"
PGPASSWORD="$R" exec psql -h 127.0.0.1 -U "$R" -d claimsdb -P pager=off "$@"
