-- =============================================================================
-- FILE: /database/sql/01_create_database.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Create the main application database with required PostgreSQL
--              extensions for UUID generation, cryptographic functions,
--              fuzzy string matching, and full-text search capabilities.
-- USAGE: Run as PostgreSQL superuser:
--        psql -U postgres -f 01_create_database.sql
-- =============================================================================

-- -----------------------------------------------------------------------------
-- STEP 1: Create the application database
-- Drop if exists for clean re-initialization (development only)
-- In production, remove the DROP line and run only CREATE
-- -----------------------------------------------------------------------------
DROP DATABASE IF EXISTS smart_attendance_db;

CREATE DATABASE smart_attendance_db
    WITH
    OWNER = postgres
    ENCODING = 'UTF8'
    LC_COLLATE = 'en_US.UTF-8'
    LC_CTYPE = 'en_US.UTF-8'
    TABLESPACE = pg_default
    CONNECTION LIMIT = 100
    TEMPLATE = template0;

-- Add a comment to describe the database
COMMENT ON DATABASE smart_attendance_db IS
    'Smart Attendance & Sentiment Analysis System - Production Database
     Stack: Flask 3.0 + PostgreSQL 15 + Redis 7
     Created: 2025';

-- -----------------------------------------------------------------------------
-- STEP 2: Connect to the newly created database
-- -----------------------------------------------------------------------------
\connect smart_attendance_db;

-- -----------------------------------------------------------------------------
-- STEP 3: Enable required PostgreSQL extensions
-- -----------------------------------------------------------------------------

-- UUID generation functions: uuid_generate_v4() for primary keys
CREATE EXTENSION IF NOT EXISTS "uuid-ossp"
    SCHEMA public
    VERSION "1.1";

COMMENT ON EXTENSION "uuid-ossp" IS
    'Provides UUID generation functions including uuid_generate_v4() used
     as default values for all primary key UUID columns.';

-- Cryptographic functions: gen_salt(), crypt(), pgp_sym_encrypt()
-- Used for additional password hashing options and data encryption
CREATE EXTENSION IF NOT EXISTS "pgcrypto"
    SCHEMA public
    VERSION "1.3";

COMMENT ON EXTENSION "pgcrypto" IS
    'Provides cryptographic functions including gen_salt() and crypt()
     for password hashing, and pgp_* functions for data encryption.';

-- Fuzzy string matching: soundex(), metaphone(), levenshtein()
-- Used for student name search and duplicate detection
CREATE EXTENSION IF NOT EXISTS "fuzzystrmatch"
    SCHEMA public;

COMMENT ON EXTENSION "fuzzystrmatch" IS
    'Provides fuzzy string matching functions used in student search
     and duplicate record detection workflows.';

-- pg_trgm: Trigram-based similarity for fast ILIKE queries
-- Used for fast full-text search on student names, departments
CREATE EXTENSION IF NOT EXISTS "pg_trgm"
    SCHEMA public;

COMMENT ON EXTENSION "pg_trgm" IS
    'Provides trigram-based text similarity for fast fuzzy search on
     student names, faculty names, and department fields.';

-- btree_gist: Allows GiST indexes on scalar types
-- Used for exclusion constraints on class scheduling (no room overlap)
CREATE EXTENSION IF NOT EXISTS "btree_gist"
    SCHEMA public;

COMMENT ON EXTENSION "btree_gist" IS
    'Allows GiST indexes on scalar data types, enabling exclusion
     constraints for class scheduling conflict detection.';

-- -----------------------------------------------------------------------------
-- STEP 4: Create custom ENUM types used across multiple tables
-- Defined here so all tables can reference them
-- -----------------------------------------------------------------------------

-- User role enumeration
CREATE TYPE user_role AS ENUM (
    'student',   -- Can view own attendance and feedback
    'faculty',   -- Can mark attendance, view class reports
    'admin',     -- Full system access
    'superadmin' -- Can manage admins, system config
);

COMMENT ON TYPE user_role IS
    'Role-based access control levels. Used in users table and JWT payload.
     Permissions: student < faculty < admin < superadmin.';

-- Attendance status enumeration
CREATE TYPE attendance_status AS ENUM (
    'present',  -- Student was present and on time
    'absent',   -- Student did not attend
    'late',     -- Student arrived after grace period (configurable)
    'excused'   -- Absent with prior approved excuse
);

COMMENT ON TYPE attendance_status IS
    'Valid states for an attendance record. Late threshold is configurable
     via system settings (default: 10 minutes after class start).';

-- Attendance marking method enumeration
CREATE TYPE marking_method AS ENUM (
    'face_recognition', -- Automatically marked via face recognition pipeline
    'manual',           -- Manually marked by faculty or admin
    'qr_code',          -- Marked via QR code scan (future feature)
    'rfid'              -- Marked via RFID card (future feature)
);

COMMENT ON TYPE marking_method IS
    'Method by which an attendance record was created. Used for auditing
     and accuracy tracking of automated vs manual marking.';

-- Sentiment source enumeration
CREATE TYPE sentiment_source AS ENUM (
    'text_feedback',      -- Student submitted written feedback
    'emotion_detection',  -- Real-time facial emotion via webcam
    'survey',             -- End-of-class survey response
    'chat_message'        -- In-app chat or message analysis
);

COMMENT ON TYPE sentiment_source IS
    'The origin channel for a sentiment analysis record. Determines
     which pipeline (NLP vs vision) processed the input.';

-- Sentiment label enumeration
CREATE TYPE sentiment_label AS ENUM (
    'very_positive', -- compound score >= 0.5
    'positive',      -- compound score 0.1 to 0.49
    'neutral',       -- compound score -0.1 to 0.09
    'negative',      -- compound score -0.49 to -0.1
    'very_negative'  -- compound score <= -0.5
);

COMMENT ON TYPE sentiment_label IS
    'Discrete sentiment classification buckets. Mapped from continuous
     VADER compound scores for dashboard display and alerting.';

-- Notification type enumeration
CREATE TYPE notification_type AS ENUM (
    'attendance_alert',   -- Student below attendance threshold
    'sentiment_alert',    -- Persistent negative sentiment detected
    'system_info',        -- System maintenance or updates
    'report_ready',       -- Scheduled report has been generated
    'face_registration'   -- Face encoding registered/updated
);

COMMENT ON TYPE notification_type IS
    'Categories of system notifications sent to users.
     Determines icon, color, and delivery channel in the frontend.';

-- -----------------------------------------------------------------------------
-- STEP 5: Set default schema search path
-- -----------------------------------------------------------------------------
ALTER DATABASE smart_attendance_db SET search_path TO public;

-- -----------------------------------------------------------------------------
-- STEP 6: Create application role with limited privileges (security best practice)
-- In production, the Flask app should connect as 'app_user', not 'postgres'
-- -----------------------------------------------------------------------------
DO $$
BEGIN
    -- Create app_user role if it doesn't already exist
    IF NOT EXISTS (
        SELECT FROM pg_catalog.pg_roles WHERE rolname = 'app_user'
    ) THEN
        CREATE ROLE app_user WITH
            LOGIN
            NOSUPERUSER
            NOCREATEDB
            NOCREATEROLE
            NOINHERIT
            NOREPLICATION
            CONNECTION LIMIT 50
            PASSWORD 'change_this_in_production';

        COMMENT ON ROLE app_user IS
            'Application-level database role for Flask backend connection.
             Has SELECT, INSERT, UPDATE, DELETE on application tables only.
             Never grant SUPERUSER to this role.';
    END IF;
END
$$;

-- Grant connection privilege on database
GRANT CONNECT ON DATABASE smart_attendance_db TO app_user;

-- Grant usage on public schema
GRANT USAGE ON SCHEMA public TO app_user;

-- Grant privileges on all current and future tables
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_user;

-- Grant privileges on all current and future sequences (for serial IDs)
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    GRANT USAGE, SELECT ON SEQUENCES TO app_user;

-- Grant execute on all current and future functions
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    GRANT EXECUTE ON FUNCTIONS TO app_user;

-- -----------------------------------------------------------------------------
-- STEP 7: Verify installation
-- -----------------------------------------------------------------------------
DO $$
DECLARE
    ext_count INTEGER;
    type_count INTEGER;
BEGIN
    -- Count installed extensions
    SELECT COUNT(*) INTO ext_count
    FROM pg_extension
    WHERE extname IN ('uuid-ossp', 'pgcrypto', 'fuzzystrmatch', 'pg_trgm', 'btree_gist');

    -- Count custom types
    SELECT COUNT(*) INTO type_count
    FROM pg_type
    WHERE typname IN ('user_role', 'attendance_status', 'marking_method',
                      'sentiment_source', 'sentiment_label', 'notification_type');

    RAISE NOTICE '========================================';
    RAISE NOTICE 'DATABASE INITIALIZATION COMPLETE';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Database: smart_attendance_db';
    RAISE NOTICE 'Extensions installed: % / 5', ext_count;
    RAISE NOTICE 'Custom ENUM types created: % / 6', type_count;
    RAISE NOTICE 'Application role: app_user';
    RAISE NOTICE 'Next step: Run 02_create_users_table.sql';
    RAISE NOTICE '========================================';
END
$$;