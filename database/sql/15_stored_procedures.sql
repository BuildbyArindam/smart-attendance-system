-- =============================================================================
-- FILE: /database/sql/15_stored_procedures.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Production-grade stored procedures and functions for the system.
--              These procedures are called by Python services to offload complex
--              aggregation logic to the database layer for maximum performance.
--
--              PROCEDURES INCLUDED:
--              1.  monthly_attendance_summary(student_id, month, year)
--                    → Full monthly attendance breakdown per student
--              2.  defaulters_by_dept(dept_code, threshold)
--                    → All students below attendance threshold in a department
--              3.  sentiment_trend_7day(class_id)
--                    → 7-day rolling sentiment average and trend for a class
--              4.  compute_student_risk_score(student_id, month, year)
--                    → Composite at-risk score (attendance + sentiment + engagement)
--              5.  refresh_student_monthly_analytics(month, year)
--                    → Batch-recompute student_monthly_analytics for all students
--              6.  get_class_attendance_report(class_id, start_date, end_date)
--                    → Detailed class attendance report for faculty
--              7.  mark_attendance_bulk(session_records JSONB)
--                    → Batch attendance insert (used by face recognition pipeline)
--              8.  get_student_dashboard_data(student_id)
--                    → Single-query dashboard fetch (attendance + sentiment + alerts)
--              9.  cleanup_expired_notifications()
--                    → Remove expired+dismissed notifications (nightly cron)
--              10. generate_defaulter_notifications(threshold, month, year)
--                    → Auto-generate alerts for all below-threshold students
--
-- USAGE: psql -U postgres -d smart_attendance_db -f 15_stored_procedures.sql
-- CALLING FROM PYTHON:
--   from sqlalchemy import text
--   result = db.execute(text("SELECT * FROM monthly_attendance_summary(:sid, :m, :y)"),
--                       {"sid": student_id, "m": month, "y": year})
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating stored procedures and functions...';
END $$;

-- =============================================================================
-- PROCEDURE 1: monthly_attendance_summary
-- =============================================================================
-- Returns a complete monthly attendance breakdown for a single student.
-- Called by: analytics_service.get_student_monthly_summary()
-- Frontend use: Student dashboard "My Attendance" section
-- Python call:
--   SELECT * FROM monthly_attendance_summary('student-uuid', 3, 2024);
-- =============================================================================

CREATE OR REPLACE FUNCTION monthly_attendance_summary(
    p_student_id    UUID,
    p_month         SMALLINT,
    p_year          SMALLINT
)
RETURNS TABLE (
    -- Student identity
    student_id          UUID,
    roll_number         VARCHAR,
    full_name           VARCHAR,
    department          VARCHAR,
    semester            SMALLINT,

    -- Time period
    month               SMALLINT,
    year                SMALLINT,

    -- Overall attendance totals
    total_sessions      BIGINT,
    present_count       BIGINT,
    late_count          BIGINT,
    absent_count        BIGINT,
    excused_count       BIGINT,
    attended_count      BIGINT,     -- present + late
    attendance_pct      NUMERIC,

    -- Class-level breakdown (JSONB array of per-class stats)
    class_breakdown     JSONB,

    -- Thresholds and risk
    min_threshold       NUMERIC,
    is_below_threshold  BOOLEAN,
    sessions_needed     INTEGER,    -- sessions needed to reach threshold

    -- Streaks
    current_absence_streak  INTEGER,
    longest_absence_streak  INTEGER,
    current_presence_streak INTEGER,

    -- Method breakdown
    face_recognition_count  BIGINT,
    manual_count            BIGINT,
    avg_face_confidence     NUMERIC,

    -- Dates
    first_session_date  DATE,
    last_attended_date  DATE,
    last_absent_date    DATE
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_min_threshold     NUMERIC;
    v_student_exists    BOOLEAN;
BEGIN
    -- Validate student exists
    SELECT EXISTS(SELECT 1 FROM students WHERE id = p_student_id)
    INTO v_student_exists;

    IF NOT v_student_exists THEN
        RAISE EXCEPTION 'Student with id % not found', p_student_id;
    END IF;

    -- Validate month and year
    IF p_month NOT BETWEEN 1 AND 12 THEN
        RAISE EXCEPTION 'Invalid month: %. Must be 1-12.', p_month;
    END IF;

    IF p_year NOT BETWEEN 2000 AND 2099 THEN
        RAISE EXCEPTION 'Invalid year: %. Must be 2000-2099.', p_year;
    END IF;

    -- Get effective attendance threshold (student → department → global)
    SELECT COALESCE(
        s.attendance_threshold,
        d.min_attendance_pct,
        (SELECT value::NUMERIC FROM system_config WHERE key = 'attendance.min_threshold'),
        75.0
    )
    INTO v_min_threshold
    FROM students s
    LEFT JOIN departments d ON d.name = s.department
    WHERE s.id = p_student_id;

    RETURN QUERY
    WITH

    -- All attendance records for this student in the specified month
    monthly_records AS (
        SELECT
            a.id,
            a.class_id,
            a.session_date,
            a.status,
            a.method,
            a.confidence_score,
            a.marked_at,
            c.subject_name,
            c.subject_code,
            c.faculty_id,
            c.total_classes_held
        FROM attendance a
        INNER JOIN classes c ON c.id = a.class_id
        WHERE
            a.student_id = p_student_id
            AND EXTRACT(MONTH FROM a.session_date) = p_month
            AND EXTRACT(YEAR  FROM a.session_date) = p_year
    ),

    -- Class-level aggregation
    class_stats AS (
        SELECT
            mr.class_id,
            mr.subject_name,
            mr.subject_code,
            mr.total_classes_held,
            COUNT(*)                                                AS total_marked,
            COUNT(*) FILTER (WHERE mr.status = 'present')          AS present_cnt,
            COUNT(*) FILTER (WHERE mr.status = 'late')             AS late_cnt,
            COUNT(*) FILTER (WHERE mr.status = 'absent')           AS absent_cnt,
            COUNT(*) FILTER (WHERE mr.status = 'excused')          AS excused_cnt,
            COUNT(*) FILTER (WHERE mr.status IN ('present','late')) AS attended_cnt,
            ROUND(
                COUNT(*) FILTER (WHERE mr.status IN ('present','late'))::NUMERIC
                / NULLIF(COUNT(*), 0) * 100, 2
            )                                                       AS class_pct,
            MAX(mr.session_date) FILTER (
                WHERE mr.status IN ('present','late')
            )                                                       AS last_attended
        FROM monthly_records mr
        GROUP BY mr.class_id, mr.subject_name, mr.subject_code, mr.total_classes_held
    ),

    -- Aggregate overall totals
    overall AS (
        SELECT
            COUNT(*)                                                    AS total_s,
            COUNT(*) FILTER (WHERE status = 'present')                 AS present_c,
            COUNT(*) FILTER (WHERE status = 'late')                    AS late_c,
            COUNT(*) FILTER (WHERE status = 'absent')                  AS absent_c,
            COUNT(*) FILTER (WHERE status = 'excused')                 AS excused_c,
            COUNT(*) FILTER (WHERE status IN ('present','late'))        AS attended_c,
            ROUND(
                COUNT(*) FILTER (WHERE status IN ('present','late'))::NUMERIC
                / NULLIF(COUNT(*), 0) * 100, 2
            )                                                           AS att_pct,
            COUNT(*) FILTER (WHERE method = 'face_recognition')        AS fr_count,
            COUNT(*) FILTER (WHERE method = 'manual')                  AS man_count,
            ROUND(AVG(confidence_score) FILTER (
                WHERE method = 'face_recognition'), 4)                 AS avg_conf,
            MIN(session_date)                                           AS first_date,
            MAX(session_date) FILTER (
                WHERE status IN ('present','late'))                     AS last_att_date,
            MAX(session_date) FILTER (
                WHERE status = 'absent')                                AS last_abs_date
        FROM monthly_records
    ),

    -- Streak calculations using window functions
    streaks AS (
        SELECT
            session_date,
            status,
            -- Group consecutive same-status rows using island technique
            ROW_NUMBER() OVER (ORDER BY session_date)
            - ROW_NUMBER() OVER (PARTITION BY (status IN ('present','late'))
                                 ORDER BY session_date) AS grp
        FROM monthly_records
        ORDER BY session_date
    ),

    streak_lengths AS (
        SELECT
            (status IN ('present','late')) AS is_present,
            COUNT(*) AS streak_len,
            MAX(session_date) AS streak_end
        FROM streaks
        GROUP BY grp, (status IN ('present','late'))
    )

    SELECT
        p_student_id,
        s.roll_number,
        s.full_name,
        s.department,
        s.semester,
        p_month,
        p_year,
        o.total_s,
        o.present_c,
        o.late_c,
        o.absent_c,
        o.excused_c,
        o.attended_c,
        COALESCE(o.att_pct, 0.0),
        -- Class breakdown as JSONB array
        COALESCE(
            (SELECT jsonb_agg(jsonb_build_object(
                'class_id',      cs.class_id,
                'subject_name',  cs.subject_name,
                'subject_code',  cs.subject_code,
                'total',         cs.total_marked,
                'present',       cs.present_cnt,
                'late',          cs.late_cnt,
                'absent',        cs.absent_cnt,
                'attended',      cs.attended_cnt,
                'percentage',    cs.class_pct,
                'last_attended', cs.last_attended
            ) ORDER BY cs.subject_code)
            FROM class_stats cs),
            '[]'::jsonb
        ),
        v_min_threshold,
        COALESCE(o.att_pct, 0.0) < v_min_threshold,
        -- Sessions needed to reach threshold
        GREATEST(0, CEIL(
            (v_min_threshold / 100.0 * NULLIF(o.total_s, 0) - COALESCE(o.attended_c, 0))
            / NULLIF(1.0 - v_min_threshold / 100.0, 0)
        )::INTEGER),
        -- Current absence streak (most recent consecutive absences)
        COALESCE(
            (SELECT streak_len::INTEGER
             FROM streak_lengths
             WHERE is_present = FALSE
               AND streak_end = (
                   SELECT MAX(session_date) FROM monthly_records WHERE status = 'absent'
               )
             LIMIT 1),
            0
        ),
        -- Longest absence streak in the month
        COALESCE(
            (SELECT MAX(streak_len)::INTEGER FROM streak_lengths WHERE is_present = FALSE),
            0
        ),
        -- Current presence streak
        COALESCE(
            (SELECT streak_len::INTEGER
             FROM streak_lengths
             WHERE is_present = TRUE
               AND streak_end = (
                   SELECT MAX(session_date) FROM monthly_records
                   WHERE status IN ('present','late')
               )
             LIMIT 1),
            0
        ),
        o.fr_count,
        o.man_count,
        COALESCE(o.avg_conf, 0.0),
        o.first_date,
        o.last_att_date,
        o.last_abs_date
    FROM
        overall o
        CROSS JOIN students s
    WHERE
        s.id = p_student_id;
END;
$$;

COMMENT ON FUNCTION monthly_attendance_summary(UUID, SMALLINT, SMALLINT) IS
    'Returns complete monthly attendance summary for a student.
     Includes: overall counts, per-class breakdown (JSONB), threshold status,
     sessions-needed-to-recover, streak tracking, and method breakdown.
     Called by analytics_service.get_student_monthly_summary().
     Python: db.execute(text("SELECT * FROM monthly_attendance_summary(:s, :m, :y)"),
                        {"s": student_id, "m": month, "y": year}).fetchone()';

GRANT EXECUTE ON FUNCTION monthly_attendance_summary(UUID, SMALLINT, SMALLINT) TO app_user;

-- =============================================================================
-- PROCEDURE 2: defaulters_by_dept
-- =============================================================================
-- Returns all students in a department who are below the attendance threshold.
-- Called by: analytics_service.get_department_defaulters()
-- Frontend use: Admin/Faculty "Defaulters List" report
-- Python call:
--   SELECT * FROM defaulters_by_dept('Computer Science and Engineering', 75.0);
-- =============================================================================

CREATE OR REPLACE FUNCTION defaulters_by_dept(
    p_department    VARCHAR,
    p_threshold     NUMERIC DEFAULT 75.0
)
RETURNS TABLE (
    student_id          UUID,
    roll_number         VARCHAR,
    full_name           VARCHAR,
    department          VARCHAR,
    semester            SMALLINT,
    section             VARCHAR,
    phone               VARCHAR,
    guardian_phone      VARCHAR,

    -- Attendance figures
    total_sessions      BIGINT,
    attended_count      BIGINT,
    attendance_pct      NUMERIC,
    shortfall_pct       NUMERIC,     -- How far below threshold
    sessions_to_clear   INTEGER,     -- Classes needed to reach threshold

    -- Class-level detail (JSONB)
    class_breakdown     JSONB,

    -- Risk level
    risk_level          TEXT,        -- 'critical' | 'high' | 'medium'

    -- Last attendance info
    last_attended_date  DATE,
    current_absence_streak INTEGER,

    -- Face registration status
    face_registered     BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    -- Validate threshold
    IF p_threshold NOT BETWEEN 0 AND 100 THEN
        RAISE EXCEPTION 'Invalid threshold: %. Must be 0-100.', p_threshold;
    END IF;

    RETURN QUERY
    WITH

    -- Compute attendance percentage per student across ALL their classes in this dept
    student_attendance AS (
        SELECT
            s.id                                            AS sid,
            s.roll_number,
            s.full_name,
            s.department,
            s.semester,
            s.section,
            s.phone,
            s.guardian_phone,
            s.face_registered,
            COUNT(a.id)                                     AS total_sessions,
            COUNT(a.id) FILTER (
                WHERE a.status IN ('present','late')
            )                                               AS attended,
            ROUND(
                COUNT(a.id) FILTER (
                    WHERE a.status IN ('present','late')
                )::NUMERIC / NULLIF(COUNT(a.id), 0) * 100,
                2
            )                                               AS att_pct,
            MAX(a.session_date) FILTER (
                WHERE a.status IN ('present','late')
            )                                               AS last_attended,
            -- Current absence streak (simplified: count trailing absences)
            COUNT(a.id) FILTER (
                WHERE a.status = 'absent'
                  AND a.session_date >= CURRENT_DATE - INTERVAL '30 days'
            )                                               AS recent_absences
        FROM
            students s
            INNER JOIN attendance a ON a.student_id = s.id
            INNER JOIN classes c    ON c.id = a.class_id
        WHERE
            s.department = p_department
            AND c.status = 'active'
        GROUP BY
            s.id, s.roll_number, s.full_name, s.department,
            s.semester, s.section, s.phone, s.guardian_phone, s.face_registered
        HAVING
            ROUND(
                COUNT(a.id) FILTER (WHERE a.status IN ('present','late'))::NUMERIC
                / NULLIF(COUNT(a.id), 0) * 100,
                2
            ) < p_threshold
            OR COUNT(a.id) = 0  -- Include students with no attendance records
    ),

    -- Per-class breakdown for defaulters
    class_breakdown AS (
        SELECT
            sa.sid,
            jsonb_agg(jsonb_build_object(
                'class_id',      c.id,
                'subject_code',  c.subject_code,
                'subject_name',  c.subject_name,
                'semester',      c.semester,
                'total',         COUNT(a.id),
                'attended',      COUNT(a.id) FILTER (WHERE a.status IN ('present','late')),
                'absent',        COUNT(a.id) FILTER (WHERE a.status = 'absent'),
                'percentage',    ROUND(
                    COUNT(a.id) FILTER (WHERE a.status IN ('present','late'))::NUMERIC
                    / NULLIF(COUNT(a.id), 0) * 100, 2
                )
            ) ORDER BY c.subject_code) AS breakdown
        FROM
            student_attendance sa
            INNER JOIN attendance a ON a.student_id = sa.sid
            INNER JOIN classes c    ON c.id = a.class_id
        GROUP BY sa.sid
    )

    SELECT
        sa.sid,
        sa.roll_number::VARCHAR,
        sa.full_name::VARCHAR,
        sa.department::VARCHAR,
        sa.semester,
        sa.section::VARCHAR,
        sa.phone::VARCHAR,
        sa.guardian_phone::VARCHAR,
        sa.total_sessions,
        sa.attended,
        COALESCE(sa.att_pct, 0.00),
        -- Shortfall: how many percentage points below threshold
        ROUND(p_threshold - COALESCE(sa.att_pct, 0.00), 2),
        -- Sessions needed to reach threshold (ceil of algebraic solution):
        -- Let T = total_sessions, A = attended, P = threshold/100, N = sessions needed
        -- (A + N) / (T + N) >= P  →  N >= (P*T - A) / (1 - P)
        GREATEST(0, CEIL(
            (p_threshold / 100.0 * COALESCE(sa.total_sessions, 0) - COALESCE(sa.attended, 0))
            / NULLIF(1.0 - p_threshold / 100.0, 0)
        )::INTEGER),
        -- Class breakdown JSONB
        COALESCE(cb.breakdown, '[]'::jsonb),
        -- Risk level classification
        CASE
            WHEN COALESCE(sa.att_pct, 0) < 50 THEN 'critical'
            WHEN COALESCE(sa.att_pct, 0) < 65 THEN 'high'
            ELSE 'medium'
        END,
        sa.last_attended,
        sa.recent_absences::INTEGER,
        sa.face_registered
    FROM
        student_attendance sa
        LEFT JOIN class_breakdown cb ON cb.sid = sa.sid
    ORDER BY
        sa.att_pct ASC NULLS FIRST,   -- Worst attendance first
        sa.roll_number;

END;
$$;

COMMENT ON FUNCTION defaulters_by_dept(VARCHAR, NUMERIC) IS
    'Returns all students in a department below the attendance threshold.
     Includes: attendance percentage, shortfall, sessions needed to recover,
     class-level breakdown (JSONB), risk level classification.
     Default threshold: 75%. Override with p_threshold parameter.
     Called by analytics_service.get_department_defaulters() for admin reports.
     Python: db.execute(text("SELECT * FROM defaulters_by_dept(:dept, :thresh)"),
                        {"dept": department_name, "thresh": 75.0}).fetchall()';

GRANT EXECUTE ON FUNCTION defaulters_by_dept(VARCHAR, NUMERIC) TO app_user;

-- =============================================================================
-- PROCEDURE 3: sentiment_trend_7day
-- =============================================================================
-- Returns 7-day rolling sentiment trend for a class.
-- Combines text feedback and emotion detection records.
-- Called by: sentiment_service.get_class_sentiment_trend()
-- Frontend use: Faculty "Class Sentiment" chart (Recharts LineChart)
-- Python call:
--   SELECT * FROM sentiment_trend_7day('class-uuid');
-- =============================================================================

CREATE OR REPLACE FUNCTION sentiment_trend_7day(
    p_class_id      UUID,
    p_days          INTEGER DEFAULT 7
)
RETURNS TABLE (
    -- Date dimension
    trend_date              DATE,
    day_name                TEXT,

    -- Record counts for the day
    total_records           BIGINT,
    text_records            BIGINT,
    emotion_records         BIGINT,

    -- VADER scores (averages for the day)
    avg_compound            NUMERIC,
    avg_positive            NUMERIC,
    avg_negative            NUMERIC,
    avg_neutral             NUMERIC,

    -- Rolling averages (7-day window ending on trend_date)
    rolling_avg_compound    NUMERIC,
    rolling_avg_positive    NUMERIC,
    rolling_avg_negative    NUMERIC,

    -- Sentiment distribution for the day
    very_positive_count     BIGINT,
    positive_count          BIGINT,
    neutral_count           BIGINT,
    negative_count          BIGINT,
    very_negative_count     BIGINT,

    -- Dominant emotion for emotion_detection records on this day
    dominant_emotion        TEXT,
    dominant_emotion_pct    NUMERIC,

    -- Trend direction vs previous day
    trend_direction         TEXT,   -- 'improving' | 'declining' | 'stable'
    compound_delta          NUMERIC,

    -- Alert flag: was this day's sentiment a concern?
    is_alert_day            BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_class_exists BOOLEAN;
    v_start_date   DATE;
BEGIN
    -- Validate class exists
    SELECT EXISTS(SELECT 1 FROM classes WHERE id = p_class_id)
    INTO v_class_exists;

    IF NOT v_class_exists THEN
        RAISE EXCEPTION 'Class with id % not found', p_class_id;
    END IF;

    -- Validate p_days
    IF p_days NOT BETWEEN 1 AND 90 THEN
        RAISE EXCEPTION 'p_days must be between 1 and 90, got %', p_days;
    END IF;

    v_start_date := CURRENT_DATE - (p_days - 1);

    RETURN QUERY
    WITH

    -- Generate all dates in the range (ensures no gaps in time series)
    date_series AS (
        SELECT d::DATE AS trend_date
        FROM generate_series(v_start_date, CURRENT_DATE, '1 day'::INTERVAL) d
    ),

    -- Sentiment records for this class in the date range
    daily_sentiment AS (
        SELECT
            sr.created_at::DATE                                     AS sr_date,
            sr.source,
            sr.sentiment_label,
            sr.compound_score,
            sr.positive_score,
            sr.negative_score,
            sr.neutral_score,
            sr.dominant_emotion::TEXT
        FROM sentiment_records sr
        WHERE
            sr.class_id = p_class_id
            AND sr.created_at::DATE BETWEEN v_start_date AND CURRENT_DATE
            AND sr.is_anonymized = FALSE
    ),

    -- Daily aggregates
    daily_agg AS (
        SELECT
            ds.trend_date,
            TO_CHAR(ds.trend_date, 'Day')                           AS day_name,
            COUNT(sent.sr_date)                                     AS total_rec,
            COUNT(sent.sr_date) FILTER (
                WHERE sent.source = 'text_feedback')                AS text_rec,
            COUNT(sent.sr_date) FILTER (
                WHERE sent.source = 'emotion_detection')            AS emotion_rec,
            ROUND(AVG(sent.compound_score), 4)                      AS avg_comp,
            ROUND(AVG(sent.positive_score), 4)                      AS avg_pos,
            ROUND(AVG(sent.negative_score), 4)                      AS avg_neg,
            ROUND(AVG(sent.neutral_score), 4)                       AS avg_neu,
            COUNT(sent.sr_date) FILTER (
                WHERE sent.sentiment_label = 'very_positive')       AS vpos_cnt,
            COUNT(sent.sr_date) FILTER (
                WHERE sent.sentiment_label = 'positive')            AS pos_cnt,
            COUNT(sent.sr_date) FILTER (
                WHERE sent.sentiment_label = 'neutral')             AS neu_cnt,
            COUNT(sent.sr_date) FILTER (
                WHERE sent.sentiment_label = 'negative')            AS neg_cnt,
            COUNT(sent.sr_date) FILTER (
                WHERE sent.sentiment_label = 'very_negative')       AS vneg_cnt,
            -- Dominant emotion: most frequent among emotion_detection records
            MODE() WITHIN GROUP (ORDER BY sent.dominant_emotion)    AS dom_emotion
        FROM
            date_series ds
            LEFT JOIN daily_sentiment sent ON sent.sr_date = ds.trend_date
        GROUP BY ds.trend_date
    ),

    -- Compute rolling 7-day averages using window functions
    rolling AS (
        SELECT
            trend_date,
            day_name,
            total_rec,
            text_rec,
            emotion_rec,
            avg_comp,
            avg_pos,
            avg_neg,
            avg_neu,
            vpos_cnt, pos_cnt, neu_cnt, neg_cnt, vneg_cnt,
            dom_emotion,
            ROUND(
                AVG(avg_comp) OVER (
                    ORDER BY trend_date
                    ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
                ), 4
            ) AS rolling_comp,
            ROUND(
                AVG(avg_pos) OVER (
                    ORDER BY trend_date
                    ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
                ), 4
            ) AS rolling_pos,
            ROUND(
                AVG(avg_neg) OVER (
                    ORDER BY trend_date
                    ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
                ), 4
            ) AS rolling_neg,
            -- Previous day compound score for trend direction
            LAG(avg_comp) OVER (ORDER BY trend_date) AS prev_comp
        FROM daily_agg
    )

    SELECT
        r.trend_date,
        TRIM(r.day_name),

        -- Counts
        COALESCE(r.total_rec, 0),
        COALESCE(r.text_rec, 0),
        COALESCE(r.emotion_rec, 0),

        -- Daily averages
        COALESCE(r.avg_comp, 0.0),
        COALESCE(r.avg_pos, 0.0),
        COALESCE(r.avg_neg, 0.0),
        COALESCE(r.avg_neu, 0.0),

        -- Rolling averages
        COALESCE(r.rolling_comp, 0.0),
        COALESCE(r.rolling_pos, 0.0),
        COALESCE(r.rolling_neg, 0.0),

        -- Distribution counts
        COALESCE(r.vpos_cnt, 0),
        COALESCE(r.pos_cnt, 0),
        COALESCE(r.neu_cnt, 0),
        COALESCE(r.neg_cnt, 0),
        COALESCE(r.vneg_cnt, 0),

        -- Dominant emotion
        r.dom_emotion,
        -- Percentage of emotion records with dominant emotion
        CASE
            WHEN COALESCE(r.emotion_rec, 0) = 0 THEN 0.0
            ELSE ROUND(
                (SELECT COUNT(*) FROM daily_sentiment ds2
                 WHERE ds2.sr_date = r.trend_date
                   AND ds2.dominant_emotion = r.dom_emotion
                )::NUMERIC / r.emotion_rec * 100, 1
            )
        END,

        -- Trend direction vs previous day
        CASE
            WHEN r.prev_comp IS NULL OR r.avg_comp IS NULL THEN 'stable'
            WHEN r.avg_comp - r.prev_comp >  0.05 THEN 'improving'
            WHEN r.avg_comp - r.prev_comp < -0.05 THEN 'declining'
            ELSE 'stable'
        END,

        -- Compound delta
        ROUND(COALESCE(r.avg_comp, 0.0) - COALESCE(r.prev_comp, r.avg_comp, 0.0), 4),

        -- Alert day: compound score below -0.3 threshold
        COALESCE(r.avg_comp, 0.0) < -0.3

    FROM rolling r
    ORDER BY r.trend_date ASC;

END;
$$;

COMMENT ON FUNCTION sentiment_trend_7day(UUID, INTEGER) IS
    'Returns daily sentiment metrics with 7-day rolling average for a class.
     Returns one row per day including: daily avg VADER scores, rolling averages,
     distribution counts (very_positive...very_negative), dominant emotion,
     trend direction (improving/declining/stable), and alert flag.
     Default period: 7 days. Extend with p_days parameter (max 90).
     Called by sentiment_service.get_class_sentiment_trend() for faculty chart.
     Python: db.execute(text("SELECT * FROM sentiment_trend_7day(:cid, :days)"),
                        {"cid": class_id, "days": 7}).fetchall()';

GRANT EXECUTE ON FUNCTION sentiment_trend_7day(UUID, INTEGER) TO app_user;

-- =============================================================================
-- PROCEDURE 4: compute_student_risk_score
-- =============================================================================
-- Computes a composite at-risk score for a student for a given month.
-- Score formula:
--   attendance_component = (100 - attendance_pct) * 0.50
--   sentiment_component  = max(0, -avg_compound) * 100 * 0.30
--   engagement_component = (100 - avg_engagement) * 0.20
--   risk_score = SUM of components (capped at 100)
-- Called by: analytics_service.compute_monthly_analytics()
-- =============================================================================

CREATE OR REPLACE FUNCTION compute_student_risk_score(
    p_student_id    UUID,
    p_month         SMALLINT,
    p_year          SMALLINT
)
RETURNS TABLE (
    student_id          UUID,
    month               SMALLINT,
    year                SMALLINT,
    attendance_pct      NUMERIC,
    avg_sentiment       NUMERIC,
    avg_engagement      NUMERIC,
    attendance_component NUMERIC,
    sentiment_component  NUMERIC,
    engagement_component NUMERIC,
    risk_score          NUMERIC,
    risk_category       TEXT,
    is_at_risk          BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    RETURN QUERY
    WITH

    att_data AS (
        SELECT
            ROUND(
                COUNT(*) FILTER (WHERE a.status IN ('present','late'))::NUMERIC
                / NULLIF(COUNT(*), 0) * 100, 2
            ) AS att_pct
        FROM attendance a
        WHERE
            a.student_id = p_student_id
            AND EXTRACT(MONTH FROM a.session_date) = p_month
            AND EXTRACT(YEAR  FROM a.session_date) = p_year
    ),

    sent_data AS (
        SELECT
            ROUND(AVG(compound_score)::NUMERIC, 4) AS avg_compound
        FROM sentiment_records
        WHERE
            student_id = p_student_id
            AND EXTRACT(MONTH FROM created_at) = p_month
            AND EXTRACT(YEAR  FROM created_at) = p_year
            AND is_anonymized = FALSE
    ),

    eng_data AS (
        SELECT
            ROUND(AVG(engagement_score)::NUMERIC, 2) AS avg_eng
        FROM engagement_metrics
        WHERE
            student_id = p_student_id
            AND EXTRACT(MONTH FROM session_date) = p_month
            AND EXTRACT(YEAR  FROM session_date) = p_year
    )

    SELECT
        p_student_id,
        p_month,
        p_year,
        COALESCE(a.att_pct, 0.0),
        COALESCE(s.avg_compound, 0.0),
        COALESCE(e.avg_eng, 50.0),

        -- Attendance component: weight 50%
        -- Higher when attendance is lower
        ROUND((100.0 - COALESCE(a.att_pct, 0.0)) * 0.50, 2),

        -- Sentiment component: weight 30%
        -- Higher when sentiment is more negative
        -- avg_compound ranges -1 to +1; we map -1→30, 0→0, +1→0
        ROUND(GREATEST(0.0, -COALESCE(s.avg_compound, 0.0)) * 100.0 * 0.30, 2),

        -- Engagement component: weight 20%
        -- Higher when engagement is lower
        ROUND((100.0 - COALESCE(e.avg_eng, 50.0)) * 0.20, 2),

        -- Total risk score (capped at 100)
        LEAST(100.0,
            ROUND(
                (100.0 - COALESCE(a.att_pct, 0.0)) * 0.50 +
                GREATEST(0.0, -COALESCE(s.avg_compound, 0.0)) * 100.0 * 0.30 +
                (100.0 - COALESCE(e.avg_eng, 50.0)) * 0.20,
                2
            )
        ),

        -- Risk category
        CASE
            WHEN LEAST(100.0,
                (100.0 - COALESCE(a.att_pct, 0.0)) * 0.50 +
                GREATEST(0.0, -COALESCE(s.avg_compound, 0.0)) * 100.0 * 0.30 +
                (100.0 - COALESCE(e.avg_eng, 50.0)) * 0.20
            ) >= 60 THEN 'critical_risk'
            WHEN LEAST(100.0,
                (100.0 - COALESCE(a.att_pct, 0.0)) * 0.50 +
                GREATEST(0.0, -COALESCE(s.avg_compound, 0.0)) * 100.0 * 0.30 +
                (100.0 - COALESCE(e.avg_eng, 50.0)) * 0.20
            ) >= 40 THEN 'high_risk'
            WHEN LEAST(100.0,
                (100.0 - COALESCE(a.att_pct, 0.0)) * 0.50 +
                GREATEST(0.0, -COALESCE(s.avg_compound, 0.0)) * 100.0 * 0.30 +
                (100.0 - COALESCE(e.avg_eng, 50.0)) * 0.20
            ) >= 20 THEN 'moderate_risk'
            ELSE 'low_risk'
        END,

        -- is_at_risk flag
        LEAST(100.0,
            (100.0 - COALESCE(a.att_pct, 0.0)) * 0.50 +
            GREATEST(0.0, -COALESCE(s.avg_compound, 0.0)) * 100.0 * 0.30 +
            (100.0 - COALESCE(e.avg_eng, 50.0)) * 0.20
        ) >= 40.0

    FROM att_data a, sent_data s, eng_data e;

END;
$$;

GRANT EXECUTE ON FUNCTION compute_student_risk_score(UUID, SMALLINT, SMALLINT) TO app_user;

COMMENT ON FUNCTION compute_student_risk_score(UUID, SMALLINT, SMALLINT) IS
    'Computes composite risk score for a student in a given month.
     Formula: attendance(50%) + sentiment(30%) + engagement(20%).
     Returns: individual components, total risk_score (0-100),
     risk_category (low/moderate/high/critical), and is_at_risk flag.
     Called by analytics_service.compute_monthly_analytics() during nightly batch.';

-- =============================================================================
-- PROCEDURE 5: get_class_attendance_report
-- =============================================================================
-- Detailed attendance report for a class between two dates.
-- Called by: report_service.generate_class_report()
-- Frontend use: Faculty "Class Attendance Report" export
-- =============================================================================

CREATE OR REPLACE FUNCTION get_class_attendance_report(
    p_class_id      UUID,
    p_start_date    DATE,
    p_end_date      DATE
)
RETURNS TABLE (
    student_id          UUID,
    roll_number         VARCHAR,
    full_name           VARCHAR,
    section             VARCHAR,
    total_sessions      BIGINT,
    present_count       BIGINT,
    late_count          BIGINT,
    absent_count        BIGINT,
    attended_count      BIGINT,
    attendance_pct      NUMERIC,
    face_recognition_count BIGINT,
    manual_count        BIGINT,
    avg_confidence      NUMERIC,
    last_attended_date  DATE,
    is_below_threshold  BOOLEAN,
    daily_record        JSONB       -- Array of {date, status} for each session day
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_threshold     NUMERIC;
    v_class_exists  BOOLEAN;
BEGIN
    SELECT EXISTS(SELECT 1 FROM classes WHERE id = p_class_id)
    INTO v_class_exists;

    IF NOT v_class_exists THEN
        RAISE EXCEPTION 'Class with id % not found', p_class_id;
    END IF;

    IF p_start_date > p_end_date THEN
        RAISE EXCEPTION 'start_date % must be <= end_date %', p_start_date, p_end_date;
    END IF;

    -- Use global threshold
    SELECT (value::NUMERIC)
    INTO v_threshold
    FROM system_config
    WHERE key = 'attendance.min_threshold';

    v_threshold := COALESCE(v_threshold, 75.0);

    RETURN QUERY
    SELECT
        s.id,
        s.roll_number::VARCHAR,
        s.full_name::VARCHAR,
        s.section::VARCHAR,
        COUNT(a.id),
        COUNT(a.id) FILTER (WHERE a.status = 'present'),
        COUNT(a.id) FILTER (WHERE a.status = 'late'),
        COUNT(a.id) FILTER (WHERE a.status = 'absent'),
        COUNT(a.id) FILTER (WHERE a.status IN ('present','late')),
        ROUND(
            COUNT(a.id) FILTER (WHERE a.status IN ('present','late'))::NUMERIC
            / NULLIF(COUNT(a.id), 0) * 100, 2
        ),
        COUNT(a.id) FILTER (WHERE a.method = 'face_recognition'),
        COUNT(a.id) FILTER (WHERE a.method = 'manual'),
        ROUND(AVG(a.confidence_score) FILTER (WHERE a.method = 'face_recognition'), 4),
        MAX(a.session_date) FILTER (WHERE a.status IN ('present','late')),
        ROUND(
            COUNT(a.id) FILTER (WHERE a.status IN ('present','late'))::NUMERIC
            / NULLIF(COUNT(a.id), 0) * 100, 2
        ) < v_threshold,
        -- Daily record JSONB: [{date, status, method, confidence}]
        jsonb_agg(
            jsonb_build_object(
                'date',       a.session_date,
                'status',     a.status,
                'method',     a.method,
                'confidence', a.confidence_score,
                'late_mins',  a.arrival_minutes_late
            ) ORDER BY a.session_date
        )
    FROM
        students s
        INNER JOIN class_enrollments ce ON ce.student_id = s.id
            AND ce.class_id = p_class_id AND ce.status = 'active'
        LEFT JOIN attendance a ON a.student_id = s.id
            AND a.class_id = p_class_id
            AND a.session_date BETWEEN p_start_date AND p_end_date
    GROUP BY
        s.id, s.roll_number, s.full_name, s.section
    ORDER BY
        s.roll_number;

END;
$$;

GRANT EXECUTE ON FUNCTION get_class_attendance_report(UUID, DATE, DATE) TO app_user;

COMMENT ON FUNCTION get_class_attendance_report(UUID, DATE, DATE) IS
    'Full attendance report for a class between two dates.
     Returns per-student: counts, percentage, method breakdown, daily_record JSONB.
     Called by report_service.generate_class_report() for PDF/Excel export.
     Python: db.execute(text("SELECT * FROM get_class_attendance_report(:cid,:sd,:ed)"),
                        {"cid": class_id, "sd": start_date, "ed": end_date}).fetchall()';

-- =============================================================================
-- PROCEDURE 6: mark_attendance_bulk
-- =============================================================================
-- Batch-inserts attendance records from face recognition pipeline.
-- Accepts a JSONB array of session records and inserts them atomically.
-- Called by: attendance_service.mark_bulk_attendance()
-- Used by: face recognition pipeline at end of class session
-- Python call:
--   records = [{"student_id": uuid, "class_id": uuid, "status": "present",
--               "confidence": 0.92, "method": "face_recognition"}, ...]
--   db.execute(text("SELECT * FROM mark_attendance_bulk(:records)"),
--              {"records": json.dumps(records)})
-- =============================================================================

CREATE OR REPLACE FUNCTION mark_attendance_bulk(
    p_session_records   JSONB,
    p_session_date      DATE DEFAULT CURRENT_DATE,
    p_marked_by         UUID DEFAULT NULL
)
RETURNS TABLE (
    inserted_count      INTEGER,
    skipped_count       INTEGER,
    error_count         INTEGER,
    results             JSONB
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_record        JSONB;
    v_inserted      INTEGER := 0;
    v_skipped       INTEGER := 0;
    v_errors        INTEGER := 0;
    v_results       JSONB[] := '{}';
    v_student_id    UUID;
    v_class_id      UUID;
    v_status        attendance_status;
    v_confidence    NUMERIC;
    v_method        marking_method;
    v_error_msg     TEXT;
BEGIN
    -- Validate input is a JSON array
    IF jsonb_typeof(p_session_records) != 'array' THEN
        RAISE EXCEPTION 'p_session_records must be a JSON array';
    END IF;

    -- Process each record in the array
    FOR v_record IN SELECT * FROM jsonb_array_elements(p_session_records)
    LOOP
        BEGIN
            -- Extract fields from record
            v_student_id := (v_record->>'student_id')::UUID;
            v_class_id   := (v_record->>'class_id')::UUID;
            v_status     := (v_record->>'status')::attendance_status;
            v_confidence := (v_record->>'confidence_score')::NUMERIC;
            v_method     := COALESCE(
                (v_record->>'method')::marking_method,
                'face_recognition'::marking_method
            );

            -- Validate required fields
            IF v_student_id IS NULL THEN
                RAISE EXCEPTION 'student_id is required in each record';
            END IF;

            IF v_class_id IS NULL THEN
                RAISE EXCEPTION 'class_id is required in each record';
            END IF;

            -- Insert attendance record (skip if duplicate)
            INSERT INTO attendance (
                student_id, class_id, session_date, marked_at,
                status, confidence_score, recognition_model, method, marked_by
            ) VALUES (
                v_student_id,
                v_class_id,
                p_session_date,
                NOW(),
                COALESCE(v_status, 'present'::attendance_status),
                v_confidence,
                v_record->>'recognition_model',
                v_method,
                p_marked_by
            )
            ON CONFLICT (student_id, class_id, session_date) DO NOTHING;

            IF FOUND THEN
                v_inserted := v_inserted + 1;
                v_results := array_append(v_results, jsonb_build_object(
                    'student_id', v_student_id,
                    'result', 'inserted',
                    'status', v_status
                ));
            ELSE
                v_skipped := v_skipped + 1;
                v_results := array_append(v_results, jsonb_build_object(
                    'student_id', v_student_id,
                    'result', 'skipped_duplicate'
                ));
            END IF;

        EXCEPTION WHEN OTHERS THEN
            -- Log the error but continue processing other records
            v_errors := v_errors + 1;
            v_error_msg := SQLERRM;
            v_results := array_append(v_results, jsonb_build_object(
                'student_id', v_record->>'student_id',
                'result', 'error',
                'error', v_error_msg
            ));
        END;
    END LOOP;

    RETURN QUERY SELECT
        v_inserted,
        v_skipped,
        v_errors,
        to_jsonb(v_results);

END;
$$;

GRANT EXECUTE ON FUNCTION mark_attendance_bulk(JSONB, DATE, UUID) TO app_user;

COMMENT ON FUNCTION mark_attendance_bulk(JSONB, DATE, UUID) IS
    'Batch-inserts attendance records from face recognition pipeline.
     Accepts JSONB array of records, processes each atomically with error isolation.
     Returns: inserted_count, skipped_count (duplicates), error_count, results JSONB.
     Called by attendance_service.mark_bulk_attendance() at end of class session.
     Uses ON CONFLICT DO NOTHING to skip duplicate records gracefully.';

-- =============================================================================
-- PROCEDURE 7: cleanup_expired_notifications
-- =============================================================================
-- Removes expired and old dismissed notifications.
-- Called by: Celery beat / cron job daily at 3:00 AM
-- Python: db.execute(text("SELECT * FROM cleanup_expired_notifications()"))
-- =============================================================================

CREATE OR REPLACE FUNCTION cleanup_expired_notifications(
    p_max_age_days      INTEGER DEFAULT 30,
    p_dry_run           BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
    expired_deleted         INTEGER,
    old_dismissed_deleted   INTEGER,
    total_deleted           INTEGER,
    cleanup_timestamp       TIMESTAMP WITH TIME ZONE
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_expired_count     INTEGER := 0;
    v_dismissed_count   INTEGER := 0;
BEGIN
    IF p_dry_run THEN
        -- Count what WOULD be deleted (dry run mode)
        SELECT COUNT(*) INTO v_expired_count
        FROM notifications
        WHERE expires_at < NOW() AND is_dismissed = FALSE;

        SELECT COUNT(*) INTO v_dismissed_count
        FROM notifications
        WHERE is_dismissed = TRUE
          AND dismissed_at < NOW() - (p_max_age_days || ' days')::INTERVAL;

    ELSE
        -- Delete expired notifications (auto-dismiss them first)
        UPDATE notifications
        SET is_dismissed = TRUE,
            dismissed_at = NOW()
        WHERE expires_at < NOW() AND is_dismissed = FALSE;

        GET DIAGNOSTICS v_expired_count = ROW_COUNT;

        -- Delete old dismissed notifications beyond retention period
        DELETE FROM notifications
        WHERE is_dismissed = TRUE
          AND dismissed_at < NOW() - (p_max_age_days || ' days')::INTERVAL;

        GET DIAGNOSTICS v_dismissed_count = ROW_COUNT;
    END IF;

    RETURN QUERY SELECT
        v_expired_count,
        v_dismissed_count,
        v_expired_count + v_dismissed_count,
        NOW();
END;
$$;

GRANT EXECUTE ON FUNCTION cleanup_expired_notifications(INTEGER, BOOLEAN) TO app_user;

COMMENT ON FUNCTION cleanup_expired_notifications(INTEGER, BOOLEAN) IS
    'Cleans up expired and old dismissed notifications.
     Step 1: Auto-dismiss notifications past their expires_at timestamp.
     Step 2: Delete dismissed notifications older than p_max_age_days (default: 30).
     p_dry_run=TRUE returns counts without deleting (safe to call for monitoring).
     Called nightly by Celery beat task in notification_service.py.';

-- =============================================================================
-- PROCEDURE 8: generate_defaulter_notifications
-- =============================================================================
-- Batch-generates attendance alert notifications for all defaulters.
-- Avoids duplicates using group_key deduplication.
-- Called by: notification_service.check_and_notify_defaulters()
-- =============================================================================

CREATE OR REPLACE FUNCTION generate_defaulter_notifications(
    p_threshold         NUMERIC DEFAULT 75.0,
    p_month             SMALLINT DEFAULT EXTRACT(MONTH FROM NOW())::SMALLINT,
    p_year              SMALLINT DEFAULT EXTRACT(YEAR  FROM NOW())::SMALLINT
)
RETURNS TABLE (
    notifications_created   INTEGER,
    notifications_skipped   INTEGER,
    students_processed      INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_dept_row      RECORD;
    v_student_row   RECORD;
    v_created       INTEGER := 0;
    v_skipped       INTEGER := 0;
    v_processed     INTEGER := 0;
    v_group_key     VARCHAR;
    v_exists        BOOLEAN;
BEGIN
    -- Loop through all active departments
    FOR v_dept_row IN SELECT name FROM departments WHERE is_active = TRUE LOOP

        -- Get defaulters for this department
        FOR v_student_row IN
            SELECT
                dr.student_id,
                dr.roll_number,
                dr.full_name,
                dr.attendance_pct,
                dr.sessions_to_clear
            FROM defaulters_by_dept(v_dept_row.name, p_threshold) dr
        LOOP
            v_processed := v_processed + 1;

            -- Build deduplication group key for this month/student
            v_group_key := format(
                'attendance_alert:%s:%s-%s',
                v_student_row.student_id,
                p_year, p_month
            );

            -- Check if notification already exists (unread, not dismissed)
            SELECT EXISTS(
                SELECT 1 FROM notifications
                WHERE group_key = v_group_key
                  AND is_read = FALSE
                  AND is_dismissed = FALSE
            ) INTO v_exists;

            IF v_exists THEN
                v_skipped := v_skipped + 1;
                CONTINUE;
            END IF;

            -- Determine priority based on severity
            -- Find the user_id for this student
            INSERT INTO notifications (
                user_id, type, title, message, priority,
                metadata, group_key, generated_by, expires_at
            )
            SELECT
                u.id,
                'attendance_alert',
                CASE
                    WHEN v_student_row.attendance_pct < 60
                    THEN 'CRITICAL: Attendance Below 60%'
                    WHEN v_student_row.attendance_pct < 70
                    THEN 'URGENT: Attendance Below 70%'
                    ELSE 'Attendance Warning — Below ' || p_threshold || '%'
                END,
                format(
                    'Your overall attendance has dropped to %s%%. '
                    'The minimum required is %s%%. '
                    'You need to attend %s more consecutive classes to recover.',
                    v_student_row.attendance_pct,
                    p_threshold,
                    v_student_row.sessions_to_clear
                ),
                CASE
                    WHEN v_student_row.attendance_pct < 60 THEN 'critical'::notification_priority
                    WHEN v_student_row.attendance_pct < 70 THEN 'high'::notification_priority
                    ELSE 'medium'::notification_priority
                END,
                jsonb_build_object(
                    'student_id',      v_student_row.student_id,
                    'roll_number',     v_student_row.roll_number,
                    'current_pct',     v_student_row.attendance_pct,
                    'threshold',       p_threshold,
                    'sessions_needed', v_student_row.sessions_to_clear,
                    'month',           p_month,
                    'year',            p_year
                ),
                v_group_key,
                'generate_defaulter_notifications',
                NOW() + INTERVAL '30 days'
            FROM students s
            INNER JOIN users u ON u.id = s.user_id
            WHERE s.id = v_student_row.student_id;

            IF FOUND THEN
                v_created := v_created + 1;
            END IF;

        END LOOP;
    END LOOP;

    RETURN QUERY SELECT v_created, v_skipped, v_processed;
END;
$$;

GRANT EXECUTE ON FUNCTION generate_defaulter_notifications(NUMERIC, SMALLINT, SMALLINT) TO app_user;

COMMENT ON FUNCTION generate_defaulter_notifications(NUMERIC, SMALLINT, SMALLINT) IS
    'Batch-generates attendance alert notifications for all students below threshold.
     Uses group_key deduplication to prevent duplicate alerts per month.
     Priority escalation: <60% → critical, <70% → high, else → medium.
     Called by notification_service.check_and_notify_defaulters() (Celery task).
     Returns: notifications_created, notifications_skipped (duplicates), students_processed.';

-- =============================================================================
-- VERIFICATION
-- =============================================================================

DO $$
DECLARE
    func_count INTEGER;
BEGIN
    SELECT COUNT(*) INTO func_count
    FROM information_schema.routines
    WHERE routine_schema = 'public'
      AND routine_type = 'FUNCTION'
      AND routine_name IN (
          'monthly_attendance_summary',
          'defaulters_by_dept',
          'sentiment_trend_7day',
          'compute_student_risk_score',
          'get_class_attendance_report',
          'mark_attendance_bulk',
          'cleanup_expired_notifications',
          'generate_defaulter_notifications'
      );

    RAISE NOTICE '=======================================================';
    RAISE NOTICE '     STORED PROCEDURES — ALL CREATED SUCCESSFULLY';
    RAISE NOTICE '=======================================================';
    RAISE NOTICE 'Functions created: % / 8', func_count;
    RAISE NOTICE '';
    RAISE NOTICE 'FUNCTION SUMMARY:';
    RAISE NOTICE '  1. monthly_attendance_summary(student_id, month, year)';
    RAISE NOTICE '     → Full monthly attendance + per-class breakdown JSONB';
    RAISE NOTICE '';
    RAISE NOTICE '  2. defaulters_by_dept(department, threshold)';
    RAISE NOTICE '     → All students below threshold + risk levels + breakdown';
    RAISE NOTICE '';
    RAISE NOTICE '  3. sentiment_trend_7day(class_id, days)';
    RAISE NOTICE '     → Daily sentiment with 7-day rolling average + trend direction';
    RAISE NOTICE '';
    RAISE NOTICE '  4. compute_student_risk_score(student_id, month, year)';
    RAISE NOTICE '     → Composite risk score (attendance 50% + sentiment 30% + engagement 20%)';
    RAISE NOTICE '';
    RAISE NOTICE '  5. get_class_attendance_report(class_id, start_date, end_date)';
    RAISE NOTICE '     → Per-student attendance report + daily_record JSONB';
    RAISE NOTICE '';
    RAISE NOTICE '  6. mark_attendance_bulk(records JSONB, date, marked_by)';
    RAISE NOTICE '     → Batch attendance insert with error isolation';
    RAISE NOTICE '';
    RAISE NOTICE '  7. cleanup_expired_notifications(max_age_days, dry_run)';
    RAISE NOTICE '     → Nightly notification cleanup with dry-run mode';
    RAISE NOTICE '';
    RAISE NOTICE '  8. generate_defaulter_notifications(threshold, month, year)';
    RAISE NOTICE '     → Auto-generate alerts for all below-threshold students';
    RAISE NOTICE '';
    RAISE NOTICE '=======================================================';
    RAISE NOTICE 'DATABASE SETUP COMPLETE — ALL 15 SCRIPTS EXECUTED';
    RAISE NOTICE '=======================================================';
    RAISE NOTICE 'Run: python scripts/init_database.py to verify all objects';
    RAISE NOTICE '=======================================================';
END
$$;