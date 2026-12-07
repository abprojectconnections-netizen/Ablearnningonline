-- Corporate course seats. Assigning a learning path enrolls employees and
-- charges the organization's training budget once per employee and course
-- (unique key). These charges count as instructor revenue in payouts.
CREATE TABLE corporate_enrollment_charges (
  id               BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  organization_id  BIGINT UNSIGNED NOT NULL,
  learning_path_id BIGINT UNSIGNED NULL,
  user_id          BIGINT UNSIGNED NOT NULL,
  course_id        BIGINT UNSIGNED NOT NULL,
  amount           DECIMAL(10,2) NOT NULL,
  created_by       BIGINT UNSIGNED NULL,
  created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_corp_charge (organization_id, user_id, course_id),
  KEY idx_corp_charge_created (created_at),
  FOREIGN KEY (organization_id) REFERENCES organizations(id) ON DELETE CASCADE,
  FOREIGN KEY (learning_path_id) REFERENCES learning_paths(id) ON DELETE SET NULL,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (course_id) REFERENCES courses(id),
  FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

ALTER TABLE learning_path_assignments
  ADD COLUMN assigned_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP;
