-- FocusShield backend storage schema (PostgreSQL).
-- Apply with: psql $DATABASE_URL -f sql/schema.sql

CREATE TABLE IF NOT EXISTS entitlements (
  id UUID PRIMARY KEY,
  platform TEXT NOT NULL CHECK (platform IN ('android','ios')),
  product_id TEXT NOT NULL,
  original_transaction_id TEXT NOT NULL,
  purchase_token TEXT NOT NULL,        -- AES-256-GCM encrypted
  status TEXT NOT NULL CHECK (status IN ('active','revoked','refunded','pending')),
  user_id TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (platform, original_transaction_id)
);

CREATE INDEX IF NOT EXISTS idx_entitlements_user ON entitlements(user_id);

CREATE TABLE IF NOT EXISTS blocklist_versions (
  id SERIAL PRIMARY KEY,
  version TEXT NOT NULL UNIQUE,
  sha256 TEXT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
