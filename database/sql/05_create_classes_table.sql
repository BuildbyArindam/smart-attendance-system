-- =============================================================================
-- FILE: /database/sql/05_create_classes_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Classes / course schedule table. Represents a recurring class
--              slot (e.g., "CS301 Mon 10:00-11:00 Room A201"). Each row is
--              a unique subject-time-room combination for a faculty member.
--              Attendance records reference class_id to identify which class
--              a student attended.
-- DEPENDENCIES: 04_create_faculty_table.sql (faculty table must exist)
-- USAGE: psql -U postgres -d smart_attendance_db -f 05_create_classes_table.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating classes table on database: %', current_database();
END $$;

-- =============================================================================
-- ENUM TYPE: day_of_week
-- =============================================================================

CREATE TYPE day_of_week AS ENUM (
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday'
);

COMMENT ON TYPE day_of_week IS
    'Days of the week for class scheduling. Saturday/Sunday included
     for institutions with weekend classes.';

-- =============================================================================
-- ENUM TYPE: class_status
-- =============================================================================

CREATE TYPE class_status AS ENUM (
    'active',       -- Class is currently running this semester
    'cancelled',    -- Class has been permanently cancelled
    'suspended',    -- Temporarily suspended (e.g., exam period)
    'completed'     -- Semester ended, class is archived
);

COMMENT ON TYPE class_status IS
    'Lifecycle status of a class. Only active classes appear on
     attendance dashboards. Completed classes are kept for history.';

-- =============================================================================
-- TABLE: classes
-- =============================================================================
-- Represents a recurring weekly class session.
-- A "class" is a specific subject taught by a specific faculty member
-- at a specific time/day/room combination.
-- Student enrollment is handled by class_enrollments table (optional),
-- or students are auto-enrolled by department + semester match.
-- =============================================================================

CREATE TABLE IF NOT EXISTS classes (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- SUBJECT INFORMATION
    -- -------------------------------------------------------------------------

    -- Full subject/course name (e.g., "Data Structures and Algorithms")
    subject_name        VARCHAR(200)    NOT NULL,

    -- Short subject code (e.g., "CS301", "MAT202")
    -- Used in reports, exports, and displays
    subject_code        VARCHAR(20)     NOT NULL,

    -- -------------------------------------------------------------------------
    -- FACULTY ASSIGNMENT
    -- -------------------------------------------------------------------------

    -- Which faculty member teaches this class
    faculty_id          UUID            NOT NULL,

    -- -------------------------------------------------------------------------
    -- CLASS CONTEXT
    -- -------------------------------------------------------------------------

    -- Department this class belongs to
    department          VARCHAR(100)    NOT NULL,

    -- Semester in which this class is taught (1-12)
    semester            SMALLINT        NOT NULL,

    -- Academic year (e.g., 2024 for academic year 2024-2025)
    academic_year       SMALLINT        NOT NULL,

    -- Student section (e.g., "A", "B") — NULL means all sections
    section             VARCHAR(10)     NULL,

    -- -------------------------------------------------------------------------
    -- SCHEDULING
    -- -------------------------------------------------------------------------

    -- Day of the week this class recurs
    day_of_week         day_of_week     NOT NULL,

    -- Class start time (timezone-naive, interpreted as institution local time)
    start_time          TIME            NOT NULL,

    -- Class end time
    end_time            TIME            NOT NULL,

    -- Physical room or virtual meeting link
    -- e.g., "A-201", "Lab-3", "https://meet.google.com/xyz"
    room_number         VARCHAR(100)    NOT NULL,

    -- -------------------------------------------------------------------------
    -- ATTENDANCE CONFIGURATION (per-class overrides)
    -- -------------------------------------------------------------------------

    -- Minutes after start_time within which arrival is still "on time"
    -- Students arriving within this window are marked PRESENT, not LATE
    -- NULL = use global default (10 minutes)
    grace_period_minutes SMALLINT       NULL DEFAULT 10,

    -- Minimum attendance percentage required for this class specifically
    -- NULL = use global default (75%)
    min_attendance_pct  NUMERIC(5, 2)   NULL DEFAULT NULL,

    -- -------------------------------------------------------------------------
    -- CLASS STATUS & LIFECYCLE
    -- -------------------------------------------------------------------------
    status              class_status    NOT NULL DEFAULT 'active',

    -- Date range when this class is active in the academic calendar
    -- NULL start_date = begins immediately
    start_date          DATE            NULL,
    end_date            DATE            NULL,

    -- Total number of classes conducted (updated by attendance service)
    -- Cached count to avoid expensive COUNT(*) on attendance table
    total_classes_held  INTEGER         NOT NULL DEFAULT 0,

    -- -------------------------------------------------------------------------
    -- METADATA
    -- -------------------------------------------------------------------------

    -- Optional description or syllabus notes
    description         TEXT            NULL,

    -- Credit hours for this subject (for weighted attendance if needed)
    credit_hours        SMALLINT        NOT NULL DEFAULT 3,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- End time must be after start time
    CONSTRAINT chk_classes_time_order
        CHECK (end_time > start_time),

    -- Class duration must be at least 30 minutes and at most 4 hours
    CONSTRAINT chk_classes_duration
        CHECK (
            (end_time - start_time) >= INTERVAL '30 minutes' AND
            (end_time - start_time) <= INTERVAL '4 hours'
        ),

    -- Semester must be between 1 and 12
    CONSTRAINT chk_classes_semester_range
        CHECK (semester BETWEEN 1 AND 12),

    -- Academic year must be a valid 4-digit year
    CONSTRAINT chk_classes_academic_year
        CHECK (academic_year BETWEEN 2000 AND 2099),

    -- Grace period must be reasonable (0-30 minutes)
    CONSTRAINT chk_classes_grace_period
        CHECK (grace_period_minutes IS NULL OR grace_period_minutes BETWEEN 0 AND 30),

    -- Minimum attendance percentage must be 0-100
    CONSTRAINT chk_classes_min_attendance
        CHECK (min_attendance_pct IS NULL OR min_attendance_pct BETWEEN 0.00 AND 100.00),

    -- Total classes held must be non-negative
    CONSTRAINT chk_classes_total_held_non_negative
        CHECK (total_classes_held >= 0),

    -- Credit hours must be between 1 and 6
    CONSTRAINT chk_classes_credit_hours
        CHECK (credit_hours BETWEEN 1 AND 6),

    -- Unique: same subject code for same faculty in same semester/year/section
    -- (prevents duplicate class entries)
    CONSTRAINT uq_classes_subject_faculty_semester
        UNIQUE (subject_code, faculty_id, semester, academic_year, section, day_of_week, start_time),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------
    CONSTRAINT fk_classes_faculty_id
        FOREIGN KEY (faculty_id)
        REFERENCES faculty(id)
        ON DELETE RESTRICT     -- Cannot delete faculty who has classes
        ON UPDATE CASCADE
);

-- =============================================================================
-- EXCLUSION CONSTRAINT: Prevent room double-booking
-- Two classes cannot occupy the same room at the same day/time
-- Requires btree_gist extension (installed in 01_create_database.sql)
-- =============================================================================

ALTER TABLE classes
    ADD CONSTRAINT excl_classes_no_room_overlap
    EXCLUDE USING GIST (
        room_number WITH =,
        day_of_week WITH =,
        tsrange(
            NOW()::date + start_time,
            NOW()::date + end_time
        ) WITH &&
    )
    WHERE (status = 'active');

COMMENT ON CONSTRAINT excl_classes_no_room_overlap ON classes IS
    'Prevents two active classes from booking the same room at the same
     time on the same day. Uses GiST exclusion constraint with btree_gist.';

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Lookup classes by faculty (faculty dashboard: "my classes")
CREATE INDEX IF NOT EXISTS idx_classes_faculty_id
    ON classes (faculty_id)
    WHERE status = 'active';

COMMENT ON INDEX idx_classes_faculty_id IS
    'Fast lookup of active classes for a specific faculty member.
     Used in faculty dashboard and class list API.';

-- Filter by department + semester (student class list)
CREATE INDEX IF NOT EXISTS idx_classes_dept_semester
    ON classes (department, semester)
    WHERE status = 'active';

COMMENT ON INDEX idx_classes_dept_semester IS
    'Filter active classes by department and semester for student enrollment
     and class roster generation.';

-- Subject code lookup (attendance marking by class code)
CREATE INDEX IF NOT EXISTS idx_classes_subject_code
    ON classes (subject_code);

COMMENT ON INDEX idx_classes_subject_code IS
    'Fast lookup by subject code for attendance marking and exports.';

-- Day-of-week schedule queries (timetable view)
CREATE INDEX IF NOT EXISTS idx_classes_day_of_week
    ON classes (day_of_week, start_time)
    WHERE status = 'active';

COMMENT ON INDEX idx_classes_day_of_week IS
    'Schedule queries filtered by day of week. Used for daily timetable
     display and triggering end-of-day attendance reports.';

-- Room number lookup (room conflict detection)
CREATE INDEX IF NOT EXISTS idx_classes_room_number
    ON classes (room_number, day_of_week)
    WHERE status = 'active';

COMMENT ON INDEX idx_classes_room_number IS
    'Room-based queries for timetable conflict detection and facility management.';

-- Status filter (most queries only care about active classes)
CREATE INDEX IF NOT EXISTS idx_classes_status
    ON classes (status);

COMMENT ON INDEX idx_classes_status IS
    'Filter by class lifecycle status. Most queries use WHERE status=''active''.';

-- Academic year filter for semester transitions
CREATE INDEX IF NOT EXISTS idx_classes_academic_year
    ON classes (academic_year, semester);

COMMENT ON INDEX idx_classes_academic_year IS
    'Filter by academic year and semester for end-of-year archiving
     and historical report generation.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_classes_set_updated_at
    BEFORE UPDATE ON classes
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_classes_set_updated_at ON classes IS
    'Automatically updates updated_at on any row modification.';

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON classes TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE classes IS
    'Class schedule table. Each row represents a recurring weekly class session.
     A class is defined by: subject + faculty + department + semester + day + time + room.
     Attendance records reference class_id to identify the specific class session.
     Related tables: faculty (parent via faculty_id), attendance (child),
     sentiment_records (child), engagement_metrics (child).';

COMMENT ON COLUMN classes.id IS
    'UUID v4 primary key. Referenced as class_id in attendance and sentiment tables.';

COMMENT ON COLUMN classes.faculty_id IS
    'FK to faculty.id. RESTRICT prevents deleting faculty with assigned classes.
     Must reassign or delete classes before deleting faculty profile.';

COMMENT ON COLUMN classes.subject_code IS
    'Short institutional subject code (e.g., CS301). Used in reports and exports.
     Not globally unique — same code can exist for different academic years.';

COMMENT ON COLUMN classes.grace_period_minutes IS
    'Minutes after start_time that a student can arrive and still be marked PRESENT.
     After this period, late arrivals are marked LATE. Default: 10 minutes.
     NULL means use the global system setting from config.';

COMMENT ON COLUMN classes.total_classes_held IS
    'Cached count of attendance sessions recorded for this class.
     Updated by attendance_service.py on each mark_attendance call.
     Used to calculate attendance percentage without expensive COUNT(*).';

COMMENT ON COLUMN classes.status IS
    'Class lifecycle status. Only ''active'' classes appear in dashboards.
     Use ''suspended'' for exam periods, ''completed'' at semester end.';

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
    WHERE table_name = 'classes' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'classes' AND schemaname = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: classes — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'Next step: Run 06_create_attendance_table.sql';
    RAISE NOTICE '========================================';
END
$$;