-- Synthetic data, no real people. 50,000 members, 400,000 claims, ~1,000,000 claim lines.
SELECT setseed(0.42);

INSERT INTO members (member_id, source_ref, full_name, dob, plan_code, created_at)
SELECT i,
       'ENR-' || lpad(i::text, 7, '0'),
       (ARRAY['Ana','Luis','Maria','Jose','Sofia','Carlos','Elena','Diego','Laura','Miguel'])[1 + i % 10] || ' ' ||
       (ARRAY['Garcia','Lopez','Martinez','Hernandez','Perez','Sanchez','Ramirez','Torres'])[1 + (i * 7) % 8],
       DATE '1950-01-01' + (i * 37) % 20000,
       (ARRAY['HMO01','PPO01','EPO01','HDHP1'])[1 + i % 4],
       now() - ((50000 - i) || ' minutes')::interval
FROM generate_series(1, 50000) i;

-- Ticket 4: the enrollment system re-sent 25 members; they were inserted again with new ids.
INSERT INTO members (member_id, source_ref, full_name, dob, plan_code, created_at)
SELECT 90000 + n, m.source_ref, m.full_name, m.dob, m.plan_code, now() - ((25 - n) || ' hours')::interval
FROM generate_series(1, 25) n
JOIN members m ON m.member_id = n * 1873;

ALTER TABLE claims DROP CONSTRAINT claims_amount_check;   -- re-added after the real amounts are set
INSERT INTO claims (claim_id, member_id, service_date, amount, status, updated_at)
SELECT c,
       (1 + (c::bigint * 7919) % 50000)::int,
       current_date - ((c + (c / 50000) * 53) % 400)::int,
       0,      -- placeholder, fixed below from the lines
       (ARRAY['SUBMITTED','IN_REVIEW','APPROVED','DENIED','PAID','PAID','PAID'])[1 + (c * 13) % 7],
       now() - ((c % 400) || ' days')::interval
FROM generate_series(1, 400000) c;

INSERT INTO claim_lines (claim_id, line_no, procedure_code, line_amount)
SELECT c, l,
       (ARRAY['99213','99214','80053','71046','93000','36415'])[1 + (c + l) % 6],
       round((20 + random() * 480)::numeric, 2)
FROM generate_series(1, 400000) c, generate_series(1, 4) l
WHERE l <= 1 + c % 4;

UPDATE claims c SET amount = s.total
FROM (SELECT claim_id, sum(line_amount) AS total FROM claim_lines GROUP BY claim_id) s
WHERE s.claim_id = c.claim_id;
ALTER TABLE claims ADD CONSTRAINT claims_amount_check CHECK (amount > 0);

-- Ticket 4: some claims landed on the duplicate member ids
UPDATE claims SET member_id = 90000 + (claim_id % 25) + 1
WHERE claim_id % 997 = 0 AND claim_id <= 100000;

ANALYZE;
