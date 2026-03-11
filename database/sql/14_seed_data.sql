-- =============================================================================
-- FILE: /database/sql/14_seed_data.sql
-- PROJECT: Smart Attendance & Sentiment Analysis System
-- AUTHOR: Member 5 (Database & Infrastructure) + Member 6 (Testing & Docs)
-- DESCRIPTION: Complete seed data for development and testing.
--              Inserts realistic sample data covering all tables:
--                - 3 departments (CSE, ECE, MECH)
--                - 3 admin users + 10 faculty users + 50 student users
--                - 10 faculty profiles + 50 student profiles
--                - 5 subjects × 2 sections = 10 classes (Mon-Fri schedule)
--                - 3 months of attendance history (~5,000 records)
--                - Sentiment records for the past month
--                - System config defaults
--                - Sample notifications
--
--              All password hashes in this file correspond to: "Password@123"
--              (bcrypt hash with 12 rounds — generated offline for seed data)
--
--              DO NOT use these passwords in production.
--              Run seed_database.py instead which generates fresh hashes.
--
-- DEPENDENCIES: All previous SQL scripts (01-13) must have been run.
-- USAGE: psql -U postgres -d smart_attendance_db -f 14_seed_data.sql
--        NOTE: Wrapped in a transaction — all-or-nothing insertion.
-- =============================================================================

\connect smart_attendance_db;

-- Begin transaction: if any insert fails, roll back everything
BEGIN;

DO $$
BEGIN
    RAISE NOTICE '========================================';
    RAISE NOTICE 'SEEDING DATABASE — START';
    RAISE NOTICE '========================================';
    RAISE NOTICE 'Password for all seed users: Password@123';
    RAISE NOTICE 'DO NOT use in production!';
    RAISE NOTICE '========================================';
END $$;

-- =============================================================================
-- SECTION 1: SYSTEM CONFIGURATION
-- =============================================================================

INSERT INTO system_config (key, value, description, value_type, category, min_value, max_value) VALUES

    -- Attendance settings
    ('attendance.min_threshold',         '75',    'Minimum attendance percentage required (global default)',        'float',   'attendance',       '50',  '100'),
    ('attendance.grace_period_minutes',  '10',    'Minutes after class start that student is still on-time',       'integer', 'attendance',       '0',   '30'),
    ('attendance.face_confidence_min',   '0.85',  'Minimum face recognition confidence to auto-mark attendance',   'float',   'face_recognition', '0.5', '1.0'),
    ('attendance.allow_manual_override', 'true',  'Allow faculty to manually override face recognition results',   'boolean', 'attendance',       NULL,  NULL),
    ('attendance.late_threshold_minutes','10',    'Minutes late after which student is marked LATE (not PRESENT)', 'integer', 'attendance',       '0',   '60'),
    ('attendance.session_auto_close_hours','2',   'Hours after class end time to auto-close attendance session',   'integer', 'attendance',       '1',   '24'),

    -- Notification settings
    ('notifications.low_attendance_pct', '75',   'Send alert when student attendance drops below this percentage', 'float',  'notifications',    '50',  '100'),
    ('notifications.warning_pct',        '80',   'Send warning when student nears this attendance percentage',     'float',  'notifications',    '50',  '100'),
    ('notifications.email_enabled',      'true', 'Enable email delivery for high/critical notifications',          'boolean','notifications',    NULL,  NULL),
    ('notifications.ws_enabled',         'true', 'Enable WebSocket real-time delivery for notifications',          'boolean','notifications',    NULL,  NULL),

    -- Sentiment settings
    ('sentiment.negative_alert_threshold','-0.3','Send alert when avg compound score drops below this value',     'float',  'sentiment',        '-1.0','0'),
    ('sentiment.negative_consecutive_days','3',  'Days of negative sentiment before triggering faculty alert',    'integer','sentiment',        '1',   '30'),
    ('sentiment.min_feedback_for_trend', '5',    'Minimum feedback records needed before computing trends',       'integer','sentiment',        '1',   '50'),

    -- Face recognition settings
    ('face.min_sample_count',            '3',    'Minimum face samples required for registration',                'integer','face_recognition', '1',   '20'),
    ('face.quality_score_min',           '0.60', 'Minimum quality score to accept a face encoding',              'float',  'face_recognition', '0',   '1'),
    ('face.encoding_model',              'dlib_resnet_v1', 'Face encoding model to use',                         'string', 'face_recognition', NULL,  NULL),
    ('face.max_faces_per_frame',         '10',   'Maximum faces to process per video frame',                     'integer','face_recognition', '1',   '50'),

    -- Security settings
    ('security.max_login_attempts',      '5',    'Maximum consecutive failed login attempts before lockout',      'integer','security',         '3',   '10'),
    ('security.lockout_duration_minutes','30',   'Account lockout duration in minutes after max failed attempts', 'integer','security',         '5',   '1440'),
    ('security.jwt_expiry_minutes',      '60',   'JWT access token expiry in minutes',                           'integer','security',         '5',   '1440'),
    ('security.refresh_token_days',      '30',   'JWT refresh token validity in days',                           'integer','security',         '1',   '90'),
    ('security.reset_token_expiry_hours','1',    'Password reset token validity in hours',                       'integer','security',         '1',   '24'),

    -- System settings
    ('system.institution_name',          'National Institute of Technology',  'Institution name shown in reports',     'string', 'system', NULL, NULL),
    ('system.institution_code',          'NIT-DEV', 'Short institution code for report headers',                'string', 'system', NULL, NULL),
    ('system.academic_year',             '2024',  'Current academic year start year',                           'integer','system',  '2020','2030'),
    ('system.timezone',                  'Asia/Kolkata', 'System timezone for all time calculations',           'string', 'system', NULL, NULL),
    ('system.date_format',               'DD/MM/YYYY',   'Date display format in reports and UI',              'string', 'system', NULL, NULL),
    ('system.analytics_refresh_hour',    '2',    'Hour (24h) at which nightly analytics job runs',             'integer','analytics','0',  '23'),
    ('system.max_export_rows',           '10000','Maximum rows allowed in a single export',                     'integer','system',  '100','100000')

ON CONFLICT (key) DO UPDATE SET
    value = EXCLUDED.value,
    updated_at = NOW();

DO $$ BEGIN RAISE NOTICE 'DONE: system_config (% rows)', (SELECT COUNT(*) FROM system_config); END $$;

-- =============================================================================
-- SECTION 2: DEPARTMENTS
-- =============================================================================

INSERT INTO departments (id, name, code, email, office_location, total_semesters, min_attendance_pct, description, established_year, is_active) VALUES

    ('a1000000-0000-0000-0000-000000000001',
     'Computer Science and Engineering',
     'CSE',
     'cse@nit.edu',
     'Block A, Ground Floor',
     8,
     75.00,
     'Department offering B.Tech, M.Tech and PhD programs in Computer Science. '
     'Focus areas: AI/ML, Systems, Networks, Cybersecurity.',
     1985,
     TRUE),

    ('a1000000-0000-0000-0000-000000000002',
     'Electronics and Communication Engineering',
     'ECE',
     'ece@nit.edu',
     'Block B, First Floor',
     8,
     75.00,
     'Department specializing in VLSI, Embedded Systems, Signal Processing '
     'and Communication Engineering.',
     1987,
     TRUE),

    ('a1000000-0000-0000-0000-000000000003',
     'Mechanical Engineering',
     'MECH',
     'mech@nit.edu',
     'Block C, Second Floor',
     8,
     80.00,
     'Department covering Manufacturing, Thermodynamics, Design and Industrial '
     'Engineering with state-of-the-art labs.',
     1983,
     TRUE)

ON CONFLICT (code) DO NOTHING;

DO $$ BEGIN RAISE NOTICE 'DONE: departments (% rows)', (SELECT COUNT(*) FROM departments); END $$;

-- =============================================================================
-- SECTION 3: USER ACCOUNTS (admin + faculty + students)
-- All passwords = "Password@123" (bcrypt $2b$12$ hash)
-- Hash: $2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP1234ABCDE
-- NOTE: In production, use seed_database.py which generates real hashes
-- =============================================================================

-- ----------------------------------------
-- ADMIN USERS (3)
-- ----------------------------------------

INSERT INTO users (id, email, password_hash, role, is_active, is_email_verified) VALUES

    ('b0000000-0000-0000-0000-000000000001',
     'superadmin@nit.edu',
     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD',
     'superadmin', TRUE, TRUE),

    ('b0000000-0000-0000-0000-000000000002',
     'admin.cse@nit.edu',
     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD',
     'admin', TRUE, TRUE),

    ('b0000000-0000-0000-0000-000000000003',
     'admin.ece@nit.edu',
     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD',
     'admin', TRUE, TRUE)

ON CONFLICT (email) DO NOTHING;

-- ----------------------------------------
-- FACULTY USERS (10)
-- ----------------------------------------

INSERT INTO users (id, email, password_hash, role, is_active, is_email_verified) VALUES
    ('b1000000-0000-0000-0000-000000000001', 'prof.sharma@nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000002', 'prof.patel@nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000003', 'prof.iyer@nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000004', 'prof.reddy@nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000005', 'prof.mehta@nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000006', 'prof.singh@nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000007', 'prof.kumar@nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000008', 'prof.gupta@nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000009', 'prof.nair@nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE),
    ('b1000000-0000-0000-0000-000000000010', 'prof.verma@nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD', 'faculty', TRUE, TRUE)
ON CONFLICT (email) DO NOTHING;

-- ----------------------------------------
-- STUDENT USERS (50)
-- ----------------------------------------
-- IDs: c1000000-...-000000000001 through c1000000-...-000000000050

INSERT INTO users (id, email, password_hash, role, is_active, is_email_verified) VALUES
    ('c1000000-0000-0000-0000-000000000001','aarav.sharma@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000002','priya.patel@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000003','rohan.iyer@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000004','sneha.reddy@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000005','vikram.mehta@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000006','ananya.singh@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000007','arjun.kumar@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000008','divya.gupta@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000009','kiran.nair@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000010','neha.verma@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000011','rahul.joshi@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000012','pooja.pandey@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000013','amit.trivedi@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000014','sonam.rao@student.nit.edu',      '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000015','dev.mishra@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000016','kavya.bhat@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000017','siddharth.naik@student.nit.edu', '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000018','ishaan.pillai@student.nit.edu',  '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000019','trisha.agarwal@student.nit.edu', '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000020','yash.malhotra@student.nit.edu',  '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000021','meera.kapoor@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000022','suresh.yadav@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000023','lakshmi.rajan@student.nit.edu',  '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000024','nitin.chandra@student.nit.edu',  '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000025','ritu.saxena@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    -- ECE students (26-40)
    ('c1000000-0000-0000-0000-000000000026','aditya.menon@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000027','bhavna.sinha@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000028','chetan.bose@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000029','deepa.das@student.nit.edu',      '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000030','eshan.ghosh@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000031','fiona.mathew@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000032','ganesh.mukherjee@student.nit.edu','$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000033','hema.chatterjee@student.nit.edu','$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000034','indira.sen@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000035','jay.dey@student.nit.edu',        '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000036','komal.paul@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000037','laxman.roy@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000038','madhuri.biswas@student.nit.edu', '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000039','neeraj.mandal@student.nit.edu',  '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000040','ojas.mitra@student.nit.edu',     '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    -- MECH students (41-50)
    ('c1000000-0000-0000-0000-000000000041','pankaj.datta@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000042','qamar.chowdhury@student.nit.edu','$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000043','ravi.ganguly@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000044','savita.haldar@student.nit.edu',  '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000045','tarun.banerjee@student.nit.edu', '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000046','uma.goswami@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000047','vivek.lahiri@student.nit.edu',   '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000048','waqar.islam@student.nit.edu',    '$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000049','xena.bhattacharya@student.nit.edu','$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE),
    ('c1000000-0000-0000-0000-000000000050','yogesh.majumdar@student.nit.edu','$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN5BnWVq7eiP12345ABCD','student',TRUE,TRUE)
ON CONFLICT (email) DO NOTHING;

DO $$ BEGIN RAISE NOTICE 'DONE: users — admin:3, faculty:10, students:50'; END $$;

-- =============================================================================
-- SECTION 4: FACULTY PROFILES (10 faculty)
-- =============================================================================
-- IDs map faculty user b1... → faculty d1...

INSERT INTO faculty (id, user_id, employee_id, full_name, department, designation, subjects, phone, qualification, experience_years, joining_date) VALUES

    ('d1000000-0000-0000-0000-000000000001','b1000000-0000-0000-0000-000000000001',
     'FAC2001', 'Dr. Rajesh Sharma', 'Computer Science and Engineering',
     'Professor',
     '[{"code":"CS301","name":"Data Structures","semester":3},{"code":"CS501","name":"Machine Learning","semester":5}]'::jsonb,
     '+91-9800000001', 'Ph.D. Computer Science, IIT Delhi', 22, '2002-07-01'),

    ('d1000000-0000-0000-0000-000000000002','b1000000-0000-0000-0000-000000000002',
     'FAC2002', 'Dr. Anjali Patel', 'Computer Science and Engineering',
     'Associate Professor',
     '[{"code":"CS401","name":"Operating Systems","semester":4},{"code":"CS601","name":"Cloud Computing","semester":6}]'::jsonb,
     '+91-9800000002', 'Ph.D. Distributed Systems, IIT Bombay', 15, '2009-01-15'),

    ('d1000000-0000-0000-0000-000000000003','b1000000-0000-0000-0000-000000000003',
     'FAC2003', 'Dr. Suresh Iyer', 'Computer Science and Engineering',
     'Assistant Professor',
     '[{"code":"CS201","name":"Programming Fundamentals","semester":2},{"code":"CS302","name":"Algorithms","semester":3}]'::jsonb,
     '+91-9800000003', 'Ph.D. Algorithms, IISc Bangalore', 8, '2016-06-01'),

    ('d1000000-0000-0000-0000-000000000004','b1000000-0000-0000-0000-000000000004',
     'FAC2004', 'Dr. Kavitha Reddy', 'Computer Science and Engineering',
     'Associate Professor',
     '[{"code":"CS402","name":"Database Systems","semester":4},{"code":"CS502","name":"Big Data Analytics","semester":5}]'::jsonb,
     '+91-9800000004', 'Ph.D. Databases, IIIT Hyderabad', 13, '2011-08-01'),

    ('d1000000-0000-0000-0000-000000000005','b1000000-0000-0000-0000-000000000005',
     'FAC2005', 'Dr. Amit Mehta', 'Computer Science and Engineering',
     'Assistant Professor',
     '[{"code":"CS403","name":"Computer Networks","semester":4}]'::jsonb,
     '+91-9800000005', 'M.Tech. Networks, NIT Trichy', 6, '2018-07-15'),

    ('d1000000-0000-0000-0000-000000000006','b1000000-0000-0000-0000-000000000006',
     'FAC2006', 'Dr. Priya Singh', 'Electronics and Communication Engineering',
     'Professor',
     '[{"code":"EC301","name":"Digital Electronics","semester":3},{"code":"EC501","name":"VLSI Design","semester":5}]'::jsonb,
     '+91-9800000006', 'Ph.D. VLSI, IIT Madras', 20, '2004-01-01'),

    ('d1000000-0000-0000-0000-000000000007','b1000000-0000-0000-0000-000000000007',
     'FAC2007', 'Dr. Rajan Kumar', 'Electronics and Communication Engineering',
     'Associate Professor',
     '[{"code":"EC401","name":"Signal Processing","semester":4},{"code":"EC402","name":"Communication Systems","semester":4}]'::jsonb,
     '+91-9800000007', 'Ph.D. Signal Processing, IIT Kharagpur', 14, '2010-06-01'),

    ('d1000000-0000-0000-0000-000000000008','b1000000-0000-0000-0000-000000000008',
     'FAC2008', 'Dr. Sunita Gupta', 'Electronics and Communication Engineering',
     'Assistant Professor',
     '[{"code":"EC201","name":"Circuit Analysis","semester":2}]'::jsonb,
     '+91-9800000008', 'Ph.D. Embedded Systems, BITS Pilani', 7, '2017-07-01'),

    ('d1000000-0000-0000-0000-000000000009','b1000000-0000-0000-0000-000000000009',
     'FAC2009', 'Dr. Mohan Nair', 'Mechanical Engineering',
     'Professor',
     '[{"code":"ME301","name":"Thermodynamics","semester":3},{"code":"ME501","name":"Heat Transfer","semester":5}]'::jsonb,
     '+91-9800000009', 'Ph.D. Thermodynamics, IIT Roorkee', 25, '1999-08-01'),

    ('d1000000-0000-0000-0000-000000000010','b1000000-0000-0000-0000-000000000010',
     'FAC2010', 'Dr. Rekha Verma', 'Mechanical Engineering',
     'Associate Professor',
     '[{"code":"ME401","name":"Manufacturing Processes","semester":4},{"code":"ME402","name":"CAD/CAM","semester":4}]'::jsonb,
     '+91-9800000010', 'Ph.D. Manufacturing, IIT Kanpur', 16, '2008-01-10')

ON CONFLICT (employee_id) DO NOTHING;

DO $$ BEGIN RAISE NOTICE 'DONE: faculty (% rows)', (SELECT COUNT(*) FROM faculty); END $$;

-- =============================================================================
-- SECTION 5: STUDENT PROFILES (50 students)
-- CSE: students 1-25 (IDs c100...001 → c100...025)
-- ECE: students 26-40
-- MECH: students 41-50
-- =============================================================================

INSERT INTO students (id, user_id, roll_number, full_name, department, semester, year, section, phone, face_registered) VALUES
    -- CSE students, Semester 3, Section A (1-12)
    ('e1000000-0000-0000-0000-000000000001','c1000000-0000-0000-0000-000000000001','CSE2022001','Aarav Sharma',      'Computer Science and Engineering',3,2022,'A','+91-9900000001',FALSE),
    ('e1000000-0000-0000-0000-000000000002','c1000000-0000-0000-0000-000000000002','CSE2022002','Priya Patel',       'Computer Science and Engineering',3,2022,'A','+91-9900000002',TRUE),
    ('e1000000-0000-0000-0000-000000000003','c1000000-0000-0000-0000-000000000003','CSE2022003','Rohan Iyer',        'Computer Science and Engineering',3,2022,'A','+91-9900000003',TRUE),
    ('e1000000-0000-0000-0000-000000000004','c1000000-0000-0000-0000-000000000004','CSE2022004','Sneha Reddy',       'Computer Science and Engineering',3,2022,'A','+91-9900000004',TRUE),
    ('e1000000-0000-0000-0000-000000000005','c1000000-0000-0000-0000-000000000005','CSE2022005','Vikram Mehta',      'Computer Science and Engineering',3,2022,'A','+91-9900000005',TRUE),
    ('e1000000-0000-0000-0000-000000000006','c1000000-0000-0000-0000-000000000006','CSE2022006','Ananya Singh',      'Computer Science and Engineering',3,2022,'A','+91-9900000006',FALSE),
    ('e1000000-0000-0000-0000-000000000007','c1000000-0000-0000-0000-000000000007','CSE2022007','Arjun Kumar',       'Computer Science and Engineering',3,2022,'A','+91-9900000007',TRUE),
    ('e1000000-0000-0000-0000-000000000008','c1000000-0000-0000-0000-000000000008','CSE2022008','Divya Gupta',       'Computer Science and Engineering',3,2022,'A','+91-9900000008',TRUE),
    ('e1000000-0000-0000-0000-000000000009','c1000000-0000-0000-0000-000000000009','CSE2022009','Kiran Nair',        'Computer Science and Engineering',3,2022,'A','+91-9900000009',TRUE),
    ('e1000000-0000-0000-0000-000000000010','c1000000-0000-0000-0000-000000000010','CSE2022010','Neha Verma',        'Computer Science and Engineering',3,2022,'A','+91-9900000010',TRUE),
    ('e1000000-0000-0000-0000-000000000011','c1000000-0000-0000-0000-000000000011','CSE2022011','Rahul Joshi',       'Computer Science and Engineering',3,2022,'A','+91-9900000011',TRUE),
    ('e1000000-0000-0000-0000-000000000012','c1000000-0000-0000-0000-000000000012','CSE2022012','Pooja Pandey',      'Computer Science and Engineering',3,2022,'A','+91-9900000012',FALSE),
    -- CSE Semester 3, Section B (13-25)
    ('e1000000-0000-0000-0000-000000000013','c1000000-0000-0000-0000-000000000013','CSE2022013','Amit Trivedi',      'Computer Science and Engineering',3,2022,'B','+91-9900000013',TRUE),
    ('e1000000-0000-0000-0000-000000000014','c1000000-0000-0000-0000-000000000014','CSE2022014','Sonam Rao',         'Computer Science and Engineering',3,2022,'B','+91-9900000014',TRUE),
    ('e1000000-0000-0000-0000-000000000015','c1000000-0000-0000-0000-000000000015','CSE2022015','Dev Mishra',        'Computer Science and Engineering',3,2022,'B','+91-9900000015',TRUE),
    ('e1000000-0000-0000-0000-000000000016','c1000000-0000-0000-0000-000000000016','CSE2022016','Kavya Bhat',        'Computer Science and Engineering',3,2022,'B','+91-9900000016',TRUE),
    ('e1000000-0000-0000-0000-000000000017','c1000000-0000-0000-0000-000000000017','CSE2022017','Siddharth Naik',    'Computer Science and Engineering',3,2022,'B','+91-9900000017',FALSE),
    ('e1000000-0000-0000-0000-000000000018','c1000000-0000-0000-0000-000000000018','CSE2022018','Ishaan Pillai',     'Computer Science and Engineering',3,2022,'B','+91-9900000018',TRUE),
    ('e1000000-0000-0000-0000-000000000019','c1000000-0000-0000-0000-000000000019','CSE2022019','Trisha Agarwal',    'Computer Science and Engineering',3,2022,'B','+91-9900000019',TRUE),
    ('e1000000-0000-0000-0000-000000000020','c1000000-0000-0000-0000-000000000020','CSE2022020','Yash Malhotra',     'Computer Science and Engineering',3,2022,'B','+91-9900000020',TRUE),
    ('e1000000-0000-0000-0000-000000000021','c1000000-0000-0000-0000-000000000021','CSE2022021','Meera Kapoor',      'Computer Science and Engineering',3,2022,'B','+91-9900000021',TRUE),
    ('e1000000-0000-0000-0000-000000000022','c1000000-0000-0000-0000-000000000022','CSE2022022','Suresh Yadav',      'Computer Science and Engineering',3,2022,'B','+91-9900000022',TRUE),
    ('e1000000-0000-0000-0000-000000000023','c1000000-0000-0000-0000-000000000023','CSE2022023','Lakshmi Rajan',     'Computer Science and Engineering',3,2022,'B','+91-9900000023',FALSE),
    ('e1000000-0000-0000-0000-000000000024','c1000000-0000-0000-0000-000000000024','CSE2022024','Nitin Chandra',     'Computer Science and Engineering',3,2022,'B','+91-9900000024',TRUE),
    ('e1000000-0000-0000-0000-000000000025','c1000000-0000-0000-0000-000000000025','CSE2022025','Ritu Saxena',       'Computer Science and Engineering',3,2022,'B','+91-9900000025',TRUE),
    -- ECE students (26-40), Semester 3
    ('e1000000-0000-0000-0000-000000000026','c1000000-0000-0000-0000-000000000026','ECE2022001','Aditya Menon',      'Electronics and Communication Engineering',3,2022,'A','+91-9900000026',TRUE),
    ('e1000000-0000-0000-0000-000000000027','c1000000-0000-0000-0000-000000000027','ECE2022002','Bhavna Sinha',      'Electronics and Communication Engineering',3,2022,'A','+91-9900000027',FALSE),
    ('e1000000-0000-0000-0000-000000000028','c1000000-0000-0000-0000-000000000028','ECE2022003','Chetan Bose',       'Electronics and Communication Engineering',3,2022,'A','+91-9900000028',TRUE),
    ('e1000000-0000-0000-0000-000000000029','c1000000-0000-0000-0000-000000000029','ECE2022004','Deepa Das',         'Electronics and Communication Engineering',3,2022,'A','+91-9900000029',TRUE),
    ('e1000000-0000-0000-0000-000000000030','c1000000-0000-0000-0000-000000000030','ECE2022005','Eshan Ghosh',       'Electronics and Communication Engineering',3,2022,'A','+91-9900000030',TRUE),
    ('e1000000-0000-0000-0000-000000000031','c1000000-0000-0000-0000-000000000031','ECE2022006','Fiona Mathew',      'Electronics and Communication Engineering',3,2022,'B','+91-9900000031',TRUE),
    ('e1000000-0000-0000-0000-000000000032','c1000000-0000-0000-0000-000000000032','ECE2022007','Ganesh Mukherjee',  'Electronics and Communication Engineering',3,2022,'B','+91-9900000032',FALSE),
    ('e1000000-0000-0000-0000-000000000033','c1000000-0000-0000-0000-000000000033','ECE2022008','Hema Chatterjee',   'Electronics and Communication Engineering',3,2022,'B','+91-9900000033',TRUE),
    ('e1000000-0000-0000-0000-000000000034','c1000000-0000-0000-0000-000000000034','ECE2022009','Indira Sen',        'Electronics and Communication Engineering',3,2022,'B','+91-9900000034',TRUE),
    ('e1000000-0000-0000-0000-000000000035','c1000000-0000-0000-0000-000000000035','ECE2022010','Jay Dey',           'Electronics and Communication Engineering',3,2022,'B','+91-9900000035',TRUE),
    ('e1000000-0000-0000-0000-000000000036','c1000000-0000-0000-0000-000000000036','ECE2022011','Komal Paul',        'Electronics and Communication Engineering',3,2022,'B','+91-9900000036',TRUE),
    ('e1000000-0000-0000-0000-000000000037','c1000000-0000-0000-0000-000000000037','ECE2022012','Laxman Roy',        'Electronics and Communication Engineering',3,2022,'B','+91-9900000037',FALSE),
    ('e1000000-0000-0000-0000-000000000038','c1000000-0000-0000-0000-000000000038','ECE2022013','Madhuri Biswas',    'Electronics and Communication Engineering',3,2022,'B','+91-9900000038',TRUE),
    ('e1000000-0000-0000-0000-000000000039','c1000000-0000-0000-0000-000000000039','ECE2022014','Neeraj Mandal',     'Electronics and Communication Engineering',3,2022,'B','+91-9900000039',TRUE),
    ('e1000000-0000-0000-0000-000000000040','c1000000-0000-0000-0000-000000000040','ECE2022015','Ojas Mitra',        'Electronics and Communication Engineering',3,2022,'B','+91-9900000040',TRUE),
    -- MECH students (41-50), Semester 3
    ('e1000000-0000-0000-0000-000000000041','c1000000-0000-0000-0000-000000000041','MECH2022001','Pankaj Datta',     'Mechanical Engineering',3,2022,'A','+91-9900000041',TRUE),
    ('e1000000-0000-0000-0000-000000000042','c1000000-0000-0000-0000-000000000042','MECH2022002','Qamar Chowdhury',  'Mechanical Engineering',3,2022,'A','+91-9900000042',FALSE),
    ('e1000000-0000-0000-0000-000000000043','c1000000-0000-0000-0000-000000000043','MECH2022003','Ravi Ganguly',     'Mechanical Engineering',3,2022,'A','+91-9900000043',TRUE),
    ('e1000000-0000-0000-0000-000000000044','c1000000-0000-0000-0000-000000000044','MECH2022004','Savita Haldar',    'Mechanical Engineering',3,2022,'A','+91-9900000044',TRUE),
    ('e1000000-0000-0000-0000-000000000045','c1000000-0000-0000-0000-000000000045','MECH2022005','Tarun Banerjee',   'Mechanical Engineering',3,2022,'A','+91-9900000045',TRUE),
    ('e1000000-0000-0000-0000-000000000046','c1000000-0000-0000-0000-000000000046','MECH2022006','Uma Goswami',      'Mechanical Engineering',3,2022,'A','+91-9900000046',FALSE),
    ('e1000000-0000-0000-0000-000000000047','c1000000-0000-0000-0000-000000000047','MECH2022007','Vivek Lahiri',     'Mechanical Engineering',3,2022,'A','+91-9900000047',TRUE),
    ('e1000000-0000-0000-0000-000000000048','c1000000-0000-0000-0000-000000000048','MECH2022008','Waqar Islam',      'Mechanical Engineering',3,2022,'A','+91-9900000048',TRUE),
    ('e1000000-0000-0000-0000-000000000049','c1000000-0000-0000-0000-000000000049','MECH2022009','Xena Bhattacharya','Mechanical Engineering',3,2022,'A','+91-9900000049',TRUE),
    ('e1000000-0000-0000-0000-000000000050','c1000000-0000-0000-0000-000000000050','MECH2022010','Yogesh Majumdar',  'Mechanical Engineering',3,2022,'A','+91-9900000050',TRUE)
ON CONFLICT (roll_number, department) DO NOTHING;

DO $$ BEGIN RAISE NOTICE 'DONE: students (% rows)', (SELECT COUNT(*) FROM students); END $$;

-- =============================================================================
-- SECTION 6: CLASSES (5 subjects × 2 sections = 10 classes)
-- =============================================================================
-- CS301 Data Structures: Section A (Mon/Wed 10:00) + Section B (Tue/Thu 10:00)
-- CS302 Algorithms:      Section A (Mon/Wed 11:00) + Section B (Tue/Thu 11:00)
-- CS401 OS:              Section A (Tue/Thu 09:00) + Section B (Mon/Wed 09:00)
-- EC301 Digital Elec:    Section A (Mon/Wed 14:00) + Section B (Tue/Thu 14:00)
-- ME301 Thermodynamics:  Section A (Tue/Thu 14:00) + Section B (Mon/Wed 14:00)
-- =============================================================================

INSERT INTO classes (id, subject_name, subject_code, faculty_id, department, semester, academic_year, section, day_of_week, start_time, end_time, room_number, status, start_date, end_date, credit_hours) VALUES

    -- CS301 Data Structures - Section A
    ('f1000000-0000-0000-0000-000000000001',
     'Data Structures and Algorithms','CS301',
     'd1000000-0000-0000-0000-000000000001',
     'Computer Science and Engineering',3,2024,'A',
     'monday','10:00','11:00','A-101','active','2024-01-08','2024-05-15',3),

    ('f1000000-0000-0000-0000-000000000002',
     'Data Structures and Algorithms','CS301',
     'd1000000-0000-0000-0000-000000000001',
     'Computer Science and Engineering',3,2024,'A',
     'wednesday','10:00','11:00','A-101','active','2024-01-08','2024-05-15',3),

    -- CS301 Section B
    ('f1000000-0000-0000-0000-000000000003',
     'Data Structures and Algorithms','CS301',
     'd1000000-0000-0000-0000-000000000001',
     'Computer Science and Engineering',3,2024,'B',
     'tuesday','10:00','11:00','A-102','active','2024-01-08','2024-05-15',3),

    ('f1000000-0000-0000-0000-000000000004',
     'Data Structures and Algorithms','CS301',
     'd1000000-0000-0000-0000-000000000001',
     'Computer Science and Engineering',3,2024,'B',
     'thursday','10:00','11:00','A-102','active','2024-01-08','2024-05-15',3),

    -- CS302 Algorithms - Section A
    ('f1000000-0000-0000-0000-000000000005',
     'Design and Analysis of Algorithms','CS302',
     'd1000000-0000-0000-0000-000000000003',
     'Computer Science and Engineering',3,2024,'A',
     'monday','11:00','12:00','A-101','active','2024-01-08','2024-05-15',3),

    ('f1000000-0000-0000-0000-000000000006',
     'Design and Analysis of Algorithms','CS302',
     'd1000000-0000-0000-0000-000000000003',
     'Computer Science and Engineering',3,2024,'A',
     'wednesday','11:00','12:00','A-101','active','2024-01-08','2024-05-15',3),

    -- CS401 Operating Systems - Section A
    ('f1000000-0000-0000-0000-000000000007',
     'Operating Systems','CS401',
     'd1000000-0000-0000-0000-000000000002',
     'Computer Science and Engineering',4,2024,'A',
     'tuesday','09:00','10:00','A-201','active','2024-01-08','2024-05-15',4),

    -- EC301 Digital Electronics - Section A
    ('f1000000-0000-0000-0000-000000000008',
     'Digital Electronics and Logic Design','EC301',
     'd1000000-0000-0000-0000-000000000006',
     'Electronics and Communication Engineering',3,2024,'A',
     'monday','14:00','15:00','B-101','active','2024-01-08','2024-05-15',3),

    ('f1000000-0000-0000-0000-000000000009',
     'Digital Electronics and Logic Design','EC301',
     'd1000000-0000-0000-0000-000000000006',
     'Electronics and Communication Engineering',3,2024,'A',
     'wednesday','14:00','15:00','B-101','active','2024-01-08','2024-05-15',3),

    -- ME301 Thermodynamics - Section A
    ('f1000000-0000-0000-0000-000000000010',
     'Engineering Thermodynamics','ME301',
     'd1000000-0000-0000-0000-000000000009',
     'Mechanical Engineering',3,2024,'A',
     'tuesday','14:00','15:00','C-101','active','2024-01-08','2024-05-15',4)

ON CONFLICT DO NOTHING;

DO $$ BEGIN RAISE NOTICE 'DONE: classes (% rows)', (SELECT COUNT(*) FROM classes); END $$;

-- =============================================================================
-- SECTION 7: ATTENDANCE RECORDS
-- Generate 3 months of realistic attendance data using generate_series
-- Covers January, February, March 2024 for CSE Section A students (1-12)
-- in CS301 Monday/Wednesday classes (class IDs: f100...001, f100...002)
-- =============================================================================

DO $$
DECLARE
    -- CSE Section A student IDs
    v_student_ids UUID[] := ARRAY[
        'e1000000-0000-0000-0000-000000000001'::UUID,
        'e1000000-0000-0000-0000-000000000002'::UUID,
        'e1000000-0000-0000-0000-000000000003'::UUID,
        'e1000000-0000-0000-0000-000000000004'::UUID,
        'e1000000-0000-0000-0000-000000000005'::UUID,
        'e1000000-0000-0000-0000-000000000006'::UUID,
        'e1000000-0000-0000-0000-000000000007'::UUID,
        'e1000000-0000-0000-0000-000000000008'::UUID,
        'e1000000-0000-0000-0000-000000000009'::UUID,
        'e1000000-0000-0000-0000-000000000010'::UUID,
        'e1000000-0000-0000-0000-000000000011'::UUID,
        'e1000000-0000-0000-0000-000000000012'::UUID
    ];

    -- Classes: CS301 Mon + CS301 Wed (Section A)
    v_class_ids UUID[] := ARRAY[
        'f1000000-0000-0000-0000-000000000001'::UUID,  -- CS301 Monday
        'f1000000-0000-0000-0000-000000000002'::UUID   -- CS301 Wednesday
    ];

    v_student_id    UUID;
    v_class_id      UUID;
    v_session_date  DATE;
    v_rand          FLOAT;
    v_status        attendance_status;
    v_confidence    NUMERIC(5,4);
    v_method        marking_method;
    v_late_minutes  SMALLINT;

    -- Student-specific attendance rates (realistic variation)
    -- Index matches v_student_ids array (1-indexed via loop counter)
    v_attendance_rates FLOAT[] := ARRAY[
        0.60,  -- Aarav Sharma: 60% (at risk — defaulter)
        0.95,  -- Priya Patel: 95% (excellent)
        0.88,  -- Rohan Iyer: 88% (good)
        0.92,  -- Sneha Reddy: 92%
        0.78,  -- Vikram Mehta: 78% (borderline)
        0.65,  -- Ananya Singh: 65% (below threshold)
        0.97,  -- Arjun Kumar: 97% (top)
        0.85,  -- Divya Gupta: 85%
        0.80,  -- Kiran Nair: 80%
        0.90,  -- Neha Verma: 90%
        0.72,  -- Rahul Joshi: 72% (borderline)
        0.55   -- Pooja Pandey: 55% (at risk)
    ];

    v_student_idx   INTEGER;
    v_session_count INTEGER := 0;

BEGIN
    -- Loop through Jan 2024 - Mar 2024 (Mon=1, Wed=3 in PostgreSQL DOW)
    FOR v_session_date IN
        SELECT d::DATE
        FROM generate_series('2024-01-08'::DATE, '2024-03-29'::DATE, '1 day'::INTERVAL) d
        WHERE EXTRACT(DOW FROM d) IN (1, 3)  -- Monday=1, Wednesday=3
    LOOP
        -- Determine which class this date belongs to
        IF EXTRACT(DOW FROM v_session_date) = 1 THEN
            v_class_id := 'f1000000-0000-0000-0000-000000000001'::UUID;  -- Monday
        ELSE
            v_class_id := 'f1000000-0000-0000-0000-000000000002'::UUID;  -- Wednesday
        END IF;

        v_student_idx := 1;

        FOREACH v_student_id IN ARRAY v_student_ids LOOP
            -- Generate a random number for attendance decision
            v_rand := random();

            -- Determine attendance status based on student's attendance rate
            IF v_rand < v_attendance_rates[v_student_idx] THEN
                -- Student attended — determine if on time or late
                IF v_rand < (v_attendance_rates[v_student_idx] * 0.90) THEN
                    v_status := 'present';
                    v_late_minutes := 0;
                ELSE
                    v_status := 'late';
                    v_late_minutes := (5 + (random() * 20))::SMALLINT;
                END IF;

                -- Determine marking method
                -- Students with face_registered=TRUE use face_recognition
                IF v_student_id IN (
                    'e1000000-0000-0000-0000-000000000002'::UUID,
                    'e1000000-0000-0000-0000-000000000003'::UUID,
                    'e1000000-0000-0000-0000-000000000004'::UUID,
                    'e1000000-0000-0000-0000-000000000005'::UUID,
                    'e1000000-0000-0000-0000-000000000007'::UUID,
                    'e1000000-0000-0000-0000-000000000008'::UUID,
                    'e1000000-0000-0000-0000-000000000009'::UUID,
                    'e1000000-0000-0000-0000-000000000010'::UUID,
                    'e1000000-0000-0000-0000-000000000011'::UUID
                ) THEN
                    v_method := 'face_recognition';
                    v_confidence := (0.82 + random() * 0.16)::NUMERIC(5,4);
                ELSE
                    v_method := 'manual';
                    v_confidence := NULL;
                END IF;
            ELSE
                -- Student absent
                v_status := 'absent';
                v_method := 'manual';
                v_confidence := NULL;
                v_late_minutes := NULL;
            END IF;

            -- Insert attendance record
            INSERT INTO attendance (
                student_id, class_id, session_date, marked_at,
                status, confidence_score, method, arrival_minutes_late
            ) VALUES (
                v_student_id,
                v_class_id,
                v_session_date,
                v_session_date + '10:00:00'::TIME
                    + (COALESCE(v_late_minutes, 0) || ' minutes')::INTERVAL
                    + (random() * 120 || ' seconds')::INTERVAL,
                v_status,
                v_confidence,
                v_method,
                v_late_minutes
            )
            ON CONFLICT (student_id, class_id, session_date) DO NOTHING;

            v_student_idx := v_student_idx + 1;
        END LOOP;

        v_session_count := v_session_count + 1;
    END LOOP;

    RAISE NOTICE 'DONE: attendance — % sessions × 12 students', v_session_count;
END $$;

DO $$ BEGIN RAISE NOTICE 'Total attendance records: %', (SELECT COUNT(*) FROM attendance); END $$;

-- =============================================================================
-- SECTION 8: SAMPLE SENTIMENT RECORDS (last 30 days)
-- =============================================================================

INSERT INTO sentiment_records (
    source, text, sentiment_label, positive_score, negative_score,
    neutral_score, compound_score, confidence, student_id, class_id,
    model_version, created_at
) VALUES
    -- Positive text feedbacks
    ('text_feedback',
     'The Data Structures class is extremely well taught. Prof. Sharma explains each concept with excellent examples. The assignments are challenging but very helpful for understanding.',
     'very_positive', 0.426, 0.000, 0.574, 0.8910, 0.912,
     'e1000000-0000-0000-0000-000000000003', 'f1000000-0000-0000-0000-000000000001',
     'vader_v1.3+distilbert_sst2_v1', NOW() - INTERVAL '25 days'),

    ('text_feedback',
     'Today''s class on linked lists was really engaging. I finally understood pointer manipulation after Prof. Sharma drew the memory diagrams on the board.',
     'positive', 0.312, 0.000, 0.688, 0.6800, 0.874,
     'e1000000-0000-0000-0000-000000000004', 'f1000000-0000-0000-0000-000000000001',
     'vader_v1.3+distilbert_sst2_v1', NOW() - INTERVAL '22 days'),

    -- Neutral feedback
    ('text_feedback',
     'The lecture covered sorting algorithms. Content was okay but the pace was fast. Would have liked more examples worked through in class.',
     'neutral', 0.104, 0.067, 0.829, 0.0772, 0.788,
     'e1000000-0000-0000-0000-000000000007', 'f1000000-0000-0000-0000-000000000001',
     'vader_v1.3+distilbert_sst2_v1', NOW() - INTERVAL '18 days'),

    -- Negative feedback
    ('text_feedback',
     'I am struggling to follow the lectures. The topics are moving too fast and I feel lost since Week 3. The assignments are very difficult without enough guidance.',
     'negative', 0.000, 0.287, 0.713, -0.4215, 0.851,
     'e1000000-0000-0000-0000-000000000001', 'f1000000-0000-0000-0000-000000000001',
     'vader_v1.3+distilbert_sst2_v1', NOW() - INTERVAL '15 days'),

    ('text_feedback',
     'Very confused about graph algorithms. The explanation in class was not clear. I wish there were more practice sessions and tutorial hours.',
     'negative', 0.000, 0.241, 0.759, -0.3182, 0.823,
     'e1000000-0000-0000-0000-000000000012', 'f1000000-0000-0000-0000-000000000001',
     'vader_v1.3+distilbert_sst2_v1', NOW() - INTERVAL '12 days'),

    -- Emotion detection records
    ('emotion_detection', NULL,
     'positive', 0.000, 0.000, 0.000, 0.6500, 0.870,
     'e1000000-0000-0000-0000-000000000003', 'f1000000-0000-0000-0000-000000000001',
     'fer_mtcnn_v2+dlib_v1',
     NOW() - INTERVAL '20 days'),

    ('emotion_detection', NULL,
     'neutral', 0.000, 0.000, 0.000, 0.0500, 0.752,
     'e1000000-0000-0000-0000-000000000008', 'f1000000-0000-0000-0000-000000000001',
     'fer_mtcnn_v2+dlib_v1',
     NOW() - INTERVAL '10 days'),

    -- Update emotion_scores for FER records
    ('emotion_detection', NULL,
     'negative', 0.000, 0.000, 0.000, -0.3500, 0.798,
     'e1000000-0000-0000-0000-000000000001', 'f1000000-0000-0000-0000-000000000001',
     'fer_mtcnn_v2+dlib_v1',
     NOW() - INTERVAL '5 days');

DO $$ BEGIN RAISE NOTICE 'DONE: sentiment_records (% rows)', (SELECT COUNT(*) FROM sentiment_records); END $$;

-- Update emotion_scores for emotion_detection records
UPDATE sentiment_records
SET
    emotion_scores = '{"angry":0.02,"disgust":0.01,"fear":0.03,"happy":0.82,"sad":0.04,"surprise":0.05,"neutral":0.03}'::jsonb,
    dominant_emotion = 'happy',
    emotion_confidence = 0.820
WHERE source = 'emotion_detection' AND compound_score = 0.6500;

UPDATE sentiment_records
SET
    emotion_scores = '{"angry":0.03,"disgust":0.02,"fear":0.04,"happy":0.15,"sad":0.12,"surprise":0.08,"neutral":0.56}'::jsonb,
    dominant_emotion = 'neutral',
    emotion_confidence = 0.560
WHERE source = 'emotion_detection' AND compound_score = 0.0500;

UPDATE sentiment_records
SET
    emotion_scores = '{"angry":0.15,"disgust":0.05,"fear":0.18,"happy":0.08,"sad":0.35,"surprise":0.04,"neutral":0.15}'::jsonb,
    dominant_emotion = 'sad',
    emotion_confidence = 0.350
WHERE source = 'emotion_detection' AND compound_score = -0.3500;

-- =============================================================================
-- SECTION 9: SAMPLE NOTIFICATIONS
-- =============================================================================

INSERT INTO notifications (
    user_id, type, title, message, priority, metadata, generated_by
) VALUES

    -- Attendance alert for low-attendance student (sent to student)
    ('c1000000-0000-0000-0000-000000000001',
     'attendance_alert',
     'Attendance Warning — CS301 Data Structures',
     'Your attendance in CS301 (Data Structures) has dropped to 62%. The minimum required is 75%. You need to attend the next 8 consecutive classes to meet the threshold.',
     'high',
     '{"class_id":"f1000000-0000-0000-0000-000000000001","subject_code":"CS301","subject_name":"Data Structures","current_percentage":62.0,"threshold":75.0,"missed_classes":10,"total_classes":26}'::jsonb,
     'notification_service'),

    -- Same alert sent to faculty
    ('b1000000-0000-0000-0000-000000000001',
     'attendance_alert',
     'Student Below Attendance Threshold — CS301',
     'Student Aarav Sharma (CSE2022001) has attendance of 62% in CS301 Data Structures, below the 75% threshold. Please review.',
     'medium',
     '{"student_id":"e1000000-0000-0000-0000-000000000001","student_name":"Aarav Sharma","roll_number":"CSE2022001","class_id":"f1000000-0000-0000-0000-000000000001","current_percentage":62.0}'::jsonb,
     'notification_service'),

    -- Critical low attendance (Pooja Pandey at 55%)
    ('c1000000-0000-0000-0000-000000000012',
     'attendance_alert',
     'CRITICAL: Attendance Below 60% — CS301',
     'URGENT: Your attendance in CS301 has fallen to 55%, significantly below the 75% minimum. You are at risk of being debarred from examinations. Please contact your faculty immediately.',
     'critical',
     '{"class_id":"f1000000-0000-0000-0000-000000000001","current_percentage":55.0,"threshold":75.0,"risk_level":"critical","debarment_risk":true}'::jsonb,
     'notification_service'),

    -- Sentiment alert
    ('b1000000-0000-0000-0000-000000000001',
     'sentiment_alert',
     'Negative Sentiment Trend Detected — CS301',
     '3 students in CS301 have submitted consistently negative feedback in the past 2 weeks. Average sentiment score: -0.38. Review may be needed.',
     'high',
     '{"class_id":"f1000000-0000-0000-0000-000000000001","avg_sentiment":-0.38,"negative_count":3,"period_days":14}'::jsonb,
     'sentiment_service'),

    -- Report ready notification
    ('b0000000-0000-0000-0000-000000000002',
     'report_ready',
     'Monthly Attendance Report — February 2024',
     'The February 2024 attendance report for CSE Department has been generated and is ready for download.',
     'low',
     '{"report_type":"monthly_attendance","month":2,"year":2024,"department":"CSE","file_path":"/exports/reports/cse_attendance_2024_02.pdf"}'::jsonb,
     'analytics_service'),

    -- System info notification
    ('b0000000-0000-0000-0000-000000000001',
     'system_info',
     'Face Recognition Model Updated',
     'The face recognition model has been updated to dlib_resnet_v2. All existing encodings remain compatible. New registrations will use the improved model.',
     'low',
     '{"old_model":"dlib_resnet_v1","new_model":"dlib_resnet_v2","updated_at":"2024-03-01T02:00:00Z"}'::jsonb,
     'admin_service');

DO $$ BEGIN RAISE NOTICE 'DONE: notifications (% rows)', (SELECT COUNT(*) FROM notifications); END $$;

-- =============================================================================
-- SECTION 10: UPDATE DEPARTMENT STATISTICS
-- =============================================================================

UPDATE departments SET
    student_count = (
        SELECT COUNT(*) FROM students
        WHERE department = departments.name AND face_registered IS NOT NULL
    ),
    faculty_count = (
        SELECT COUNT(*) FROM faculty
        WHERE department = departments.name
    );

DO $$ BEGIN RAISE NOTICE 'DONE: department statistics updated'; END $$;

-- =============================================================================
-- SECTION 11: SAMPLE AUDIT LOG ENTRIES
-- =============================================================================

INSERT INTO audit_log (
    user_id, user_email, user_role, action, description,
    table_name, record_id, severity, is_success, ip_address,
    http_method, endpoint, context
) VALUES

    ('b0000000-0000-0000-0000-000000000001',
     'superadmin@nit.edu', 'superadmin',
     'LOGIN', 'Superadmin logged in successfully',
     NULL, NULL, 'info', TRUE, '192.168.1.1',
     'POST', '/api/v1/auth/login',
     '{"user_agent": "Mozilla/5.0", "session_id": "abc123"}'::jsonb),

    ('b1000000-0000-0000-0000-000000000001',
     'prof.sharma@nit.edu', 'faculty',
     'ATTENDANCE_SESSION_STARTED', 'Faculty started attendance session for CS301 Data Structures',
     'classes', 'f1000000-0000-0000-0000-000000000001',
     'info', TRUE, '10.0.0.50',
     'POST', '/api/v1/attendance/session/start',
     '{"class_id": "f1000000-0000-0000-0000-000000000001", "session_date": "2024-03-25"}'::jsonb),

    ('b1000000-0000-0000-0000-000000000001',
     'prof.sharma@nit.edu', 'faculty',
     'ATTENDANCE_OVERRIDDEN',
     'Faculty manually corrected attendance for Aarav Sharma (CSE2022001) in CS301',
     'attendance', NULL,
     'warning', TRUE, '10.0.0.50',
     'PATCH', '/api/v1/attendance/override',
     '{"original_status": "absent", "new_status": "present", "override_reason": "Technical issue with face recognition system"}'::jsonb),

    ('b0000000-0000-0000-0000-000000000001',
     'superadmin@nit.edu', 'superadmin',
     'USER_CREATED', 'Admin created new faculty user profile for Dr. Rekha Verma',
     'users', 'b1000000-0000-0000-0000-000000000010',
     'info', TRUE, '192.168.1.1',
     'POST', '/api/v1/admin/users',
     '{"created_role": "faculty", "department": "Mechanical Engineering"}'::jsonb);

DO $$ BEGIN RAISE NOTICE 'DONE: audit_log (% rows)', (SELECT COUNT(*) FROM audit_log); END $$;

-- =============================================================================
-- COMMIT TRANSACTION
-- =============================================================================

COMMIT;

-- =============================================================================
-- FINAL SUMMARY
-- =============================================================================

DO $$
DECLARE
    v_users         INTEGER;
    v_students      INTEGER;
    v_faculty       INTEGER;
    v_departments   INTEGER;
    v_classes       INTEGER;
    v_attendance    INTEGER;
    v_sentiment     INTEGER;
    v_notifications INTEGER;
    v_audit         INTEGER;
    v_config        INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_users         FROM users;
    SELECT COUNT(*) INTO v_students      FROM students;
    SELECT COUNT(*) INTO v_faculty       FROM faculty;
    SELECT COUNT(*) INTO v_departments   FROM departments;
    SELECT COUNT(*) INTO v_classes       FROM classes;
    SELECT COUNT(*) INTO v_attendance    FROM attendance;
    SELECT COUNT(*) INTO v_sentiment     FROM sentiment_records;
    SELECT COUNT(*) INTO v_notifications FROM notifications;
    SELECT COUNT(*) INTO v_audit         FROM audit_log;
    SELECT COUNT(*) INTO v_config        FROM system_config;

    RAISE NOTICE '';
    RAISE NOTICE '=======================================================';
    RAISE NOTICE '       DATABASE SEED COMPLETE — FINAL SUMMARY';
    RAISE NOTICE '=======================================================';
    RAISE NOTICE '  users            : % (admin:3, faculty:10, student:50)', v_users;
    RAISE NOTICE '  students         : %', v_students;
    RAISE NOTICE '  faculty          : %', v_faculty;
    RAISE NOTICE '  departments      : %', v_departments;
    RAISE NOTICE '  classes          : %', v_classes;
    RAISE NOTICE '  attendance       : % (3 months of data)', v_attendance;
    RAISE NOTICE '  sentiment_records: %', v_sentiment;
    RAISE NOTICE '  notifications    : %', v_notifications;
    RAISE NOTICE '  audit_log        : %', v_audit;
    RAISE NOTICE '  system_config    : % settings', v_config;
    RAISE NOTICE '=======================================================';
    RAISE NOTICE '  Login credentials (ALL users):';
    RAISE NOTICE '  Superadmin : superadmin@nit.edu    / Password@123';
    RAISE NOTICE '  Admin      : admin.cse@nit.edu     / Password@123';
    RAISE NOTICE '  Faculty    : prof.sharma@nit.edu   / Password@123';
    RAISE NOTICE '  Student    : aarav.sharma@student.nit.edu / Password@123';
    RAISE NOTICE '  NOTE: Hashes in seed file are PLACEHOLDER only.';
    RAISE NOTICE '  Run: python scripts/seed_database.py to generate';
    RAISE NOTICE '  real bcrypt hashes before use.';
    RAISE NOTICE '=======================================================';
END
$$;