-- TRADAX initial PostgreSQL schema foundation.
-- No demo balance is inserted. Monetary balances begin at zero.

CREATE TABLE IF NOT EXISTS members (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email TEXT UNIQUE,
  display_name TEXT NOT NULL DEFAULT 'Member',
  username TEXT UNIQUE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','active','suspended','closed')),
  withdrawals_restricted BOOLEAN NOT NULL DEFAULT FALSE,
  withdrawal_restriction_reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS wallets (
  member_id BIGINT PRIMARY KEY REFERENCES members(id) ON DELETE RESTRICT,
  currency CHAR(3) NOT NULL DEFAULT 'PHP' CHECK (currency = 'PHP'),
  available NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (available >= 0),
  locked NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (locked >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS wallet_ledger (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE RESTRICT,
  entry_type TEXT NOT NULL,
  amount NUMERIC(18,2) NOT NULL CHECK (amount > 0),
  currency CHAR(3) NOT NULL DEFAULT 'PHP' CHECK (currency = 'PHP'),
  direction TEXT NOT NULL CHECK (direction IN ('credit','debit')),
  reference TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('pending','posted','reversed')),
  description TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS deposit_requests (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE RESTRICT,
  amount NUMERIC(18,2) NOT NULL CHECK (amount > 0),
  method TEXT NOT NULL,
  payment_reference TEXT,
  proof_storage_key TEXT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','cancelled')),
  reviewed_by BIGINT REFERENCES members(id) ON DELETE RESTRICT,
  reviewed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS withdrawal_requests (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE RESTRICT,
  amount NUMERIC(18,2) NOT NULL CHECK (amount > 0),
  payout_method TEXT NOT NULL,
  payout_details_encrypted TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','paid','cancelled')),
  reviewed_by BIGINT REFERENCES members(id) ON DELETE RESTRICT,
  reviewed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS trading_plans (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  display_rate NUMERIC(9,4) NOT NULL DEFAULT 0 CHECK (display_rate >= 0),
  term_days INTEGER NOT NULL CHECK (term_days > 0),
  enabled BOOLEAN NOT NULL DEFAULT FALSE,
  promotional BOOLEAN NOT NULL DEFAULT FALSE,
  starts_at TIMESTAMPTZ,
  ends_at TIMESTAMPTZ,
  capacity INTEGER CHECK (capacity IS NULL OR capacity >= 0),
  claimed_count_override INTEGER CHECK (claimed_count_override IS NULL OR claimed_count_override >= 0),
  claimed_count_note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS referral_links (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  referrer_member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE RESTRICT,
  referred_member_id BIGINT NOT NULL UNIQUE REFERENCES members(id) ON DELETE RESTRICT,
  qualified_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (referrer_member_id <> referred_member_id)
);

CREATE TABLE IF NOT EXISTS member_transactions (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE RESTRICT,
  reference TEXT NOT NULL UNIQUE,
  transaction_type TEXT NOT NULL,
  amount NUMERIC(18,2) NOT NULL CHECK (amount >= 0),
  status TEXT NOT NULL,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS admin_audit_log (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  admin_member_id BIGINT REFERENCES members(id) ON DELETE RESTRICT,
  action TEXT NOT NULL,
  target_type TEXT,
  target_id TEXT,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_deposits_member_created ON deposit_requests(member_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_deposits_status_created ON deposit_requests(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_withdrawals_member_created ON withdrawal_requests(member_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_withdrawals_status_created ON withdrawal_requests(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_ledger_member_created ON wallet_ledger(member_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_transactions_member_created ON member_transactions(member_id, created_at DESC);

-- Member authentication. Passwords are bcrypt hashes; sessions store SHA-256 token hashes only.
ALTER TABLE members ADD COLUMN IF NOT EXISTS password_hash TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_members_email_lower ON members (LOWER(email)) WHERE email IS NOT NULL;
CREATE TABLE IF NOT EXISTS member_sessions (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE CASCADE,
  token_hash CHAR(64) NOT NULL UNIQUE,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_member_sessions_member ON member_sessions(member_id);
CREATE INDEX IF NOT EXISTS idx_member_sessions_expiry ON member_sessions(expires_at);

-- TRADAX 2.0 transactional workflows
ALTER TABLE members ADD COLUMN IF NOT EXISTS referral_code TEXT;
UPDATE members
SET referral_code = 'TRX-' || UPPER(SUBSTRING(MD5(id::text || COALESCE(email, '')) FROM 1 FOR 10))
WHERE referral_code IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_members_referral_code ON members(referral_code);

ALTER TABLE trading_plans ADD COLUMN IF NOT EXISTS min_amount NUMERIC(18,2) NOT NULL DEFAULT 0;
ALTER TABLE trading_plans ADD COLUMN IF NOT EXISTS max_amount NUMERIC(18,2);

CREATE TABLE IF NOT EXISTS platform_reserve (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  available NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (available >= 0),
  locked NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (locked >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
INSERT INTO platform_reserve(id, available, locked) VALUES (1, 0, 0) ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS plan_positions (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE RESTRICT,
  plan_id BIGINT NOT NULL REFERENCES trading_plans(id) ON DELETE RESTRICT,
  principal NUMERIC(18,2) NOT NULL CHECK (principal > 0),
  rate_percent NUMERIC(9,4) NOT NULL CHECK (rate_percent >= 0),
  term_days INTEGER NOT NULL CHECK (term_days > 0),
  matures_at TIMESTAMPTZ NOT NULL,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','matured','cancelled')),
  reward_paid NUMERIC(18,2) NOT NULL DEFAULT 0,
  is_gift BOOLEAN NOT NULL DEFAULT FALSE,
  completed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_positions_due ON plan_positions(status, matures_at);
CREATE INDEX IF NOT EXISTS idx_positions_member ON plan_positions(member_id, created_at DESC);

CREATE TABLE IF NOT EXISTS platform_settings (
  setting_key TEXT PRIMARY KEY,
  setting_value NUMERIC(18,2) NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
INSERT INTO platform_settings(setting_key, setting_value)
VALUES ('referral_reward_php', 0)
ON CONFLICT (setting_key) DO NOTHING;

ALTER TABLE referral_links ADD COLUMN IF NOT EXISTS reward_amount NUMERIC(18,2) NOT NULL DEFAULT 0;
ALTER TABLE referral_links ADD COLUMN IF NOT EXISTS reward_paid_at TIMESTAMPTZ;
ALTER TABLE withdrawal_requests ADD COLUMN IF NOT EXISTS ledger_reference TEXT;

-- Actual deposit proof storage (bounded by the API to 3 MiB per file).
ALTER TABLE deposit_requests ADD COLUMN IF NOT EXISTS proof_data BYTEA;
ALTER TABLE deposit_requests ADD COLUMN IF NOT EXISTS proof_mime TEXT;
ALTER TABLE deposit_requests ADD COLUMN IF NOT EXISTS proof_filename TEXT;

ALTER TABLE trading_plans
  ADD COLUMN IF NOT EXISTS min_amount NUMERIC(18,2) NOT NULL DEFAULT 0 CHECK (min_amount >= 0);
ALTER TABLE trading_plans
  ADD COLUMN IF NOT EXISTS max_amount NUMERIC(18,2) CHECK (max_amount IS NULL OR max_amount > 0);

-- Restore the three original TRADAX V3.5 plan cards as real database records.
-- These are illustrative display rates only; they are not guaranteed returns.
INSERT INTO trading_plans(code, name, description, display_rate, term_days, enabled, promotional)
VALUES
  ('SCALP', 'Scalp Trade', 'Short-term strategy overview. Review all terms and risks.', 2, 7, TRUE, FALSE),
  ('INTRA', 'Intra Trade', 'Intraday strategy overview. Review all terms and risks.', 75, 30, TRUE, FALSE),
  ('SWING', 'Swing Trade', 'Longer-term strategy overview. Review all terms and risks.', 90, 30, TRUE, FALSE)
ON CONFLICT (code) DO NOTHING;


-- Compatibility columns required by the current server.js admin/member workflows.
-- Safe to run repeatedly; existing member and transaction data is preserved.
ALTER TABLE members
  ADD COLUMN IF NOT EXISTS withdrawals_restricted BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE members
  ADD COLUMN IF NOT EXISTS withdrawal_restriction_reason TEXT;
ALTER TABLE plan_positions
  ADD COLUMN IF NOT EXISTS is_gift BOOLEAN NOT NULL DEFAULT FALSE;
