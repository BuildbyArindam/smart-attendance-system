@echo off
REM ================================================================
REM  Smart Attendance System — Daily GitHub Push Script
REM  Usage: push_day.bat <day_number>
REM  Example: push_day.bat 1
REM ================================================================

SET DAY=%1

IF "%DAY%"=="" (
    echo ERROR: Please provide day number.
    echo Usage: push_day.bat 1
    exit /b 1
)

echo.
echo ============================================
echo   Pushing Day %DAY% code to GitHub
echo ============================================
echo.

cd /d C:\smart_attendance_system

REM Stage all new and modified files
git add .

REM Show what's being committed
echo Files being committed:
git status --short

REM Commit with day-specific message
git commit -m "Day %DAY%: [smart-attendance] Add production code for Day %DAY% — See PROJECT_PROGRESS.md for details"

REM Push to main branch
git push origin main

IF %ERRORLEVEL% EQU 0 (
    echo.
    echo ✅ Day %DAY% code successfully pushed to GitHub!
    echo    View at: https://github.com/YOUR_USERNAME/smart-attendance-system
) ELSE (
    echo.
    echo ❌ Push failed. Check your internet connection or GitHub credentials.
)

pause
```

---

## Step 3 — VS Code Workflow Per Day

Here is your **exact daily routine** in VS Code:

### After Claude generates a file:

**Option A — Copy-paste method (simplest):**
```
1. Claude gives you a file (e.g. database/sql/02_create_users_table.sql)
2. In VS Code Explorer: right-click the folder → New File → type the exact filename
3. Paste Claude's code into the file
4. Ctrl+S to save
5. Repeat for all files that day
6. At the end: open terminal and run: push_day.bat 1