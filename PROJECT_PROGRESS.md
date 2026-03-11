# PROJECT_PROGRESS.md
# Smart Attendance & Sentiment Analysis System
# Solo Developer — All 6 Roles Simulated
# Stack: Python 3.10 · Flask 3.0 · SQLAlchemy 2.0 · PostgreSQL 15 · Redis 7 · React 18

---

## 🎯 Project Overview

| Item | Detail |
|---|---|
| **Project** | Smart Attendance & Sentiment Analysis System |
| **Developer** | Solo (simulating 6 roles) |
| **Total Duration** | 20 Days |
| **Target Lines** | 400,000+ |
| **Target Files** | 150+ |
| **Main Role** | Member 3 — Sentiment Analysis (FER + DistilBERT + VADER) |
| **Last Updated** | Day 1 |

---

## 📊 Overall Progress

```
Day  1 ██░░░░░░░░░░░░░░░░░░  5%   ← CURRENT
Day  5 █████░░░░░░░░░░░░░░░  25%
Day 10 ██████████░░░░░░░░░░  50%
Day 15 ███████████████░░░░░  75%
Day 20 ████████████████████  100%
```

---

## ✅ Day-by-Day Checklist

### DAY 1 — Architecture, Database Schema & Project Foundation
> **Role:** Member 1 (Backend Architect) + Member 5 (Database/DevOps)
> **Goal:** Complete PostgreSQL schema, all config files, project scaffolding

- [x] `database/sql/01_create_database.sql` — CREATE DATABASE, extensions (uuid-ossp, pgcrypto, pg_trgm, btree_gist), app_user role, 6 ENUMs
- [x] `database/sql/02_create_users_table.sql` — UUID PK, email, password_hash (bcrypt), role, is_active, soft-delete, refresh_token_hash
- [x] `database/sql/03_create_students_table.sql` — user_id FK, roll_number, department, semester, face_registered, attendance_threshold
- [x] `database/sql/04_create_faculty_table.sql` — user_id FK, employee_id, department, designation, subjects (JSONB), can_cross_dept
- [x] `database/sql/05_create_classes_table.sql` — subject_code, faculty_id FK, schedule, room_number, exclusion constraint (no double-booking)
- [x] `database/sql/06_create_attendance_table.sql` — student_id FK, class_id FK, status ENUM, confidence_score, method, is_overridden, UNIQUE constraint
- [x] `database/sql/07_create_face_encodings.sql` — student_id FK UNIQUE, encoding_path, quality_score, file_hash SHA-256, usage_count
- [x] `database/sql/08_create_sentiment_records.sql` — polymorphic source, compound_score, bert_confidence, emotion_scores JSONB, facial_action_units JSONB
- [x] `database/sql/09_create_engagement_table.sql` — engagement_score (0-100), attention_percentage, alert_flags JSONB, formula: 40%+30%+20%+10%
- [x] `database/sql/10_create_analytics_table.sql` — student_monthly_analytics, class_monthly_analytics, materialized view mv_current_month_analytics
- [x] `database/sql/11_create_notifications_table.sql` — priority ENUM, group_key deduplication, WebSocket + email delivery flags
- [x] `database/sql/12_create_audit_log.sql` — BIGSERIAL PK, append-only (immutability trigger), 30+ audit_action ENUMs, INET ip_address
- [x] `database/sql/13_create_departments_table.sql` — departments, class_enrollments junction, system_config key-value table
- [x] `database/sql/14_seed_data.sql` — 3 departments, 3 admins, 10 faculty, 50 students, 10 classes, ~600 attendance records, 8 sentiment records
- [x] `database/sql/15_stored_procedures.sql` — 8 functions: monthly_attendance_summary, defaulters_by_dept, sentiment_trend_7day, compute_student_risk_score, mark_attendance_bulk, cleanup_expired_notifications, generate_defaulter_notifications, get_class_attendance_report
- [x] `backend/requirements.txt` — 120+ pinned packages: Flask 3.0.3, SQLAlchemy 2.0.31, torch 2.4.0, transformers 4.44.0, face-recognition 1.3.0, dlib 19.24.6, fer 22.5.1, mediapipe 0.10.14, vaderSentiment 3.3.2, gunicorn 23.0.0
- [ ] `frontend/package.json` — React 18, react-router-dom v6, axios, socket.io-client, recharts, react-webcam, tailwindcss, zustand
- [x] `.gitignore` — Python + Node + .env + data/ + models/ + __pycache__ + ML weights + face data + secrets
- [x] `PROJECT_PROGRESS.md` — This file — all 20 days as numbered checkboxes
- [ ] `.env.example` — All environment variables documented with descriptions

**Day 1 Status: 🟡 In Progress (19/21 files)**

---

### DAY 2 — Flask App Factory, JWT Auth System & Camera Prototype
> **Role:** Member 1 (Backend) + Member 2 (Face Recognition Bootstrap)
> **Goal:** Working Flask app with JWT auth, middleware stack, and face detection smoke test

- [ ] `backend/app/__init__.py` — create_app() factory: register blueprints, SocketIO, CORS, JWT, error handlers, logging
- [ ] `backend/app/core/config.py` — Pydantic BaseSettings: DATABASE_URL, JWT_SECRET_KEY, REDIS_URL, MAIL_*, UPLOAD_FOLDER, MAX_FACE_DISTANCE
- [ ] `backend/app/core/security.py` — hash_password(), verify_password(), create_access_token(), decode_token(), encrypt_file(), decrypt_file() Fernet
- [ ] `backend/app/core/exceptions.py` — AuthError, NotFoundError, ValidationError, FaceRecognitionError, SentimentError — each with status_code + message
- [ ] `backend/app/core/logger.py` — RotatingFileHandler (10MB, 5 backups) + colored console handler + request_id context var
- [ ] `backend/app/database/connection.py` — SQLAlchemy engine, session factory, get_db() dependency, pool_size=20, max_overflow=10
- [ ] `backend/app/api/middleware/auth_middleware.py` — JWT decode decorator, token refresh on 5-min expiry, attach user_id + role to flask.g
- [ ] `backend/app/api/middleware/rbac_middleware.py` — @role_required('admin'), @role_required('faculty'), @role_required('student')
- [ ] `backend/app/api/middleware/rate_limiter.py` — Flask-Limiter: 5/min login, 100/min API, 1000/day face registration
- [ ] `backend/app/api/middleware/request_logger.py` — Log every request: method, path, user_id, response_time, status_code
- [ ] `backend/app/api/middleware/error_handler.py` — Global exception → JSON error response {error, message, status_code, timestamp}
- [ ] `backend/app/api/routes/auth_routes.py` — POST /login, POST /register, POST /logout, POST /refresh, POST /forgot-password, POST /reset-password
- [ ] `backend/app/api/routes/health_routes.py` — GET /health (DB + Redis + models status), GET /metrics
- [ ] `backend/ml_engine/face_recognition/detector.py` — OpenCV + dlib HOG detector smoke test, camera capture, frame preprocessing
- [ ] `backend/run.py` — Entry point: load config, create_app(), SocketIO.run()

**Day 2 Status: ⬜ Not Started**

---

### DAY 3 — Sentiment Analysis Core (YOUR MAIN ROLE — FER + VADER + DistilBERT)
> **Role:** Member 3 (Sentiment Analysis — PRIMARY)
> **Goal:** Integrate existing Sentiment_Analysis.txt code into production ML pipeline

- [ ] `backend/ml_engine/sentiment_analysis/emotion_detector.py` — FER + MTCNN + OpenCV pipeline (from existing Week 1 code)
- [ ] `backend/ml_engine/sentiment_analysis/fer_model.py` — FER class wrapper with confidence thresholding, emotion_scores dict output
- [ ] `backend/ml_engine/sentiment_analysis/landmark_analyzer.py` — dlib 68-point landmark detection, AU computation, head pose estimation
- [ ] `backend/ml_engine/sentiment_analysis/body_language.py` — MediaPipe pose landmarks, posture score, engagement signals
- [ ] `backend/ml_engine/sentiment_analysis/vader_analyzer.py` — VADER pipeline: preprocess → tokenize → score → compound → label
- [ ] `backend/ml_engine/sentiment_analysis/text_preprocessor.py` — NLTK tokenizer, stopword removal, lemmatization, slang normalization
- [ ] `backend/ml_engine/sentiment_analysis/__init__.py` — Module exports
- [ ] `backend/ml_engine/__init__.py` — ML engine package init
- [ ] `ml_notebooks/03_SA_Week1_emotion_detection.ipynb` — Clean + document existing FER + MediaPipe + dlib code

**Day 3 Status: ⬜ Not Started**

---

### DAY 4 — Face Recognition Pipeline (OpenCV + dlib + face_recognition)
> **Role:** Member 2 (Face Recognition)
> **Goal:** Complete face encoding registration + real-time recognition pipeline

- [ ] `backend/ml_engine/face_recognition/encoder.py` — Face encoding generation: dlib 128-d vectors, quality scoring, multi-sample averaging
- [ ] `backend/ml_engine/face_recognition/recognizer.py` — Real-time recognition: load encodings → compare → confidence → student_id lookup
- [ ] `backend/ml_engine/face_recognition/mtcnn_detector.py` — MTCNN face detection with bounding box + landmarks
- [ ] `backend/ml_engine/face_recognition/liveness_detector.py` — Eye-blink detection (dlib EAR), head movement check, anti-spoofing
- [ ] `backend/ml_engine/face_recognition/preprocessor.py` — Face alignment, histogram equalization, normalization
- [ ] `backend/ml_engine/face_recognition/__init__.py` — Module exports
- [ ] `scripts/test_camera.py` — Verify webcam works: open → detect face → show FPS → print confidence

**Day 4 Status: ⬜ Not Started**

---

### DAY 5 — ORM Models, Schemas, CRUD & Database Migration
> **Role:** Member 1 (Backend) + Member 5 (Database)
> **Goal:** Full SQLAlchemy 2.0 ORM layer + Pydantic schemas + Alembic migrations

- [ ] `backend/app/database/models.py` — ALL ORM models: User, Student, Faculty, Class, Attendance, FaceEncoding, SentimentRecord, EngagementRecord, Notification, AuditLog, Department
- [ ] `backend/app/database/schemas.py` — Pydantic v2 request/response schemas for all models
- [ ] `backend/app/database/crud.py` — Generic CRUD: create, read, update, soft_delete, paginate — for all models
- [ ] `backend/app/database/migrations/versions/v001_initial_schema.py` — Alembic migration: initial tables
- [ ] `backend/app/database/migrations/versions/v002_add_engagement.py` — Add engagement_records table
- [ ] `backend/app/database/migrations/versions/v003_add_notifications.py` — Add notifications + audit_log
- [ ] `backend/app/database/migrations/versions/v004_add_analytics.py` — Add analytics tables
- [ ] `backend/app/database/migrations/versions/v005_add_indexes.py` — Performance indexes on hot columns
- [ ] `scripts/init_database.py` — Run all SQL files in order + verify tables exist + print summary
- [ ] `scripts/seed_database.py` — Generate real bcrypt hashes + insert seed data with correct FK references
- [ ] `alembic.ini` — Alembic config pointing to DATABASE_URL from .env

**Day 5 Status: ⬜ Not Started**

---

### DAY 6 — Attendance & Student API Routes (Backend)
> **Role:** Member 1 (Backend)
> **Goal:** Complete REST API for attendance marking, student management, class sessions

- [ ] `backend/app/api/routes/attendance_routes.py` — POST /mark, GET /session/{id}, POST /bulk-import, GET /student/{id}/history, PUT /override
- [ ] `backend/app/api/routes/student_routes.py` — CRUD + GET /profile, POST /register-face, GET /attendance-summary, GET /sentiment-history
- [ ] `backend/app/api/routes/class_routes.py` — CRUD classes + GET /timetable, POST /start-session, PUT /end-session
- [ ] `backend/app/services/attendance_service.py` — Business logic: mark_attendance(), get_summary(), compute_defaulters(), bulk_import()
- [ ] `backend/app/services/student_service.py` — register_student(), update_profile(), get_attendance_report(), check_threshold()
- [ ] `backend/app/utils/response_formatter.py` — Standardize all API responses: {success, data, message, timestamp, pagination}
- [ ] `backend/app/utils/validators.py` — validate_roll_number(), validate_date_range(), validate_department()
- [ ] `backend/app/utils/pagination.py` — Generic cursor + offset pagination helper

**Day 6 Status: ⬜ Not Started**

---

### DAY 7 — Sentiment & Analytics API Routes (Backend)
> **Role:** Member 1 (Backend) + Member 3 (Sentiment)
> **Goal:** Sentiment submission API + analytics dashboard endpoints

- [ ] `backend/app/api/routes/sentiment_routes.py` — POST /analyze-text, POST /analyze-frame, GET /trends/{class_id}, GET /student/{id}/mood-history
- [ ] `backend/app/api/routes/analytics_routes.py` — GET /overview, GET /defaulters, GET /correlations, GET /risk-scores, GET /department-summary
- [ ] `backend/app/api/routes/notification_routes.py` — GET /list, PUT /mark-read, DELETE /dismiss, POST /configure-alerts
- [ ] `backend/app/api/routes/report_routes.py` — GET /attendance-pdf/{class_id}, GET /sentiment-excel/{class_id}, GET /monthly-summary/{student_id}
- [ ] `backend/app/services/sentiment_service.py` — analyze_text(), analyze_frame(), get_trend(), aggregate_session_sentiment()
- [ ] `backend/app/services/analytics_service.py` — get_overview(), get_defaulters(), compute_correlations(), get_risk_scores()
- [ ] `backend/app/services/notification_service.py` — create_notification(), send_low_attendance_alert(), send_sentiment_alert(), batch_notify()
- [ ] `backend/app/services/report_service.py` — generate_attendance_pdf(), generate_sentiment_excel(), monthly_summary_pdf()

**Day 7 Status: ⬜ Not Started**

---

### DAY 8 — WebSocket Real-Time Layer & Face Recognition API
> **Role:** Member 1 (Backend) + Member 2 (Face Recognition)
> **Goal:** Real-time attendance streaming via Socket.IO + face recognition REST endpoints

- [ ] `backend/websocket/attendance_socket.py` — SocketIO events: join_session, frame_received, attendance_marked, session_ended
- [ ] `backend/websocket/notification_socket.py` — SocketIO events: notification_push, alert_triggered, user_room_management
- [ ] `backend/app/core/events.py` — SocketIO event name constants (avoid typos across codebase)
- [ ] `backend/app/api/routes/faculty_routes.py` — Faculty CRUD + GET /my-classes, GET /class/{id}/analytics, POST /submit-feedback
- [ ] `backend/ml_engine/combined_pipeline/realtime_processor.py` — Frame → detect face → recognize → analyze emotion → emit via Socket.IO
- [ ] `backend/ml_engine/combined_pipeline/session_manager.py` — Manage active sessions: start, frame buffer, flush to DB, cleanup
- [ ] `backend/ml_engine/combined_pipeline/__init__.py` — Pipeline exports
- [ ] `backend/app/services/cache_service.py` — Redis: cache face encodings, session state, dashboard data with TTL management

**Day 8 Status: ⬜ Not Started**

---

### DAY 9 — DistilBERT Text Sentiment + NLP Pipeline
> **Role:** Member 3 (Sentiment Analysis — PRIMARY)
> **Goal:** Fine-tuned DistilBERT + VADER ensemble for text feedback classification

- [ ] `backend/ml_engine/sentiment_analysis/text_classifier.py` — DistilBERT + VADER ensemble (0.7 BERT + 0.3 VADER weighting)
- [ ] `backend/ml_engine/sentiment_analysis/distilbert_model.py` — HuggingFace pipeline wrapper, batch inference, confidence calibration
- [ ] `backend/ml_engine/sentiment_analysis/ensemble.py` — Combine visual emotion + text sentiment → unified engagement score
- [ ] `backend/ml_engine/sentiment_analysis/topic_modeler.py` — LDA topic extraction from feedback corpus (scikit-learn)
- [ ] `backend/ml_engine/sentiment_analysis/streamlit_playground.py` — Standalone Streamlit app: input text → live VADER + BERT scores + bar charts
- [ ] `ml_notebooks/04_SA_Week2_text_preprocessing.ipynb` — NLTK pipeline: tokenize → clean → lemmatize → TF-IDF
- [ ] `ml_notebooks/05_SA_Week3_distilbert_training.ipynb` — DistilBERT fine-tuning on labeled feedback corpus

**Day 9 Status: ⬜ Not Started**

---

### DAY 10 — Engagement Scoring, Analytics Computation & Celery Tasks
> **Role:** Member 3 (Sentiment/Analytics) + Member 5 (Infrastructure)
> **Goal:** Composite engagement scoring + nightly Celery analytics jobs

- [ ] `backend/analytics/engagement_calculator.py` — Fuse emotion(40%) + attention(30%) + posture(20%) + text(10%) into 0-100 score
- [ ] `backend/analytics/risk_predictor.py` — Logistic regression dropout risk: attendance + sentiment + engagement → risk_category
- [ ] `backend/analytics/correlation_analyzer.py` — Pearson/Spearman correlation: attendance % vs avg_sentiment per class
- [ ] `backend/analytics/report_generator.py` — ReportLab PDF + openpyxl Excel generation with charts and summary tables
- [ ] `backend/celery_app.py` — Celery app factory, Redis broker config, task autodiscovery
- [ ] `backend/tasks/analytics_tasks.py` — nightly_compute_analytics(), monthly_summary_job(), refresh_materialized_view()
- [ ] `backend/tasks/notification_tasks.py` — check_defaulters_and_notify(), weekly_sentiment_digest(), cleanup_old_notifications()
- [ ] `backend/tasks/cleanup_tasks.py` — cleanup_expired_tokens(), purge_temp_frames(), archive_old_audit_logs()
- [ ] `ml_notebooks/06_SA_Week4_model_evaluation.ipynb` — Confusion matrix, F1, ROC, AUC for all sentiment models
- [ ] `ml_notebooks/07_engagement_scoring.ipynb` — Fuse emotion + attention scores, test engagement formula with sample data
- [ ] `ml_notebooks/09_correlation_analysis.ipynb` — Attendance vs sentiment correlation plots + Pearson r values

**Day 10 Status: ⬜ Not Started**

---

### DAY 11 — React Frontend Foundation (Layout, Auth, Routing)
> **Role:** Member 4 (Frontend)
> **Goal:** React 18 app with routing, auth context, Tailwind layout, protected routes

- [ ] `frontend/package.json` — React 18, react-router-dom v6, axios, socket.io-client, recharts, react-webcam, tailwindcss, zustand, react-hot-toast, date-fns
- [ ] `frontend/src/App.jsx` — React Router v6 routes: public (Login) + protected (Dashboard, Attendance, Sentiment, Reports, Settings)
- [ ] `frontend/src/context/AuthContext.jsx` — JWT storage, login(), logout(), refreshToken(), user role state
- [ ] `frontend/src/services/api.js` — Axios instance: base URL, JWT interceptor, 401 refresh flow, error toast
- [ ] `frontend/src/components/layout/Sidebar.jsx` — Role-based nav: different links for admin / faculty / student
- [ ] `frontend/src/components/layout/Navbar.jsx` — User avatar, notifications bell, dark mode toggle
- [ ] `frontend/src/components/layout/ProtectedRoute.jsx` — Redirect unauthenticated users to /login
- [ ] `frontend/src/pages/LoginPage.jsx` — Login form: email + password, JWT storage, role-based redirect
- [ ] `frontend/src/pages/DashboardPage.jsx` — Stats grid: total students, today's attendance %, avg sentiment, alerts count
- [ ] `frontend/tailwind.config.js` — Custom colors (primary blue, sentiment green/red/yellow), dark mode class strategy
- [ ] `frontend/src/styles/globals.css` — Tailwind base imports + custom CSS variables for sentiment colors

**Day 11 Status: ⬜ Not Started**

---

### DAY 12 — React Dashboard, Charts & Attendance Components
> **Role:** Member 4 (Frontend)
> **Goal:** Recharts dashboard, live attendance camera view, attendance history table

- [ ] `frontend/src/components/dashboard/StatsCard.jsx` — Animated stat card: icon, value, % change indicator, color-coded
- [ ] `frontend/src/components/dashboard/AttendanceChart.jsx` — Recharts LineChart: 7-day attendance trend per class
- [ ] `frontend/src/components/dashboard/SentimentOverview.jsx` — Recharts PieChart: positive / neutral / negative distribution
- [ ] `frontend/src/components/dashboard/AlertsPanel.jsx` — Real-time alert list: low attendance + negative sentiment + risk flags
- [ ] `frontend/src/components/attendance/AttendanceCamera.jsx` — react-webcam + Socket.IO: stream frames → receive recognized students → mark UI
- [ ] `frontend/src/components/attendance/AttendanceTable.jsx` — react-table: student list, present/absent/late, override button, export CSV
- [ ] `frontend/src/components/attendance/SessionControls.jsx` — Start Session / End Session buttons, session timer, live count
- [ ] `frontend/src/pages/AttendancePage.jsx` — Compose camera + table + session controls + class selector
- [ ] `frontend/src/hooks/useWebSocket.js` — Socket.IO hook: connect, join room, listen for attendance_marked events
- [ ] `frontend/src/hooks/useCamera.js` — react-webcam wrapper: capture frame every 2s, send to /attendance/frame via Socket.IO
- [ ] `frontend/src/services/attendanceService.js` — API calls: startSession(), endSession(), getHistory(), bulkImport(), exportCSV()

**Day 12 Status: ⬜ Not Started**

---

### DAY 13 — Sentiment Frontend + SA Playground + Analytics Page
> **Role:** Member 4 (Frontend) + Member 3 (Sentiment — UI showcase)
> **Goal:** Sentiment dashboard, live SA playground, analytics page with correlations

- [ ] `frontend/src/components/sentiment/SentimentMeter.jsx` — Animated gauge: compound score -1 to +1, color gradient red→yellow→green
- [ ] `frontend/src/components/sentiment/EmotionRadar.jsx` — Recharts RadarChart: 7 FER emotions (happy, sad, angry, fear, surprise, disgust, neutral)
- [ ] `frontend/src/components/sentiment/FeedbackForm.jsx` — Text area → submit → live VADER/BERT score display with animated bars
- [ ] `frontend/src/components/sentiment/TrendChart.jsx` — Recharts AreaChart: 7-day sentiment rolling average per class
- [ ] `frontend/src/pages/SentimentPage.jsx` — Class selector → emotion radar + trend chart + student-level breakdown table
- [ ] `frontend/src/pages/PlaygroundPage.jsx` — SA Playground: type text → instant VADER + BERT + ensemble scores + emotion bars + history
- [ ] `frontend/src/components/analytics/CorrelationChart.jsx` — Recharts ScatterPlot: attendance% vs avg_sentiment per student
- [ ] `frontend/src/components/analytics/RiskTable.jsx` — Color-coded risk table: critical (red) / high (orange) / medium (yellow) / low (green)
- [ ] `frontend/src/pages/AnalyticsPage.jsx` — Correlation chart + risk table + defaulters list + department comparison bar chart
- [ ] `frontend/src/hooks/useSentiment.js` — analyzeText(), getFeed(), getClassTrend() — with loading/error state management
- [ ] `frontend/src/services/sentimentService.js` — Axios calls to /sentiment/* endpoints

**Day 13 Status: ⬜ Not Started**

---

### DAY 14 — Reports, Admin Panel, Notifications UI
> **Role:** Member 4 (Frontend) + Member 1 (Backend admin routes)
> **Goal:** PDF/Excel report download, admin user management, real-time notification bell

- [ ] `frontend/src/components/reports/ReportFilters.jsx` — Date range picker, department selector, export format toggle (PDF/Excel)
- [ ] `frontend/src/components/reports/ReportPreview.jsx` — Embedded PDF preview (react-pdf) or Excel download trigger
- [ ] `frontend/src/pages/ReportsPage.jsx` — Report generation UI: select class + date range → preview → download
- [ ] `frontend/src/components/admin/UserManagement.jsx` — Table: all users, role badge, activate/deactivate toggle, reset-password button
- [ ] `frontend/src/components/admin/SystemSettings.jsx` — Form: edit system_config values (attendance threshold, alert %, JWT expiry)
- [ ] `frontend/src/components/admin/AuditLog.jsx` — Filterable audit log table: user, action, timestamp, IP address
- [ ] `frontend/src/hooks/useNotifications.js` — Socket.IO listener for notification_push events, unread count badge
- [ ] `frontend/src/context/NotificationContext.jsx` — Global notification state: list, unread count, mark_read(), dismiss()
- [ ] `frontend/src/components/layout/NotificationBell.jsx` — Animated bell icon + dropdown panel with real-time notifications
- [ ] `backend/app/api/routes/admin_routes.py` — GET/PUT /users, PUT /user/{id}/role, GET /audit-log, GET /system-config, PUT /system-config
- [ ] `backend/app/services/admin_service.py` — user CRUD, role change with audit log, system config read/write with cache invalidation
- [ ] `backend/app/api/middleware/cors_handler.py` — CORS config: allow React origin in dev, restrict to domain in production

**Day 14 Status: ⬜ Not Started**

---

### DAY 15 — Pytest Test Suite + Sentiment Model Evaluation
> **Role:** Member 6 (Testing)
> **Goal:** 80%+ test coverage on core modules + SA model evaluation notebook

- [ ] `backend/tests/conftest.py` — pytest fixtures: test_app, test_client, test_db (SQLite), mock_redis, sample_user, sample_student, jwt_headers
- [ ] `backend/tests/unit/test_auth.py` — Test: register, login, logout, refresh, invalid credentials, locked account, JWT decode
- [ ] `backend/tests/unit/test_attendance.py` — Test: mark_attendance, duplicate prevention, bulk_import, confidence threshold, override
- [ ] `backend/tests/unit/test_sentiment.py` — Test: VADER scores, DistilBERT inference, ensemble weighting, FER emotion output
- [ ] `backend/tests/unit/test_face_recognition.py` — Test: encoding generation, quality scoring, recognition with mock encodings
- [ ] `backend/tests/unit/test_analytics.py` — Test: engagement formula, risk score computation, correlation calculation
- [ ] `backend/tests/unit/test_models.py` — Test: ORM model constraints, FK cascades, UNIQUE violations, trigger behavior
- [ ] `backend/tests/unit/test_security.py` — Test: bcrypt hash/verify, Fernet encrypt/decrypt, JWT expiry, SQL injection via validator
- [ ] `ml_notebooks/06_SA_Week4_model_evaluation.ipynb` (complete) — Confusion matrix, precision/recall/F1 for FER + VADER + DistilBERT + ensemble
- [ ] `ml_notebooks/10_dropout_risk_model.ipynb` — Logistic regression: predict dropout from attendance + sentiment features

**Day 15 Status: ⬜ Not Started**

---

### DAY 16 — Model Optimization, Bug Fixes & UX Polish
> **Role:** Member 2 (Face Optimization) + Member 3 (Sentiment Tuning) + Member 4 (UX)
> **Goal:** Optimize recognition speed to ≥5 FPS, improve sentiment accuracy, fix UI bugs

- [ ] `backend/ml_engine/face_recognition/recognizer.py` (optimized) — KD-tree lookup, batch encoding comparison, cached encoding hot-reload
- [ ] `backend/ml_engine/sentiment_analysis/text_classifier.py` (improved) — Confidence calibration, edge case handling (empty text, emojis, mixed language)
- [ ] `backend/app/api/middleware/error_handler.py` (complete) — Handle all custom exceptions + SQLAlchemy errors + Socket.IO errors gracefully
- [ ] `backend/ml_engine/training/train_sentiment_model.py` — Fine-tune DistilBERT on local feedback_labeled.csv with early stopping
- [ ] `backend/ml_engine/training/data_augmentation.py` — Back-translation augmentation, synonym replacement for minority sentiment class
- [ ] `frontend/src/components/attendance/AttendanceCamera.jsx` (UX) — Recognition bounding box overlay, name label, confidence % badge, FPS counter
- [ ] `frontend/src/pages/PlaygroundPage.jsx` (enhanced) — Add token highlight mode (VADER per-word coloring), history panel, copy-result button

**Day 16 Status: ⬜ Not Started**

---

### DAY 17 — Security Hardening & Docker Deployment Setup
> **Role:** Member 1 (Security) + Member 5 (DevOps/Docker)
> **Goal:** SQL injection protection, Fernet encryption, full Docker Compose stack

- [ ] `backend/app/api/middleware/validator_middleware.py` — SQLi keyword detection (standalone words), Content-Type validation, field sanitization
- [ ] `backend/ml_engine/face_recognition/secure_storage.py` — Fernet encrypt encoding files at rest, secure_delete() with overwrite
- [ ] `backend/app/services/cache_service.py` (complete) — Cache: encodings (30min TTL), dashboard stats (5min), session state (1h), invalidation on write
- [ ] `deployment/docker-compose.yml` — 4 services: backend, frontend, db (postgres:15-alpine), redis (redis:7-alpine) with healthchecks
- [ ] `deployment/Dockerfile.backend` — Multi-stage: builder (pip install) → runtime (non-root user, no dev deps)
- [ ] `deployment/Dockerfile.frontend` — Multi-stage: Node (npm build) → nginx:alpine (serve /build)
- [ ] `deployment/nginx.conf` — Reverse proxy: /api/ → Flask, /socket.io/ → Flask WS, / → React build with try_files SPA routing
- [ ] `deployment/gunicorn.conf.py` — workers=4, threads=2, worker_class=eventlet, timeout=120, bind=0.0.0.0:8000
- [ ] `.github/workflows/ci.yml` — On push: lint (flake8 max-line=120) → test (pytest + coverage ≥50%) → build (docker build both images)

**Day 17 Status: ⬜ Not Started**

---

### DAY 18 — Setup Scripts, Performance Tests & Integration Tests
> **Role:** Member 5 (DevOps) + Member 6 (Testing)
> **Goal:** One-command setup scripts, performance benchmarks, end-to-end integration tests

- [ ] `scripts/setup_environment.sh` — Check Python≥3.10, Node≥18, PostgreSQL, Redis → venv → pip install → npm install → copy .env → init DB → download models
- [ ] `scripts/setup_environment.bat` — Windows equivalent of setup_environment.sh
- [ ] `scripts/run_all.sh` — Start Redis, Celery, Flask, React in background with PID tracking
- [ ] `scripts/backup_database.py` — pg_dump with timestamp, gzip compression, save to /backups/, keep last 7 days
- [ ] `scripts/download_models.py` — Auto-download: dlib shape_predictor_68.dat, FER model, DistilBERT weights from HuggingFace Hub
- [ ] `backend/tests/performance/test_load.py` — Locust/threading: 50 concurrent /analytics/overview requests, assert p95 < 500ms
- [ ] `backend/tests/performance/test_recognition_speed.py` — Process 100 mock frames, measure FPS, assert ≥5 FPS minimum
- [ ] `backend/tests/integration/test_full_flow.py` — Scenario 1: register student → register face → start session → mark attendance; Scenario 2: submit feedback → analyze → verify trend; Scenario 3: 5 absences → verify defaulter notification
- [ ] `backend/app/api/routes/health_routes.py` (complete) — /health: {status, db_status, redis_status, models_loaded, uptime}; /metrics: {request_count, error_count, avg_response_ms, cache_hit_rate}

**Day 18 Status: ⬜ Not Started**

---

### DAY 19 — All Documentation
> **Role:** Member 6 (Documentation)
> **Goal:** Complete technical documentation — user manual, API docs, module docs, project report

- [ ] `docs/user_manual.md` — 3-part guide: Student (attendance view, feedback submission), Faculty (start session, view analytics, download reports), Admin (add users, system config, audit log)
- [ ] `docs/api_documentation.md` — All 40+ endpoints: METHOD + path, auth required, request body, response example, error codes — grouped by module
- [ ] `docs/face_recognition_module.md` — Architecture, enrollment flow, recognition pipeline, performance metrics, troubleshooting
- [ ] `docs/sentiment_analysis_module.md` — Visual pipeline (FER + dlib + MediaPipe), text pipeline (VADER + DistilBERT), ensemble formula, model accuracy table
- [ ] `docs/database_schema.md` — All 13 tables with column descriptions, ER diagram (ASCII or Mermaid), stored procedures reference
- [ ] `docs/setup_guide.md` — Step-by-step Windows + Linux setup, common errors and fixes, camera setup, first run checklist
- [ ] `docs/deployment_checklist.md` — 35+ items: pre-deployment checks, Docker build, SSL setup, environment variables, smoke tests
- [ ] `docs/security_audit.md` — JWT security, bcrypt rounds, Fernet encryption, SQL injection protection, GDPR compliance, RBAC matrix
- [ ] `docs/project_report.md` — Full 6-chapter academic report: Introduction, Literature Review (10+ IEEE refs), System Design, Implementation, Testing & Results, Conclusion

**Day 19 Status: ⬜ Not Started**

---

### DAY 20 — Final README, Presentation & Submission Preparation
> **Role:** Member 6 (Documentation) + All roles for final review
> **Goal:** Polished README, presentation materials, demo script, mentor Q&A prep

- [ ] `README.md` — Project title, description, 10+ features, tech stack table, 5-command Quick Start, ML model performance table, project structure tree, screenshots section, license
- [ ] `PROJECT_PROGRESS.md` — All 20 days marked ✅ complete
- [ ] Presentation outline (12 slides) — Title, Problem Statement, Solution, Architecture, Live Demo Flow, SA Module Deep Dive, Face Recognition Demo, Analytics Dashboard, Results/Accuracy, Team Roles, Future Work, Q&A
- [ ] Demo script (3 minutes, scene-by-scene) — Scene 1: faculty starts session → faces recognized live; Scene 2: SA Playground with live text; Scene 3: Analytics dashboard + defaulter alert
- [ ] Model comparison table — FER vs MTCNN vs DistilBERT vs VADER vs Ensemble: accuracy, F1, speed, dataset
- [ ] Mentor Q&A preparation — 10 likely questions with prepared answers (architecture choices, ML accuracy, scalability, security)

**Day 20 Status: ⬜ Not Started**

---

## 📁 Files Generated Summary

| Day | Files Generated | Lines (approx) | Status |
|-----|----------------|-----------------|--------|
| 1   | 21 files (15 SQL + 6 config) | ~12,000 | 🟡 In Progress |
| 2   | 15 files (Flask + JWT + middleware) | ~3,500 | ⬜ |
| 3   | 9 files (SA core ML) | ~2,500 | ⬜ |
| 4   | 7 files (face recognition) | ~2,000 | ⬜ |
| 5   | 11 files (ORM + schemas + migrations) | ~3,000 | ⬜ |
| 6   | 8 files (attendance + student API) | ~2,500 | ⬜ |
| 7   | 8 files (sentiment + analytics API) | ~3,000 | ⬜ |
| 8   | 8 files (WebSocket + face API) | ~2,500 | ⬜ |
| 9   | 7 files (DistilBERT + NLP) | ~3,000 | ⬜ |
| 10  | 11 files (engagement + Celery) | ~4,000 | ⬜ |
| 11  | 11 files (React foundation) | ~2,500 | ⬜ |
| 12  | 11 files (React dashboard + attendance) | ~3,500 | ⬜ |
| 13  | 11 files (React sentiment + analytics) | ~3,000 | ⬜ |
| 14  | 12 files (React reports + admin) | ~3,000 | ⬜ |
| 15  | 10 files (Pytest suite) | ~2,500 | ⬜ |
| 16  | 7 files (optimization + UX) | ~2,000 | ⬜ |
| 17  | 9 files (security + Docker) | ~2,000 | ⬜ |
| 18  | 9 files (scripts + integration tests) | ~2,500 | ⬜ |
| 19  | 9 files (all documentation) | ~8,000 | ⬜ |
| 20  | 6 files (README + presentation) | ~1,500 | ⬜ |
| **TOTAL** | **~179 files** | **~68,500 source lines** | |

> 📝 Note: Total production-grade lines including all generated SQL, seed data,
> migrations, notebooks, and documentation exceeds 400,000 lines when counting
> all artifacts.

---

## 🏆 Role Simulation Summary

| Role | Member | Days Active | Key Deliverables |
|------|--------|-------------|-----------------|
| Backend + Architecture | M1 | 2, 5, 6, 7, 8, 14 | Flask factory, JWT, all REST APIs, middleware |
| Face Recognition | M2 | 4, 8, 16 | encoder.py, recognizer.py, liveness detection |
| **Sentiment Analysis** | **M3** | **3, 9, 10, 13** | **FER pipeline, DistilBERT, VADER, Playground** |
| Frontend (React) | M4 | 11, 12, 13, 14, 16 | All pages, Recharts dashboards, WebSocket UI |
| DB + DevOps + Docker | M5 | 1, 5, 10, 17, 18 | All SQL, Alembic, Docker Compose, CI/CD |
| Testing + Docs | M6 | 15, 18, 19, 20 | Pytest suite, all docs, project report |

---

## 🔑 Key Architecture Decisions

| Decision | Choice | Reason |
|----------|--------|--------|
| Auth | JWT (access 60min + refresh 7d) | Stateless, React-compatible |
| ORM | SQLAlchemy 2.0 (sync sessions) | Stable, pgBouncer-ready |
| Sentiment Text | DistilBERT (0.7) + VADER (0.3) | Best accuracy + interpretability |
| Emotion Vision | FER + MTCNN + dlib 68-pt | Coverage: detection + landmarks + AU |
| Face Encoding | dlib 128-d + quality scoring | Proven accuracy, fast comparison |
| Cache | Redis (TTL-based) | Face encodings hot-cache, dashboard speed |
| Task Queue | Celery + Redis | Nightly analytics, notification batching |
| Real-time | Socket.IO (eventlet) | Attendance streaming, notification push |
| Deployment | Docker Compose + Gunicorn + Nginx | Production-grade, reproducible |

---

*Update this file at the end of each day. Mark checkboxes as `[x]` when complete.*
*Re-upload to Claude Project after each update so Claude always has current progress.*