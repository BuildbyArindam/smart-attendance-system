-- =============================================================================
-- FILE: /database/sql/08_create_sentiment_records.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure) + Member 3 (Sentiment Analysis)
-- DESCRIPTION: Sentiment analysis records table. Stores outputs from both the
--              NLP text analysis pipeline (VADER + DistilBERT) and the facial
--              emotion detection pipeline (FER + MTCNN + dlib).
--              Every sentiment analysis result — whether from text feedback,
--              real-time emotion detection, or surveys — is stored here.
--              This is the primary table for Member 3's ML pipeline outputs.
-- DEPENDENCIES:
--   - 03_create_students_table.sql
--   - 04_create_faculty_table.sql
--   - 05_create_classes_table.sql
-- USAGE: psql -U postgres -d smart_attendance_db -f 08_create_sentiment_records.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating sentiment_records table on database: %', current_database();
END $$;

-- =============================================================================
-- ENUM TYPE: emotion_label
-- The 7 basic emotions detected by FER2013 / FER library
-- =============================================================================

CREATE TYPE emotion_label AS ENUM (
    'angry',
    'disgust',
    'fear',
    'happy',
    'sad',
    'surprise',
    'neutral'
);

COMMENT ON TYPE emotion_label IS
    'The 7 basic emotions from Ekman''s model, as used by FER2013 dataset
     and the FER library (fer.FER). Used as dominant_emotion field.';

-- =============================================================================
-- TABLE: sentiment_records
-- =============================================================================
-- Polymorphic record: can store output from either the text pipeline or the
-- emotion detection pipeline, or both. The source field indicates which.
--
-- For TEXT_FEEDBACK (VADER + DistilBERT pipeline):
--   - text is populated with the student's written feedback
--   - positive_score, negative_score, neutral_score, compound_score are VADER scores
--   - sentiment_label is the classified label (very_positive...very_negative)
--   - bert_label and bert_confidence are from DistilBERT
--
-- For EMOTION_DETECTION (FER + MTCNN pipeline):
--   - text is NULL
--   - emotion_scores JSONB contains all 7 emotion probabilities
--   - dominant_emotion is the highest-probability emotion
--   - sentiment_label is the mapped sentiment (happy→positive, sad→negative, etc.)
--   - facial_action_units JSONB contains dlib landmark-derived action units
-- =============================================================================

CREATE TABLE IF NOT EXISTS sentiment_records (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- SOURCE / PIPELINE IDENTIFIER
    -- -------------------------------------------------------------------------

    -- Which input channel and pipeline generated this record
    source              sentiment_source NOT NULL,

    -- -------------------------------------------------------------------------
    -- TEXT INPUT (NLP pipeline only)
    -- -------------------------------------------------------------------------

    -- The original input text (student feedback, survey response, chat message)
    -- NULL for emotion_detection records (no text input)
    -- Max 10,000 characters to prevent abuse
    text                TEXT            NULL,

    -- Cleaned/preprocessed version of the text (after stopword removal, etc.)
    -- Stored for debugging the NLP pipeline
    processed_text      TEXT            NULL,

    -- Language of the text (ISO 639-1 code, e.g., "en", "hi")
    -- Detected automatically by langdetect
    text_language       VARCHAR(10)     NULL DEFAULT 'en',

    -- -------------------------------------------------------------------------
    -- SENTIMENT CLASSIFICATION OUTPUT
    -- -------------------------------------------------------------------------

    -- Final classified sentiment label (from VADER compound score mapping)
    -- Mapping: >= 0.5 → very_positive, 0.1-0.49 → positive, etc.
    sentiment_label     sentiment_label NOT NULL,

    -- -------------------------------------------------------------------------
    -- VADER SCORE OUTPUTS (for text_feedback source)
    -- These are the raw VADER SentimentIntensityAnalyzer scores
    -- All scores are between 0.0 and 1.0 (except compound: -1.0 to 1.0)
    -- -------------------------------------------------------------------------

    -- Positive sentiment proportion (0.0 to 1.0)
    positive_score      NUMERIC(7, 6)   NOT NULL DEFAULT 0.000000,

    -- Negative sentiment proportion (0.0 to 1.0)
    negative_score      NUMERIC(7, 6)   NOT NULL DEFAULT 0.000000,

    -- Neutral sentiment proportion (0.0 to 1.0)
    neutral_score       NUMERIC(7, 6)   NOT NULL DEFAULT 0.000000,

    -- VADER compound score (-1.0 to 1.0): normalized weighted composite
    -- Most important VADER score. Used for sentiment_label classification.
    compound_score      NUMERIC(7, 6)   NOT NULL DEFAULT 0.000000,

    -- -------------------------------------------------------------------------
    -- DISTILBERT / TRANSFORMER MODEL OUTPUT
    -- DistilBERT fine-tuned on SST-2 or custom dataset
    -- -------------------------------------------------------------------------

    -- DistilBERT classification label ("POSITIVE", "NEGATIVE")
    -- NULL for emotion_detection records
    bert_label          VARCHAR(20)     NULL,

    -- DistilBERT softmax confidence score (0.0 to 1.0)
    bert_confidence     NUMERIC(7, 6)   NULL,

    -- -------------------------------------------------------------------------
    -- OVERALL PIPELINE CONFIDENCE
    -- Combined confidence from all models in the pipeline
    -- -------------------------------------------------------------------------

    -- Overall confidence in the sentiment_label classification (0.0 to 1.0)
    confidence          NUMERIC(7, 6)   NOT NULL DEFAULT 0.000000,

    -- -------------------------------------------------------------------------
    -- FACIAL EMOTION DETECTION OUTPUT (for emotion_detection source)
    -- -------------------------------------------------------------------------

    -- All 7 FER emotion probabilities as JSONB
    -- Example: {"angry": 0.02, "disgust": 0.01, "fear": 0.03,
    --           "happy": 0.85, "sad": 0.04, "surprise": 0.03, "neutral": 0.02}
    emotion_scores      JSONB           NULL,

    -- The highest-probability emotion from FER output
    dominant_emotion    emotion_label   NULL,

    -- Confidence of the dominant emotion classification
    emotion_confidence  NUMERIC(7, 6)   NULL,

    -- -------------------------------------------------------------------------
    -- DLIB FACIAL LANDMARK FEATURES
    -- From 68-point landmark analysis (Member 2's dlib pipeline)
    -- -------------------------------------------------------------------------

    -- Action unit approximations from dlib landmarks
    -- Example: {"AU01": 0.3, "AU04": 0.1, "AU06": 0.8, "AU12": 0.9}
    -- AU12 = lip corner puller (smile), AU04 = brow lowerer (anger)
    facial_action_units JSONB           NULL,

    -- Valence (positive/negative) derived from facial features (-1.0 to 1.0)
    facial_valence      NUMERIC(5, 4)   NULL,

    -- Arousal (calm/excited) derived from facial features (0.0 to 1.0)
    facial_arousal      NUMERIC(5, 4)   NULL,

    -- -------------------------------------------------------------------------
    -- MEDIAPIPE BODY LANGUAGE FEATURES
    -- From MediaPipe pose estimation (body language analysis)
    -- -------------------------------------------------------------------------

    -- Body language classification from MediaPipe pose landmarks
    -- Example: {"posture": "engaged", "head_tilt": -5.2, "shoulder_tension": 0.3}
    body_language_data  JSONB           NULL,

    -- Body language engagement score derived from pose (0.0 to 1.0)
    engagement_from_pose NUMERIC(5, 4)  NULL,

    -- -------------------------------------------------------------------------
    -- CONTEXTUAL ASSOCIATIONS
    -- All FKs are nullable — a sentiment record can be linked to any combination
    -- of student, class, and/or faculty, or none (e.g., anonymous feedback)
    -- -------------------------------------------------------------------------

    -- Associated student (NULL for anonymous feedback)
    student_id          UUID            NULL,

    -- Associated class (NULL for general system feedback)
    class_id            UUID            NULL,

    -- Associated faculty (NULL if not class-specific)
    faculty_id          UUID            NULL,

    -- Session date for emotion detection records (which class session)
    session_date        DATE            NULL,

    -- -------------------------------------------------------------------------
    -- MODEL VERSIONING
    -- Tracks which version of the sentiment pipeline generated this record
    -- Allows filtering by model version for A/B testing and accuracy audits
    -- -------------------------------------------------------------------------

    -- Version string for the sentiment analysis pipeline
    -- e.g., "vader_v1.3+distilbert_sst2_v1", "fer_mtcnn_v2+dlib_v1"
    model_version       VARCHAR(100)    NOT NULL DEFAULT 'vader_v1.3',

    -- -------------------------------------------------------------------------
    -- PROCESSING METADATA
    -- -------------------------------------------------------------------------

    -- Time taken to process this input (milliseconds)
    processing_time_ms  INTEGER         NULL,

    -- Was this record flagged for human review?
    -- Set TRUE when: confidence < 0.60, or conflicting model outputs
    is_flagged          BOOLEAN         NOT NULL DEFAULT FALSE,

    -- Reason for flagging
    flag_reason         TEXT            NULL,

    -- Was this record reviewed and verified by a human?
    is_verified         BOOLEAN         NOT NULL DEFAULT FALSE,

    -- Who verified it and when
    verified_by         UUID            NULL,
    verified_at         TIMESTAMP WITH TIME ZONE NULL,

    -- -------------------------------------------------------------------------
    -- ANONYMIZATION SUPPORT (GDPR compliance)
    -- -------------------------------------------------------------------------

    -- Set to TRUE when student account is deleted but record must be kept
    -- for analytics. When TRUE, student_id is set to NULL.
    is_anonymized       BOOLEAN         NOT NULL DEFAULT FALSE,

    -- -------------------------------------------------------------------------
    -- CREATION TIMESTAMP
    -- (No updated_at: sentiment records are immutable after creation)
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Text must be provided for text_feedback, survey, chat_message sources
    CONSTRAINT chk_sentiment_text_required_for_text_source
        CHECK (
            source NOT IN ('text_feedback', 'survey', 'chat_message') OR
            (text IS NOT NULL AND LENGTH(TRIM(text)) > 0)
        ),

    -- Text must not be too long (10,000 char limit)
    CONSTRAINT chk_sentiment_text_max_length
        CHECK (text IS NULL OR LENGTH(text) <= 10000),

    -- VADER scores must be in valid ranges (0.0 to 1.0)
    CONSTRAINT chk_sentiment_positive_score_range
        CHECK (positive_score BETWEEN 0.000000 AND 1.000000),

    CONSTRAINT chk_sentiment_negative_score_range
        CHECK (negative_score BETWEEN 0.000000 AND 1.000000),

    CONSTRAINT chk_sentiment_neutral_score_range
        CHECK (neutral_score BETWEEN 0.000000 AND 1.000000),

    -- VADER compound score range (-1.0 to 1.0)
    CONSTRAINT chk_sentiment_compound_score_range
        CHECK (compound_score BETWEEN -1.000000 AND 1.000000),

    -- Confidence must be in valid range
    CONSTRAINT chk_sentiment_confidence_range
        CHECK (confidence BETWEEN 0.000000 AND 1.000000),

    -- DistilBERT confidence must be valid if provided
    CONSTRAINT chk_sentiment_bert_confidence_range
        CHECK (bert_confidence IS NULL OR bert_confidence BETWEEN 0.000000 AND 1.000000),

    -- Processing time must be non-negative
    CONSTRAINT chk_sentiment_processing_time_non_negative
        CHECK (processing_time_ms IS NULL OR processing_time_ms >= 0),

    -- Emotion scores must be a JSON object if provided
    CONSTRAINT chk_sentiment_emotion_scores_is_object
        CHECK (emotion_scores IS NULL OR jsonb_typeof(emotion_scores) = 'object'),

    -- Facial valence must be in range
    CONSTRAINT chk_sentiment_facial_valence_range
        CHECK (facial_valence IS NULL OR facial_valence BETWEEN -1.0 AND 1.0),

    -- Facial arousal must be in range
    CONSTRAINT chk_sentiment_facial_arousal_range
        CHECK (facial_arousal IS NULL OR facial_arousal BETWEEN 0.0 AND 1.0),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------

    CONSTRAINT fk_sentiment_student_id
        FOREIGN KEY (student_id)
        REFERENCES students(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE,

    CONSTRAINT fk_sentiment_class_id
        FOREIGN KEY (class_id)
        REFERENCES classes(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE,

    CONSTRAINT fk_sentiment_faculty_id
        FOREIGN KEY (faculty_id)
        REFERENCES faculty(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE,

    CONSTRAINT fk_sentiment_verified_by
        FOREIGN KEY (verified_by)
        REFERENCES users(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE
);

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Student sentiment history (most common query: student's sentiment over time)
CREATE INDEX IF NOT EXISTS idx_sentiment_student_id
    ON sentiment_records (student_id, created_at DESC)
    WHERE student_id IS NOT NULL;

COMMENT ON INDEX idx_sentiment_student_id IS
    'Student sentiment history ordered by date. Used in student profile
     dashboard to show sentiment trend over time.';

-- Class sentiment analysis (faculty: how does my class feel about the subject)
CREATE INDEX IF NOT EXISTS idx_sentiment_class_id
    ON sentiment_records (class_id, created_at DESC)
    WHERE class_id IS NOT NULL;

COMMENT ON INDEX idx_sentiment_class_id IS
    'Class-level sentiment aggregation. Used in faculty dashboard to show
     average sentiment for a specific class.';

-- Source filter (separate text feedback from emotion detection queries)
CREATE INDEX IF NOT EXISTS idx_sentiment_source
    ON sentiment_records (source, created_at DESC);

COMMENT ON INDEX idx_sentiment_source IS
    'Filter by input source. Used to separate NLP pipeline outputs from
     emotion detection outputs in analytics.';

-- Sentiment label filter (find negative/very_negative records for alerts)
CREATE INDEX IF NOT EXISTS idx_sentiment_label
    ON sentiment_records (sentiment_label, created_at DESC);

COMMENT ON INDEX idx_sentiment_label IS
    'Filter by sentiment classification. Used for alert triggers:
     "Find all very_negative sentiment records in last 7 days."';

-- Date range queries (trend analysis)
CREATE INDEX IF NOT EXISTS idx_sentiment_created_at
    ON sentiment_records (created_at DESC);

COMMENT ON INDEX idx_sentiment_created_at IS
    'Time-series queries for sentiment trends. Used in analytics charts.';

-- Negative sentiment alert index
CREATE INDEX IF NOT EXISTS idx_sentiment_negative_alerts
    ON sentiment_records (student_id, class_id, created_at DESC)
    WHERE sentiment_label IN ('negative', 'very_negative')
      AND is_flagged = FALSE;

COMMENT ON INDEX idx_sentiment_negative_alerts IS
    'Partial index for unflagged negative sentiment records.
     Used by notification_service to trigger low-sentiment alerts.';

-- Dominant emotion filter (emotion detection analytics)
CREATE INDEX IF NOT EXISTS idx_sentiment_dominant_emotion
    ON sentiment_records (dominant_emotion, created_at DESC)
    WHERE dominant_emotion IS NOT NULL;

COMMENT ON INDEX idx_sentiment_dominant_emotion IS
    'Filter emotion detection records by dominant emotion.
     Used for "happy/sad/angry class distribution" analytics.';

-- Model version index (A/B testing and accuracy comparison)
CREATE INDEX IF NOT EXISTS idx_sentiment_model_version
    ON sentiment_records (model_version, created_at DESC);

COMMENT ON INDEX idx_sentiment_model_version IS
    'Filter by pipeline version for model comparison and accuracy audits.';

-- GIN index on emotion_scores JSONB for complex emotion queries
CREATE INDEX IF NOT EXISTS idx_sentiment_emotion_scores_gin
    ON sentiment_records USING GIN (emotion_scores)
    WHERE emotion_scores IS NOT NULL;

COMMENT ON INDEX idx_sentiment_emotion_scores_gin IS
    'GIN index for complex JSONB emotion score queries.
     Supports: WHERE emotion_scores ->> ''happy'' > ''0.8''.';

-- Faculty sentiment monitoring
CREATE INDEX IF NOT EXISTS idx_sentiment_faculty_id
    ON sentiment_records (faculty_id, created_at DESC)
    WHERE faculty_id IS NOT NULL;

COMMENT ON INDEX idx_sentiment_faculty_id IS
    'Faculty-level sentiment aggregation for HOD dashboards.';

-- =============================================================================
-- VIEW: Aggregated sentiment per student per class
-- =============================================================================

CREATE OR REPLACE VIEW v_sentiment_summary AS
SELECT
    sr.student_id,
    sr.class_id,
    sr.session_date,
    c.subject_name,
    c.subject_code,
    COUNT(*)                                                    AS total_records,
    COUNT(*) FILTER (WHERE sr.source = 'text_feedback')         AS text_records,
    COUNT(*) FILTER (WHERE sr.source = 'emotion_detection')     AS emotion_records,
    ROUND(AVG(sr.compound_score)::NUMERIC, 4)                   AS avg_compound_score,
    ROUND(AVG(sr.positive_score)::NUMERIC, 4)                   AS avg_positive,
    ROUND(AVG(sr.negative_score)::NUMERIC, 4)                   AS avg_negative,
    ROUND(AVG(sr.neutral_score)::NUMERIC, 4)                    AS avg_neutral,
    ROUND(AVG(sr.confidence)::NUMERIC, 4)                       AS avg_confidence,
    -- Most frequent sentiment label for this student/class combination
    MODE() WITHIN GROUP (ORDER BY sr.sentiment_label)           AS dominant_sentiment,
    -- Most frequent emotion for emotion detection records
    MODE() WITHIN GROUP (ORDER BY sr.dominant_emotion)          AS dominant_emotion,
    MAX(sr.created_at)                                          AS last_recorded_at
FROM
    sentiment_records sr
    LEFT JOIN classes c ON c.id = sr.class_id
WHERE
    sr.is_anonymized = FALSE
GROUP BY
    sr.student_id,
    sr.class_id,
    sr.session_date,
    c.subject_name,
    c.subject_code;

COMMENT ON VIEW v_sentiment_summary IS
    'Aggregated sentiment scores per student per class per session.
     Returns average VADER scores and dominant sentiment/emotion labels.
     Used by analytics_service.py and student/faculty dashboards.';

GRANT SELECT ON v_sentiment_summary TO app_user;

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON sentiment_records TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE sentiment_records IS
    'Sentiment analysis output table. Stores results from both NLP text pipeline
     (VADER + DistilBERT) and facial emotion detection pipeline (FER + MTCNN + dlib).
     Source field distinguishes between text_feedback (NLP) and emotion_detection (vision).
     All FK associations (student, class, faculty) are nullable to support anonymous feedback.
     Records are immutable after creation (no updated_at) for audit integrity.
     Member 3 writes to this table via sentiment_service.py.';

COMMENT ON COLUMN sentiment_records.source IS
    'Input channel: text_feedback (student wrote feedback), emotion_detection
     (real-time webcam analysis), survey (structured form), chat_message (in-app).';

COMMENT ON COLUMN sentiment_records.compound_score IS
    'VADER compound score range: -1.0 (most negative) to +1.0 (most positive).
     Thresholds: >=0.5 very_positive, 0.1-0.49 positive, -0.1 to 0.09 neutral,
     -0.49 to -0.1 negative, <=-0.5 very_negative.';

COMMENT ON COLUMN sentiment_records.emotion_scores IS
    'JSONB object with FER probabilities for all 7 emotions.
     Keys: angry, disgust, fear, happy, sad, surprise, neutral.
     Values: float 0.0-1.0, all values sum to ~1.0.
     NULL for text_feedback records.';

COMMENT ON COLUMN sentiment_records.model_version IS
    'Pipeline version string for model tracking and A/B testing.
     Format: "{nlp_model}_{nlp_version}+{vision_model}_{vision_version}".
     Update in sentiment_config.py when models are upgraded.';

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
    WHERE table_name = 'sentiment_records' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'sentiment_records' AND schemaname = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: sentiment_records — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'View v_sentiment_summary: CREATED';
    RAISE NOTICE 'Next step: Run 09_create_engagement_table.sql';
    RAISE NOTICE '========================================';
END
$$;