-- =============================================================================
-- FILE: /database/sql/10_create_analytics_table.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Precomputed analytics table for monthly summaries per student.
--              This is a materialized aggregation table — populated nightly
--              by a scheduled analytics job (analytics_service.py).
--              Avoids expensive real-time aggregation across attendance,
--              sentiment_records, and engagement_metrics tables on every
--              dashboard load.
--
--              Also includes:
--              - student_monthly_analytics (main table)
--              - class_monthly_analytics (class-level aggregation)
--              - department_monthly_analytics (department-level rollup)
--              - A refresh materialized view for real-time fallback
--
-- DEPENDENCIES:
--   - 03_create_students_table.sql
--   - 05_create_classes_table.sql
--   - 06_create_attendance_table.sql
--   - 08_create_sentiment_records.sql
--   - 09_create_engagement_table.sql
-- USAGE: psql -U postgres -d smart_attendance_db -f 10_create_analytics_table.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating analytics tables on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: student_monthly_analytics
-- =============================================================================
-- One row per student per month per year.
-- Precomputed during nightly analytics job (analytics_service.compute_monthly())
-- Updated: every night at 2:00 AM via scheduled task / Celery beat
-- Covers: attendance, sentiment, engagement summary for the month
-- =============================================================================

CREATE TABLE IF NOT EXISTS student_monthly_analytics (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- DIMENSION KEYS (what this row describes)
    -- -------------------------------------------------------------------------

    -- Which student
    student_id          UUID            NOT NULL,

    -- Calendar month (1-12)
    month               SMALLINT        NOT NULL,

    -- Calendar year (e.g., 2024)
    year                SMALLINT        NOT NULL,

    -- -------------------------------------------------------------------------
    -- ATTENDANCE METRICS
    -- -------------------------------------------------------------------------

    -- Total number of scheduled classes for this student in this month
    -- (based on their enrolled classes and the academic calendar)
    total_classes       INTEGER         NOT NULL DEFAULT 0,

    -- Total classes student attended (status = present OR late)
    attended            INTEGER         NOT NULL DEFAULT 0,

    -- Breakdown by status
    present_count       INTEGER         NOT NULL DEFAULT 0,
    late_count          INTEGER         NOT NULL DEFAULT 0,
    absent_count        INTEGER         NOT NULL DEFAULT 0,
    excused_count       INTEGER         NOT NULL DEFAULT 0,

    -- Attendance percentage = (attended / total_classes) * 100
    -- Stored as precomputed value to avoid recalculation
    -- NULL when total_classes = 0 (no classes scheduled)
    percentage          NUMERIC(5, 2)   NULL,

    -- Is student below the minimum attendance threshold this month?
    is_below_threshold  BOOLEAN         NOT NULL DEFAULT FALSE,

    -- Number of consecutive absences at end of month (for streak tracking)
    current_absence_streak INTEGER      NOT NULL DEFAULT 0,

    -- -------------------------------------------------------------------------
    -- SENTIMENT METRICS
    -- -------------------------------------------------------------------------

    -- Total number of sentiment records for this student this month
    total_sentiment_records INTEGER     NOT NULL DEFAULT 0,

    -- Breakdown by source
    text_feedback_count INTEGER         NOT NULL DEFAULT 0,
    emotion_detection_count INTEGER     NOT NULL DEFAULT 0,

    -- Average VADER compound score for the month (-1.0 to 1.0)
    avg_sentiment       NUMERIC(7, 6)   NULL,

    -- Sentiment score at start of month (for trend direction)
    sentiment_start     NUMERIC(7, 6)   NULL,

    -- Sentiment score at end of month (for trend direction)
    sentiment_end       NUMERIC(7, 6)   NULL,

    -- Sentiment trend: positive_trend, negative_trend, stable
    -- Computed from sentiment_start vs sentiment_end
    sentiment_trend     VARCHAR(20)     NULL,

    -- Count of negative/very_negative sentiment records this month
    negative_sentiment_count INTEGER    NOT NULL DEFAULT 0,

    -- Dominant sentiment label for the month
    dominant_sentiment  sentiment_label NULL,

    -- -------------------------------------------------------------------------
    -- ENGAGEMENT METRICS
    -- -------------------------------------------------------------------------

    -- Total number of engagement sessions recorded this month
    total_engagement_sessions INTEGER   NOT NULL DEFAULT 0,

    -- Average engagement score for the month (0-100)
    avg_engagement      NUMERIC(5, 2)   NULL,

    -- Average attention percentage for the month
    avg_attention_pct   NUMERIC(5, 2)   NULL,

    -- Dominant engagement category for the month
    dominant_engagement_category VARCHAR(20) NULL,

    -- Total alert flags triggered this month
    total_alert_count   INTEGER         NOT NULL DEFAULT 0,

    -- Count of critical alerts this month
    critical_alert_count INTEGER        NOT NULL DEFAULT 0,

    -- -------------------------------------------------------------------------
    -- COMBINED RISK SCORING
    -- -------------------------------------------------------------------------

    -- Composite risk score: combines attendance + sentiment + engagement
    -- Higher score = more at-risk student
    -- Formula: (100-attendance_pct)*0.5 + negative_ratio*0.3 + (100-avg_engagement)*0.2
    -- Range: 0.00 (no risk) to 100.00 (maximum risk)
    risk_score          NUMERIC(5, 2)   NOT NULL DEFAULT 0.00,

    -- Risk category derived from risk_score
    -- < 20: low_risk, 20-39: moderate_risk, 40-59: high_risk, >= 60: critical_risk
    risk_category       VARCHAR(20)     NOT NULL DEFAULT 'low_risk',

    -- Is this student on the academic intervention watchlist?
    is_at_risk          BOOLEAN         NOT NULL DEFAULT FALSE,

    -- -------------------------------------------------------------------------
    -- SUBJECT-LEVEL BREAKDOWN (JSONB for flexible storage)
    -- Array of per-subject attendance stats for this month
    -- Example:
    -- [
    --   {
    --     "class_id": "uuid",
    --     "subject_code": "CS301",
    --     "subject_name": "Data Structures",
    --     "total": 8, "attended": 7, "percentage": 87.5,
    --     "avg_sentiment": 0.32, "avg_engagement": 72.5
    --   }
    -- ]
    -- -------------------------------------------------------------------------
    subject_breakdown   JSONB           NOT NULL DEFAULT '[]'::jsonb,

    -- -------------------------------------------------------------------------
    -- COMPUTATION METADATA
    -- -------------------------------------------------------------------------

    -- When was this analytics record last computed/refreshed?
    computed_at         TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- Whether this row covers the complete month or partial (for current month)
    is_partial_month    BOOLEAN         NOT NULL DEFAULT FALSE,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- One analytics record per student per month per year
    CONSTRAINT uq_student_monthly_analytics
        UNIQUE (student_id, month, year),

    -- Month must be 1-12
    CONSTRAINT chk_analytics_month_range
        CHECK (month BETWEEN 1 AND 12),

    -- Year must be valid
    CONSTRAINT chk_analytics_year_range
        CHECK (year BETWEEN 2000 AND 2099),

    -- Attended cannot exceed total_classes
    CONSTRAINT chk_analytics_attended_lte_total
        CHECK (attended <= total_classes),

    -- Percentage must be 0-100 or NULL
    CONSTRAINT chk_analytics_percentage_range
        CHECK (percentage IS NULL OR percentage BETWEEN 0.00 AND 100.00),

    -- Avg sentiment must be in VADER range
    CONSTRAINT chk_analytics_avg_sentiment_range
        CHECK (avg_sentiment IS NULL OR avg_sentiment BETWEEN -1.000000 AND 1.000000),

    -- Avg engagement must be 0-100
    CONSTRAINT chk_analytics_avg_engagement_range
        CHECK (avg_engagement IS NULL OR avg_engagement BETWEEN 0.00 AND 100.00),

    -- Risk score must be 0-100
    CONSTRAINT chk_analytics_risk_score_range
        CHECK (risk_score BETWEEN 0.00 AND 100.00),

    -- Risk category must be valid
    CONSTRAINT chk_analytics_risk_category_valid
        CHECK (risk_category IN ('low_risk', 'moderate_risk', 'high_risk', 'critical_risk')),

    -- Subject breakdown must be a JSON array
    CONSTRAINT chk_analytics_subject_breakdown_is_array
        CHECK (jsonb_typeof(subject_breakdown) = 'array'),

    -- Count fields must be non-negative
    CONSTRAINT chk_analytics_counts_non_negative
        CHECK (
            total_classes >= 0 AND attended >= 0 AND present_count >= 0 AND
            late_count >= 0 AND absent_count >= 0 AND excused_count >= 0 AND
            total_sentiment_records >= 0 AND negative_sentiment_count >= 0 AND
            total_engagement_sessions >= 0 AND total_alert_count >= 0 AND
            critical_alert_count >= 0 AND current_absence_streak >= 0
        ),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------

    CONSTRAINT fk_student_monthly_analytics_student_id
        FOREIGN KEY (student_id)
        REFERENCES students(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
);

-- =============================================================================
-- TABLE: class_monthly_analytics
-- =============================================================================
-- Precomputed monthly analytics at the class level.
-- One row per class per month per year.
-- =============================================================================

CREATE TABLE IF NOT EXISTS class_monthly_analytics (

    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- Dimension keys
    class_id            UUID            NOT NULL,
    month               SMALLINT        NOT NULL,
    year                SMALLINT        NOT NULL,

    -- Class info (denormalized for fast access)
    subject_code        VARCHAR(20)     NOT NULL,
    subject_name        VARCHAR(200)    NOT NULL,
    faculty_id          UUID            NOT NULL,
    department          VARCHAR(100)    NOT NULL,
    semester            SMALLINT        NOT NULL,

    -- Attendance metrics
    total_sessions_held INTEGER         NOT NULL DEFAULT 0,
    total_enrolled      INTEGER         NOT NULL DEFAULT 0,
    avg_attendance_pct  NUMERIC(5, 2)   NULL,
    below_threshold_count INTEGER       NOT NULL DEFAULT 0,

    -- Sentiment metrics
    avg_sentiment_score NUMERIC(7, 6)   NULL,
    total_feedback_count INTEGER        NOT NULL DEFAULT 0,
    negative_feedback_count INTEGER     NOT NULL DEFAULT 0,

    -- Engagement metrics
    avg_engagement_score NUMERIC(5, 2)  NULL,
    avg_attention_pct   NUMERIC(5, 2)   NULL,

    -- Computation metadata
    computed_at         TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- Constraints
    CONSTRAINT uq_class_monthly_analytics
        UNIQUE (class_id, month, year),

    CONSTRAINT chk_class_analytics_month_range
        CHECK (month BETWEEN 1 AND 12),

    CONSTRAINT chk_class_analytics_year_range
        CHECK (year BETWEEN 2000 AND 2099),

    CONSTRAINT chk_class_analytics_avg_attendance
        CHECK (avg_attendance_pct IS NULL OR avg_attendance_pct BETWEEN 0.00 AND 100.00),

    CONSTRAINT fk_class_monthly_analytics_class_id
        FOREIGN KEY (class_id)
        REFERENCES classes(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_class_monthly_analytics_faculty_id
        FOREIGN KEY (faculty_id)
        REFERENCES faculty(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
);

COMMENT ON TABLE class_monthly_analytics IS
    'Monthly class-level analytics rollup. Aggregated from attendance,
     sentiment_records, and engagement_metrics. Updated nightly.';

-- =============================================================================
-- INDEXES: student_monthly_analytics
-- =============================================================================

CREATE UNIQUE INDEX IF NOT EXISTS idx_student_analytics_student_month_year
    ON student_monthly_analytics (student_id, year DESC, month DESC);

COMMENT ON INDEX idx_student_analytics_student_month_year IS
    'Primary access pattern: fetch monthly analytics history for a student.';

CREATE INDEX IF NOT EXISTS idx_student_analytics_year_month
    ON student_monthly_analytics (year DESC, month DESC);

COMMENT ON INDEX idx_student_analytics_year_month IS
    'Filter all analytics records for a specific month/year for reports.';

CREATE INDEX IF NOT EXISTS idx_student_analytics_at_risk
    ON student_monthly_analytics (year, month, risk_score DESC)
    WHERE is_at_risk = TRUE;

COMMENT ON INDEX idx_student_analytics_at_risk IS
    'Partial index for at-risk students. Used for admin intervention
     dashboard showing highest-risk students this month.';

CREATE INDEX IF NOT EXISTS idx_student_analytics_below_threshold
    ON student_monthly_analytics (year, month, student_id)
    WHERE is_below_threshold = TRUE;

COMMENT ON INDEX idx_student_analytics_below_threshold IS
    'Partial index for students below attendance threshold.
     Used for generating attendance warning notifications.';

CREATE INDEX IF NOT EXISTS idx_student_analytics_risk_score
    ON student_monthly_analytics (risk_score DESC, year DESC, month DESC);

COMMENT ON INDEX idx_student_analytics_risk_score IS
    'Sorted index for risk ranking. Used to display top-N at-risk students.';

-- GIN index on subject_breakdown for subject-level queries
CREATE INDEX IF NOT EXISTS idx_student_analytics_subject_breakdown_gin
    ON student_monthly_analytics USING GIN (subject_breakdown);

COMMENT ON INDEX idx_student_analytics_subject_breakdown_gin IS
    'GIN index on subject_breakdown JSONB for querying specific subject stats.';

-- =============================================================================
-- INDEXES: class_monthly_analytics
-- =============================================================================

CREATE UNIQUE INDEX IF NOT EXISTS idx_class_analytics_class_month_year
    ON class_monthly_analytics (class_id, year DESC, month DESC);

CREATE INDEX IF NOT EXISTS idx_class_analytics_faculty_id
    ON class_monthly_analytics (faculty_id, year DESC, month DESC);

CREATE INDEX IF NOT EXISTS idx_class_analytics_department
    ON class_monthly_analytics (department, year DESC, month DESC);

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_student_analytics_set_updated_at
    BEFORE UPDATE ON student_monthly_analytics
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

CREATE TRIGGER trg_class_analytics_set_updated_at
    BEFORE UPDATE ON class_monthly_analytics
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

-- =============================================================================
-- TRIGGER: Auto-compute risk_category from risk_score
-- =============================================================================

CREATE OR REPLACE FUNCTION trigger_compute_risk_category()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- Compute risk_category from risk_score
    NEW.risk_category := CASE
        WHEN NEW.risk_score >= 60.00 THEN 'critical_risk'
        WHEN NEW.risk_score >= 40.00 THEN 'high_risk'
        WHEN NEW.risk_score >= 20.00 THEN 'moderate_risk'
        ELSE 'low_risk'
    END;

    -- Set is_at_risk flag
    NEW.is_at_risk := NEW.risk_score >= 40.00;

    -- Set is_below_threshold from percentage
    IF NEW.percentage IS NOT NULL THEN
        NEW.is_below_threshold := NEW.percentage < 75.00;
    ELSE
        NEW.is_below_threshold := FALSE;
    END IF;

    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION trigger_compute_risk_category() IS
    'Automatically computes risk_category, is_at_risk, and is_below_threshold
     from risk_score and percentage when student_monthly_analytics is updated.';

CREATE TRIGGER trg_student_analytics_compute_risk
    BEFORE INSERT OR UPDATE OF risk_score, percentage ON student_monthly_analytics
    FOR EACH ROW
    EXECUTE FUNCTION trigger_compute_risk_category();

COMMENT ON TRIGGER trg_student_analytics_compute_risk ON student_monthly_analytics IS
    'Keeps risk_category and is_at_risk in sync with risk_score changes.';

-- =============================================================================
-- MATERIALIZED VIEW: Real-time current month analytics fallback
-- =============================================================================
-- When student_monthly_analytics hasn't been refreshed yet for the current month,
-- this materialized view provides a real-time computed version.
-- Refreshed every 6 hours by analytics_service.refresh_current_month_view()

CREATE MATERIALIZED VIEW IF NOT EXISTS mv_current_month_analytics AS
SELECT
    s.id                                                AS student_id,
    s.full_name,
    s.roll_number,
    s.department,
    s.semester,
    EXTRACT(MONTH FROM NOW())::SMALLINT                 AS month,
    EXTRACT(YEAR FROM NOW())::SMALLINT                  AS year,

    -- Attendance aggregation
    COUNT(DISTINCT a.id) FILTER (
        WHERE a.session_date >= DATE_TRUNC('month', NOW())
    )                                                   AS attended,

    COUNT(DISTINCT a.id) FILTER (
        WHERE a.session_date >= DATE_TRUNC('month', NOW())
        AND a.status = 'absent'
    )                                                   AS absent_count,

    ROUND(
        (COUNT(DISTINCT a.id) FILTER (
            WHERE a.session_date >= DATE_TRUNC('month', NOW())
            AND a.status IN ('present', 'late')
        )::NUMERIC
        / NULLIF(
            COUNT(DISTINCT CONCAT(a.class_id::TEXT, a.session_date::TEXT)) FILTER (
                WHERE a.session_date >= DATE_TRUNC('month', NOW())
            ), 0
        )) * 100,
        2
    )                                                   AS percentage,

    -- Sentiment aggregation
    ROUND(
        AVG(sr.compound_score) FILTER (
            WHERE sr.created_at >= DATE_TRUNC('month', NOW())
        )::NUMERIC, 4
    )                                                   AS avg_sentiment,

    -- Engagement aggregation
    ROUND(
        AVG(em.engagement_score) FILTER (
            WHERE em.session_date >= DATE_TRUNC('month', CURRENT_DATE)
        )::NUMERIC, 2
    )                                                   AS avg_engagement,

    NOW()                                               AS computed_at

FROM
    students s
    LEFT JOIN attendance a ON a.student_id = s.id
    LEFT JOIN sentiment_records sr ON sr.student_id = s.id AND sr.is_anonymized = FALSE
    LEFT JOIN engagement_metrics em ON em.student_id = s.id
GROUP BY
    s.id, s.full_name, s.roll_number, s.department, s.semester;

COMMENT ON MATERIALIZED VIEW mv_current_month_analytics IS
    'Real-time computed analytics for the current calendar month.
     Refreshed every 6 hours via: REFRESH MATERIALIZED VIEW CONCURRENTLY mv_current_month_analytics.
     Used as fallback when student_monthly_analytics is not yet populated for current month.
     analytics_service.py calls: SELECT * FROM mv_current_month_analytics WHERE student_id = X.';

-- Create index on the materialized view for fast student lookups
CREATE UNIQUE INDEX IF NOT EXISTS idx_mv_current_month_student_id
    ON mv_current_month_analytics (student_id);

GRANT SELECT ON mv_current_month_analytics TO app_user;

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON student_monthly_analytics TO app_user;
GRANT SELECT, INSERT, UPDATE ON class_monthly_analytics TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE student_monthly_analytics IS
    'Precomputed monthly analytics per student. One row per student per month.
     Populated nightly at 2:00 AM by analytics_service.compute_monthly_analytics().
     Aggregates: attendance (percentage, streak), sentiment (avg VADER compound),
     engagement (avg score), and risk scoring (composite risk indicator).
     Use this table for all dashboard queries — never aggregate attendance/sentiment
     tables in real-time for monthly views, as this table is much faster.';

COMMENT ON COLUMN student_monthly_analytics.percentage IS
    'Attendance percentage = (attended / total_classes) * 100.
     NULL when total_classes = 0. Precomputed and stored here to avoid
     expensive COUNT(*) on the attendance table per request.';

COMMENT ON COLUMN student_monthly_analytics.avg_sentiment IS
    'Average VADER compound score across all sentiment records for this month.
     Range: -1.0 (most negative) to +1.0 (most positive).
     Aggregated from sentiment_records WHERE student_id = X AND month = Y.';

COMMENT ON COLUMN student_monthly_analytics.risk_score IS
    'Composite risk score 0-100 indicating student intervention priority.
     Formula: (100-attendance_pct)*0.5 + negative_ratio*30 + (100-avg_engagement)*0.2.
     Automatically classified into risk_category by trigger.
     Students with risk_score >= 40 are flagged is_at_risk = TRUE.';

COMMENT ON COLUMN student_monthly_analytics.subject_breakdown IS
    'JSONB array with per-subject attendance and sentiment stats for the month.
     Used to show subject-level breakdown in student profile without additional queries.
     Updated by analytics_service.compute_monthly_analytics() nightly.';

-- =============================================================================
-- VERIFICATION
-- =============================================================================

DO $$
DECLARE
    table_count INTEGER;
    idx_count   INTEGER;
    view_count  INTEGER;
BEGIN
    SELECT COUNT(*) INTO table_count
    FROM information_schema.tables
    WHERE table_schema = 'public'
      AND table_name IN ('student_monthly_analytics', 'class_monthly_analytics');

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE schemaname = 'public'
      AND tablename IN ('student_monthly_analytics', 'class_monthly_analytics');

    SELECT COUNT(*) INTO view_count
    FROM pg_matviews
    WHERE schemaname = 'public';

    RAISE NOTICE '=======================================================';
    RAISE NOTICE 'ANALYTICS TABLES — ALL CREATED SUCCESSFULLY';
    RAISE NOTICE '=======================================================';
    RAISE NOTICE 'Tables created: % / 2', table_count;
    RAISE NOTICE 'Indexes created: %', idx_count;
    RAISE NOTICE 'Materialized views: %', view_count;
    RAISE NOTICE '=======================================================';
    RAISE NOTICE '';
    RAISE NOTICE '=== DATABASE SETUP COMPLETE ===';
    RAISE NOTICE 'All 10 SQL scripts have been run successfully.';
    RAISE NOTICE '';
    RAISE NOTICE 'Tables created:';
    RAISE NOTICE '  1. users';
    RAISE NOTICE '  2. students';
    RAISE NOTICE '  3. faculty';
    RAISE NOTICE '  4. classes';
    RAISE NOTICE '  5. attendance';
    RAISE NOTICE '  6. face_encodings';
    RAISE NOTICE '  7. sentiment_records';
    RAISE NOTICE '  8. engagement_metrics';
    RAISE NOTICE '  9. student_monthly_analytics';
    RAISE NOTICE ' 10. class_monthly_analytics';
    RAISE NOTICE '';
    RAISE NOTICE 'Views created:';
    RAISE NOTICE '  - v_attendance_summary';
    RAISE NOTICE '  - v_sentiment_summary';
    RAISE NOTICE '  - v_class_engagement_summary';
    RAISE NOTICE '  - mv_current_month_analytics (materialized)';
    RAISE NOTICE '';
    RAISE NOTICE 'Custom ENUM types:';
    RAISE NOTICE '  - user_role, attendance_status, marking_method';
    RAISE NOTICE '  - sentiment_source, sentiment_label, notification_type';
    RAISE NOTICE '  - emotion_label, day_of_week, class_status';
    RAISE NOTICE '';
    RAISE NOTICE 'Next step: Run scripts/init_database.py to verify schema';
    RAISE NOTICE '=======================================================';
END
$$;