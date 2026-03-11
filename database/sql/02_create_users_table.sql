-- =============================================================================
-- FILE: /database/sql/02_create_users_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Core authentication table. Every person in the system
--              (student, faculty, admin) has exactly ONE users record.
--              Students and faculty have additional profile records in
--              their respective tables linked via user_id FK.
-- DEPENDENCIES: 01_create_database.sql (uuid-ossp, pgcrypto, user_role enum)
-- USAGE: psql -U postgres -d smart_attendance_db -f 02_create_users_table.sql
-- =============================================================================

\connect smart_attendance_db;

-- Confirm we're on the right database
DO $$
BEGIN
    RAISE NOTICE 'Creating users table on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: users
-- =============================================================================
-- Central authentication table. One row per system user regardless of role.
-- Passwords are NEVER stored in plaintext — only bcrypt hashes via Flask-Bcrypt.
-- The role field determines which profile table contains extended info:
--   role=student  → students table (student_id, roll_number, etc.)
--   role=faculty  → faculty table (employee_id, designation, etc.)
--   role=admin    → no additional table (admins only have this record)
-- =============================================================================

CREATE TABLE IF NOT EXISTS users (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- Using UUID v4 for security (non-sequential, prevents ID enumeration)
    -- uuid_generate_v4() requires uuid-ossp extension
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- AUTHENTICATION FIELDS
    -- -------------------------------------------------------------------------

    -- Email is the primary login identifier (unique across all roles)
    email               VARCHAR(255)    NOT NULL,

    -- Bcrypt hash of the password (Flask-Bcrypt default: 12 rounds)
    -- Format: $2b$12$... (60 characters for bcrypt)
    -- NEVER store raw passwords here
    password_hash       VARCHAR(255)    NOT NULL,

    -- -------------------------------------------------------------------------
    -- ROLE & ACCESS CONTROL
    -- -------------------------------------------------------------------------

    -- Role determines permissions and which profile table is linked
    role                user_role       NOT NULL DEFAULT 'student',

    -- Whether the account is active. Inactive accounts cannot log in.
    -- Use this instead of DELETE to preserve referential integrity and audit trail
    is_active           BOOLEAN         NOT NULL DEFAULT TRUE,

    -- Whether email has been verified (if email verification is enabled)
    is_email_verified   BOOLEAN         NOT NULL DEFAULT FALSE,

    -- -------------------------------------------------------------------------
    -- PROFILE & DISPLAY
    -- -------------------------------------------------------------------------

    -- Profile photo URL (stored in /backend/uploads/profile_photos/{user_id}.jpg)
    -- NULL until user uploads a photo
    profile_photo_url   TEXT            NULL,

    -- -------------------------------------------------------------------------
    -- PASSWORD RESET FLOW
    -- -------------------------------------------------------------------------

    -- Token sent via email for password reset (single-use)
    -- NULL when no active reset request
    reset_token         VARCHAR(255)    NULL,

    -- Expiry for the reset token (typically 1 hour from issuance)
    reset_token_expires TIMESTAMP WITH TIME ZONE NULL,

    -- -------------------------------------------------------------------------
    -- SESSION MANAGEMENT
    -- -------------------------------------------------------------------------

    -- Timestamp of most recent successful login
    last_login          TIMESTAMP WITH TIME ZONE NULL,

    -- Count of consecutive failed login attempts (for lockout logic)
    failed_login_attempts INTEGER        NOT NULL DEFAULT 0,

    -- Timestamp when account was locked due to too many failed attempts
    -- NULL means account is not locked
    locked_until        TIMESTAMP WITH TIME ZONE NULL,

    -- -------------------------------------------------------------------------
    -- REFRESH TOKEN MANAGEMENT
    -- Token hash stored to allow server-side revocation of refresh tokens
    -- -------------------------------------------------------------------------
    refresh_token_hash  VARCHAR(255)    NULL,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------

    -- When the user account was first created
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- When any field in this row was last modified
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- Soft-delete: when the account was deactivated (NULL = active)
    deleted_at          TIMESTAMP WITH TIME ZONE NULL,

    -- Who deactivated this account (admin's user_id)
    deleted_by          UUID            NULL,

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Email must be unique across the entire users table
    CONSTRAINT uq_users_email
        UNIQUE (email),

    -- Email must be a valid format
    CONSTRAINT chk_users_email_format
        CHECK (email ~* '^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$'),

    -- Password hash must be a bcrypt hash (starts with $2b$ or $2a$)
    CONSTRAINT chk_users_password_hash_format
        CHECK (password_hash ~ '^\$2[ab]\$'),

    -- Failed login attempts must be non-negative
    CONSTRAINT chk_users_failed_attempts_non_negative
        CHECK (failed_login_attempts >= 0),

    -- deleted_by must reference an existing user (if set)
    CONSTRAINT fk_users_deleted_by
        FOREIGN KEY (deleted_by) REFERENCES users(id)
        ON DELETE SET NULL
        DEFERRABLE INITIALLY DEFERRED
);

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Primary lookup: find user by email at login
-- This is the most frequent query (every login request)
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_email_lower
    ON users (LOWER(email));

COMMENT ON INDEX idx_users_email_lower IS
    'Case-insensitive unique index on email for fast login lookups.
     Prevents duplicate emails that differ only in case.';

-- Role-based queries: find all students, all faculty, all admins
CREATE INDEX IF NOT EXISTS idx_users_role
    ON users (role)
    WHERE deleted_at IS NULL;

COMMENT ON INDEX idx_users_role IS
    'Filter users by role. Partial index excludes soft-deleted users
     since admin queries should only show active accounts.';

-- Active users filter (most queries exclude inactive accounts)
CREATE INDEX IF NOT EXISTS idx_users_is_active
    ON users (is_active)
    WHERE is_active = TRUE;

COMMENT ON INDEX idx_users_is_active IS
    'Fast filter for active-only user queries.';

-- Password reset token lookup
CREATE INDEX IF NOT EXISTS idx_users_reset_token
    ON users (reset_token)
    WHERE reset_token IS NOT NULL;

COMMENT ON INDEX idx_users_reset_token IS
    'Fast lookup for password reset token validation. Partial index
     only indexes rows with active reset tokens.';

-- Refresh token lookup for JWT refresh flow
CREATE INDEX IF NOT EXISTS idx_users_refresh_token_hash
    ON users (refresh_token_hash)
    WHERE refresh_token_hash IS NOT NULL;

COMMENT ON INDEX idx_users_refresh_token_hash IS
    'Fast lookup when validating refresh tokens. Partial index for
     users with active refresh tokens only.';

-- Created date for reporting and admin analytics
CREATE INDEX IF NOT EXISTS idx_users_created_at
    ON users (created_at DESC);

COMMENT ON INDEX idx_users_created_at IS
    'Sorted index for date-range queries and new user reports.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at on row modification
-- =============================================================================

-- Function to update the updated_at timestamp
-- Shared across all tables that need auto-timestamp
CREATE OR REPLACE FUNCTION trigger_set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- Set updated_at to current timestamp whenever any column changes
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION trigger_set_updated_at() IS
    'Trigger function that automatically sets updated_at = NOW() on UPDATE.
     Used by all tables with an updated_at column.';

-- Attach the trigger to users table
CREATE TRIGGER trg_users_set_updated_at
    BEFORE UPDATE ON users
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_users_set_updated_at ON users IS
    'Automatically updates the updated_at timestamp on any row modification.';

-- =============================================================================
-- TRIGGER: Normalize email to lowercase before insert/update
-- =============================================================================

CREATE OR REPLACE FUNCTION trigger_normalize_email()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- Always store email in lowercase to prevent case-sensitivity issues
    NEW.email = LOWER(TRIM(NEW.email));
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION trigger_normalize_email() IS
    'Normalizes email to lowercase and trims whitespace before storage.
     Ensures consistent lookups regardless of input case.';

CREATE TRIGGER trg_users_normalize_email
    BEFORE INSERT OR UPDATE OF email ON users
    FOR EACH ROW
    EXECUTE FUNCTION trigger_normalize_email();

COMMENT ON TRIGGER trg_users_normalize_email ON users IS
    'Normalizes email to lowercase before insert or update.';

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON users TO app_user;
-- Note: DELETE not granted. Use soft-delete (deleted_at) instead.

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE users IS
    'Core authentication table for all system users (students, faculty, admins).
     Every person has exactly one row here. Extended profile data lives in
     the students or faculty tables linked via user_id foreign key.
     Passwords are stored as bcrypt hashes only — never plaintext.
     Soft-delete pattern used (deleted_at) to preserve audit trail.';

COMMENT ON COLUMN users.id IS
    'UUID v4 primary key. Generated by uuid_generate_v4() on insert.
     Non-sequential for security (prevents ID enumeration attacks).';

COMMENT ON COLUMN users.email IS
    'Login email address. Normalized to lowercase on save.
     Must be unique across all roles. Validated by regex constraint.';

COMMENT ON COLUMN users.password_hash IS
    'Bcrypt hash of user password. Generated by Flask-Bcrypt with 12 rounds.
     Format: $2b$12$<22-char-salt><31-char-hash>. Never store raw passwords.';

COMMENT ON COLUMN users.role IS
    'User role for RBAC. Determines permissions and linked profile table.
     student→students table, faculty→faculty table, admin→no profile table.';

COMMENT ON COLUMN users.is_active IS
    'Account active flag. Set to FALSE to deactivate without deleting.
     Inactive users cannot log in. Use this for suspensions.';

COMMENT ON COLUMN users.failed_login_attempts IS
    'Counter for consecutive failed login attempts.
     Reset to 0 on successful login. Triggers lockout at 5 attempts.';

COMMENT ON COLUMN users.locked_until IS
    'Timestamp until which the account is locked due to failed attempts.
     NULL means account is unlocked. Implement in auth_service.py.';

COMMENT ON COLUMN users.reset_token IS
    'Cryptographically secure token for password reset flow.
     Generated by secrets.token_urlsafe(32). Single-use, expires in 1 hour.';

COMMENT ON COLUMN users.refresh_token_hash IS
    'SHA-256 hash of the JWT refresh token for server-side revocation.
     Allows logout from all devices by clearing this field.';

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
    WHERE table_name = 'users' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'users' AND schemaname = 'public';

    SELECT COUNT(*) INTO trg_count
    FROM information_schema.triggers
    WHERE event_object_table = 'users' AND trigger_schema = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: users — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'Triggers: %', trg_count;
    RAISE NOTICE 'Next step: Run 03_create_students_table.sql';
    RAISE NOTICE '========================================';
END
$$;