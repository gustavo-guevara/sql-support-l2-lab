#!/usr/bin/env bash
# INC-06: overnight, several things touched claims. One of them changed claim 250000's amount.
cd "$(dirname "$0")/.."
as() { PGPASSWORD="$1" PGAPPNAME="$2" psql -h 127.0.0.1 -U "$1" -d claimsdb -q -c "$3"; }
# start of the night: claim 250000 is PAID with its full amount (triggers off, so this leaves no audit row)
PGPASSWORD=support psql -h 127.0.0.1 -U support -d claimsdb -q -c "SET session_replication_role = replica" -c "
  UPDATE claims SET status='PAID', amount=(SELECT sum(line_amount) FROM claim_lines WHERE claim_id=250000),
         updated_at = now() - interval '3 days' WHERE claim_id=250000"
sleep 1
as claims_app claims-portal     "UPDATE claims SET status='APPROVED', updated_at=now() WHERE claim_id BETWEEN 249990 AND 249999"
sleep 1
as batch_job  nightly-repricing "UPDATE claims SET amount = round(amount * 0.10, 2), updated_at=now() WHERE claim_id = 250000"
sleep 1
as claims_app claims-portal     "UPDATE claims SET status='IN_REVIEW', updated_at=now() WHERE claim_id = 250000"
as batch_job  nightly-approvals "UPDATE claims SET status='PAID', updated_at=now() WHERE claim_id BETWEEN 250001 AND 250010"
echo ">>> $(date +%T) the night is over."
echo
echo ">>> Ticket: 'Claim 250000 was billed in full, now it shows 10% of the amount. Who changed it, when, and from what?'"
echo ">>> Follow RUNBOOK.md INC-06."
