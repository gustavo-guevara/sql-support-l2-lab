#!/usr/bin/env bash
# INC-05: the app and the nightly job update the same two claims, in opposite order.
cd "$(dirname "$0")/.."
run() {  # role app_name first_id second_id
  PGPASSWORD="$1" PGAPPNAME="$2" psql -h 127.0.0.1 -U "$1" -d claimsdb -v ON_ERROR_STOP=1 -q <<SQL
BEGIN;
UPDATE claims SET status = 'APPROVED', updated_at = now() WHERE claim_id = $3;
\! sleep 2
UPDATE claims SET status = 'APPROVED', updated_at = now() WHERE claim_id = $4;
COMMIT;
SQL
}
run batch_job nightly-approvals 202 101 > /tmp/inc05_batch.out 2>&1 &
sleep 0.5
run claims_app claims-portal 101 202 > /tmp/inc05_app.out 2>&1 &
wait
echo ">>> $(date +%T) nightly-approvals (batch_job):"; cat /tmp/inc05_batch.out
echo ">>> claims-portal (claims_app):";               cat /tmp/inc05_app.out
echo
echo ">>> Ticket: 'The nightly approvals job failed with ERROR: deadlock detected. Rerun it?'"
echo ">>> Follow RUNBOOK.md INC-05."
