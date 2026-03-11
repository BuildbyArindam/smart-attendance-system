-- =============================================================================
-- FILE: /database/sql/06_create_attendance_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Core attendance records table. Every attendance marking event
--              (automatic via face recognition or manual by faculty) creates
--              one row here. This is the highest-volume table in the system.
--              Expected write volume: ~1000-5000 records per day for 500 students.
-- DEPENDENCIES: 03_create_students_table.sql, 05_create_classes_table.sql
-- USAGE: psql -U postgres -d smart_attendance_db -f 06_create_attendance_table.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating attendance table on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: attendance
-- =============================================================================
-- Each row = one student's attendance record for one specific class session.
-- A class session is defined by (class_id, session_date).
-- The UNIQUE constraint on (student_id, class_id, session_date) ensures
-- a student cannot be marked twice for the same class on the same day.
-- =============================================================================

CREATE TABLE IF NOT EXISTS attendance (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- CORE RELATIONSHIPS
    -- -------------------------------------------------------------------------

    -- Which student this record belongs to
    student_id          UUID            NOT NULL,

    -- Which class this attendance is for
    class_id            UUID            NOT NULL,

    -- -------------------------------------------------------------------------
    -- SESSION IDENTIFICATION
    -- -------------------------------------------------------------------------

    -- The actual calendar date of the class session
    -- Separate from marked_at to handle timezone differences and late marking
    session_date        DATE            NOT NULL DEFAULT CURRENT_DATE,

    -- -------------------------------------------------------------------------
    -- ATTENDANCE DETAILS
    -- -------------------------------------------------------------------------

    -- Full timestamp when the attendance was marked (with timezone)
    -- For face recognition: timestamp when face was detected and confirmed
    -- For manual: timestamp when faculty submitted the attendance form
    marked_at           TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- Attendance outcome
    status              attendance_status NOT NULL DEFAULT 'present',

    -- -------------------------------------------------------------------------
    -- FACE RECOGNITION METADATA
    -- -------------------------------------------------------------------------

    -- Confidence score from face recognition pipeline (0.0 to 1.0)
    -- NULL for manually marked attendance
    -- >= 0.85: high confidence (auto-approved)
    -- 0.70-0.84: medium confidence (flagged for review)
    -- < 0.70: low confidence (rejected, not marked)
    confidence_score    NUMERIC(5, 4)   NULL,

    -- Which algorithm/method was used to detect and match the face
    -- e.g., "deepface_arcface", "face_recognition_dlib", "mediapipe"
    -- NULL for manually marked attendance
    recognition_model   VARCHAR(50)     NULL,

    -- -------------------------------------------------------------------------
    -- MARKING METHOD & AUDIT
    -- -------------------------------------------------------------------------

    -- How was this attendance record created?
    method              marking_method  NOT NULL DEFAULT 'face_recognition',

    -- Who created/approved this record?
    -- For face_recognition: NULL (automated)
    -- For manual: faculty's user_id who marked it
    -- For corrections: admin's user_id who overrode it
    marked_by           UUID            NULL,

    -- -------------------------------------------------------------------------
    -- TIMING ANALYSIS
    -- -------------------------------------------------------------------------

    -- Number of minutes after class start_time that student arrived
    -- Negative values mean student arrived early
    -- NULL for manually marked absence or if time data unavailable
    arrival_minutes_late SMALLINT       NULL,

    -- -------------------------------------------------------------------------
    -- LOCATION VERIFICATION (future feature)
    -- -------------------------------------------------------------------------

    -- GPS coordinates when attendance was marked (optional)
    -- Used to verify student was physically present in the building
    location_lat        NUMERIC(10, 7)  NULL,
    location_lng        NUMERIC(10, 7)  NULL,

    -- -------------------------------------------------------------------------
    -- OVERRIDE / CORRECTION AUDIT
    -- -------------------------------------------------------------------------

    -- Was this record manually overridden after initial marking?
    is_overridden       BOOLEAN         NOT NULL DEFAULT FALSE,

    -- Original status before any override
    -- NULL if record was never overridden
    original_status     attendance_status NULL,

    -- Reason for override (required when is_overridden = TRUE)
    -- e.g., "Student submitted medical certificate", "System error"
    override_reason     TEXT            NULL,

    -- Who made the override and when
    overridden_by       UUID            NULL,
    overridden_at       TIMESTAMP WITH TIME ZONE NULL,

    -- -------------------------------------------------------------------------
    -- DEVICE / SOURCE METADATA
    -- -------------------------------------------------------------------------

    -- IP address from which attendance was marked (for audit)
    ip_address          INET            NULL,

    -- Device or camera identifier used (e.g., "webcam-room-A201", "mobile-app")
    device_id           VARCHAR(100)    NULL,

    -- -------------------------------------------------------------------------
    -- PHOTO CAPTURE (for audit/dispute resolution)
    -- -------------------------------------------------------------------------

    -- Path to the captured frame used for face recognition
    -- Stored for 30 days then auto-deleted by cleanup job
    -- Format: /uploads/attendance_captures/{session_date}/{student_id}_{timestamp}.jpg
    capture_photo_path  TEXT            NULL,

    -- -------------------------------------------------------------------------
    -- NOTES
    -- -------------------------------------------------------------------------

    -- Free-text notes (e.g., "Student entered 15 min late due to transport issue")
    notes               TEXT            NULL,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- A student can only have ONE attendance record per class per session date
    -- This is the most important uniqueness constraint in the system
    CONSTRAINT uq_attendance_student_class_session
        UNIQUE (student_id, class_id, session_date),

    -- Confidence score must be between 0 and 1 (or NULL)
    CONSTRAINT chk_attendance_confidence_range
        CHECK (confidence_score IS NULL OR confidence_score BETWEEN 0.0 AND 1.0),

    -- If overridden, must have reason and overrider
    CONSTRAINT chk_attendance_override_consistency
        CHECK (
            (is_overridden = FALSE) OR
            (is_overridden = TRUE AND override_reason IS NOT NULL AND overridden_by IS NOT NULL)
        ),

    -- Original status only set when overridden
    CONSTRAINT chk_attendance_original_status_only_on_override
        CHECK (
            (is_overridden = FALSE AND original_status IS NULL) OR
            (is_overridden = TRUE)
        ),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------

    CONSTRAINT fk_attendance_student_id
        FOREIGN KEY (student_id)
        REFERENCES students(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_attendance_class_id
        FOREIGN KEY (class_id)
        REFERENCES classes(id)
        ON DELETE RESTRICT     -- Prevent deleting classes with attendance history
        ON UPDATE CASCADE,

    CONSTRAINT fk_attendance_marked_by
        FOREIGN KEY (marked_by)
        REFERENCES users(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE,

    CONSTRAINT fk_attendance_overridden_by
        FOREIGN KEY (overridden_by)
        REFERENCES users(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE
);

-- =============================================================================
-- TABLE PARTITIONING COMMENT
-- =============================================================================
-- NOTE: For production with >100K records/month, consider partitioning by
-- session_date (monthly partitions). Example:
-- CREATE TABLE attendance_2024_01 PARTITION OF attendance
--     FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');
-- PostgreSQL 15 supports declarative partitioning natively.
-- Implement via Alembic migration v002 after initial load testing.
-- =============================================================================

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Most common query: all attendance for a specific student
CREATE INDEX IF NOT EXISTS idx_attendance_student_id
    ON attendance (student_id, session_date DESC);

COMMENT ON INDEX idx_attendance_student_id IS
    'Primary access pattern: fetch all attendance records for a student,
     ordered by most recent date. Used in student profile and percentage calc.';

-- Faculty view: all attendance for a specific class
CREATE INDEX IF NOT EXISTS idx_attendance_class_id
    ON attendance (class_id, session_date DESC);

COMMENT ON INDEX idx_attendance_class_id IS
    'Fetch all attendance records for a class, ordered by date.
     Used in faculty dashboard class view and attendance reports.';

-- Date-based queries (daily/weekly reports)
CREATE INDEX IF NOT EXISTS idx_attendance_session_date
    ON attendance (session_date DESC);

COMMENT ON INDEX idx_attendance_session_date IS
    'Date-range queries for daily/weekly attendance reports.
     Most frequent admin analytics query.';

-- Status filter (absentee reports, late reports)
CREATE INDEX IF NOT EXISTS idx_attendance_status
    ON attendance (status, session_date DESC);

COMMENT ON INDEX idx_attendance_status IS
    'Filter by attendance status for absentee tracking and
     low-attendance alerts. Ordered by date for time-series reports.';

-- Method filter (audit: how much is face recognition vs manual)
CREATE INDEX IF NOT EXISTS idx_attendance_method
    ON attendance (method, session_date DESC);

COMMENT ON INDEX idx_attendance_method IS
    'Filter by marking method for accuracy analytics and
     face recognition vs manual comparison reports.';

-- Compound index for the most common analytics query:
-- "All records for students in department X in date range Y"
-- This requires a join to students table, but the index helps the attendance side
CREATE INDEX IF NOT EXISTS idx_attendance_class_date_status
    ON attendance (class_id, session_date, status);

COMMENT ON INDEX idx_attendance_class_date_status IS
    'Compound index for analytics queries joining class + date + status.
     Supports: "How many students were present in CS301 this month?"';

-- Override records (admin audit queries)
CREATE INDEX IF NOT EXISTS idx_attendance_overridden
    ON attendance (is_overridden, overridden_at DESC)
    WHERE is_overridden = TRUE;

COMMENT ON INDEX idx_attendance_overridden IS
    'Partial index on overridden records for audit trail queries.';

-- Low confidence records (face recognition review queue)
CREATE INDEX IF NOT EXISTS idx_attendance_low_confidence
    ON attendance (confidence_score, session_date DESC)
    WHERE method = 'face_recognition' AND confidence_score < 0.85;

COMMENT ON INDEX idx_attendance_low_confidence IS
    'Partial index for low-confidence face recognition records that
     require manual review by faculty.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_attendance_set_updated_at
    BEFORE UPDATE ON attendance
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_attendance_set_updated_at ON attendance IS
    'Automatically updates updated_at on any row modification.';

-- =============================================================================
-- TRIGGER: Update classes.total_classes_held on new attendance session
-- =============================================================================

CREATE OR REPLACE FUNCTION trigger_update_total_classes_held()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    existing_session_count INTEGER;
BEGIN
    -- Check if this is the FIRST attendance record for this class+date combination
    -- (i.e., the first student marked for a new session)
    SELECT COUNT(*) INTO existing_session_count
    FROM attendance
    WHERE class_id = NEW.class_id
      AND session_date = NEW.session_date
      AND id != NEW.id;  -- Exclude the row just inserted

    -- Only increment if this is the first record for this session
    IF existing_session_count = 0 THEN
        UPDATE classes
        SET total_classes_held = total_classes_held + 1,
            updated_at = NOW()
        WHERE id = NEW.class_id;
    END IF;

    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION trigger_update_total_classes_held() IS
    'Increments classes.total_classes_held when the first attendance record
     is inserted for a new class session (class_id + session_date).
     Called by trg_attendance_update_class_count trigger.';

CREATE TRIGGER trg_attendance_update_class_count
    AFTER INSERT ON attendance
    FOR EACH ROW
    EXECUTE FUNCTION trigger_update_total_classes_held();

COMMENT ON TRIGGER trg_attendance_update_class_count ON attendance IS
    'Updates total_classes_held in classes table when a new session is started.';

-- =============================================================================
-- VIEW: Attendance summary per student per class
-- =============================================================================
-- Useful for calculating attendance percentage without repeated aggregation
-- Used by analytics_service.py and the student dashboard API

CREATE OR REPLACE VIEW v_attendance_summary AS
SELECT
    a.student_id,
    a.class_id,
    c.subject_name,
    c.subject_code,
    c.department,
    c.semester,
    c.faculty_id,
    COUNT(*) FILTER (WHERE a.status IN ('present', 'late'))   AS attended_count,
    COUNT(*) FILTER (WHERE a.status = 'present')               AS present_count,
    COUNT(*) FILTER (WHERE a.status = 'late')                  AS late_count,
    COUNT(*) FILTER (WHERE a.status = 'absent')                AS absent_count,
    COUNT(*) FILTER (WHERE a.status = 'excused')               AS excused_count,
    c.total_classes_held                                        AS total_sessions,
    CASE
        WHEN c.total_classes_held = 0 THEN 0.00
        ELSE ROUND(
            (COUNT(*) FILTER (WHERE a.status IN ('present', 'late'))::NUMERIC
             / NULLIF(c.total_classes_held, 0)) * 100,
            2
        )
    END                                                         AS attendance_percentage,
    MAX(a.session_date)                                         AS last_attended_date,
    MIN(a.session_date)                                         AS first_attended_date
FROM
    attendance a
    INNER JOIN classes c ON c.id = a.class_id
GROUP BY
    a.student_id,
    a.class_id,
    c.subject_name,
    c.subject_code,
    c.department,
    c.semester,
    c.faculty_id,
    c.total_classes_held;

COMMENT ON VIEW v_attendance_summary IS
    'Pre-aggregated attendance summary per student per class.
     Returns attended/absent/late counts and attendance percentage.
     Used by student dashboard and faculty reports without manual aggregation.';

GRANT SELECT ON v_attendance_summary TO app_user;

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON attendance TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE attendance IS
    'Core attendance records. One row per student per class session.
     Highest-volume table: ~1000-5000 rows/day for 500 students.
     UNIQUE constraint on (student_id, class_id, session_date) prevents duplicates.
     Supports both face_recognition (automated) and manual marking methods.
     Full audit trail via marked_by, overridden_by, override_reason fields.
     Related: students (parent), classes (parent), users (marked_by FK).';

COMMENT ON COLUMN attendance.session_date IS
    'The calendar date of the class session. Separate from marked_at to handle
     timezone differences and retrospective manual marking.';

COMMENT ON COLUMN attendance.confidence_score IS
    'Face recognition confidence (0.0–1.0). Thresholds:
     >=0.85 auto-approved, 0.70-0.84 flagged for review, <0.70 rejected.
     NULL for manually marked records.';

COMMENT ON COLUMN attendance.is_overridden IS
    'TRUE when faculty/admin manually corrected an automated record.
     Requires override_reason and overridden_by fields to be set.
     Original status preserved in original_status column.';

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
    WHERE table_name = 'attendance' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'attendance' AND schemaname = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: attendance — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'View v_attendance_summary: CREATED';
    RAISE NOTICE 'Next step: Run 07_create_face_encodings.sql';
    RAISE NOTICE '========================================';
END
$$;