# Remediation Baseline & Decision Log (Phase 0)

**Date:** 2026-12-21  
**Repository:** `sanatery_app-`  
**Phase 0 Status:** Completed prior to any code edits.

---

## 1. Baseline Branch, Working Tree & Discovered Commands

- **Current branch:** `member-2` (tracking `origin/member-2`)
- **Working-tree status at baseline:** `M backend/db.sqlite3` (updated during local login check), plus untracked gitignored `backend/.env`.
- **Discovered backend test command (must be executed from `backend/`):**
  - `python manage.py test` -> Baseline result: `Ran 7 tests in 10.658s` — `OK` (emitted `InsecureKeyLengthWarning` because local `.env` `DJANGO_SECRET_KEY` was 20 bytes).
  - `python manage.py check` -> Baseline result: `System check identified no issues (0 silenced).`
- **Discovered Flutter test & analysis commands (executed from repo root):**
  - `flutter test --no-pub` -> Baseline result: 5 passed, 1 failed (`Department and Shift models test` in `test/widget_test.dart:51` expected `'08:00 - 16:00'`, actual `'08:00 - 16:00 (8.0 hrs)'`).
  - `flutter analyze --no-pub` -> Baseline result: `No issues found! (ran in 13.3s)`.

---

## 2. Actual Model Relationships & Role Names

### Roles (`apps.accounts.models.User.Role`)
- `ADMIN` (`is_admin` is `role == 'ADMIN' or is_superuser`)
- `MANAGER` (`is_manager` is `role == 'MANAGER'`)
- `SUPERVISOR` (`is_supervisor` is `role == 'SUPERVISOR'`)

### Models & Foreign Keys
- `Department` (`departments`)
- `Shift` (`shifts`)
- `Staff` (`staff`): `department -> Department (PROTECT)`, `shift -> Shift (PROTECT, null=True)`. Status: `ACTIVE | INACTIVE`. Compensation fields: `monthly_salary`, `overtime_rate`, computed properties `daily_salary`, `shift_hours`, `hourly_salary`, `standard_ot_rate_1_5x`.
- `Attendance` (`attendance`): `staff -> Staff (PROTECT)`. Status: `PRESENT | HALF_DAY | ABSENT | LEAVE`. Constraints: `UniqueConstraint(['staff', 'date'], name='unique_staff_date_attendance')`, `CheckConstraint` `0 <= overtime_hours <= 12`. Verified `backend/db.sqlite3` currently contains `0` duplicate `(staff_id, date)` rows.
- `AdvanceSalary` (`advances`): `staff -> Staff (PROTECT)`. Status: `APPROVED | DEDUCTED | CANCELLED`. Constraint: `amount > 0`.
- `Payroll` (`payroll`): `staff -> Staff (PROTECT)`. Status: `DRAFT | FINALIZED`. Constraints: `UniqueConstraint(['staff', 'month', 'year'], name='unique_staff_month_year_payroll')`, non-negative `base_salary` & `net_salary`, `0 <= paid_days <= 31`, `1 <= month <= 12`.

---

## 3. Exact Current Payroll Fields, Formulas & Defects

### Current `Payroll` Model Fields
`id`, `staff`, `month`, `year`, `base_salary`, `payroll_days` (default `30.00`), `paid_days`, `attendance_deduction`, `overtime_hours`, `overtime_rate`, `overtime_amount`, `gross_salary`, `advance_deduction`, `other_deductions`, `net_salary`, `status`, `generated_at`, `finalized_at`, `created_at`, `updated_at`. Computed property: `base_payable`.

### Current Calculation (`backend/apps/payroll/services.py`)
- `daily_salary = (base_salary / 30.00).quantize(0.01)`
- `paid_days = (present_count * 1.0 + half_day_count * 0.5).quantize(0.01)`
- `base_payable = (paid_days * daily_salary).quantize(0.01)`
- `attendance_deduction = (max(0, 30.00 - paid_days) * daily_salary).quantize(0.01)`
- `overtime_amount = (total_ot_hours * overtime_rate).quantize(0.01)`
- **Confirmed defect (gross formula):** `gross_salary = (base_salary + overtime_amount).quantize(0.01)` uses contractual `base_salary` instead of `base_payable + overtime_amount + other_bonuses`.
- **Confirmed defect (net formula & missing bonuses/other deductions):** `net_salary = max(0.00, base_payable + overtime_amount - advance_deduction)` ignores `other_bonuses` and `other_deductions`.
- **Confirmed defect (snapshot gaps):** `days_present`, `days_half_day`, `days_absent`, `days_leave`, `base_payable`, and `other_bonuses` are not persisted on `Payroll`.
- **Confirmed defect (`finalize_all` atomicity in `backend/apps/payroll/views.py`):** Iterates over `qs` calling `PayrollCalculator.finalize_payroll_record(payroll)` per row in separate transactions with no outer `transaction.atomic()` and no row locking (`select_for_update`), permitting partial batch finalization on failure.

---

## 4. Current API Response vs. Flutter Model Fields

### Attendance Serializer Defect (`backend/apps/attendance/serializers.py`)
- `AttendanceCreateUpdateSerializer.validate_overtime_hours` returns early on line 33, leaving finalized-payroll lock validation and duplicate `(staff, date)` checks (lines 36–49) completely unreachable. Furthermore, lines 44–48 only check `self.instance is None`, omitting collision checks when updating an existing record's `staff` or `date`.

### Payroll API vs. `PayrollModel` (`lib/features/payroll/models/payroll_model.dart`)
- `PayrollListSerializer` (`GET /api/payroll/`) omits `shift_name`, `payroll_days`/`total_working_days`, `days_present`, `days_half_day`, `days_absent`, `days_leave`, `overtime_rate`, `base_payable`/`calculated_earned_salary`, `attendance_deduction`, `other_deductions`, `other_bonuses`, `is_finalized`.
- `PayrollDetailSerializer` (`GET /api/payroll/{id}/`) omits `days_present`, `days_half_day`, `days_absent`, `days_leave`, `other_bonuses`, `calculated_earned_salary`, `total_working_days`, `is_finalized`.
- `PayrollModel.fromJson` silently defaults omitted numeric fields to `0.0` and `is_finalized` to `false` (even when `status == 'FINALIZED'`), causing payslips opened from the payroll list to display `0` for earned wage and attendance day counts.

### RBAC Exposure (`backend/apps/staff/views.py`, `attendance`, `dashboard`)
- `StaffViewSet` allows `SUPERVISOR` (`IsAuthenticated`) to call `list` and `retrieve` with full compensation fields (`monthly_salary`, `overtime_rate`, `daily_salary`, `hourly_salary`, `standard_ot_rate_1_5x`).
- `AttendanceViewSet.daily_roster` and `AttendanceSerializer` expose `overtime_rate` and `overtime_amount` to `SUPERVISOR`.
- `DashboardKPIView` uses `permissions.IsAuthenticated` and returns `total_net_salary` and `total_advances_disbursed` to `SUPERVISOR`.

---

## 5. Current Offline & Token Storage Behaviour

- **Token storage (`lib/core/storage/token_storage.dart`):** Stores JWT `access_token`, `refresh_token`, and `user_data` in plain `SharedPreferences`.
- **Offline attendance (`lib/features/attendance/providers/attendance_provider.dart`):** Only saves a per-date draft (`attendance_draft_<YYYY-MM-DD>`) to `SharedPreferences` when `submitBulkAttendance` fails; if initial roster load fails offline, the screen shows an error view; there is no durable operation queue, operation ID/idempotency contract, retry/backoff, lifecycle/connectivity sync trigger, or per-operation state.

---

## 6. Confirmed Tracked Sensitive Files

- `backend/db.sqlite3` is tracked by Git (`git ls-files backend/db.sqlite3` -> `backend/db.sqlite3`) and is not ignored in `.gitignore`. It contains seeded accounts (`admin`, `manager`, `supervisor`) with password hashes and factory/payroll records.
- `backend/.env` is ignored by `.gitignore` (not tracked). `backend/.env.example` is tracked and contains placeholder development credentials.
- No pinned Python dependency file (`requirements.txt`) exists in `backend/` or repo root.

---

## 7. Implementation Decisions from Established Business Rules

1. **Payroll Arithmetic & Rounding:**
   - Fixed 30-day month (`payroll_days = Decimal('30.00')`) with explicit `ROUND_HALF_UP` to `Decimal('0.01')`.
   - `daily_rate = (base_salary / payroll_days).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)`
   - `paid_days = (days_present * Decimal('1.0') + days_half_day * Decimal('0.5')).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)`
   - `base_payable = (paid_days * daily_rate).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)`
   - `attendance_deduction = (max(Decimal('0.00'), payroll_days - paid_days) * daily_rate).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)`
   - `overtime_amount = (overtime_hours * overtime_rate).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)`
   - `gross_salary = (base_payable + overtime_amount + other_bonuses).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)`
   - `net_salary = max(Decimal('0.00'), (gross_salary - advance_deduction - other_deductions).quantize(Decimal('0.01'), rounding=ROUND_HALF_UP))`
2. **Payroll Snapshot Persistence:** Add `days_present`, `days_half_day`, `days_absent`, `days_leave`, `base_payable`, and `other_bonuses` fields to `Payroll` (via additive Django migration) so finalized payslips remain historically accurate and self-contained.
3. **Canonical Payroll API Contract:** Unify list and detail responses to include all canonical fields (`days_present`, `days_half_day`, `days_absent`, `days_leave`, `paid_days`, `payroll_days`/`total_working_days`, `base_salary`, `base_payable`/`calculated_earned_salary`, `attendance_deduction`, `overtime_hours`, `overtime_rate`, `overtime_amount`, `other_bonuses`, `advance_deduction`, `other_deductions`, `gross_salary`, `net_salary`, `status`, `is_finalized`, `generated_at`, `finalized_at`). Update `PayrollModel.fromJson` to require core financial fields explicitly rather than silently defaulting omitted fields to `0`.
4. **Access Control Policy (per `SRS_DOCUMENT.md` FR-AUTH-3 & NFR-SEC-4):**
   - `SUPERVISOR` is strictly denied all compensation fields (`monthly_salary`, `daily_salary`, `hourly_salary`, `overtime_rate`, `standard_ot_rate_1_5x`, `overtime_amount`) across Staff, Attendance, and Dashboard KPI endpoints, and remains denied access to Advances and Payroll endpoints.
   - `MANAGER` and `ADMIN` retain compensation/payroll read access per existing documented SRS policy; only `ADMIN` can alter employee `monthly_salary`/`overtime_rate`, activate/deactivate/delete staff, or generate/finalize payroll (Wait: verify `generate` — currently `IsAdminRole` in `PayrollViewSet`, preserve `IsAdminRole`!).
5. **Firebase / Auth Boundary:** Preserve `AuthNotifier`, `LoginScreen`, and `AuthRepository` public behavior; implement secure token storage behind the existing `TokenStorage` static API (`flutter_secure_storage`).
6. **Offline Sync Queue:** Implement a durable queue in `SharedPreferences` (non-sensitive roster drafts + queued operations with `operation_id`, `payload_version`, `staff_id`/`date` business keys, `created_at`, `retry_count`, `state`, `last_error`) paired with a backend idempotency key record on `bulk_mark` and single attendance creation so network retries are idempotent while distinct duplicate submissions are rejected.
