# RUNBOOK — SQL support on claimsdb

Open a session with `bash scripts/sql.sh`. Inside psql, `\timing on` shows how long each statement takes,
`\x auto` makes wide rows readable, `\d claims` describes a table.

Golden rules for touching production data:
1. **Look before you change.** `SELECT` the exact rows your `UPDATE`/`DELETE` will touch, with the same `WHERE`.
2. **Back up what you change** (`CREATE TABLE <ticket>_backup AS SELECT ...`).
3. **Change inside a transaction** (`BEGIN`), read the row count, then `COMMIT` only if it matches. Otherwise `ROLLBACK`.
4. **Write it in the ticket**: the query, the count, the backup table name.

---

## INC-01 · The report doesn't reconcile (JOIN fan-out)

**Symptom.** Totals too high, and not by a fixed factor: EPO01 is ~4x, PPO01 is almost right.

**Investigate.** A JOIN repeats the left row once per matching row on the right. One claim with 4 lines becomes 4 rows,
so `sum(c.amount)` adds the claim total 4 times, and `count(*)` counts it 4 times.
```sql
-- how many lines per claim? (it changes by plan in this data, which is why the error is uneven)
SELECT m.plan_code, avg(n)::numeric(3,1) AS lines_per_claim
FROM (SELECT claim_id, count(*) n FROM claim_lines GROUP BY 1) l
JOIN claims c USING (claim_id) JOIN members m USING (member_id) GROUP BY 1 ORDER BY 1;

-- prove it with one claim
SELECT c.claim_id, c.amount, l.line_no, l.line_amount
FROM claims c JOIN claim_lines l USING (claim_id) WHERE c.claim_id = 3;   -- 4 lines -> 4 rows, same amount each
```

**Fix.** The report doesn't use any column from `claim_lines`, so remove the JOIN:
```sql
SELECT m.plan_code, count(*) AS paid_claims, sum(c.amount) AS paid_amount
FROM claims c
JOIN members m ON m.member_id = c.member_id
WHERE c.status = 'PAID'
  AND c.service_date >= date_trunc('month', current_date) - interval '1 month'
  AND c.service_date <  date_trunc('month', current_date)
GROUP BY m.plan_code ORDER BY m.plan_code;
```
If line detail is really needed, aggregate the lines **first** (subquery / CTE grouped by claim_id) and join that:
one row per claim on both sides, no fan-out. `count(DISTINCT c.claim_id)` fixes the count but **not** the sum.

**Interview line.** "Before I trust a total, I check the grain: one row per what? A JOIN to a child table changes the grain."

---

## INC-02 · Bulk status update from a file (safe data fix)

```sql
-- 1. load the file into a temp table (only lives in this session)
CREATE TEMP TABLE inc02_ids (claim_id int PRIMARY KEY);
\copy inc02_ids FROM 'tickets/data/inc02_claims.csv' CSV

-- 2. look: are they all where the ticket says?
SELECT c.status, count(*) FROM inc02_ids i LEFT JOIN claims c USING (claim_id) GROUP BY 1;
--   IN_REVIEW 34, PAID 3   <- 3 are already PAID. Moving PAID back to APPROVED would undo a payment.

-- 3. back up every row in the file (permanent table, not TEMP)
CREATE TABLE inc02_backup AS SELECT c.* FROM claims c JOIN inc02_ids USING (claim_id);

-- 4. change, guarded by the expected current state
BEGIN;
UPDATE claims c SET status = 'APPROVED', updated_at = now()
FROM inc02_ids i
WHERE c.claim_id = i.claim_id AND c.status = 'IN_REVIEW'
RETURNING c.claim_id;
-- UPDATE 34  -> expected (37 minus the 3 PAID). COMMIT.  Anything else -> ROLLBACK and find out why.
COMMIT;
```
Reply to the ticket: 34 approved, 3 not touched because they were already PAID (list them), backup in `inc02_backup`.

**Rollback plan**, if they ask to undo:
```sql
UPDATE claims c SET status = b.status, updated_at = b.updated_at FROM inc02_backup b WHERE c.claim_id = b.claim_id;
```

---

## INC-03 · The query got slow (sargable predicates)

```sql
\timing on
EXPLAIN ANALYZE <paste the query from sql/reports/member_claims_by_month.sql>;
--   Parallel Seq Scan on claims ... Execution Time: ~20 ms   (reads all 400,000 rows)
```
Two problems, both "cleanups" that hid the columns from the indexes:
- `to_char(service_date, 'YYYY-MM') = ...` — a function on the column. The index has `service_date`, not `to_char(service_date)`.
- `member_id + 0 = 4690` — arithmetic on the column. Same thing: `idx_claims_member` can't be used.

**Fix.** Leave the column bare and move the work to the other side:
```sql
EXPLAIN ANALYZE
SELECT claim_id, service_date, amount, status
FROM claims
WHERE member_id = 4690
  AND service_date >= date_trunc('month', current_date - interval '1 month')
  AND service_date <  date_trunc('month', current_date)
ORDER BY service_date;
--   Bitmap Index Scan on idx_claims_member ... Execution Time: ~0.2 ms   (~100x faster)
```
Optional: `CREATE INDEX idx_claims_member_date ON claims (member_id, service_date);` serves this exact query.
In production an index is a change request, not a hotfix: `CREATE INDEX CONCURRENTLY` avoids blocking writes.

Why 20 ms matters: the portal calls it thousands of times a day, and in production the table is much bigger.
A Seq Scan grows with the table; the index lookup barely does.

---

## INC-04 · Duplicate members (GROUP BY / ROW_NUMBER)

```sql
-- 1. find them
SELECT source_ref, count(*), array_agg(member_id ORDER BY created_at) AS ids
FROM members GROUP BY source_ref HAVING count(*) > 1 ORDER BY 1;          -- 25

-- 2. decide who survives: the oldest profile. Build a map dup_id -> keep_id.
CREATE TABLE inc04_map AS
SELECT member_id AS dup_id, first_value(member_id) OVER w AS keep_id
FROM members
WHERE source_ref IN (SELECT source_ref FROM members GROUP BY 1 HAVING count(*) > 1)
WINDOW w AS (PARTITION BY source_ref ORDER BY created_at, member_id);
DELETE FROM inc04_map WHERE dup_id = keep_id;                               -- leaves 25 rows to remove
-- (ROW_NUMBER() OVER (PARTITION BY source_ref ORDER BY created_at) = 1 is the other common way to pick the survivor)

-- 3. back up, then move children before deleting parents (the FK won't let you do it the other way)
CREATE TABLE inc04_members_backup AS SELECT m.* FROM members m JOIN inc04_map ON m.member_id = dup_id;
BEGIN;
UPDATE claims c SET member_id = keep_id, updated_at = now() FROM inc04_map WHERE c.member_id = dup_id;  -- UPDATE 100
DELETE FROM members m USING inc04_map WHERE m.member_id = dup_id;                                       -- DELETE 25
COMMIT;
```
Root cause to report: nothing stops a second row with the same `source_ref`. Permanent fix (change request):
`ALTER TABLE members ADD CONSTRAINT uq_members_source_ref UNIQUE (source_ref);` — then a resent batch fails loudly
instead of duplicating people. Also ask enrollment to make the load idempotent (`INSERT ... ON CONFLICT DO NOTHING`).

---

## INC-05 · Deadlock

**Evidence.** The error the job saw says *that* it happened; the server log says *with what*:
```bash
sudo tail -n 30 /var/log/postgresql/postgresql-16-main.log
# ERROR:  deadlock detected
# Process 450 waits for ShareLock on transaction 919; blocked by process 455.
# Process 455 waits for ShareLock on transaction 918; blocked by process 450.
# Process 450: UPDATE claims ... WHERE claim_id = 101;
# Process 455: UPDATE claims ... WHERE claim_id = 202;
```
**What happened.** `nightly-approvals` locked 202 then wanted 101; `claims-portal` locked 101 then wanted 202.
Each waits for the other forever, so PostgreSQL (after `deadlock_timeout`, 1 s) kills one of them. The other one commits.

**Can we rerun?** Yes: the victim's transaction was rolled back entirely, nothing half-done. But rerunning doesn't fix it.

**Fix (for the dev team).** Always take locks in the same order. When a transaction updates several rows, lock them
sorted first:
```sql
BEGIN;
SELECT claim_id FROM claims WHERE claim_id IN (202, 101) ORDER BY claim_id FOR UPDATE;   -- 101 then 202, always
UPDATE claims SET status = 'APPROVED' WHERE claim_id IN (101, 202);
COMMIT;
```
Also: keep transactions short (no waiting, no calls to other systems inside them), and make the job retry on SQLSTATE `40P01`.

---

## INC-05b · Blocked session (pg_stat_activity, pg_locks)

```sql
-- who is waiting, and on whom
SELECT pid, usename, application_name, state, wait_event_type,
       now() - xact_start AS xact_age, pg_blocking_pids(pid) AS blocked_by, left(query, 60) AS query
FROM pg_stat_activity WHERE datname = 'claimsdb' AND pid <> pg_backend_pid() ORDER BY xact_start;
--  adhoc-fix      idle in transaction  ...  {}      <- holds the lock, doing nothing
--  claims-portal  active  Lock          ...  {465}   <- waiting for 465

-- the locks behind it (granted = f is the one waiting)
SELECT l.pid, l.locktype, l.mode, l.granted, a.application_name
FROM pg_locks l JOIN pg_stat_activity a USING (pid)
WHERE l.relation = 'claims'::regclass OR l.locktype = 'transactionid' ORDER BY granted DESC;
```
`idle in transaction` = someone ran `BEGIN; UPDATE ...` and walked away (a manual fix, a script that died before COMMIT).

**Decide.** Find the owner first (application_name, usename, client_addr). If they can't be reached and the business is
impacted, end it — it rolls back their uncommitted change:
```sql
SELECT pg_cancel_backend(<pid>);     -- cancels the current statement (useless here: it's idle)
SELECT pg_terminate_backend(<pid>);  -- ends the session, rolls back its transaction
```
The portal's UPDATE goes through immediately. Prevention: `ALTER DATABASE claimsdb SET idle_in_transaction_session_timeout = '5min';`

---

## INC-06 · Who changed it? (audit trail)

**Step 1, without audit.** What the database has today:
```sql
SELECT claim_id, status, amount, updated_at FROM claims WHERE claim_id = 250000;
```
Only *when* (`updated_at`) — not who, not from where, not the old values. `pg_stat_activity` shows only current sessions.
Honest answer: "the database can't tell us; we need the application logs, and an audit trail from now on."

**Step 2, with audit.** `bash scripts/sql.sh -f sql/audit.sql`, then `bash incidents/06_who_changed.sh` again.
```sql
SELECT audit_id, changed_at, db_user, application, old_status, new_status, old_amount, new_amount
FROM claim_audit WHERE claim_id = 250000 ORDER BY audit_id;
--  batch_job   nightly-repricing  PAID -> PAID       423.02 -> 42.30    <- the amount change
--  claims_app  claims-portal      PAID -> IN_REVIEW  42.30  -> 42.30    <- the status change, a second later
```
Answer: the nightly repricing job (role batch_job) cut the amount to 10%; the portal then moved it back to review.
Next steps: escalate to the repricing job's owner, restore the amount from `old_amount` once they confirm.

How the trigger works: `AFTER UPDATE ... FOR EACH ROW` writes one row per real change (`IS DISTINCT FROM`).
`SECURITY DEFINER` lets it write the audit even though `claims_app`/`batch_job` have no rights on `claim_audit`
(try `ROLE=batch_job bash scripts/sql.sh -c "DELETE FROM claim_audit"` → permission denied).
Inside a SECURITY DEFINER function `current_user` is the function's owner, so the trigger records `session_user` —
the role that actually logged in. `application_name` only helps if every app sets it (PGAPPNAME / connection string):
worth asking for in every project.

---

## Reset

`bash scripts/setup.sh` rebuilds everything from zero (about 30 s).
