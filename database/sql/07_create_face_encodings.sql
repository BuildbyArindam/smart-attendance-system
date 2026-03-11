-- =============================================================================
-- FILE: /database/sql/07_create_face_encodings.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure)
-- DESCRIPTION: Face encoding metadata table. Stores the location of face
--              encoding files (numpy arrays) on disk along with quality
--              metrics and versioning info. The actual encoding data
--              (128-d/512-d float arrays) is stored as .pkl/.npy files
--              on disk, NOT in the database (too large for DB storage).
--              This table tracks: where the file is, when it was created,
--              how many face samples were used, and the quality score.
-- DEPENDENCIES: 03_create_students_table.sql (students table must exist)
-- USAGE: psql -U postgres -d smart_attendance_db -f 07_create_face_encodings.sql
-- =============================================================================

\connect smart_attendance_db;

DO $$
BEGIN
    RAISE NOTICE 'Creating face_encodings table on database: %', current_database();
END $$;

-- =============================================================================
-- TABLE: face_encodings
-- =============================================================================
-- One row per student — stores metadata about their face encoding file.
-- The actual 128-dimensional or 512-dimensional face embedding vectors
-- are stored as .pkl (pickle) or .npy (numpy) files on disk.
-- File path format: /backend/data/face_encodings/{student_id}/{version}.pkl
--
-- When a student's face is re-registered, a new version is created and
-- this record is updated. Old versions are archived, not deleted.
-- =============================================================================

CREATE TABLE IF NOT EXISTS face_encodings (

    -- -------------------------------------------------------------------------
    -- PRIMARY KEY
    -- -------------------------------------------------------------------------
    id                  UUID            PRIMARY KEY DEFAULT uuid_generate_v4(),

    -- -------------------------------------------------------------------------
    -- STUDENT REFERENCE (One-to-One: each student has at most one active encoding)
    -- -------------------------------------------------------------------------

    -- Foreign key to students.id — UNIQUE ensures one encoding per student
    student_id          UUID            NOT NULL,

    -- -------------------------------------------------------------------------
    -- FILE STORAGE
    -- -------------------------------------------------------------------------

    -- Path to the primary encoding file on disk
    -- Format: /backend/data/face_encodings/{student_id}/encoding_v{version}.pkl
    -- This file contains: {"encoding": np.array, "metadata": {...}}
    encoding_path       TEXT            NOT NULL,

    -- Directory containing all versions for this student
    -- Format: /backend/data/face_encodings/{student_id}/
    encoding_dir        TEXT            NOT NULL,

    -- -------------------------------------------------------------------------
    -- VERSIONING
    -- -------------------------------------------------------------------------

    -- Version counter: incremented each time face is re-registered
    -- Starts at 1, never reset to 0
    encoding_version    SMALLINT        NOT NULL DEFAULT 1,

    -- String version label for display (e.g., "v1", "v2_updated_2024_01_15")
    version_label       VARCHAR(50)     NOT NULL DEFAULT 'v1',

    -- -------------------------------------------------------------------------
    -- ENCODING QUALITY METRICS
    -- -------------------------------------------------------------------------

    -- Number of face images/samples used to generate this encoding
    -- More samples = more robust recognition (ideal: 5-10 samples)
    sample_count        SMALLINT        NOT NULL DEFAULT 1,

    -- Quality score of the encoding (0.00 to 1.00)
    -- Calculated by face registration pipeline based on:
    -- - Image sharpness (blur detection)
    -- - Face size (must be > minimum pixels)
    -- - Lighting consistency
    -- - Angle variation across samples
    -- >= 0.80: excellent quality
    -- 0.60-0.79: acceptable quality
    -- < 0.60: poor quality (flag for re-registration)
    quality_score       NUMERIC(5, 4)   NOT NULL DEFAULT 0.00,

    -- -------------------------------------------------------------------------
    -- ENCODING TECHNICAL DETAILS
    -- -------------------------------------------------------------------------

    -- Which face recognition model generated this encoding
    -- e.g., "dlib_resnet_v1", "deepface_arcface", "facenet_512d"
    model_used          VARCHAR(100)    NOT NULL DEFAULT 'dlib_resnet_v1',

    -- Dimensionality of the embedding vector
    -- dlib: 128, FaceNet: 128 or 512, ArcFace: 512
    embedding_dimensions INTEGER        NOT NULL DEFAULT 128,

    -- Hash of the encoding file content (SHA-256)
    -- Used to detect file corruption or unauthorized modification
    file_hash           VARCHAR(64)     NULL,

    -- File size in bytes (for storage monitoring)
    file_size_bytes     INTEGER         NULL,

    -- -------------------------------------------------------------------------
    -- REGISTRATION SESSION METADATA
    -- -------------------------------------------------------------------------

    -- Which camera/device was used for registration
    -- e.g., "webcam-lab-A201", "mobile-upload", "admin-upload"
    registration_device VARCHAR(100)    NULL,

    -- Which user performed/approved the registration
    -- Usually admin or faculty who processed the student's enrollment
    registered_by       UUID            NULL,

    -- Source of face images: "live_capture", "photo_upload", "id_card"
    registration_source VARCHAR(50)     NOT NULL DEFAULT 'live_capture',

    -- Number of times this encoding has been used for recognition
    -- Incremented by face recognition pipeline on each match attempt
    -- Used for analytics: "how many attendance markings via face recognition"
    usage_count         INTEGER         NOT NULL DEFAULT 0,

    -- Last time this encoding was successfully used for attendance
    last_used_at        TIMESTAMP WITH TIME ZONE NULL,

    -- -------------------------------------------------------------------------
    -- STATUS FLAGS
    -- -------------------------------------------------------------------------

    -- Whether this encoding is active and should be used for recognition
    -- FALSE = encoding exists but is disabled (e.g., quality too low)
    is_active           BOOLEAN         NOT NULL DEFAULT TRUE,

    -- Whether a re-registration has been requested
    -- Set to TRUE by admin when current quality is poor
    reregistration_requested BOOLEAN   NOT NULL DEFAULT FALSE,

    -- Reason for re-registration request (if applicable)
    reregistration_reason TEXT         NULL,

    -- -------------------------------------------------------------------------
    -- BACKUP / ARCHIVE
    -- -------------------------------------------------------------------------

    -- Path to backup of previous encoding version (before re-registration)
    -- Format: /backend/data/face_encodings/{student_id}/archive/v{n-1}.pkl
    previous_encoding_path TEXT        NULL,

    -- -------------------------------------------------------------------------
    -- AUDIT TIMESTAMPS
    -- -------------------------------------------------------------------------
    created_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),

    -- -------------------------------------------------------------------------
    -- CONSTRAINTS
    -- -------------------------------------------------------------------------

    -- Each student can have only ONE active encoding record
    CONSTRAINT uq_face_encodings_student_id
        UNIQUE (student_id),

    -- Encoding path must be a valid file path (non-empty)
    CONSTRAINT chk_face_encodings_path_not_empty
        CHECK (LENGTH(TRIM(encoding_path)) > 0),

    -- Version must be positive
    CONSTRAINT chk_face_encodings_version_positive
        CHECK (encoding_version >= 1),

    -- Sample count must be at least 1
    CONSTRAINT chk_face_encodings_sample_count
        CHECK (sample_count >= 1),

    -- Quality score must be in valid range
    CONSTRAINT chk_face_encodings_quality_range
        CHECK (quality_score BETWEEN 0.0000 AND 1.0000),

    -- Embedding dimensions must be a common valid value
    CONSTRAINT chk_face_encodings_embedding_dims
        CHECK (embedding_dimensions IN (128, 256, 512, 1024)),

    -- Usage count must be non-negative
    CONSTRAINT chk_face_encodings_usage_count_non_negative
        CHECK (usage_count >= 0),

    -- File hash must be exactly 64 hex characters (SHA-256) if provided
    CONSTRAINT chk_face_encodings_file_hash_format
        CHECK (file_hash IS NULL OR file_hash ~ '^[0-9a-f]{64}$'),

    -- File size must be positive if provided
    CONSTRAINT chk_face_encodings_file_size_positive
        CHECK (file_size_bytes IS NULL OR file_size_bytes > 0),

    -- -------------------------------------------------------------------------
    -- FOREIGN KEY CONSTRAINTS
    -- -------------------------------------------------------------------------

    CONSTRAINT fk_face_encodings_student_id
        FOREIGN KEY (student_id)
        REFERENCES students(id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_face_encodings_registered_by
        FOREIGN KEY (registered_by)
        REFERENCES users(id)
        ON DELETE SET NULL
        ON UPDATE CASCADE
);

-- =============================================================================
-- INDEXES
-- =============================================================================

-- Primary lookup: find encoding by student_id (face recognition pipeline)
CREATE UNIQUE INDEX IF NOT EXISTS idx_face_encodings_student_id
    ON face_encodings (student_id)
    WHERE is_active = TRUE;

COMMENT ON INDEX idx_face_encodings_student_id IS
    'Unique index on student_id for active encodings. Used by face recognition
     pipeline to fetch encoding path: SELECT encoding_path WHERE student_id=X.';

-- Active encodings only (face recognition pipeline loads all active encodings)
CREATE INDEX IF NOT EXISTS idx_face_encodings_is_active
    ON face_encodings (is_active, quality_score DESC)
    WHERE is_active = TRUE;

COMMENT ON INDEX idx_face_encodings_is_active IS
    'Fetches all active encodings ordered by quality score.
     Used at system startup to pre-load all face encodings into memory.';

-- Quality-based queries (admin: find students needing re-registration)
CREATE INDEX IF NOT EXISTS idx_face_encodings_quality_score
    ON face_encodings (quality_score ASC)
    WHERE is_active = TRUE AND quality_score < 0.60;

COMMENT ON INDEX idx_face_encodings_quality_score IS
    'Partial index for low-quality encodings needing re-registration.
     Used in admin dashboard to show re-registration queue.';

-- Model version queries (for re-encoding after model upgrade)
CREATE INDEX IF NOT EXISTS idx_face_encodings_model_used
    ON face_encodings (model_used);

COMMENT ON INDEX idx_face_encodings_model_used IS
    'Find all encodings using a specific model version.
     Used when upgrading face recognition model to re-encode all students.';

-- Re-registration queue
CREATE INDEX IF NOT EXISTS idx_face_encodings_reregistration
    ON face_encodings (reregistration_requested, created_at DESC)
    WHERE reregistration_requested = TRUE;

COMMENT ON INDEX idx_face_encodings_reregistration IS
    'Partial index for students awaiting re-registration.
     Used in admin face registration management panel.';

-- Usage analytics
CREATE INDEX IF NOT EXISTS idx_face_encodings_last_used
    ON face_encodings (last_used_at DESC NULLS LAST)
    WHERE is_active = TRUE;

COMMENT ON INDEX idx_face_encodings_last_used IS
    'Analytics: find encodings that have never been used or not used recently.
     Helps identify students who never attended face recognition sessions.';

-- =============================================================================
-- TRIGGER: Auto-update updated_at
-- =============================================================================

CREATE TRIGGER trg_face_encodings_set_updated_at
    BEFORE UPDATE ON face_encodings
    FOR EACH ROW
    EXECUTE FUNCTION trigger_set_updated_at();

COMMENT ON TRIGGER trg_face_encodings_set_updated_at ON face_encodings IS
    'Automatically updates updated_at on any row modification.';

-- =============================================================================
-- TRIGGER: Sync students.face_registered flag
-- When a face_encodings row is inserted or activated, mark student as registered
-- When deactivated, mark student as unregistered
-- =============================================================================

CREATE OR REPLACE FUNCTION trigger_sync_student_face_registered()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.is_active = TRUE THEN
        -- New active encoding inserted: mark student as face-registered
        UPDATE students
        SET face_registered = TRUE,
            face_registered_at = NOW(),
            updated_at = NOW()
        WHERE id = NEW.student_id;

    ELSIF TG_OP = 'UPDATE' THEN
        IF NEW.is_active = TRUE AND OLD.is_active = FALSE THEN
            -- Encoding reactivated
            UPDATE students
            SET face_registered = TRUE,
                face_registered_at = NOW(),
                updated_at = NOW()
            WHERE id = NEW.student_id;

        ELSIF NEW.is_active = FALSE AND OLD.is_active = TRUE THEN
            -- Encoding deactivated: mark student as not face-registered
            UPDATE students
            SET face_registered = FALSE,
                face_registered_at = NULL,
                updated_at = NOW()
            WHERE id = NEW.student_id;
        END IF;

    ELSIF TG_OP = 'DELETE' THEN
        -- Encoding deleted: mark student as not face-registered
        UPDATE students
        SET face_registered = FALSE,
            face_registered_at = NULL,
            updated_at = NOW()
        WHERE id = OLD.student_id;
    END IF;

    RETURN COALESCE(NEW, OLD);
END;
$$;

COMMENT ON FUNCTION trigger_sync_student_face_registered() IS
    'Keeps students.face_registered in sync with face_encodings.is_active.
     When an encoding is activated, student is marked as registered.
     When deactivated or deleted, student is marked as unregistered.';

CREATE TRIGGER trg_face_encodings_sync_student_flag
    AFTER INSERT OR UPDATE OF is_active OR DELETE ON face_encodings
    FOR EACH ROW
    EXECUTE FUNCTION trigger_sync_student_face_registered();

COMMENT ON TRIGGER trg_face_encodings_sync_student_flag ON face_encodings IS
    'Automatically syncs students.face_registered flag based on encoding status.';

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================

GRANT SELECT, INSERT, UPDATE ON face_encodings TO app_user;

-- =============================================================================
-- TABLE & COLUMN COMMENTS
-- =============================================================================

COMMENT ON TABLE face_encodings IS
    'Face encoding metadata table. One row per student (UNIQUE student_id).
     The actual encoding vectors (.pkl/.npy files) are stored on disk,
     not in the database (too large for DB storage at 128-512 dimensions).
     This table tracks: encoding file path, version, quality score, usage count.
     Triggers keep students.face_registered in sync automatically.
     Related: students (parent), users (registered_by FK).';

COMMENT ON COLUMN face_encodings.encoding_path IS
    'Absolute path to the .pkl file containing the face embedding array.
     Format: /backend/data/face_encodings/{student_id}/encoding_v{n}.pkl
     Load with: import pickle; encoding = pickle.load(open(path, "rb"))';

COMMENT ON COLUMN face_encodings.quality_score IS
    'Composite quality score 0.0-1.0 calculated by registration pipeline.
     Based on: image sharpness, face size, lighting, angle variation.
     Thresholds: >=0.80 excellent, 0.60-0.79 acceptable, <0.60 poor.';

COMMENT ON COLUMN face_encodings.sample_count IS
    'Number of face images used to generate the encoding.
     1 sample: basic registration. 5+ samples: robust recognition.
     Recommend minimum 3 samples for production use.';

COMMENT ON COLUMN face_encodings.usage_count IS
    'Cumulative count of face recognition matches using this encoding.
     Incremented by face_recognition_service on each successful match.
     High usage_count with declining match rate indicates need for re-encoding.';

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
    WHERE table_name = 'face_encodings' AND table_schema = 'public';

    SELECT COUNT(*) INTO idx_count
    FROM pg_indexes
    WHERE tablename = 'face_encodings' AND schemaname = 'public';

    SELECT COUNT(*) INTO trg_count
    FROM information_schema.triggers
    WHERE event_object_table = 'face_encodings' AND trigger_schema = 'public';

    RAISE NOTICE '========================================';
    RAISE NOTICE 'TABLE: face_encodings — CREATED SUCCESSFULLY';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Columns: %', col_count;
    RAISE NOTICE 'Indexes: %', idx_count;
    RAISE NOTICE 'Triggers: %', trg_count;
    RAISE NOTICE 'Next step: Run 08_create_sentiment_records.sql';
    RAISE NOTICE '========================================';
END
$$;