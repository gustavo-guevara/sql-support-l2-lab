-- Monthly report: amount PAID per plan, last calendar month.
-- Owner: reporting team. Used by finance for reconciliation.
SELECT m.plan_code,
       count(*)       AS paid_claims,
       sum(c.amount)  AS paid_amount
FROM claims c
JOIN members m      ON m.member_id = c.member_id
JOIN claim_lines l  ON l.claim_id  = c.claim_id      -- added in v2 "to show procedure detail"
WHERE c.status = 'PAID'
  AND c.service_date >= date_trunc('month', current_date) - interval '1 month'
  AND c.service_date <  date_trunc('month', current_date)
GROUP BY m.plan_code
ORDER BY m.plan_code;
