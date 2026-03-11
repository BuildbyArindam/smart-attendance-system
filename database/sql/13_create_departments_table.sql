-- =============================================================================
-- FILE: /database/sql/13_create_departments_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Academic departments table. Departments are the top-level
--              organizational unit in the system. Every student, faculty member,
--              and class belongs to a department.
--              This table serves as the authoritative reference for valid
--              department names and codes, replacing the VARCHAR department
--              columns in students/faculty/classes with proper FK references.
--
--              NOTE: The students, faculty, and classes tables store department
--              as VARCHAR for initial schema simplicity and backward compatibility.
--              This table acts as a validation lookup and admin management
--              interface. Alembic migration v004 can add FK constraints later.
--
--              Also includes:
--                - class_enrollments table (student ↔ class many-to-many)
--                - system_config table (key-value system settings)
-- DEPENDENCIES: 04_create_faculty_table.sql (faculty must exist for head_faculty_id)
-- USAGE: psql -U postgres -d smart_attendance_db -f 13_create_departments_table.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating departments table and related tables on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: departments
-- =============================================================================
-- Reference table for academic departments.
-- Departments group students, faculty, and classes for:
--   - Admin management (department-level reports)
--   - RBAC (HOD has elevated access within their department)
--   - Analytics (cross-department comparisons)
--   - Default attendance thresholds per department
-- =============================================================================

CREATE TABLE IF NOT EXISTS departments (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- DEPARTMENT IDENTITY
    -- -------------------------------------------------------------------------

    -- Full department name (displayed in reports and UI)
    -- e.g., "Computer Science and Engineering", "Electronics and Communication"
    name                VARCHAR(200)    NOT NULL,

    -- Short department code (used in roll numbers, class codes, exports)
    -- e.g., "CSE", "ECE", "MECH", "CIVIL", "IT", "EEE"
    -- Must be uppercase and unique
    code                VARCHAR(20)     NOT NULL,

    -- -------------------------------------------------------------------------
    -- DEPARTMENT HEAD
    -- -------------------------------------------------------------------------

    -- The faculty member who is currently HOD (Head of Department)
    -- NULL if position is vacant or not yet assigned
    -- HOD gets elevated access: can view all classes and students in dept
    head_faculty_id     UUID            NULL,

    -- -------------------------------------------------------------------------
    -- DEPARTMENT CONTACT
    -- -------------------------------------------------------------------------

    -- Department email address (for communications)
    -- e.g., "cse@institution.edu"
    email               VARCHAR(255)    NULL,

    -- Department phone/extension number
    phone               VARCHAR(30)     NULL,

    -- Physical location of department office
    -- e.g., "Block A, Ground Floor", "Main Building, Room 101"
    office_location     VARCHAR(200)    NULL,

    -- -------------------------------------------------------------------------
    -- ACADEMIC CONFIGURATION
    -- -------------------------------------------------------------------------

    -- Total number of semesters in the program offered by this department
    -- e.g., 8 for B.Tech, 6 for B.Sc, 4 for M.Tech
    total_semesters     SMALLINT        NOT NULL DEFAULT 8,

    -- Department-specific minimum attendance percentage
    -- Overrides global system default (75%) for students in this department
    -- NULL = use global system default
    min_attendance_pct  NUMERIC(5, 2)   NULL DEFAULT NULL,

    -- -------------------------------------------------------------------------
    -- METADATA / DESCRIPTION
    -- -------------------------------------------------------------------------

    -- Brief department description (displayed on department profile page)
    description         TEXT            NULL,

    -- Department website URL
    website_url         TEXT            NULL,

    -- Year the department was established
    established_year    SMALLINT        NULL,

    -- Whether the department is currently active
    -- FALSE = department closed/merged; students still linked for history
    is_active           BOOLEAN         NOT NULL DEFAULT TRUE,

    -- -------------------------------------------------------------------------
    -- STATISTICS (Cached counts for fast display — updated nightly)
    -- -------------------------------------------------------------------------

    -- Cached count of active students in this department
    student_count       INTEGER         NOT NULL DEFAULT 0,

    -- Cached count of faculty members in this department
    faculty_count       INTEGER         NOT NULL DEFAULT 0,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Department name must be unique
    CONSTRAINT uq_departments_name
        UNIQUE (name),

    -- Department code must be unique (used in class codes and roll numbers)
    CONSTRAINT uq_departments_code
        UNIQUE (code),

    -- Code must be uppercase alphanumeric (no spaces)
    CONSTRAINT chk_departments_code_format
        CHECK (code ~ '^[A-Z0-9]{2,10}$'),

    -- Total semesters must be a reasonable number
    CONSTRAINT chk_departments_total_semesters
        CHECK (total_semesters BETWEEN 2 AND 16),

    -- Attendance percentage must be valid if set
    CONSTRAINT chk_departments_min_attendance
        CHECK (min_attendance_pct IS NULL OR min_attendance_pct BETWEEN 50.00 AND 100.00),

    -- Student count must be non-negative
    CONSTRAINT chk_departments_student_count_non_negative
        CHECK (student_count >= 0),

    -- Faculty count must be non-negative
    CONSTRAINT chk_departments_faculty_count_non_negative
        CHECK (faculty_count >= 0),

    -- Email format validation (if provided)
    CONSTRAINT chk_departments_email_format
        CHECK (email IS NULL OR
               email ~* '^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$'),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- Note: Using DEFERRABLE to handle the circular reference scenario
    -- (when inserting department + faculty in the same transaction)
    -- -------------------------------------------------------------------------
    CONSTRAINT fk_departments_head_faculty_id
        FOREIGN KEY (head_faculty_id)
        REFERENCES faculty(id)
        ON DELETE SET NULL  -- If HOD leaves, vacancy is set (not cascade delete)
        ON UPDATE CASCADE
        DEFERRABLE INITIALLY DEFERRED
);

-- =============================================================================
-- INDEXES: departments
-- =============================================================================

-- Code lookup (most frequent: validate department code on student/class creation)
CREATE UNIQUE INDEX IF NOT EXISTS idx_departments_code_upper
    ON departments (UPPER(code));

COMMENT ON INDEX idx_departments_code_upper IS
    'Case-insensitive unique index on department code.
     Used to validate department codes during student and class creation.';

-- Name search (admin department management)
CREATE INDEX IF NOT EXISTS idx_departments_name_trgm
    ON departments USING GIN (name gin_trgm_ops);

COMMENT ON INDEX idx_departments_name_trgm IS
    'Trigram index for fuzzy department name search in admin UI.';

-- Active departments filter
CREATE INDEX IF NOT EXISTS idx_departments_is_active
    ON departments (is_active)
    WHERE is_active = TRUE;

COMMENT ON INDEX idx_departments_is_active IS
    'Partial index for active departments only.
     Used in dropdowns and analytics to show only active departments.';

-- Head faculty lookup (find which department a faculty is HOD of)
CREATE INDEX IF NOT EXISTS idx_departments_head_faculty
    ON departments (head_faculty_id)
    WHERE head_faculty_id IS NOT NULL;

COMMENT ON INDEX idx_departments_head_faculty IS
    'Find which department a faculty member is HOD of.
     Used in RBAC checks for HOD-level permissions.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_departments_set_updated_at
    BEFORE UPDATE ON departments
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_departments_set_updated_at ON departments IS
    'Automatically updates updated_at on any row modification.';

-- =============================================================================
-- GRANT PERMISSIONS: departments
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON departments TO app_user;

-- =============================================================================
-- TABLE: class_enrollments
-- =============================================================================
-- Many-to-many junction table between students and classes.
-- Represents which students are enrolled in which classes.
-- Alternative to auto-enrollment by department+semester matching.
-- Allows explicit enrollment management by faculty/admin.
-- =============================================================================

CREATE TABLE IF NOT EXISTS class_enrollments (

    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- Student being enrolled
    student_id          UUID            NOT NULL,

    -- Class being enrolled into
    class_id            UUID            NOT NULL,

    -- When the enrollment was created
    enrolled_at         TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- Who created the enrollment (admin/faculty user_id, or NULL for auto-enrollment)
    enrolled_by         UUID            NULL,

    -- Enrollment status
    -- active: student is currently enrolled
    -- dropped: student dropped the course
    -- completed: course finished, student completed it
    status              VARCHAR(20)     NOT NULL DEFAULT 'active',

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- One enrollment record per student per class
    CONSTRAINT uq_class_enrollments_student_class
        UNIQUE (student_id, class_id),

    -- Status must be valid
    CONSTRAINT chk_class_enrollments_status_valid
        CHECK (status IN ('active', 'dropped', 'completed', 'waitlisted')),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEYS
    -- -------------------------------------------------------------------------
    CONSTRAINT fk_class_enrollments_student_id
        FOREIGN KEY (student_id)
        REFERENCES students(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_class_enrollments_class_id
        FOREIGN KEY (class_id)
        REFERENCES classes(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_class_enrollments_enrolled_by
        FOREIGN KEY (enrolled_by)
        REFERENCES users(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE
);

-- Indexes for class_enrollments
CREATE INDEX IF NOT EXISTS idx_class_enrollments_student_id
    ON class_enrollments (student_id)
    WHERE status = 'active';

CREATE INDEX IF NOT EXISTS idx_class_enrollments_class_id
    ON class_enrollments (class_id)
    WHERE status = 'active';

COMMENT ON TABLE class_enrollments IS
    'Student-class enrollment junction table. Manages which students are
     enrolled in which classes. Supports both manual enrollment (admin/faculty)
     and auto-enrollment by department+semester matching.
     Status field tracks enrollment lifecycle: active → dropped/completed.';

GRANT SELECT, INSERT, UPDATE ON class_enrollments TO app_user;

-- =============================================================================
-- TABLE: system_config
-- =============================================================================
-- Key-value store for system-wide configuration settings.
-- All configurable thresholds, timeouts, and feature flags live here.
-- Updated by admin_service.py via the admin settings UI.
-- Cached in Redis by cache_service.py (TTL: 5 minutes).
-- =============================================================================

CREATE TABLE IF NOT EXISTS system_config (

    -- Using VARCHAR key as PK (natural key for config)
    key                 VARCHAR(100)    PRIMARY KEY,

    -- The configuration value (stored as text, cast by application as needed)
    value               TEXT            NOT NULL,

    -- Human-readable description of what this setting controls
    description         TEXT            NOT NULL,

    -- The data type of the value (for frontend form rendering)
    -- e.g., "integer", "float", "boolean", "string", "json"
    value_type          VARCHAR(20)     NOT NULL DEFAULT 'string',

    -- The category/group this setting belongs to (for admin UI grouping)
    -- e.g., "attendance", "notifications", "face_recognition", "sentiment", "system"
    category            VARCHAR(50)     NOT NULL DEFAULT 'system',

    -- Minimum allowed value (for numeric settings, NULL if not applicable)
    min_value           TEXT            NULL,

    -- Maximum allowed value (for numeric settings, NULL if not applicable)
    max_value           TEXT            NULL,

    -- Whether this setting requires a system restart to take effect
    requires_restart    BOOLEAN         NOT NULL DEFAULT FALSE,

    -- Whether this setting is editable via the admin UI
    -- FALSE = only editable via direct DB access (system-critical settings)
    is_editable         BOOLEAN         NOT NULL DEFAULT TRUE,

    -- Timestamp of last modification
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- Who last modified this setting (admin user_id)
    updated_by          UUID            NULL,

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    CONSTRAINT chk_system_config_key_format
        CHECK (key ~ '^[a-z][a-z0-9_\.]{1,98}[a-z0-9]$'),

    CONSTRAINT chk_system_config_value_type_valid
        CHECK (value_type IN ('integer', 'float', 'boolean', 'string', 'json', 'color', 'email')),

    CONSTRAINT chk_system_config_category_valid
        CHECK (category IN ('attendance', 'notifications', 'face_recognition',
                            'sentiment', 'system', 'email', 'security', 'analytics')),

    CONSTRAINT fk_system_config_updated_by
        FOREIGN KEY (updated_by)
        REFERENCES users(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE
);

GRANT SELECT, INSERT, UPDATE ON system_config TO app_user;

COMMENT ON TABLE system_config IS
    'System-wide configuration key-value store. All tunable thresholds and
     feature flags are stored here and managed via admin_service.py.
     Values are cached in Redis (TTL: 5 minutes) by cache_service.py.
     Audit log captures all changes via audit_log table.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at on system_config
-- =============================================================================

CREATE TRIGGER trg_system_config_set_updated_at
    BEFORE UPDATE ON system_config
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

-- =============================================================================
-- TABLE COMMENTS: departments
-- =============================================================================

COMMENT ON TABLE departments IS
    'Academic departments reference table. Top-level organizational unit.
     Every student, faculty member, and class belongs to a department.
     head_faculty_id links to the current HOD (Head of Department).
     HOD role gets elevated RBAC permissions for their department.
     Student/faculty counts are cached nightly by analytics_service.py.
     Related: faculty (head_faculty_id FK), students (dept VARCHAR col),
     classes (dept VARCHAR col). Full FK migration in Alembic v004.';

COMMENT ON COLUMN departments.code IS
    'Short uppercase code used in class codes, roll numbers, and exports.
     Format: 2-10 uppercase alphanumeric characters (regex: ^[A-Z0-9]{2,10}$).
     Examples: CSE, ECE, MECH, IT, CIVIL, EEE, MBA.';

COMMENT ON COLUMN departments.head_faculty_id IS
    'FK to faculty.id. The current HOD (Head of Department).
     DEFERRABLE constraint handles circular insert (dept + faculty in one txn).
     ON DELETE SET NULL: position becomes vacant when HOD faculty is removed.';

COMMENT ON COLUMN departments.min_attendance_pct IS
    'Department-specific attendance threshold. Overrides global default (75%).
     NULL = use global system setting from system_config.attendance.threshold.
     Set higher (e.g., 85%) for lab-intensive departments.';

-- =============================================================================
-- VERIFICATION
-- =============================================================================

DO $$
DECLARE
    departments_cols    INTEGER;
    departments_idx     INTEGER;
    enrollments_cols    INTEGER;
    config_cols         INTEGER;
BEGIN
    SELECT COUNT(*) INTO departments_cols
    FROM information_schema.columns
    WHERE table_name = 'departments' AND table_schema = 'public';

    SELECT COUNT(*) INTO departments_idx
    FROM pg_indexes
    WHERE tablename = 'departments' AND schemaname = 'public';

    SELECT COUNT(*) INTO enrollments_cols
    FROM information_schema.columns
    WHERE table_name = 'class_enrollments' AND table_schema = 'public';

    SELECT COUNT(*) INTO config_cols
    FROM information_schema.columns
    WHERE table_name = 'system_config' AND table_schema = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLES CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'departments:       % columns, % indexes', departments_cols, departments_idx;
    RAISE NOTICE 'class_enrollments: % columns', enrollments_cols;
    RAISE NOTICE 'system_config:     % columns', config_cols;
    RAISE NOTICE 'Next step: Run 14_seed_data.sql';
    RAISE NOTICE '========================================';
END
$$;