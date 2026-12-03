-- Audit trail for claims: who changed what, when, from which application. Install for ticket 6.
--   bash scripts/sql.sh -f sql/audit.sql
CREATE TABLE IF NOT EXISTS claim_audit (
    audit_id     BIGSERIAL PRIMARY KEY,
    claim_id     INT         NOT NULL,
    changed_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    db_user      TEXT        NOT NULL,   -- the login role (session_user), not the function owner
    application  TEXT        DEFAULT current_setting('application_name', true),
    client_addr  INET        DEFAULT inet_client_addr(),
    old_status   TEXT,  new_status  TEXT,
    old_amount   NUMERIC(10,2), new_amount NUMERIC(10,2)
);

CREATE OR REPLACE FUNCTION audit_claims() RETURNS trigger AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status OR NEW.amount IS DISTINCT FROM OLD.amount THEN
    INSERT INTO claim_audit (claim_id, db_user, old_status, new_status, old_amount, new_amount)
    VALUES (OLD.claim_id, session_user, OLD.status, NEW.status, OLD.amount, NEW.amount);
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;   -- writes the audit row even for roles that can't touch claim_audit

DROP TRIGGER IF EXISTS trg_audit_claims ON claims;
CREATE TRIGGER trg_audit_claims AFTER UPDATE ON claims
FOR EACH ROW EXECUTE FUNCTION audit_claims();

REVOKE ALL ON claim_audit FROM claims_app, batch_job;   -- nobody but support can edit history
