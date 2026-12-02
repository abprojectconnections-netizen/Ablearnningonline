-- Gateway refunds. A refund row is reserved as 'requested' before the
-- gateway is called, then becomes 'processed' or 'rejected'.
-- provider_payment_id: the gateway's charge id (Stripe payment_intent),
-- needed to refund; provider_ref: the gateway's refund id.
ALTER TABLE payments
  ADD COLUMN provider_payment_id VARCHAR(150) NULL AFTER provider_ref;

ALTER TABLE refunds
  ADD COLUMN provider_ref   VARCHAR(150) NULL AFTER status,
  ADD COLUMN failure_reason VARCHAR(500) NULL AFTER provider_ref;

CREATE INDEX idx_refunds_payment_status ON refunds (payment_id, status);
