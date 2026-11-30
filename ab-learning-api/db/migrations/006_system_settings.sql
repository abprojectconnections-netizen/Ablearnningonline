-- Admin-editable platform settings. Only keys the API knows are accepted;
-- a missing row means the built-in default.
CREATE TABLE system_settings (
  setting_key VARCHAR(100) PRIMARY KEY,
  value       JSON NOT NULL,
  updated_by  BIGINT UNSIGNED NULL,
  updated_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE INDEX idx_audit_logs_created ON audit_logs (created_at, id);
CREATE INDEX idx_audit_logs_action ON audit_logs (action, created_at);
