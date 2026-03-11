-- =============================================================================
-- FILE: /database/sql/04_create_faculty_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Faculty profile table. Contains professional details for
--              teaching staff. Linked one-to-one with users table.
--              Faculty teach classes and can manually mark attendance.
-- DEPENDENCIES: 02_create_users_table.sql (users table must exist)
-- USAGE: psql -U postgres -d smart_attendance_db -f 04_create_faculty_table.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating faculty table on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: faculty
-- =============================================================================
-- One-to-one extension of the users table for faculty-specific data.
-- Faculty members are linked to classes they teach via classes.faculty_id.
-- The subjects field (JSONB array) stores a quick reference to assigned subjects
-- without requiring a join to the classes table.
-- =============================================================================

CREATE TABLE IF NOT EXISTS faculty (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- LINK TO AUTHENTICATION (One-to-One with users table)
    -- -------------------------------------------------------------------------

    -- Foreign key to users.id. One faculty member = one user account.
    user_id             UUID            NOT NULL,

    -- -------------------------------------------------------------------------
    -- PROFESSIONAL IDENTIFICATION
    -- -------------------------------------------------------------------------

    -- Institutional employee ID (e.g., "FAC001", "EMP2021045")
    employee_id         VARCHAR(50)     NOT NULL,

    -- -------------------------------------------------------------------------
    -- PERSONAL & PROFESSIONAL INFORMATION
    -- -------------------------------------------------------------------------

    -- Full legal name for reports and official documents
    full_name           VARCHAR(200)    NOT NULL,

    -- Academic department (e.g., "Computer Science", "Mathematics")
    department          VARCHAR(100)    NOT NULL,

    -- Academic designation / rank
    -- e.g., "Assistant Professor", "Associate Professor", "Professor", "HOD"
    designation         VARCHAR(100)    NOT NULL,

    -- -------------------------------------------------------------------------
    -- SUBJECTS / COURSES TAUGHT
    -- JSONB array stores a denormalized quick-reference list of subjects.
    -- Each entry includes: subject_code, subject_name, semester, department
    -- This avoids a JOIN to classes table for simple display purposes.
    -- Example:
    -- [
    --   {"code": "CS301", "name": "Data Structures", "semester": 3, "dept": "CS"},
    --   {"code": "CS401", "name": "Algorithms", "semester": 4, "dept": "CS"}
    -- ]
    -- Updated automatically when classes are assigned or removed
    -- -------------------------------------------------------------------------
    subjects            JSONB           NOT NULL DEFAULT '[]'::jsonb,

    -- -------------------------------------------------------------------------
    -- CONTACT INFORMATION
    -- -------------------------------------------------------------------------

    -- Office phone number
    phone               VARCHAR(20)     NULL,

    -- Office location (building and room)
    -- e.g., "A-Block, Room 201"
    office_location     VARCHAR(100)    NULL,

    -- Faculty website or profile URL (optional)
    profile_url         TEXT            NULL,

    -- -------------------------------------------------------------------------
    -- ACADEMIC CREDENTIALS
    -- -------------------------------------------------------------------------

    -- Highest academic qualification
    -- e.g., "Ph.D. Computer Science", "M.Tech. VLSI Design"
    qualification       VARCHAR(200)    NULL,

    -- Areas of research/specialization (JSONB array of strings)
    -- e.g., ["Machine Learning", "Computer Vision", "NLP"]
    specializations     JSONB           NOT NULL DEFAULT '[]'::jsonb,

    -- Years of teaching experience
    experience_years    SMALLINT        NULL,

    -- Date faculty member joined the institution
    joining_date        DATE            NULL,

    -- -------------------------------------------------------------------------
    -- AVAILABILITY & SCHEDULING
    -- -------------------------------------------------------------------------

    -- Maximum weekly teaching hours allowed
    max_weekly_hours    SMALLINT        NOT NULL DEFAULT 20,

    -- Whether this faculty member can also mark attendance for other departments
    -- (HOD or senior faculty may have cross-departmental access)
    can_cross_dept      BOOLEAN         NOT NULL DEFAULT FALSE,

    -- -------------------------------------------------------------------------
    -- NOTIFICATION PREFERENCES (JSONB for flexibility)
    -- Example: {"email_low_attendance": true, "email_negative_sentiment": true}
    -- -------------------------------------------------------------------------
    notification_prefs  JSONB           NOT NULL DEFAULT '{
        "email_low_attendance_alerts": true,
        "email_negative_sentiment_alerts": true,
        "daily_attendance_summary": false,
        "weekly_report": true
    }'::jsonb,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Each user can only have ONE faculty profile
    CONSTRAINT uq_faculty_user_id
        UNIQUE (user_id),

    -- Employee ID must be unique (institution-wide)
    CONSTRAINT uq_faculty_employee_id
        UNIQUE (employee_id),

    -- Experience years must be non-negative
    CONSTRAINT chk_faculty_experience_non_negative
        CHECK (experience_years IS NULL OR experience_years >= 0),

    -- Max weekly hours must be reasonable
    CONSTRAINT chk_faculty_max_hours
        CHECK (max_weekly_hours BETWEEN 1 AND 60),

    -- Subjects must be a JSON array
    CONSTRAINT chk_faculty_subjects_is_array
        CHECK (jsonb_typeof(subjects) = 'array'),

    -- Specializations must be a JSON array
    CONSTRAINT chk_faculty_specializations_is_array
        CHECK (jsonb_typeof(specializations) = 'array'),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------
    CONSTRAINT fk_faculty_user_id
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
);

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Lookup faculty by user_id (every authenticated faculty request)
CREATE UNIQUE INDEX IF NOT EXISTS idx_faculty_user_id
    ON faculty (user_id);

COMMENT ON INDEX idx_faculty_user_id IS
    'Fast lookup of faculty profile from user_id in JWT payload.
     Used in every faculty-authenticated API request.';

-- Employee ID lookup (admin user management)
CREATE UNIQUE INDEX IF NOT EXISTS idx_faculty_employee_id
    ON faculty (employee_id);

COMMENT ON INDEX idx_faculty_employee_id IS
    'Unique index on employee_id for fast admin lookups and
     HR system integration queries.';

-- Department filter (department-level reports and assignments)
CREATE INDEX IF NOT EXISTS idx_faculty_department
    ON faculty (department);

COMMENT ON INDEX idx_faculty_department IS
    'Filter faculty by department for admin management and
     department-level analytics.';

-- Full-text search on faculty name
CREATE INDEX IF NOT EXISTS idx_faculty_full_name_trgm
    ON faculty USING GIN (full_name gin_trgm_ops);

COMMENT ON INDEX idx_faculty_full_name_trgm IS
    'Trigram index for fuzzy name search in admin faculty management UI.';

-- GIN index on subjects JSONB for subject-based queries
CREATE INDEX IF NOT EXISTS idx_faculty_subjects_gin
    ON faculty USING GIN (subjects);

COMMENT ON INDEX idx_faculty_subjects_gin IS
    'GIN index on subjects JSONB array. Enables fast queries like:
     WHERE subjects @> ''[{"code": "CS301"}]''.';

-- Designation index (filter by rank)
CREATE INDEX IF NOT EXISTS idx_faculty_designation
    ON faculty (designation);

COMMENT ON INDEX idx_faculty_designation IS
    'Filter faculty by designation/rank for role-based reports.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_faculty_set_updated_at
    BEFORE UPDATE ON faculty
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_faculty_set_updated_at ON faculty IS
    'Automatically updates updated_at on any row modification.';

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON faculty TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE faculty IS
    'Faculty profile table. One-to-one extension of users for teaching staff.
     Each faculty member has one users row (user_id FK) for login.
     The subjects JSONB column stores a denormalized list of taught subjects
     for quick display without joining classes table.
     Related tables: users (parent), classes (child via faculty_id).';

COMMENT ON COLUMN faculty.id IS
    'UUID v4 primary key. Used as faculty_id in classes and sentiment_records.';

COMMENT ON COLUMN faculty.user_id IS
    'FK to users.id. One-to-one. CASCADE DELETE removes profile with account.';

COMMENT ON COLUMN faculty.employee_id IS
    'Unique institutional employee identifier. Assigned by HR/admin.';

COMMENT ON COLUMN faculty.subjects IS
    'JSONB array of subjects taught. Denormalized from classes table for
     performance. Each entry: {code, name, semester, department, class_id}.
     Updated by class_service.py when classes are assigned or removed.';

COMMENT ON COLUMN faculty.specializations IS
    'JSONB array of research/teaching specialization strings.
     Used for faculty profiles and internal search.';

COMMENT ON COLUMN faculty.can_cross_dept IS
    'When TRUE, faculty can view and mark attendance for classes
     outside their department. Used for HOD and senior faculty roles.';

-- =============================================================================
-- VERIFICATION
-- =============================================================================

DO $$
DECLARE
    col_count INTEGER;
    idx_count INTEGER;
BEGIN
    SELECT COUNT(*) INTO col_count
    FROM information_schema.columns
    WHERE table_name = 'faculty' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'faculty' AND schemaname = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: faculty — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'Next step: Run 05_create_classes_table.sql';
    RAISE NOTICE '========================================';
END
$$;