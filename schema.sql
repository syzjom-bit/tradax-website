-- TRADAX initial PostgreSQL schema foundation.
-- No demo balance is inserted. Monetary balances begin at zero.

CREATE TABLE IF NOT EXISTS members (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email TEXT UNIQUE,
  display_name TEXT NOT NULL DEFAULT 'Member',
  username TEXT UNIQUE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','active','suspended','closed')),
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

-- Authentication additions required by server.js.
-- ALTER TABLE is safe to rerun on existing deployments.
ALTER TABLE members
  ADD COLUMN IF NOT EXISTS password_hash TEXT;

CREATE TABLE IF NOT EXISTS member_sessions (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id BIGINT NOT NULL REFERENCES members(id) ON DELETE CASCADE,
  token_hash TEXT NOT NULL UNIQUE,
  expires_at TIMESTAMPTZ NOT NULL,
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_member_sessions_member_expires
  ON member_sessions(member_id, expires_at);
CREATE INDEX IF NOT EXISTS idx_member_sessions_expires
  ON member_sessions(expires_at);
