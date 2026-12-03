-- claimsdb: a small claims system. Safe to run again (drops and recreates).
DROP TABLE IF EXISTS claim_audit, claim_lines, claims, members CASCADE;

CREATE TABLE members (
    member_id    INT PRIMARY KEY,
    source_ref   TEXT NOT NULL,          -- id in the enrollment system that sends us members
    full_name    TEXT NOT NULL,
    dob          DATE NOT NULL,
    plan_code    TEXT NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE claims (
    claim_id      INT PRIMARY KEY,
    member_id     INT NOT NULL REFERENCES members (member_id),
    service_date  DATE NOT NULL,
    amount        NUMERIC(10,2) NOT NULL CHECK (amount > 0),   -- total billed for the claim
    status        TEXT NOT NULL CHECK (status IN ('SUBMITTED','IN_REVIEW','APPROVED','DENIED','PAID')),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- One claim has one or more procedure lines. The claim total is NOT the sum you get after joining.
CREATE TABLE claim_lines (
    claim_id        INT NOT NULL REFERENCES claims (claim_id),
    line_no         INT NOT NULL,
    procedure_code  TEXT NOT NULL,
    line_amount     NUMERIC(10,2) NOT NULL,
    PRIMARY KEY (claim_id, line_no)
);

CREATE INDEX idx_claims_member       ON claims (member_id);
CREATE INDEX idx_claims_service_date ON claims (service_date);
CREATE INDEX idx_members_source_ref  ON members (source_ref);
