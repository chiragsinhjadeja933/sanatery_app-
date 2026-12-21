import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_button.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/user_provider.dart';
import '../../departments/providers/department_provider.dart';
import '../../departments/views/departments_screen.dart';
import '../../shifts/providers/shift_provider.dart';
import '../../shifts/views/shifts_screen.dart';
import '../models/staff_model.dart';
import '../providers/staff_provider.dart';

class StaffFormScreen extends ConsumerStatefulWidget {
  final StaffModel? staff;
  final int? linkedUserId;
  final String? initialFullName;
  final String? initialPhone;

  const StaffFormScreen({
    super.key,
    this.staff,
    this.linkedUserId,
    this.initialFullName,
    this.initialPhone,
  });

  @override
  ConsumerState<StaffFormScreen> createState() => _StaffFormScreenState();
}

class _StaffFormScreenState extends ConsumerState<StaffFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _codeController;
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _desigController;
  late final TextEditingController _salaryController;
  late final TextEditingController _salaryReasonController;

  DateTime _joiningDate = DateTime.now();
  DateTime _salaryEffectiveDate = DateTime.now();
  int? _selectedDepartmentId;
  int? _selectedShiftId;
  bool _isSaving = false;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final s = widget.staff;
    _codeController = TextEditingController(text: s?.employeeCode ?? '');
    _nameController = TextEditingController(
      text: s?.fullName ?? widget.initialFullName ?? '',
    );
    _phoneController = TextEditingController(
      text: s?.phone ?? widget.initialPhone ?? '',
    );
    _desigController = TextEditingController(text: s?.designation ?? '');
    _salaryController = TextEditingController(
      text: s != null ? s.monthlySalary.toStringAsFixed(2) : '25000',
    );
    _salaryReasonController = TextEditingController();
    _salaryController.addListener(() {
      if (mounted) setState(() {});
    });

    if (s != null) {
      _selectedDepartmentId = s.departmentId;
      _selectedShiftId = s.shiftId;
      try {
        _joiningDate = DateTime.parse(s.joiningDate);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _desigController.dispose();
    _salaryController.dispose();
    _salaryReasonController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _joiningDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _joiningDate = picked);
    }
  }

  Future<void> _pickSalaryEffectiveDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _salaryEffectiveDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _salaryEffectiveDate = picked);
    }
  }

  Future<void> _saveStaff() async {
    setState(() => _submitError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_selectedDepartmentId == null) {
      setState(() => _submitError = 'Please select a department');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a department')),
      );
      return;
    }

    final isManagerOrAdmin =
        ref.read(authProvider).user?.isManagerOrAdmin ?? false;
    setState(() => _isSaving = true);

    final isEditing = widget.staff != null;
    bool ok = false;

    if (isEditing) {
      final updateData = <String, dynamic>{
        'employee_code': _codeController.text.trim(),
        'full_name': _nameController.text.trim(),
        'phone': _phoneController.text.trim(),
        'designation': _desigController.text.trim(),
        'department': _selectedDepartmentId,
        'shift': _selectedShiftId,
        'joining_date': Formatters.formatApiDate(_joiningDate),
      };
      if (isManagerOrAdmin) {
        final enteredSalary =
            double.tryParse(_salaryController.text.trim()) ?? 0;
        final salaryChanged =
            (enteredSalary - widget.staff!.monthlySalary).abs() >= 0.005;
        updateData['monthly_salary'] = enteredSalary.toStringAsFixed(2);
        if (salaryChanged) {
          updateData['effective_from'] = Formatters.formatApiDate(
            _salaryEffectiveDate,
          );
          final reason = _salaryReasonController.text.trim();
          if (reason.isNotEmpty) {
            updateData['salary_change_reason'] = reason;
          }
        }
      }
      ok = await ref
          .read(staffProvider.notifier)
          .updateStaff(widget.staff!.id, updateData);
    } else {
      final newStaff = StaffModel(
        id: 0,
        userId: widget.linkedUserId,
        employeeCode: _codeController.text.trim(),
        fullName: _nameController.text.trim(),
        phone: _phoneController.text.trim(),
        joiningDate: Formatters.formatApiDate(_joiningDate),
        departmentId: _selectedDepartmentId!,
        departmentName: '',
        designation: _desigController.text.trim(),
        shiftId: _selectedShiftId,
        salaryType: 'MONTHLY',
        monthlySalary: isManagerOrAdmin
            ? (double.tryParse(_salaryController.text.trim()) ?? 0)
            : 0,
        dailySalary: 0,
        status: 'ACTIVE',
      );
      ok = await ref.read(staffProvider.notifier).createStaff(newStaff);
    }

    if (!mounted) return;
    final staffState = ref.read(staffProvider);
    setState(() {
      _isSaving = false;
      if (!ok) {
        _submitError =
            staffState.errorMessage ?? 'Unable to save employee changes';
      }
    });

    if (ok) {
      if (widget.linkedUserId != null || widget.staff?.userId != null) {
        await ref.read(userProvider.notifier).fetchAll();
      }
      if (!mounted) return;
      final recalcCount =
          staffState.lastUpdatedStaff?.recalculatedDraftPayrolls.length ?? 0;
      final successMsg = isEditing
          ? (recalcCount > 0
                ? 'Employee updated ($recalcCount draft payroll(s) recalculated)'
                : 'Employee updated')
          : 'Employee registered successfully';
      Navigator.pop(context, true);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMsg)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_submitError ?? 'Unable to save employee changes'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final deptState = ref.watch(departmentProvider);
    final shiftState = ref.watch(shiftProvider);
    final authState = ref.watch(authProvider);
    final isManagerOrAdmin = authState.user?.isManagerOrAdmin ?? false;
    final isAdmin = authState.user?.isAdmin ?? false;
    final isEditing = widget.staff != null;

    // Auto select first department if none selected
    if (_selectedDepartmentId == null && deptState.departments.isNotEmpty) {
      _selectedDepartmentId = deptState.departments.first.id;
    }
    if (_selectedShiftId == null && shiftState.shifts.isNotEmpty) {
      _selectedShiftId = shiftState.shifts.first.id;
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(isEditing ? 'Edit Employee' : 'Register New Staff'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // General Info Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Personal & Employment Info',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: CustomTextField(
                            label: 'Employee Code',
                            controller: _codeController,
                            hint: 'EMP007',
                            validator: (v) =>
                                Validators.requiredField(v, 'Employee Code'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: CustomTextField(
                            label: 'Contact Phone',
                            controller: _phoneController,
                            hint: '9876543210',
                            keyboardType: TextInputType.phone,
                            validator: Validators.phoneField,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    CustomTextField(
                      label: 'Full Name',
                      controller: _nameController,
                      hint: 'e.g. Ramesh Patel',
                      validator: (v) =>
                          Validators.requiredField(v, 'Full Name'),
                    ),
                    const SizedBox(height: 16),
                    CustomTextField(
                      label: 'Designation / Role',
                      controller: _desigController,
                      hint: 'e.g. Machine Operator, Helper, QC Lead',
                      validator: (v) =>
                          Validators.requiredField(v, 'Designation'),
                    ),
                    const SizedBox(height: 16),

                    // Joining Date Picker
                    const Text(
                      'Joining Date',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              Formatters.formatDate(_joiningDate),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const Icon(
                              Icons.calendar_today_outlined,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Deployment & Shift Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Department & Work Shift',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Department Dropdown
                    const Text(
                      'Department',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (deptState.isLoading && deptState.departments.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: LinearProgressIndicator(),
                      )
                    else if (deptState.errorMessage != null &&
                        deptState.departments.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.dangerLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                deptState.errorMessage!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.dangerDark,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => ref
                                  .read(departmentProvider.notifier)
                                  .fetchDepartments(),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    else if (deptState.departments.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.warningLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'No departments configured yet. Create a department first.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.warningDark,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isAdmin)
                              TextButton.icon(
                                onPressed: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const DepartmentsScreen(),
                                    ),
                                  );
                                  if (!mounted) return;
                                  final depts =
                                      ref.read(departmentProvider).departments;
                                  if (_selectedDepartmentId == null &&
                                      depts.isNotEmpty) {
                                    setState(() {
                                      _selectedDepartmentId = depts.first.id;
                                    });
                                  }
                                },
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Add'),
                              ),
                          ],
                        ),
                      )
                    else
                      DropdownButtonFormField<int>(
                        key: ValueKey(
                          'dept_${deptState.departments.length}_$_selectedDepartmentId',
                        ),
                        initialValue:
                            deptState.departments.any(
                              (d) => d.id == _selectedDepartmentId,
                            )
                            ? _selectedDepartmentId
                            : null,
                        decoration: const InputDecoration(
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        validator: (val) =>
                            val == null ? 'Please select a department' : null,
                        items: deptState.departments.map((dept) {
                          return DropdownMenuItem<int>(
                            value: dept.id,
                            child: Text(dept.name),
                          );
                        }).toList(),
                        onChanged: (val) =>
                            setState(() => _selectedDepartmentId = val),
                      ),

                    const SizedBox(height: 16),

                    // Shift Dropdown
                    const Text(
                      'Work Shift',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (shiftState.isLoading && shiftState.shifts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: LinearProgressIndicator(),
                      )
                    else if (shiftState.errorMessage != null &&
                        shiftState.shifts.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.dangerLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                shiftState.errorMessage!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.dangerDark,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  ref.read(shiftProvider.notifier).fetchShifts(),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      DropdownButtonFormField<int?>(
                        key: ValueKey(
                          'shift_${shiftState.shifts.length}_$_selectedShiftId',
                        ),
                        initialValue:
                            shiftState.shifts.any((s) => s.id == _selectedShiftId)
                            ? _selectedShiftId
                            : null,
                        decoration: const InputDecoration(
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('No Specific Shift'),
                          ),
                          ...shiftState.shifts.map((shift) {
                            return DropdownMenuItem<int?>(
                              value: shift.id,
                              child: Text(
                                '${shift.name} (${shift.formattedSchedule})',
                              ),
                            );
                          }),
                        ],
                        onChanged: (val) =>
                            setState(() => _selectedShiftId = val),
                      ),
                      if (shiftState.shifts.isEmpty) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'No work shifts configured yet (optional).',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                            if (isAdmin)
                              TextButton.icon(
                                onPressed: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const ShiftsScreen(),
                                    ),
                                  );
                                  if (!mounted) return;
                                  final shifts = ref.read(shiftProvider).shifts;
                                  if (_selectedShiftId == null &&
                                      shifts.isNotEmpty) {
                                    setState(() {
                                      _selectedShiftId = shifts.first.id;
                                    });
                                  }
                                },
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Add Shift'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Compensation (Admin & Manager only)
              if (isManagerOrAdmin)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Compensation',
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      CustomTextField(
                        label: 'Monthly Base Salary (₹)',
                        controller: _salaryController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) =>
                            Validators.numericField(v, 'Monthly Salary'),
                      ),
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) {
                          final enteredSalary =
                              double.tryParse(_salaryController.text.trim()) ??
                              0;
                          final clampedSalary = enteredSalary < 0
                              ? 0.0
                              : enteredSalary;
                          double shiftHours = widget.staff?.shiftHours ?? 8.0;
                          if (_selectedShiftId != null) {
                            final matchedShift = shiftState.shifts
                                .where((e) => e.id == _selectedShiftId)
                                .firstOrNull;
                            if (matchedShift != null &&
                                matchedShift.durationHours > 0) {
                              shiftHours = matchedShift.durationHours;
                            }
                          }
                          final dailyPreview = clampedSalary / 30.0;
                          final hourlyPreview = shiftHours > 0
                              ? dailyPreview / shiftHours
                              : 0.0;
                          return Text(
                            'Daily Rate (30-day): ${Formatters.formatCurrency(dailyPreview)}  •  '
                            'Hourly Rate: ${Formatters.formatCurrency(hourlyPreview, showDecimals: true)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          );
                        },
                      ),
                      if (isEditing) ...[
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Salary Effective From',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _pickSalaryEffectiveDate,
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                                size: 16,
                              ),
                              label: Text(
                                Formatters.formatDate(_salaryEffectiveDate),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        CustomTextField(
                          label: 'Salary Change Reason (Optional)',
                          controller: _salaryReasonController,
                        ),
                      ],
                    ],
                  ),
                ),

              if (_submitError != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    _submitError!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 24),

              // Submit Button
              CustomButton(
                text: isEditing ? 'Update Employee' : 'Register Employee',
                isLoading: _isSaving,
                icon: Icons.check_circle_outline,
                onPressed: _saveStaff,
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
