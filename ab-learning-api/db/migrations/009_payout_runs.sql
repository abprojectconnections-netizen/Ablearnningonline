-- Payout runs: one payout per instructor per period, with who paid it and
-- the bank/transfer reference. Money is transferred outside the system.
ALTER TABLE creator_payouts
  ADD COLUMN reference  VARCHAR(100) NULL AFTER paid_at,
  ADD COLUMN paid_by    BIGINT UNSIGNED NULL AFTER reference,
  ADD COLUMN created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP AFTER paid_by,
  ADD UNIQUE KEY uq_payout_period (instructor_id, period_start, period_end),
  ADD KEY idx_payouts_status (status, period_start),
  ADD CONSTRAINT fk_payouts_paid_by FOREIGN KEY (paid_by) REFERENCES users(id) ON DELETE SET NULL;
