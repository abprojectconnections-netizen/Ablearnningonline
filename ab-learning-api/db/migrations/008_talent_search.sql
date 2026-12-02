-- Talent search is opt-in: a learner's portfolio is only visible to
-- employers after they turn on "open to work" (off by default).
ALTER TABLE portfolios
  ADD COLUMN open_to_work BOOLEAN NOT NULL DEFAULT FALSE AFTER social_links;

CREATE INDEX idx_portfolios_open_to_work ON portfolios (open_to_work, user_id);

-- Candidates an employer saved from talent search.
CREATE TABLE employer_shortlists (
  employer_id BIGINT UNSIGNED NOT NULL,
  user_id     BIGINT UNSIGNED NOT NULL,
  created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (employer_id, user_id),
  KEY idx_shortlists_user (user_id),
  FOREIGN KEY (employer_id) REFERENCES employers(id) ON DELETE CASCADE,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
