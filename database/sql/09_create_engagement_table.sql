-- =============================================================================
-- FILE: /database/sql/09_create_engagement_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure) + Member 3 (Sentiment Analysis)
-- DESCRIPTION: Student engagement metrics table. Stores per-session engagement
--              analysis combining facial emotion data (FER), body language
--              (MediaPipe pose), attention estimation, and alert flags.
--              One row per student per class session. Aggregated from
--              real-time sentiment_records captured during a class.
--              Used for "is this student engaged in today's lecture?" analytics.
-- DEPENDENCIES:
--   - 03_create_students_table.sql
--   - 05_create_classes_table.sql
-- USAGE: psql -U postgres -d smart_attendance_db -f 09_create_engagement_table.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating engagement_metrics table on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: engagement_metrics
-- =============================================================================
-- Aggregated per-session engagement score for a student in a class.
-- Computed at the END of a class session by the ML pipeline by aggregating
-- all real-time emotion detections captured during the session.
--
-- The emotion_scores JSONB stores time-aggregated emotion probabilities.
-- The alert_flags JSONB stores any anomalies detected during the session.
-- =============================================================================

CREATE TABLE IF NOT EXISTS engagement_metrics (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- CORE RELATIONSHIPS
    -- -------------------------------------------------------------------------

    -- Which student this engagement record belongs to
    student_id          UUID            NOT NULL,

    -- Which class session this engagement record is for
    class_id            UUID            NOT NULL,

    -- -------------------------------------------------------------------------
    -- SESSION IDENTIFICATION
    -- -------------------------------------------------------------------------

    -- The calendar date of the class session
    session_date        DATE            NOT NULL DEFAULT CURRENT_DATE,

    -- Full session start and end timestamps (for duration calculation)
    session_start       TIMESTAMP WITH TIME ZONE NULL,
    session_end         TIMESTAMP WITH TIME ZONE NULL,

    -- Total duration of the session in seconds (when student was monitored)
    -- May be less than full class duration if student arrived late or left early
    duration_seconds    INTEGER         NOT NULL DEFAULT 0,

    -- -------------------------------------------------------------------------
    -- ATTENTION METRICS
    -- -------------------------------------------------------------------------

    -- Percentage of session time student was "attentive"
    -- Attentive = face detected, eyes open, looking toward screen/board
    -- Range: 0.00 to 100.00
    attention_percentage NUMERIC(5, 2)  NOT NULL DEFAULT 0.00,

    -- Total seconds student's face was detected and visible
    face_visible_seconds INTEGER        NOT NULL DEFAULT 0,

    -- Total number of emotion detection frames captured in this session
    total_frames_captured INTEGER       NOT NULL DEFAULT 0,

    -- -------------------------------------------------------------------------
    -- EMOTION SCORE AGGREGATES (JSONB)
    -- Time-weighted average of all FER emotion probabilities during session
    -- Example:
    -- {
    --   "angry":    {"mean": 0.02, "max": 0.15, "min": 0.00, "std": 0.03},
    --   "disgust":  {"mean": 0.01, "max": 0.05, "min": 0.00, "std": 0.01},
    --   "fear":     {"mean": 0.03, "max": 0.20, "min": 0.00, "std": 0.04},
    --   "happy":    {"mean": 0.65, "max": 0.95, "min": 0.10, "std": 0.18},
    --   "sad":      {"mean": 0.08, "max": 0.30, "min": 0.00, "std": 0.07},
    --   "surprise": {"mean": 0.05, "max": 0.40, "min": 0.00, "std": 0.08},
    --   "neutral":  {"mean": 0.16, "max": 0.80, "min": 0.00, "std": 0.15}
    -- }
    -- -------------------------------------------------------------------------
    emotion_scores      JSONB           NOT NULL DEFAULT '{}'::jsonb,

    -- -------------------------------------------------------------------------
    -- BODY LANGUAGE AGGREGATES (from MediaPipe pose estimation)
    -- Aggregated posture and body language metrics for the full session
    -- Example:
    -- {
    --   "posture_score": 0.72,         -- 0=slouched, 1=upright
    --   "head_forward_lean": 0.15,     -- head tilt toward screen
    --   "shoulder_tension": 0.30,      -- raised shoulders = stress indicator
    --   "fidget_count": 12,            -- number of significant body movements
    --   "looking_away_count": 8,       -- times head turned away from screen
    --   "dominant_posture": "engaged"  -- "engaged", "disengaged", "stressed"
    -- }
    -- -------------------------------------------------------------------------
    body_language_summary JSONB         NOT NULL DEFAULT '{}'::jsonb,

    -- -------------------------------------------------------------------------
    -- ENGAGEMENT SCORE (Composite)
    -- -------------------------------------------------------------------------

    -- Final computed engagement score (0.00 to 100.00)
    -- Weighted combination of:
    --   - Attention percentage (40%)
    --   - Positive emotion ratio (30%)
    --   - Body language score (20%)
    --   - Text feedback sentiment if available (10%)
    engagement_score    NUMERIC(5, 2)   NOT NULL DEFAULT 0.00,

    -- Engagement category derived from engagement_score
    -- >= 80: highly_engaged, 60-79: engaged, 40-59: neutral,
    -- 20-39: disengaged, < 20: very_disengaged
    engagement_category VARCHAR(20)     NOT NULL DEFAULT 'neutral',

    -- -------------------------------------------------------------------------
    -- ALERT FLAGS (JSONB array of detected anomalies)
    -- Each flag has: type, severity, timestamp, description
    -- Example:
    -- [
    --   {
    --     "type": "prolonged_inattention",
    --     "severity": "warning",
    --     "start_time": "2024-01-15T10:15:00",
    --     "duration_seconds": 300,
    --     "description": "Student appeared inattentive for 5+ minutes"
    --   },
    --   {
    --     "type": "persistent_negative_emotion",
    --     "severity": "info",
    --     "emotion": "sad",
    --     "proportion": 0.45,
    --     "description": "Sad emotion detected in 45% of frames"
    --   }
    -- ]
    -- Alert types: prolonged_inattention, persistent_negative_emotion,
    --              high_stress_indicators, distress_signal, face_not_detected,
    --              low_engagement_sustained, sudden_emotion_change
    -- -------------------------------------------------------------------------
    alert_flags         JSONB           NOT NULL DEFAULT '[]'::jsonb,

    -- Count of alerts (denormalized for quick filtering)
    alert_count         SMALLINT        NOT NULL DEFAULT 0,

    -- Highest severity level among all alerts: NULL, "info", "warning", "critical"
    highest_alert_severity VARCHAR(10)  NULL DEFAULT NULL,

    -- -------------------------------------------------------------------------
    -- CORRELATION DATA
    -- -------------------------------------------------------------------------

    -- Was the student marked present in attendance for this session?
    -- Derived from attendance table; cached here for quick access
    was_present         BOOLEAN         NULL,

    -- Sentiment compound score for text feedback submitted after this class
    -- NULL if no text feedback was submitted for this session
    text_feedback_compound NUMERIC(7, 6) NULL,

    -- -------------------------------------------------------------------------
    -- PROCESSING METADATA
    -- -------------------------------------------------------------------------

    -- Which version of the engagement pipeline computed this record
    pipeline_version    VARCHAR(50)     NOT NULL DEFAULT 'v1.0',

    -- How was this record generated?
    -- "realtime": computed frame-by-frame during class
    -- "batch": computed after class from saved frames
    -- "manual": manually assessed by faculty/admin
    computation_method  VARCHAR(20)     NOT NULL DEFAULT 'realtime',

    -- Was this record flagged for review (e.g., suspicious scores)?
    is_flagged          BOOLEAN         NOT NULL DEFAULT FALSE,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- One engagement record per student per class session
    CONSTRAINT uq_engagement_student_class_session
        UNIQUE (student_id, class_id, session_date),

    -- Attention percentage must be 0-100
    CONSTRAINT chk_engagement_attention_pct
        CHECK (attention_percentage BETWEEN 0.00 AND 100.00),

    -- Engagement score must be 0-100
    CONSTRAINT chk_engagement_score_range
        CHECK (engagement_score BETWEEN 0.00 AND 100.00),

    -- Duration must be non-negative
    CONSTRAINT chk_engagement_duration_non_negative
        CHECK (duration_seconds >= 0),

    -- Face visible seconds cannot exceed total duration
    CONSTRAINT chk_engagement_face_visible_lte_duration
        CHECK (face_visible_seconds <= duration_seconds),

    -- Total frames must be non-negative
    CONSTRAINT chk_engagement_frames_non_negative
        CHECK (total_frames_captured >= 0),

    -- Alert count must be non-negative
    CONSTRAINT chk_engagement_alert_count_non_negative
        CHECK (alert_count >= 0),

    -- Alert flags must be a JSON array
    CONSTRAINT chk_engagement_alert_flags_is_array
        CHECK (jsonb_typeof(alert_flags) = 'array'),

    -- Emotion scores must be a JSON object
    CONSTRAINT chk_engagement_emotion_scores_is_object
        CHECK (jsonb_typeof(emotion_scores) = 'object'),

    -- Engagement category must be a valid value
    CONSTRAINT chk_engagement_category_valid
        CHECK (engagement_category IN (
            'highly_engaged', 'engaged', 'neutral', 'disengaged', 'very_disengaged'
        )),

    -- Highest alert severity must be a valid value
    CONSTRAINT chk_engagement_alert_severity_valid
        CHECK (highest_alert_severity IS NULL OR
               highest_alert_severity IN ('info', 'warning', 'critical')),

    -- Text feedback compound score must be in VADER range
    CONSTRAINT chk_engagement_text_compound_range
        CHECK (text_feedback_compound IS NULL OR
               text_feedback_compound BETWEEN -1.000000 AND 1.000000),

    -- Session end must be after session start
    CONSTRAINT chk_engagement_session_time_order
        CHECK (session_end IS NULL OR session_start IS NULL OR
               session_end > session_start),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------

    CONSTRAINT fk_engagement_student_id
        FOREIGN KEY (student_id)
        REFERENCES students(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_engagement_class_id
        FOREIGN KEY (class_id)
        REFERENCES classes(id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
);

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Student engagement history (primary access pattern)
CREATE INDEX IF NOT EXISTS idx_engagement_student_id
    ON engagement_metrics (student_id, session_date DESC);

COMMENT ON INDEX idx_engagement_student_id IS
    'Student engagement history ordered by date. Used in student
     profile to show engagement trend chart.';

-- Class engagement analysis (faculty dashboard)
CREATE INDEX IF NOT EXISTS idx_engagement_class_id
    ON engagement_metrics (class_id, session_date DESC);

COMMENT ON INDEX idx_engagement_class_id IS
    'Class-level engagement aggregation for faculty dashboard.
     Shows average engagement score across all students per session.';

-- Date range queries (weekly/monthly reports)
CREATE INDEX IF NOT EXISTS idx_engagement_session_date
    ON engagement_metrics (session_date DESC);

COMMENT ON INDEX idx_engagement_session_date IS
    'Time-series queries for engagement trend reports.';

-- Low engagement alerts (disengaged/very_disengaged students)
CREATE INDEX IF NOT EXISTS idx_engagement_low_engagement
    ON engagement_metrics (student_id, class_id, engagement_score ASC)
    WHERE engagement_category IN ('disengaged', 'very_disengaged');

COMMENT ON INDEX idx_engagement_low_engagement IS
    'Partial index for low-engagement records. Used to generate
     at-risk student alerts and intervention recommendations.';

-- Alert monitoring (records with critical alerts)
CREATE INDEX IF NOT EXISTS idx_engagement_critical_alerts
    ON engagement_metrics (student_id, session_date DESC)
    WHERE highest_alert_severity = 'critical';

COMMENT ON INDEX idx_engagement_critical_alerts IS
    'Partial index for critical-alert records requiring immediate
     attention from faculty or counselors.';

-- Engagement score analytics
CREATE INDEX IF NOT EXISTS idx_engagement_score
    ON engagement_metrics (engagement_score DESC, session_date DESC);

COMMENT ON INDEX idx_engagement_score IS
    'Sorted index for engagement ranking queries:
     "Top/bottom N most engaged students this week."';

-- GIN index on alert_flags JSONB for complex alert queries
CREATE INDEX IF NOT EXISTS idx_engagement_alert_flags_gin
    ON engagement_metrics USING GIN (alert_flags)
    WHERE alert_count > 0;

COMMENT ON INDEX idx_engagement_alert_flags_gin IS
    'GIN index for querying specific alert types in the JSONB array.
     Supports: WHERE alert_flags @> ''[{"type": "prolonged_inattention"}]''.';

-- GIN index on emotion_scores for emotion distribution queries
CREATE INDEX IF NOT EXISTS idx_engagement_emotion_scores_gin
    ON engagement_metrics USING GIN (emotion_scores);

COMMENT ON INDEX idx_engagement_emotion_scores_gin IS
    'GIN index for emotion score JSONB queries in engagement analytics.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_engagement_set_updated_at
    BEFORE UPDATE ON engagement_metrics
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_engagement_set_updated_at ON engagement_metrics IS
    'Automatically updates updated_at on any row modification.';

-- =============================================================================
-- TRIGGER: Auto-update alert_count and highest_alert_severity from alert_flags
-- =============================================================================

CREATE OR REPLACE FUNCTION trigger_sync_alert_metadata()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    flag_count INTEGER;
    max_severity TEXT;
BEGIN
    -- Count the number of alert flags
    SELECT jsonb_array_length(NEW.alert_flags) INTO flag_count;
    NEW.alert_count = COALESCE(flag_count, 0);

    -- Find the highest severity level
    SELECT MAX(flag_severity) INTO max_severity
    FROM (
        SELECT
            CASE (flag->>'severity')
                WHEN 'critical' THEN 3
                WHEN 'warning'  THEN 2
                WHEN 'info'     THEN 1
                ELSE 0
            END AS severity_rank,
            flag->>'severity' AS flag_severity
        FROM jsonb_array_elements(NEW.alert_flags) AS flag
    ) ranked
    WHERE severity_rank > 0;

    NEW.highest_alert_severity = max_severity;

    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION trigger_sync_alert_metadata() IS
    'Automatically syncs alert_count and highest_alert_severity from
     the alert_flags JSONB array whenever it is updated.';

CREATE TRIGGER trg_engagement_sync_alert_metadata
    BEFORE INSERT OR UPDATE OF alert_flags ON engagement_metrics
    FOR EACH ROW
    EXECUTE FUNCTION trigger_sync_alert_metadata();

COMMENT ON TRIGGER trg_engagement_sync_alert_metadata ON engagement_metrics IS
    'Keeps alert_count and highest_alert_severity in sync with alert_flags JSONB.';

-- =============================================================================
-- VIEW: Class engagement summary per session
-- =============================================================================

CREATE OR REPLACE VIEW v_class_engagement_summary AS
SELECT
    em.class_id,
    em.session_date,
    c.subject_name,
    c.subject_code,
    c.faculty_id,
    COUNT(*)                                            AS students_monitored,
    ROUND(AVG(em.engagement_score)::NUMERIC, 2)         AS avg_engagement_score,
    ROUND(AVG(em.attention_percentage)::NUMERIC, 2)     AS avg_attention_pct,
    COUNT(*) FILTER (WHERE em.engagement_category = 'highly_engaged') AS highly_engaged_count,
    COUNT(*) FILTER (WHERE em.engagement_category = 'engaged')        AS engaged_count,
    COUNT(*) FILTER (WHERE em.engagement_category = 'neutral')        AS neutral_count,
    COUNT(*) FILTER (WHERE em.engagement_category = 'disengaged')     AS disengaged_count,
    COUNT(*) FILTER (WHERE em.engagement_category = 'very_disengaged') AS very_disengaged_count,
    COUNT(*) FILTER (WHERE em.alert_count > 0)          AS students_with_alerts,
    COUNT(*) FILTER (WHERE em.highest_alert_severity = 'critical') AS critical_alert_count,
    SUM(em.total_frames_captured)                       AS total_frames,
    ROUND(AVG(em.duration_seconds)::NUMERIC, 0)         AS avg_duration_seconds
FROM
    engagement_metrics em
    INNER JOIN classes c ON c.id = em.class_id
GROUP BY
    em.class_id,
    em.session_date,
    c.subject_name,
    c.subject_code,
    c.faculty_id;

COMMENT ON VIEW v_class_engagement_summary IS
    'Per-session engagement summary for each class. Shows distribution of
     engagement categories and alert counts across all monitored students.
     Used in faculty dashboard class analytics view.';

GRANT SELECT ON v_class_engagement_summary TO app_user;

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON engagement_metrics TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE engagement_metrics IS
    'Student engagement analytics table. One row per student per class session.
     Aggregated from real-time sentiment_records captured during a class.
     Combines: facial emotion scores (FER), body language (MediaPipe), and
     attention estimation (face detection rate).
     The engagement_score is a weighted composite (0-100) used for at-risk alerts.
     Related: students (parent), classes (parent), sentiment_records (source data).';

COMMENT ON COLUMN engagement_metrics.emotion_scores IS
    'JSONB object with time-aggregated FER emotion statistics for the full session.
     Each emotion key has: mean, max, min, std across all captured frames.
     Computed by engagement_service.aggregate_session_emotions() at class end.';

COMMENT ON COLUMN engagement_metrics.alert_flags IS
    'JSONB array of detected engagement anomalies. Each flag has:
     type, severity (info/warning/critical), timestamp, duration_seconds, description.
     Alert types: prolonged_inattention, persistent_negative_emotion,
     high_stress_indicators, distress_signal, low_engagement_sustained.
     Triggers notifications via notification_service.py when severity=critical.';

COMMENT ON COLUMN engagement_metrics.engagement_score IS
    'Composite engagement score 0-100. Weighted formula:
     attention_percentage*0.40 + positive_emotion_ratio*30 + posture_score*0.20
     + text_feedback_sentiment*0.10 (if available).
     Computed by engagement_service.calculate_engagement_score().';

COMMENT ON COLUMN engagement_metrics.attention_percentage IS
    'Percentage of session time student was classified as "attentive".
     Attentive = face detected + head pose within forward-facing range.
     Computed from face_visible_seconds / duration_seconds * 100.';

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
    WHERE table_name = 'engagement_metrics' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'engagement_metrics' AND schemaname = 'public';

    SELECT COUNT(*) INTO trg_count
    FROM information_schema.triggers
    WHERE event_object_table = 'engagement_metrics' AND trigger_schema = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: engagement_metrics — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'Triggers: %', trg_count;
    RAISE NOTICE 'View v_class_engagement_summary: CREATED';
    RAISE NOTICE 'Next step: Run 10_create_analytics_table.sql';
    RAISE NOTICE '========================================';
END
$$;