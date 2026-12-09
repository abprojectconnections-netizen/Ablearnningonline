-- Refunds made after a payout was calculated are deducted from the
-- instructor's next payout (clawback).
--
-- creator_payouts.from_run = 1 marks payouts calculated by a payout run
-- (earnings recomputable from orders). Rows created before this migration,
-- and demo seed rows, keep 0 and are never re-examined.
-- creator_payouts.adjustment_amount: clawback deducted from this payout.
-- payout_adjustments: one row per shortfall found on an earlier payout;
-- applied_payout_id is set when a later payout deducts it.
ALTER TABLE creator_payouts
  ADD COLUMN from_run TINYINT(1) NOT NULL DEFAULT 0 AFTER net_amount,
  ADD COLUMN adjustment_amount DECIMAL(12,2) NOT NULL DEFAULT 0 AFTER from_run;

CREATE TABLE payout_adjustments (
  id                BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  instructor_id     BIGINT UNSIGNED NOT NULL,
  source_payout_id  BIGINT UNSIGNED NOT NULL,
  applied_payout_id BIGINT UNSIGNED NULL,
  gross_amount      DECIMAL(12,2) NOT NULL,  -- earnings lost on the source period
  amount            DECIMAL(12,2) NOT NULL,  -- instructor's net share to deduct
  created_at        DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY idx_adjust_pending (instructor_id, applied_payout_id),
  KEY idx_adjust_source (source_payout_id),
  CONSTRAINT fk_adjust_instructor FOREIGN KEY (instructor_id) REFERENCES instructors(id) ON DELETE CASCADE,
  CONSTRAINT fk_adjust_source FOREIGN KEY (source_payout_id) REFERENCES creator_payouts(id) ON DELETE CASCADE,
  CONSTRAINT fk_adjust_applied FOREIGN KEY (applied_payout_id) REFERENCES creator_payouts(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
