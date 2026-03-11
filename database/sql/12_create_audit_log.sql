-- =============================================================================
-- FILE: /database/sql/12_create_audit_log.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Immutable audit trail table. Records every significant action
--              taken in the system — who did what, to which record, when,
--              and from where. Provides complete before/after state snapshots
--              via JSONB old_value/new_value fields.
--
--              This table is APPEND-ONLY (no UPDATE or DELETE by app_user).
--              Records are never modified after insertion.
--              Retention policy: kept indefinitely (for academic compliance).
--              Writes are queued via audit_service.py and batch-inserted.
--
--              Used for:
--                - Security investigations
--                - Attendance override audits
--                - Admin action monitoring
--                - GDPR compliance (data access logs)
--                - Dispute resolution (who changed what and when)
-- DEPENDENCIES: 02_create_users_table.sql (users table must exist)
-- USAGE: psql -U postgres -d smart_attendance_db -f 12_create_audit_log.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating audit_log table on database: %', current_database();
END $$;

-- =============================================================================
-- ENUM TYPE: audit_action
-- =============================================================================

CREATE TYPE audit_action AS ENUM (
    -- CRUD operations
    'INSERT',           -- A new record was created
    'UPDATE',           -- An existing record was modified
    'DELETE',           -- A record was deleted (or soft-deleted)
    'SELECT',           -- A sensitive record was viewed (GDPR access log)

    -- Authentication events
    'LOGIN',            -- User successfully logged in
    'LOGOUT',           -- User logged out
    'LOGIN_FAILED',     -- Failed login attempt
    'PASSWORD_RESET',   -- Password was reset via reset token
    'PASSWORD_CHANGED', -- Password was changed by user
    'ACCOUNT_LOCKED',   -- Account locked after max failed attempts
    'TOKEN_REFRESH',    -- JWT refresh token was used

    -- Attendance-specific events
    'ATTENDANCE_MARKED',    -- Attendance was recorded
    'ATTENDANCE_OVERRIDDEN', -- Attendance record was manually corrected
    'ATTENDANCE_BULK_IMPORT', -- Bulk attendance import was executed
    'ATTENDANCE_SESSION_STARTED', -- Faculty started an attendance session
    'ATTENDANCE_SESSION_ENDED',   -- Attendance session was closed

    -- Face recognition events
    'FACE_REGISTERED',      -- Student face encoding was created
    'FACE_UPDATED',         -- Student face encoding was updated
    'FACE_DELETED',         -- Student face encoding was removed
    'FACE_RECOGNITION_MATCHED',   -- Face was successfully recognized
    'FACE_RECOGNITION_FAILED',    -- Face recognition attempt failed

    -- System administration events
    'USER_CREATED',         -- Admin created a user account
    'USER_DEACTIVATED',     -- Admin deactivated a user account
    'USER_ROLE_CHANGED',    -- Admin changed a user's role
    'SYSTEM_CONFIG_CHANGED', -- System configuration was modified
    'EXPORT_GENERATED',     -- A report/export was generated
    'BULK_OPERATION',       -- Admin performed a bulk operation

    -- Data privacy events
    'DATA_EXPORTED',        -- User data was exported (GDPR subject access request)
    'DATA_ANONYMIZED',      -- User data was anonymized
    'DATA_DELETED'          -- User data was permanently deleted
);

COMMENT ON TYPE audit_action IS
    'Complete enumeration of auditable actions in the system.
     Used in audit_log.action field for filtering and reporting.
     Authentication events are critical for security monitoring.
     Attendance events are required for dispute resolution.';

-- =============================================================================
-- TABLE: audit_log
-- =============================================================================
-- Append-only audit trail. The app_user role has INSERT-only access.
-- No UPDATE or DELETE is ever performed on this table by the application.
-- Records are IMMUTABLE after insertion — preserved for legal compliance.
-- =============================================================================

CREATE TABLE IF NOT EXISTS audit_log (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- Using BIGSERIAL (auto-increment integer) instead of UUID for:
    -- 1. Better write performance under high insert load
    -- 2. Natural chronological ordering
    -- 3. Smaller index size (8 bytes vs 16 bytes)
    -- -------------------------------------------------------------------------
    id                  BIGSERIAL       PRIMARY KEY,

    -- -------------------------------------------------------------------------
    -- WHO PERFORMED THE ACTION
    -- -------------------------------------------------------------------------

    -- The user who performed the action
    -- NULL for system-generated events (scheduled jobs, background tasks)
    user_id             UUID            NULL,

    -- User's email at time of action (denormalized: user may be deleted later)
    user_email          VARCHAR(255)    NULL,

    -- User's role at time of action (denormalized)
    user_role           user_role       NULL,

    -- -------------------------------------------------------------------------
    -- WHAT ACTION WAS PERFORMED
    -- -------------------------------------------------------------------------

    -- The type of action that was performed
    action              audit_action    NOT NULL,

    -- Human-readable description of the action
    -- e.g., "Faculty marked attendance for CS301 (session: 2024-01-15)"
    -- e.g., "Admin changed user role from 'faculty' to 'admin'"
    description         TEXT            NOT NULL,

    -- -------------------------------------------------------------------------
    -- ON WHICH RECORD / ENTITY
    -- -------------------------------------------------------------------------

    -- Which database table was affected
    -- e.g., "attendance", "users", "students", "face_encodings"
    -- NULL for system-level actions (login, export)
    table_name          VARCHAR(100)    NULL,

    -- The primary key (UUID or other ID) of the affected record
    -- NULL for system-level actions
    record_id           TEXT            NULL,

    -- -------------------------------------------------------------------------
    -- BEFORE / AFTER STATE SNAPSHOT
    -- -------------------------------------------------------------------------

    -- The complete record state BEFORE the action (for UPDATE/DELETE)
    -- NULL for INSERT actions (no previous state)
    -- NULL for non-record actions (login, export)
    -- Sensitive fields (password_hash, tokens) are MASKED before storage
    old_value           JSONB           NULL,

    -- The complete record state AFTER the action (for INSERT/UPDATE)
    -- NULL for DELETE actions
    -- NULL for non-record actions
    new_value           JSONB           NULL,

    -- Computed list of fields that changed (for UPDATE actions)
    -- Derived by audit_service.py by comparing old_value vs new_value
    -- e.g., ["status", "override_reason", "overridden_by"]
    changed_fields      TEXT[]          NULL,

    -- -------------------------------------------------------------------------
    -- CONTEXT / SOURCE
    -- -------------------------------------------------------------------------

    -- IP address of the client making the request
    -- IPv4 or IPv6 address
    ip_address          INET            NULL,

    -- User-Agent string from the HTTP request header
    -- e.g., "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
    user_agent          TEXT            NULL,

    -- HTTP request method: GET, POST, PUT, PATCH, DELETE
    http_method         VARCHAR(10)     NULL,

    -- API endpoint path that triggered this audit event
    -- e.g., "/api/v1/attendance/mark", "/api/v1/admin/users/uuid/role"
    endpoint            TEXT            NULL,

    -- Unique request ID (from X-Request-ID header or generated)
    -- Allows correlating multiple audit entries from the same HTTP request
    request_id          VARCHAR(50)     NULL,

    -- -------------------------------------------------------------------------
    -- ADDITIONAL CONTEXT (JSONB for flexibility)
    -- Stores action-specific metadata not covered by other fields
    -- Examples:
    --   login_failed: {"reason": "invalid_password", "attempt_number": 3}
    --   attendance_override: {"original_method": "face_recognition",
    --                         "confidence_score": 0.82}
    --   export_generated: {"export_format": "pdf", "record_count": 250,
    --                       "date_range": {"from": "2024-01-01", "to": "2024-01-31"}}
    --   face_recognition: {"matched_student_id": "uuid", "confidence": 0.94,
    --                       "model": "dlib_resnet_v1"}
    -- -------------------------------------------------------------------------
    context             JSONB           NOT NULL DEFAULT '{}'::jsonb,

    -- -------------------------------------------------------------------------
    -- SEVERITY / CLASSIFICATION
    -- -------------------------------------------------------------------------

    -- Severity level of the action (for security monitoring and alerting)
    -- info     → routine operations (attendance marked, report viewed)
    -- warning  → notable events (login failed, low confidence face match)
    -- error    → operation failed or was rejected
    -- critical → security events (account locked, role escalation, bulk delete)
    severity            VARCHAR(10)     NOT NULL DEFAULT 'info',

    -- Whether this audit event triggered a security alert
    triggered_alert     BOOLEAN         NOT NULL DEFAULT FALSE,

    -- -------------------------------------------------------------------------
    -- SUCCESS / FAILURE
    -- -------------------------------------------------------------------------

    -- Did the action succeed?
    is_success          BOOLEAN         NOT NULL DEFAULT TRUE,

    -- If action failed, the error code or message
    error_message       TEXT            NULL,

    -- HTTP response status code (if triggered by an API call)
    response_status_code SMALLINT       NULL,

    -- -------------------------------------------------------------------------
    -- TIMESTAMP
    -- (Single timestamp — audit records are immutable, no updated_at)
    -- -------------------------------------------------------------------------
    timestamp           TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Description must not be empty
    CONSTRAINT chk_audit_description_not_empty
        CHECK (LENGTH(TRIM(description)) > 0),

    -- Severity must be a valid value
    CONSTRAINT chk_audit_severity_valid
        CHECK (severity IN ('info', 'warning', 'error', 'critical')),

    -- HTTP method must be a valid value if provided
    CONSTRAINT chk_audit_http_method_valid
        CHECK (http_method IS NULL OR
               http_method IN ('GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS')),

    -- Response status code must be a valid HTTP status code
    CONSTRAINT chk_audit_response_status_valid
        CHECK (response_status_code IS NULL OR
               response_status_code BETWEEN 100 AND 599),

    -- Context must be a JSON object
    CONSTRAINT chk_audit_context_is_object
        CHECK (jsonb_typeof(context) = 'object'),

    -- old_value and new_value must be objects if set
    CONSTRAINT chk_audit_old_value_is_object
        CHECK (old_value IS NULL OR jsonb_typeof(old_value) = 'object'),

    CONSTRAINT chk_audit_new_value_is_object
        CHECK (new_value IS NULL OR jsonb_typeof(new_value) = 'object'),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- Note: SET NULL on delete (don't delete audit records when user is deleted)
    -- This preserves the audit trail even when the user account is removed
    -- -------------------------------------------------------------------------
    CONSTRAINT fk_audit_log_user_id
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE
);

-- =============================================================================
-- INDEXES
-- Note: Keep indexes minimal on this table — it is write-heavy.
-- Too many indexes slow down the constant INSERT stream.
-- =============================================================================

-- Most common query: all actions by a specific user (admin investigation)
CREATE INDEX IF NOT EXISTS idx_audit_log_user_id
    ON audit_log (user_id, timestamp DESC)
    WHERE user_id IS NOT NULL;

COMMENT ON INDEX idx_audit_log_user_id IS
    'Fast lookup of all audit events for a specific user.
     Used in admin user investigation and GDPR data access reports.';

-- Action type filter (find all login failures, all role changes, etc.)
CREATE INDEX IF NOT EXISTS idx_audit_log_action
    ON audit_log (action, timestamp DESC);

COMMENT ON INDEX idx_audit_log_action IS
    'Filter by action type for security monitoring.
     e.g., "Show all LOGIN_FAILED events in last 24 hours."';

-- Table + record lookup (full history of a specific record)
CREATE INDEX IF NOT EXISTS idx_audit_log_table_record
    ON audit_log (table_name, record_id, timestamp DESC)
    WHERE table_name IS NOT NULL AND record_id IS NOT NULL;

COMMENT ON INDEX idx_audit_log_table_record IS
    'Lookup complete history of a specific database record.
     e.g., "Show all changes to attendance record uuid."
     Used in dispute resolution and override justification.';

-- Time-range queries (daily/weekly security reports)
CREATE INDEX IF NOT EXISTS idx_audit_log_timestamp
    ON audit_log (timestamp DESC);

COMMENT ON INDEX idx_audit_log_timestamp IS
    'Time-range queries for security reports and admin audit views.
     The primary ordering index for the audit log.';

-- IP address tracking (detect brute force, unusual access patterns)
CREATE INDEX IF NOT EXISTS idx_audit_log_ip_address
    ON audit_log (ip_address, timestamp DESC)
    WHERE ip_address IS NOT NULL;

COMMENT ON INDEX idx_audit_log_ip_address IS
    'Track all actions from a specific IP address.
     Used for brute force detection and geographic access anomalies.';

-- Security alert index (critical events requiring review)
CREATE INDEX IF NOT EXISTS idx_audit_log_critical
    ON audit_log (timestamp DESC, user_id)
    WHERE severity IN ('warning', 'error', 'critical');

COMMENT ON INDEX idx_audit_log_critical IS
    'Partial index for notable/critical severity events.
     Used in admin security dashboard for recent alerts.';

-- Authentication events (login, logout, failed attempts)
CREATE INDEX IF NOT EXISTS idx_audit_log_auth_events
    ON audit_log (user_email, action, timestamp DESC)
    WHERE action IN ('LOGIN', 'LOGOUT', 'LOGIN_FAILED', 'ACCOUNT_LOCKED',
                     'PASSWORD_RESET', 'PASSWORD_CHANGED');

COMMENT ON INDEX idx_audit_log_auth_events IS
    'Partial index for authentication events only.
     Used for login history and security investigation per user.';

-- Failed actions (error tracking and debugging)
CREATE INDEX IF NOT EXISTS idx_audit_log_failed
    ON audit_log (timestamp DESC, action)
    WHERE is_success = FALSE;

COMMENT ON INDEX idx_audit_log_failed IS
    'Partial index for failed operations only.
     Used to monitor error rates and identify system issues.';

-- Attendance-specific events (attendance dispute resolution)
CREATE INDEX IF NOT EXISTS idx_audit_log_attendance
    ON audit_log (record_id, timestamp DESC)
    WHERE action IN ('ATTENDANCE_MARKED', 'ATTENDANCE_OVERRIDDEN');

COMMENT ON INDEX idx_audit_log_attendance IS
    'Partial index for attendance-related audit events.
     Used in attendance dispute resolution to show full change history.';

-- GIN index on context JSONB for complex queries
CREATE INDEX IF NOT EXISTS idx_audit_log_context_gin
    ON audit_log USING GIN (context);

COMMENT ON INDEX idx_audit_log_context_gin IS
    'GIN index on context JSONB. Supports queries like:
     WHERE context @> ''{"student_id": "uuid"}'' to find events for a student.';

-- =============================================================================
-- REVOKE DANGEROUS PRIVILEGES FROM app_user ON AUDIT LOG
-- The application should only INSERT into audit_log — never UPDATE or DELETE
-- This is enforced at the PostgreSQL role level for additional security
-- =============================================================================

-- First: ensure app_user has no default UPDATE/DELETE on audit_log
REVOKE UPDATE, DELETE ON audit_log FROM app_user;

-- Grant only SELECT and INSERT
GRANT SELECT, INSERT ON audit_log TO app_user;

-- Grant sequence for BIGSERIAL
GRANT USAGE, SELECT ON SEQUENCE audit_log_id_seq TO app_user;

COMMENT ON TABLE audit_log IS
    'Immutable, append-only audit trail table. Records every significant system
     action: CRUD operations, authentication events, attendance marking/overrides,
     face recognition events, and admin operations.
     Security: app_user has INSERT-only access (UPDATE/DELETE revoked).
     Records are NEVER modified after insertion — required for legal compliance.
     Before/after state snapshots in old_value/new_value JSONB fields enable
     complete change history reconstruction.
     Used by: admin audit view, security monitoring, GDPR compliance, dispute resolution.';

-- =============================================================================
-- PARTITION HINT (for high-volume deployments)
-- =============================================================================
-- NOTE: For institutions with >1M audit records/year, partition by month:
-- CREATE TABLE audit_log_2024_01 PARTITION OF audit_log
--     FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');
-- This keeps index sizes manageable for the most recent partitions.
-- Implement as a separate migration (v005_audit_log_partitioning.py) after
-- initial deployment and volume measurement.

-- =============================================================================
-- TRIGGER: Prevent UPDATE and DELETE on audit_log (defense in depth)
-- Even if app_user somehow gains UPDATE/DELETE privileges, this trigger
-- will block any modification to audit records.
-- =============================================================================

CREATE OR REPLACE FUNCTION trigger_prevent_audit_modification()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- This function should NEVER be called for UPDATE or DELETE
    -- It exists as an extra layer of protection
    RAISE EXCEPTION
        'SECURITY VIOLATION: audit_log records are immutable. '
        'Attempted % on record id=%. '
        'This incident has been logged.',
        TG_OP,
        COALESCE(OLD.id::TEXT, 'unknown');
    RETURN NULL; -- Prevent the operation
END;
$$;

COMMENT ON FUNCTION trigger_prevent_audit_modification() IS
    'Security trigger that prevents any UPDATE or DELETE on audit_log.
     Provides defense-in-depth beyond GRANT/REVOKE access control.
     Raises an exception if modification is attempted.';

CREATE TRIGGER trg_audit_log_immutable
    BEFORE UPDATE OR DELETE ON audit_log
    FOR EACH ROW
    EXECUTE FUNCTION trigger_prevent_audit_modification();

COMMENT ON TRIGGER trg_audit_log_immutable ON audit_log IS
    'Enforces append-only behavior on audit_log. Blocks any UPDATE or DELETE
     attempt with a SECURITY VIOLATION exception. Defense-in-depth layer.';

-- =============================================================================
-- COLUMN COMMENTS
-- =============================================================================

COMMENT ON COLUMN audit_log.id IS
    'BIGSERIAL (auto-increment integer) PK. Provides natural chronological ordering
     and better write performance than UUID for this high-insert-volume table.';

COMMENT ON COLUMN audit_log.user_id IS
    'FK to users.id. SET NULL on delete preserves audit trail after account deletion.
     user_email field (denormalized) preserves the identity even after deletion.';

COMMENT ON COLUMN audit_log.old_value IS
    'Complete JSONB snapshot of record state BEFORE the action.
     Sensitive fields (password_hash, reset_token, refresh_token_hash) are
     replaced with "***REDACTED***" by audit_service.py before storage.';

COMMENT ON COLUMN audit_log.new_value IS
    'Complete JSONB snapshot of record state AFTER the action.
     Same redaction rules as old_value apply.';

COMMENT ON COLUMN audit_log.changed_fields IS
    'PostgreSQL text array listing only the field names that changed.
     Computed by audit_service.py: ARRAY(old_value.keys() XOR new_value.keys())
     Makes it easy to query: WHERE ''status'' = ANY(changed_fields).';

COMMENT ON COLUMN audit_log.severity IS
    'Action severity for monitoring dashboards:
     info → routine (view, create, normal attendance mark)
     warning → notable (failed login, low confidence face match)
     error → operation failed (validation error, DB error)
     critical → security event (account lock, role escalation, bulk delete)';

COMMENT ON COLUMN audit_log.triggered_alert IS
    'TRUE when this audit event automatically triggered a security notification.
     Used to avoid duplicate alerting on the same event.';

-- =============================================================================
-- VERIFICATION
-- =============================================================================

DO $$
DECLARE
    col_count INTEGER;
    idx_count INTEGER;
    trg_count INTEGER;
BEGIN
    SELECT COUNT(*) INTO col_count
    FROM information_schema.columns
    WHERE table_name = 'audit_log' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'audit_log' AND schemaname = 'public';

    SELECT COUNT(*) INTO trg_count
    FROM information_schema.triggers
    WHERE event_object_table = 'audit_log' AND trigger_schema = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: audit_log — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns:   %', col_count;
    RAISE NOTICE 'Indexes:   %', idx_count;
    RAISE NOTICE 'Triggers:  %', trg_count;
    RAISE NOTICE 'Security:  UPDATE/DELETE revoked from app_user';
    RAISE NOTICE 'Security:  Immutability trigger active';
    RAISE NOTICE 'Next step: Run 13_create_departments_table.sql';
    RAISE NOTICE '========================================';
END
$$;