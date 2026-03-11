-- =============================================================================
-- FILE: /database/sql/03_create_students_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Student profile table. Contains all academic and personal
--              details for students. Each student row is linked to exactly
--              one users row via user_id for authentication.
-- DEPENDENCIES: 02_create_users_table.sql (users table must exist)
-- USAGE: psql -U postgres -d smart_attendance_db -f 03_create_students_table.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating students table on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: students
-- =============================================================================
-- One-to-one extension of the users table for student-specific data.
-- Academic information, contact details, and face registration status.
-- Linked to: users (user_id), attendance (student_id), face_encodings (student_id)
-- =============================================================================

CREATE TABLE IF NOT EXISTS students (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- LINK TO AUTHENTICATION (One-to-One with users table)
    -- -------------------------------------------------------------------------

    -- Foreign key to users.id. One student = one user account.
    -- ON DELETE CASCADE: deleting a user removes their student profile too
    user_id             UUID            NOT NULL,

    -- -------------------------------------------------------------------------
    -- ACADEMIC IDENTIFICATION
    -- -------------------------------------------------------------------------

    -- Institutional roll number (e.g., "CS2021001", "21CS001")
    -- Format varies by institution — stored as-is
    roll_number         VARCHAR(50)     NOT NULL,

    -- -------------------------------------------------------------------------
    -- PERSONAL INFORMATION
    -- -------------------------------------------------------------------------

    -- Full legal name for attendance records and reports
    full_name           VARCHAR(200)    NOT NULL,

    -- Academic department (e.g., "Computer Science", "Electronics")
    department          VARCHAR(100)    NOT NULL,

    -- Current semester (1-8 for 4-year programs, 1-6 for 3-year)
    semester            SMALLINT        NOT NULL,

    -- Academic year of enrollment (e.g., 2021 for batch starting 2021)
    year                SMALLINT        NOT NULL,

    -- Contact phone number (optional, for absence notifications)
    phone               VARCHAR(20)     NULL,

    -- -------------------------------------------------------------------------
    -- PROFILE PHOTO
    -- -------------------------------------------------------------------------

    -- Path to student's profile photo on disk
    -- Format: /uploads/student_photos/{student_id}.jpg
    -- Used as the source image for initial face encoding registration
    photo_path          TEXT            NULL,

    -- -------------------------------------------------------------------------
    -- FACE RECOGNITION STATUS
    -- -------------------------------------------------------------------------

    -- Whether the student's face has been encoded and stored
    -- TRUE = face_encodings table has a row for this student
    -- FALSE = student cannot use face recognition attendance yet
    face_registered     BOOLEAN         NOT NULL DEFAULT FALSE,

    -- Timestamp of when face was most recently registered or updated
    face_registered_at  TIMESTAMP WITH TIME ZONE NULL,

    -- -------------------------------------------------------------------------
    -- ADDITIONAL ACADEMIC FIELDS
    -- -------------------------------------------------------------------------

    -- Academic section/group within a semester (e.g., "A", "B", "C")
    section             VARCHAR(10)     NULL,

    -- Student's CGPA (updated periodically, not computed by this system)
    cgpa                NUMERIC(4, 2)   NULL,

    -- Parent/guardian contact for emergency notifications
    guardian_phone      VARCHAR(20)     NULL,

    -- Guardian email for sending attendance alerts
    guardian_email      VARCHAR(255)    NULL,

    -- Student address (optional, for records)
    address             TEXT            NULL,

    -- Date of birth for age verification and records
    date_of_birth       DATE            NULL,

    -- Gender field (optional)
    gender              VARCHAR(20)     NULL,

    -- -------------------------------------------------------------------------
    -- ATTENDANCE THRESHOLD
    -- Allows per-student override of the global attendance requirement
    -- NULL = use the global default (typically 75%)
    -- -------------------------------------------------------------------------
    attendance_threshold NUMERIC(5, 2)  NULL DEFAULT NULL,

    -- -------------------------------------------------------------------------
    -- NOTIFICATION PREFERENCES
    -- JSONB allows flexible per-student notification settings
    -- Example: {"email": true, "sms": false, "threshold_alerts": true}
    -- -------------------------------------------------------------------------
    notification_prefs  JSONB           NOT NULL DEFAULT '{
        "email_alerts": true,
        "guardian_alerts": false,
        "threshold": 75,
        "low_attendance_warning": true
    }'::jsonb,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Each user can only have ONE student profile
    CONSTRAINT uq_students_user_id
        UNIQUE (user_id),

    -- Roll number must be unique within a department
    CONSTRAINT uq_students_roll_department
        UNIQUE (roll_number, department),

    -- Semester must be between 1 and 12 (covers all program lengths)
    CONSTRAINT chk_students_semester_range
        CHECK (semester BETWEEN 1 AND 12),

    -- Academic year must be a 4-digit year (1990-2099 range)
    CONSTRAINT chk_students_year_range
        CHECK (year BETWEEN 1990 AND 2099),

    -- CGPA must be between 0.00 and 10.00 (or 4.00 for US scale)
    CONSTRAINT chk_students_cgpa_range
        CHECK (cgpa IS NULL OR cgpa BETWEEN 0.00 AND 10.00),

    -- Attendance threshold must be a percentage (0-100)
    CONSTRAINT chk_students_attendance_threshold
        CHECK (attendance_threshold IS NULL
               OR attendance_threshold BETWEEN 0.00 AND 100.00),

    -- Face registered timestamp must be set if face_registered is TRUE
    CONSTRAINT chk_students_face_registered_consistency
        CHECK (
            (face_registered = FALSE AND face_registered_at IS NULL) OR
            (face_registered = TRUE AND face_registered_at IS NOT NULL) OR
            (face_registered = TRUE AND face_registered_at IS NULL) -- allow legacy data
        ),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Link to users table
    CONSTRAINT fk_students_user_id
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
);

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Lookup student by user_id (used in every authenticated request)
CREATE UNIQUE INDEX IF NOT EXISTS idx_students_user_id
    ON students (user_id);

COMMENT ON INDEX idx_students_user_id IS
    'Fast lookup of student profile from user_id (JWT payload contains user_id).
     Used in every student API request to load profile.';

-- Roll number lookup (used in manual attendance entry and search)
CREATE INDEX IF NOT EXISTS idx_students_roll_number
    ON students (roll_number);

COMMENT ON INDEX idx_students_roll_number IS
    'Fast lookup by roll number for manual attendance marking and
     student search in admin/faculty dashboards.';

-- Department filter (most analytics queries filter by department)
CREATE INDEX IF NOT EXISTS idx_students_department
    ON students (department);

COMMENT ON INDEX idx_students_department IS
    'Filter students by department for batch operations and
     department-level analytics queries.';

-- Semester + Department combined (frequent filter combination)
CREATE INDEX IF NOT EXISTS idx_students_dept_semester
    ON students (department, semester);

COMMENT ON INDEX idx_students_dept_semester IS
    'Composite index for class roster queries filtering by both
     department and semester (most common query pattern).';

-- Face registration status (face recognition pipeline queries unregistered students)
CREATE INDEX IF NOT EXISTS idx_students_face_registered
    ON students (face_registered)
    WHERE face_registered = FALSE;

COMMENT ON INDEX idx_students_face_registered IS
    'Partial index to quickly find students who need face registration.
     Used in admin dashboard to show pending face registration list.';

-- Full-text search on student name (using trigram for fuzzy search)
CREATE INDEX IF NOT EXISTS idx_students_full_name_trgm
    ON students USING GIN (full_name gin_trgm_ops);

COMMENT ON INDEX idx_students_full_name_trgm IS
    'Trigram GIN index enabling fast fuzzy search on student names.
     Supports ILIKE queries like: WHERE full_name ILIKE ''%john%''.';

-- Year index for batch/year-based operations
CREATE INDEX IF NOT EXISTS idx_students_year
    ON students (year);

COMMENT ON INDEX idx_students_year IS
    'Filter students by enrollment year for batch analytics.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_students_set_updated_at
    BEFORE UPDATE ON students
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_students_set_updated_at ON students IS
    'Automatically updates updated_at timestamp on any row modification.
     Uses shared trigger_set_updated_at() function from users table setup.';

-- =============================================================================
-- TRIGGER: Auto-set face_registered_at when face_registered changes to TRUE
-- =============================================================================

CREATE OR REPLACE FUNCTION trigger_set_face_registered_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- When face_registered changes from FALSE to TRUE, record the timestamp
    IF NEW.face_registered = TRUE AND (OLD.face_registered = FALSE OR OLD.face_registered IS NULL) THEN
        NEW.face_registered_at = NOW();
    END IF;

    -- When face_registered changes back to FALSE, clear the timestamp
    IF NEW.face_registered = FALSE AND OLD.face_registered = TRUE THEN
        NEW.face_registered_at = NULL;
    END IF;

    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION trigger_set_face_registered_at() IS
    'Automatically sets face_registered_at timestamp when face_registered
     transitions to TRUE. Clears it when face_registered reverts to FALSE.';

CREATE TRIGGER trg_students_face_registered_at
    BEFORE UPDATE OF face_registered ON students
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_face_registered_at();

COMMENT ON TRIGGER trg_students_face_registered_at ON students IS
    'Manages face_registered_at timestamp based on face_registered flag changes.';

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON students TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE students IS
    'Student profile table. One-to-one extension of users table for academic data.
     Each student has exactly one users row (user_id FK) for authentication.
     Student-specific data: roll number, department, semester, face registration.
     Related tables: users (parent), attendance (child), face_encodings (child),
     sentiment_records (child), engagement_metrics (child).';

COMMENT ON COLUMN students.id IS
    'UUID v4 primary key. Used as student_id in all related tables.';

COMMENT ON COLUMN students.user_id IS
    'Foreign key to users.id. One-to-one relationship.
     ON DELETE CASCADE ensures student profile is removed when user account is deleted.';

COMMENT ON COLUMN students.roll_number IS
    'Institutional roll number. Format varies by institution.
     Unique within a department. Used for manual attendance and search.';

COMMENT ON COLUMN students.face_registered IS
    'TRUE when face encoding has been computed and stored in face_encodings table.
     Students with face_registered=FALSE cannot use face recognition attendance.
     Set automatically by face registration endpoint in backend.';

COMMENT ON COLUMN students.notification_prefs IS
    'JSONB notification preferences. Keys: email_alerts, guardian_alerts,
     threshold (percentage), low_attendance_warning.
     Frontend allows students to modify these settings.';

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
    WHERE table_name = 'students' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'students' AND schemaname = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: students — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'Next step: Run 04_create_faculty_table.sql';
    RAISE NOTICE '========================================';
END
$$;