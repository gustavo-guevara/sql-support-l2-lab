-- Portal query: a member's claims in a given month. Called thousands of times a day.
-- The portal team says it "got slow". Run with \timing on, then with EXPLAIN ANALYZE in front.
SELECT claim_id, service_date, amount, status
FROM claims
WHERE to_char(service_date, 'YYYY-MM') = to_char(current_date - interval '1 month', 'YYYY-MM')
  AND member_id + 0 = 4690          -- "+ 0" was added by a developer to "fix a type warning"
ORDER BY service_date;
