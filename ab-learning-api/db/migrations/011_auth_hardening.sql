-- Sign-up codes are burned after a few wrong guesses, and a password reset
-- records when the password changed so older refresh tokens stop working.
ALTER TABLE otp_verifications
  ADD COLUMN failed_attempts TINYINT UNSIGNED NOT NULL DEFAULT 0 AFTER consumed_at;

ALTER TABLE users
  ADD COLUMN password_changed_at DATETIME NULL;
