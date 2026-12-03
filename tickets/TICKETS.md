# Ticket queue — claimsdb

Work them in order. Each one is solved in `RUNBOOK.md`; try first, then compare.

---

## INC-01 · "Last month's paid report doesn't reconcile" · P2
> **From:** Finance
> The monthly *paid by plan* report (`sql/reports/paid_by_plan.sql`) shows EPO01 paid about
> 13 million last month. The payments system says roughly a quarter of that. PPO01 looks almost right.
> Which number is correct?

Check your answer: `bash tickets/check.sh 1 <correct EPO01 amount>`

---

## INC-02 · "Please approve these 37 claims" · P3
> **From:** Claims operations
> Medical review is done for the claims in the attached file (`tickets/data/inc02_claims.csv`).
> Please move them from IN_REVIEW to APPROVED in production today.

Rules of the support team: back up what you change, change it inside a transaction,
compare the row count with what the ticket asked for *before* you commit.

Check: `bash tickets/check.sh 2`

---

## INC-03 · "The member portal got slow" · P2
> **From:** Portal team
> The "my claims this month" page takes much longer than before. The query is in
> `sql/reports/member_claims_by_month.sql`. Nothing changed in the database, we only
> "cleaned up" the query in the last release.

Show the plan before and after your fix, and the execution time of each.

---

## INC-04 · "The same member shows up twice" · P3
> **From:** Customer service
> A member called: the portal shows two profiles for her, and half of her claims are on each one.
> Enrollment says they resent a batch last week. Find every duplicate and leave each person with one profile
> and all of their claims.

Check: `bash tickets/check.sh 4`

---

## INC-05 · "Nightly approvals failed: deadlock detected" · P2
Reproduce: `bash incidents/05_deadlock.sh`
> **From:** Batch monitoring
> `nightly-approvals` ended with `ERROR: deadlock detected`. Can we just rerun it?
> It happened three times this month.

Explain what happened (with evidence from the PostgreSQL log), and what has to change so it stops happening.

---

## INC-05b · "Approving one claim spins forever" · P1
Reproduce: `bash incidents/05b_blocked.sh` (the blocker lives about 3 minutes)
> **From:** Portal team
> Approving claim 303 never finishes. Every other claim works.

Find who is blocking, decide what to do with it, and unblock the portal.

---

## INC-06 · "Who changed this claim?" · P2
> **From:** Audit
> Claim 250000 was billed and paid in full. Today it shows 10% of the amount and is back in review.
> Who changed it, when, from which application, and what were the old values?

Step 1: run `bash incidents/06_who_changed.sh` and try to answer with what the database has today.
Step 2: install the audit trail (`bash scripts/sql.sh -f sql/audit.sql`), run the incident again, and answer.
