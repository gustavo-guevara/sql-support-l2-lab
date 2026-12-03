#!/usr/bin/env bash
# Create claimsdb, its roles and data. Safe to run again: it rebuilds everything (about 30 s).
#   bash scripts/setup.sh
set -euo pipefail
cd "$(dirname "$0")/.."
pg() { (cd /tmp && sudo -u postgres psql -q -v ON_ERROR_STOP=1 "$@"); }

echo "==> PostgreSQL running"
sudo systemctl start postgresql
pg_isready -q || { echo "PostgreSQL is not answering"; exit 1; }

echo "==> Roles: support (you), claims_app (the application), batch_job (nightly jobs)"
for r in support claims_app batch_job; do
  pg -tc "SELECT 1 FROM pg_roles WHERE rolname='$r'" | grep -q 1 || pg -c "CREATE ROLE $r LOGIN PASSWORD '$r'"
done
pg -c "ALTER ROLE support SUPERUSER"   # lab only: lets you see every lock and session

echo "==> Database claimsdb (rebuilt)"
pg -c "DROP DATABASE IF EXISTS claimsdb WITH (FORCE)"
pg -c "CREATE DATABASE claimsdb OWNER support"
export PGPASSWORD=support
P="psql -q -h 127.0.0.1 -U support -d claimsdb -v ON_ERROR_STOP=1"
$P -c "SET client_min_messages=warning" -f sql/schema.sql
echo "==> Loading data (50k members, 400k claims, ~1M lines)"
$P -f sql/seed.sql > /dev/null
$P -c "GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO claims_app, batch_job"

echo "==> Ticket data"
mkdir -p tickets/data
$P -c "\copy (
  SELECT claim_id FROM (
    (SELECT claim_id FROM claims WHERE status = 'IN_REVIEW' AND claim_id BETWEEN 300000 AND 310000 ORDER BY claim_id LIMIT 34)
    UNION ALL
    (SELECT claim_id FROM claims WHERE status = 'PAID'      AND claim_id BETWEEN 300000 AND 310000 ORDER BY claim_id LIMIT 3)
  ) x ORDER BY claim_id) TO 'tickets/data/inc02_claims.csv' CSV"
echo "   tickets/data/inc02_claims.csv: $(wc -l < tickets/data/inc02_claims.csv) claim ids"

$P -tAc "SELECT 'members=' || (SELECT count(*) FROM members) || ' claims=' || (SELECT count(*) FROM claims) || ' lines=' || (SELECT count(*) FROM claim_lines)"
echo "Setup complete. Open a SQL session with: bash scripts/sql.sh"
