#!/usr/bin/env bash
# Check your work on tickets 1, 2 and 4.
#   bash tickets/check.sh 1 <correct EPO01 paid amount>
#   bash tickets/check.sh 2
#   bash tickets/check.sh 4
cd "$(dirname "$0")/.."
q() { PGPASSWORD=support psql -h 127.0.0.1 -U support -d claimsdb -tAc "$1"; }
case "${1:-}" in
  1)
    want=$(q "SELECT sum(c.amount) FROM claims c JOIN members m USING (member_id)
              WHERE c.status='PAID' AND m.plan_code='EPO01'
                AND c.service_date >= date_trunc('month', current_date) - interval '1 month'
                AND c.service_date <  date_trunc('month', current_date)")
    [ "${2:-}" = "$want" ] && echo "correct: EPO01 paid last month = $want" \
      || echo "not quite. Hint: how many rows does one claim become after the JOIN with claim_lines?" ;;
  2)
    ids=$(paste -sd, tickets/data/inc02_claims.csv)
    approved=$(q "SELECT count(*) FROM claims WHERE claim_id IN ($ids) AND status='APPROVED'")
    paid=$(q "SELECT count(*) FROM claims WHERE claim_id IN ($ids) AND status='PAID'")
    backup=$(q "SELECT to_regclass('inc02_backup') IS NOT NULL")
    echo "approved: $approved (expected 34)   still PAID: $paid (expected 3)   backup table: $backup"
    [ "$approved" = 34 ] && [ "$paid" = 3 ] && [ "$backup" = t ] && echo "correct" || echo "not yet" ;;
  4)
    dups=$(q "SELECT count(*) FROM (SELECT source_ref FROM members GROUP BY source_ref HAVING count(*) > 1) d")
    orphan=$(q "SELECT count(*) FROM claims WHERE member_id >= 90000")
    total=$(q "SELECT count(*) FROM claims")
    echo "duplicated source_ref: $dups (expected 0)   claims on removed ids: $orphan (expected 0)   claims: $total (expected 400000)"
    [ "$dups" = 0 ] && [ "$orphan" = 0 ] && [ "$total" = 400000 ] && echo "correct" || echo "not yet" ;;
  *) echo "usage: bash tickets/check.sh 1 <amount> | 2 | 4" ;;
esac
