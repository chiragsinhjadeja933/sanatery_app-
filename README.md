# Sanitary & Ceramic Factory Workforce & Payroll Management System

An industrial ERP and workforce management platform tailored for Sanitary & Ceramic manufacturing facilities. Built with **Flutter (Riverpod 2.6, Dio 5.7, Flutter Secure Storage)** on the frontend and **Django 5.2 / Django REST Framework (DRF)** with **SQLite (local dev) / PostgreSQL (production)** on the backend.

---

## 🌟 Key Features

- **Role-Based Access Control (RBAC):**
  - `ADMIN`: Full access, effective-dated monthly salary edits, user management, payroll generation, and all-or-nothing atomic payroll finalization.
  - `MANAGER`: Staff onboarding and profile/monthly-salary editing (with effective-dated salary history preserving finalized payroll), daily attendance & editable overtime payment management, advance management, payroll review, and financial KPI visibility.
  - `USER`: Self-service access only (requires server-side linked `Staff` record via `Staff.user`): views own profile, employment details, salary/payslips, advances, own attendance/overtime hours & payment, and personal dashboard via `/api/*/me/` and self-scoped list/detail endpoints. Denied coworker data and all write operations.
- **Formula-Driven 30-Day Payroll (`Decimal`, `ROUND_HALF_UP`):**
  - `paid_days` = `days_present * 1.0 + days_half_day * 0.5` (`ABSENT` and `LEAVE` = `0.0`).
  - `base_salary` = contractual monthly salary resolved for the payroll period from effective-dated `StaffSalaryHistory`; `base_payable` (`calculated_earned_salary`) = `(base_salary * paid_days) / 30.00`.
  - `overtime_amount` = sum of editable daily `attendance.overtime_payment_amount` within the payroll period (`overtime_hours` is recorded for reporting only).
  - `gross_salary` = `base_payable + overtime_amount + other_bonuses`.
  - `net_salary` = `max(0.00, gross_salary - advance_deduction - other_deductions)`.
  - `finalize_all` executes inside a single outer database transaction with row locking and pre-finalization validation across all targets.
- **Finalized-Payroll Attendance Locks & Uniqueness:**
  - Enforces one attendance record per `(staff, date)` at both serializer/service and database constraint levels, and blocks create/update/move/delete/bulk mutations when the target or original month is finalized.
- **Secure Token Storage:**
  - JWT access/refresh tokens and user session payloads are stored via `flutter_secure_storage` (platform keystore/keychain/credential store). `SharedPreferences` is used only for non-sensitive server URL preferences and the offline attendance queue.
- **Offline Attendance Sync Queue & Idempotency:**
  - Queues offline bulk attendance operations durably in `SharedPreferences` with `operation_id`, `payload_version`, `business_key`, retry counts, and `Pending` / `Synced` / `Needs Attention` status.
  - Processes automatically on app startup, foreground resume, connectivity restoration, foreground roster refresh, and manual retry using bounded exponential backoff (up to 5 retries for transient network/5xx errors) and terminal classification for `400`/`401`/`403`/`409` errors.
  - Backend stores `AttendanceSyncOperation` records so retrying the same `operation_id` + payload replays safely while distinct duplicate submissions remain rejected.
  - *Platform limitation:* Synchronization runs while the application is active or resumed in the foreground; OS-killed background sync daemons (e.g., WorkManager/BGTaskScheduler) are not implemented.

---

## 🏗️ Architecture & Database Tables

```
users ──< staff >── attendance
             │
             ├──< advances
             │
             └──< payroll
```

* **`users`**: System operator accounts with roles (`ADMIN`, `MANAGER`, `USER`).
* **`departments`**: Factory production divisions.
* **`shifts`**: Work shift schedules with dynamic duration hours.
* **`staff`** & **`staff_salary_history`**: Master employee directory (optionally linked `1:1` to `users`), shift assignments, and effective-dated monthly salary revision history.
* **`attendance`** & **`attendance_sync_operations`**: Daily presence records, overtime hours, editable daily overtime payment amounts, and idempotent sync operation logs.
* **`advances`**: Cash advances and loan ledger.
* **`payroll`**: Monthly payroll calculation snapshots with audit locking.

---

## 🚀 Quick Start Guide

### 1. Prerequisites
- [Flutter SDK](https://flutter.dev/docs/get-started/install) (Dart `^3.12.2`)
- [Python](https://www.python.org/downloads/) (`3.10+`; verified on `3.13.5`)

---

### 2. Backend Setup (Django REST Framework)

1. Navigate to `backend/`:
   ```bash
   cd backend
   ```

2. Install pinned Python dependencies:
   ```bash
   pip install -r requirements.txt
   ```
   *(For PostgreSQL in production, also install `psycopg2-binary` or `psycopg[binary]`.)*

3. Configure environment variables:
   ```bash
   copy .env.example .env
   ```
   Set a strong random `DJANGO_SECRET_KEY` (at least 32 characters). For production, set `DJANGO_DEBUG=False`, `USE_SQLITE=False`, explicit `DJANGO_ALLOWED_HOSTS`, and `CORS_ALLOW_ALL_ORIGINS=False` with `CORS_ALLOWED_ORIGINS`.

4. Run database migrations:
   ```bash
   python manage.py migrate
   ```

5. Bootstrap accounts securely:
   - **Recommended (any environment):** Create an administrator interactively:
     ```bash
     python manage.py createsuperuser
     ```
   - **Local development fixtures only (`DJANGO_DEBUG=True`):**
     Optionally set `SEED_ADMIN_PASSWORD`, `SEED_MANAGER_PASSWORD`, and `SEED_USER_PASSWORD` in your environment before running:
     ```bash
     python manage.py seed_factory_data
     ```
     Do not use default local fixture passwords in shared, staging, or production environments.

6. Start the backend server:
   ```bash
   python manage.py runserver 127.0.0.1:8000
   ```

---

### 3. Frontend Setup (Flutter App)

1. In the project root, fetch dependencies:
   ```bash
   flutter pub get
   ```

2. Launch the application:
   * **Chrome (Web):**
     ```bash
     flutter run -d chrome --web-port=3000
     ```
   * **Windows Desktop (requires Windows Developer Mode symlink support):**
     ```bash
     flutter run -d windows
     ```

---

## 🧪 Running Tests & Verification

- **Backend tests & system checks** (run from `backend/`):
  ```bash
  python manage.py check
  python manage.py migrate --check
  python manage.py test
  ```
- **Flutter tests & static analysis** (run from project root):
  ```bash
  flutter analyze --no-pub
  flutter test --no-pub
  ```

---

## 📄 License
This project is licensed under the MIT License.
