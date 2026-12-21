import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../../advances/models/advance_model.dart';
import '../../advances/providers/advance_provider.dart';
import '../../attendance/models/attendance_model.dart';
import '../../attendance/providers/attendance_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../dashboard/models/employee_dashboard_model.dart';
import '../../dashboard/providers/dashboard_provider.dart';
import '../../payroll/models/payroll_model.dart';
import '../../payroll/providers/payroll_provider.dart';
import '../../payroll/views/payslip_detail_modal.dart';
import '../../staff/models/staff_model.dart';
import '../../staff/providers/staff_provider.dart';

class EmployeeDashboardScreen extends ConsumerStatefulWidget {
  final ValueChanged<int>? onNavigateTab;

  const EmployeeDashboardScreen({super.key, this.onNavigateTab});

  @override
  ConsumerState<EmployeeDashboardScreen> createState() =>
      _EmployeeDashboardScreenState();
}

class _EmployeeDashboardScreenState
    extends ConsumerState<EmployeeDashboardScreen> {
  EmployeeDashboardModel? _dashboard;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final response = await ref
        .read(dashboardRepositoryProvider)
        .getMyDashboard();
    if (!mounted) return;
    if (response.success && response.data != null) {
      setState(() {
        _dashboard = response.data;
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage = response.message;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'My Portal',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _loadDashboard,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: AppColors.danger),
            tooltip: 'Sign Out',
            onPressed: () => ref.read(authProvider.notifier).logout(),
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (_isLoading && _dashboard == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_errorMessage != null && _dashboard == null) {
            return _buildSelfServiceError(
              context,
              ref,
              message: _errorMessage!,
              onRetry: _loadDashboard,
            );
          }
          final data = _dashboard;
          if (data == null) {
            return EmptyStateView(
              title: 'No Dashboard Data',
              message: 'Your employee dashboard details are not available yet.',
              buttonText: 'Refresh',
              onButtonPressed: _loadDashboard,
            );
          }

          final profile = data.profile;
          final today = data.todayAttendance;
          final monthAtt = data.currentMonthAttendance;
          final payroll = data.currentMonthPayroll;

          return RefreshIndicator(
            onRefresh: _loadDashboard,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                profile.fullName.isNotEmpty
                                    ? profile.fullName
                                    : (user?.fullName ?? 'Employee'),
                                style: GoogleFonts.outfit(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            StatusBadge.fromStaffStatus(profile.status),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${profile.employeeCode} • ${profile.departmentName} • ${profile.designation}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Shift: ${profile.shiftName ?? 'Unassigned'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.accentLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  _SectionCard(
                    title: "Today's Attendance (${today.date})",
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        StatusBadge.fromAttendanceStatus(today.status),
                        Text(
                          'OT: ${today.overtimeHours.toStringAsFixed(2)} hrs • ${Formatters.formatCurrency(today.overtimePaymentAmount)}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  _SectionCard(
                    title:
                        'This Month (${Formatters.formatMonthYear(monthAtt.month, monthAtt.year)})',
                    child: Column(
                      children: [
                        Row(
                          children: [
                            _StatTile(
                              label: 'Paid Days',
                              value: monthAtt.paidDays.toStringAsFixed(1),
                            ),
                            _StatTile(
                              label: 'Present',
                              value: '${monthAtt.daysPresent}',
                            ),
                            _StatTile(
                              label: 'OT Hrs',
                              value: monthAtt.overtimeHours.toStringAsFixed(1),
                            ),
                            _StatTile(
                              label: 'OT Pay',
                              value: Formatters.formatCurrency(
                                monthAtt.overtimePaymentAmount,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  _SectionCard(
                    title: 'Current Month Payslip & Advances',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (payroll != null) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    Formatters.formatCurrency(
                                      payroll.netSalary,
                                    ),
                                    style: GoogleFonts.outfit(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  Text(
                                    'Net Payable (${payroll.status})',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              TextButton.icon(
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (_) =>
                                      PayslipDetailModal(payroll: payroll),
                                ),
                                icon: const Icon(Icons.receipt_long_outlined),
                                label: const Text('View Payslip'),
                              ),
                            ],
                          ),
                        ] else
                          const Text(
                            'Payroll for this month has not been generated yet.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        const Divider(height: 20),
                        Text(
                          'Advances This Month: ${data.currentMonthAdvancesCount} (${Formatters.formatCurrency(data.currentMonthAdvancesTotal)})',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (widget.onNavigateTab != null) ...[
                    Text(
                      'My Self-Service',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => widget.onNavigateTab!(1),
                            icon: const Icon(Icons.fact_check_outlined),
                            label: const Text('My Attendance'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => widget.onNavigateTab!(2),
                            icon: const Icon(Icons.payments_outlined),
                            label: const Text('My Payslips'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => widget.onNavigateTab!(3),
                            icon: const Icon(Icons.request_quote_outlined),
                            label: const Text('My Advances'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => widget.onNavigateTab!(4),
                            icon: const Icon(Icons.person_outline),
                            label: const Text('My Profile'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class EmployeeAttendanceScreen extends ConsumerStatefulWidget {
  const EmployeeAttendanceScreen({super.key});

  @override
  ConsumerState<EmployeeAttendanceScreen> createState() =>
      _EmployeeAttendanceScreenState();
}

class _EmployeeAttendanceScreenState
    extends ConsumerState<EmployeeAttendanceScreen> {
  late int _month;
  late int _year;
  List<AttendanceRecordModel> _records = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = now.month;
    _year = now.year;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final res = await ref
        .read(attendanceRepositoryProvider)
        .getMyAttendanceRecords(month: _month, year: _year);
    if (!mounted) return;
    if (res.success && res.data != null) {
      setState(() {
        _records = res.data!;
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = res.message;
        _isLoading = false;
      });
    }
  }

  void _changeMonth(int delta) {
    setState(() {
      _month += delta;
      if (_month < 1) {
        _month = 12;
        _year -= 1;
      } else if (_month > 12) {
        _month = 1;
        _year += 1;
      }
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Attendance'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => _changeMonth(-1),
                ),
                Text(
                  Formatters.formatMonthYear(_month, _year),
                  style: GoogleFonts.outfit(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => _changeMonth(1),
                ),
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? _buildSelfServiceError(
                    context,
                    ref,
                    message: _error!,
                    onRetry: _load,
                  )
                : _records.isEmpty
                ? EmptyStateView(
                    title: 'No Attendance Records',
                    message:
                        'No attendance logged for ${Formatters.formatMonthYear(_month, _year)}.',
                    buttonText: 'Refresh',
                    onButtonPressed: _load,
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _records.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, index) {
                        final rec = _records[index];
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    rec.date,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'OT: ${rec.overtimeHours.toStringAsFixed(2)} hrs • OT Pay: ${Formatters.formatCurrency(rec.overtimePaymentAmount)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  if (rec.remarks.isNotEmpty)
                                    Text(
                                      rec.remarks,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textTertiary,
                                      ),
                                    ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  StatusBadge.fromAttendanceStatus(rec.status),
                                  if (rec.isPayrollFinalized) ...[
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Payroll Locked',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: AppColors.textTertiary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class EmployeePayrollScreen extends ConsumerStatefulWidget {
  const EmployeePayrollScreen({super.key});

  @override
  ConsumerState<EmployeePayrollScreen> createState() =>
      _EmployeePayrollScreenState();
}

class _EmployeePayrollScreenState extends ConsumerState<EmployeePayrollScreen> {
  List<PayrollModel> _payrolls = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final res = await ref.read(payrollRepositoryProvider).getMyPayrolls();
    if (!mounted) return;
    if (res.success && res.data != null) {
      setState(() {
        _payrolls = res.data!;
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = res.message;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Payslips'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildSelfServiceError(
              context,
              ref,
              message: _error!,
              onRetry: _load,
            )
          : _payrolls.isEmpty
          ? EmptyStateView(
              title: 'No Payslips Yet',
              message: 'No payroll records have been generated for you yet.',
              buttonText: 'Refresh',
              onButtonPressed: _load,
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: _payrolls.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, index) {
                  final p = _payrolls[index];
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => showDialog(
                      context: context,
                      builder: (_) => PayslipDetailModal(payroll: p),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                Formatters.formatMonthYear(p.month, p.year),
                                style: GoogleFonts.outfit(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Paid: ${p.paidDays.toStringAsFixed(1)}d • OT: ${p.overtimeHours.toStringAsFixed(1)}h (${Formatters.formatCurrency(p.overtimePaymentAmount)})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                Formatters.formatCurrency(p.netSalary),
                                style: GoogleFonts.outfit(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              StatusBadge.fromPayrollStatus(p.status),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class EmployeeAdvancesScreen extends ConsumerStatefulWidget {
  const EmployeeAdvancesScreen({super.key});

  @override
  ConsumerState<EmployeeAdvancesScreen> createState() =>
      _EmployeeAdvancesScreenState();
}

class _EmployeeAdvancesScreenState
    extends ConsumerState<EmployeeAdvancesScreen> {
  List<AdvanceSalaryModel> _advances = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final res = await ref.read(advanceRepositoryProvider).getMyAdvances();
    if (!mounted) return;
    if (res.success && res.data != null) {
      setState(() {
        _advances = res.data!;
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = res.message;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Advances'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildSelfServiceError(
              context,
              ref,
              message: _error!,
              onRetry: _load,
            )
          : _advances.isEmpty
          ? EmptyStateView(
              title: 'No Advances',
              message: 'You have no salary advance records.',
              buttonText: 'Refresh',
              onButtonPressed: _load,
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: _advances.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) {
                  final a = _advances[index];
                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              Formatters.formatCurrency(a.amount),
                              style: GoogleFonts.outfit(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${a.date}${a.reason.isNotEmpty ? ' • ${a.reason}' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        StatusBadge.fromAdvanceStatus(a.status),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class EmployeeProfileScreen extends ConsumerStatefulWidget {
  const EmployeeProfileScreen({super.key});

  @override
  ConsumerState<EmployeeProfileScreen> createState() =>
      _EmployeeProfileScreenState();
}

class _EmployeeProfileScreenState extends ConsumerState<EmployeeProfileScreen> {
  StaffModel? _profile;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final res = await ref.read(staffRepositoryProvider).getMyProfile();
    if (!mounted) return;
    if (res.success && res.data != null) {
      setState(() {
        _profile = res.data;
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = res.message;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || _profile == null
          ? _buildSelfServiceError(
              context,
              ref,
              message: _error ?? 'Unable to load your employee profile.',
              onRetry: _load,
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  children: [
                    _SectionCard(
                      title: 'Employment Details',
                      child: Column(
                        children: [
                          _KeyValueRow('Employee Code', _profile!.employeeCode),
                          _KeyValueRow('Full Name', _profile!.fullName),
                          _KeyValueRow('Department', _profile!.departmentName),
                          _KeyValueRow('Designation', _profile!.designation),
                          _KeyValueRow(
                            'Shift',
                            _profile!.shiftName ?? 'Unassigned',
                          ),
                          _KeyValueRow('Joining Date', _profile!.joiningDate),
                          _KeyValueRow('Phone', _profile!.phone),
                          _KeyValueRow('Status', _profile!.status),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _SectionCard(
                      title: 'Compensation Summary',
                      child: Column(
                        children: [
                          _KeyValueRow(
                            'Monthly Salary',
                            Formatters.formatCurrency(_profile!.monthlySalary),
                          ),
                          _KeyValueRow(
                            'Daily Rate (30-day)',
                            Formatters.formatCurrency(_profile!.dailySalary),
                          ),
                          _KeyValueRow(
                            'Hourly Rate',
                            Formatters.formatCurrency(
                              _profile!.hourlySalary,
                              showDecimals: true,
                            ),
                          ),
                          if (_profile!.activeSalaryEffectiveFrom != null)
                            _KeyValueRow(
                              'Effective From',
                              _profile!.activeSalaryEffectiveFrom!,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.outfit(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;

  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  final String label;
  final String value;

  const _KeyValueRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

Widget _buildSelfServiceError(
  BuildContext context,
  WidgetRef ref, {
  required String message,
  required VoidCallback onRetry,
}) {
  if (message.toLowerCase().contains('not linked')) {
    final user = ref.watch(authProvider).user;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.infoLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.badge_outlined,
                    size: 36,
                    color: AppColors.infoDark,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Account Ready — Profile Not Linked Yet',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Your account is verified and active. An Administrator can link your employee profile or promote your account to Manager from User Management.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textTertiary,
                    height: 1.4,
                  ),
                ),
                if (user != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      children: [
                        _KeyValueRow('Name', user.fullName),
                        if (user.email.isNotEmpty) _KeyValueRow('Email', user.email),
                        if (user.phone.isNotEmpty) _KeyValueRow('Phone', user.phone),
                        _KeyValueRow('Role', user.role.displayName),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Check Again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
  return ErrorView(message: message, onRetry: onRetry);
}
