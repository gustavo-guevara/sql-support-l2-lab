#!/usr/bin/env bash
# INC-05b: someone left a transaction open. Everything that touches claim 303 hangs.
# Runs ~3 minutes in the background. Investigate from another terminal while it runs.
cd "$(dirname "$0")/.."
( PGPASSWORD=support PGAPPNAME=adhoc-fix psql -h 127.0.0.1 -U support -d claimsdb -q <<'SQL'
BEGIN;
UPDATE claims SET status = 'DENIED', updated_at = now() WHERE claim_id = 303;
\! sleep 180
ROLLBACK;
SQL
) > /dev/null 2>&1 &
sleep 1
( PGPASSWORD=claims_app PGAPPNAME=claims-portal psql -h 127.0.0.1 -U claims_app -d claimsdb -q \
    -c "UPDATE claims SET status = 'APPROVED', updated_at = now() WHERE claim_id = 303" ) > /tmp/inc05b_portal.out 2>&1 &
echo ">>> $(date +%T) Ticket: 'Approving claim 303 in the portal spins forever. Other claims work.'"
echo ">>> Follow RUNBOOK.md INC-05b. You have about 3 minutes."
