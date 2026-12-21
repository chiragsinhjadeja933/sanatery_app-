import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_button.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../../departments/providers/department_provider.dart';
import '../../shifts/providers/shift_provider.dart';
import '../../staff/providers/staff_provider.dart';
import '../providers/onboarding_provider.dart';
import '../widgets/auth_widgets.dart';

class ManagerAddUserScreen extends ConsumerStatefulWidget {
  const ManagerAddUserScreen({super.key});

  @override
  ConsumerState<ManagerAddUserScreen> createState() =>
      _ManagerAddUserScreenState();
}

class _ManagerAddUserScreenState extends ConsumerState<ManagerAddUserScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _employeeCodeController = TextEditingController();
  final _emailController = TextEditingController();
  final _designationController = TextEditingController();
  final _salaryController = TextEditingController(text: '15000');
  final _joiningDateController = TextEditingController(
    text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
  );
  final _tempPasswordController = TextEditingController();
  final _confirmTempPasswordController = TextEditingController();

  int? _departmentId;
  int? _shiftId;
  bool _obscurePw = true;
  bool _isSubmitting = false;
  String? _errorMessage;
  late String _operationId;

  @override
  void initState() {
    super.initState();
    _operationId = _newOperationId();
    Future.microtask(() {
      ref.read(departmentProvider.notifier).fetchDepartments();
      ref.read(shiftProvider.notifier).fetchShifts();
    });
  }

  String _newOperationId() {
    final rand = Random.secure();
    final suffix = rand.nextInt(1 << 30).toRadixString(16);
    return 'usr-create-${DateTime.now().microsecondsSinceEpoch}-$suffix';
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _phoneController.dispose();
    _employeeCodeController.dispose();
    _emailController.dispose();
    _designationController.dispose();
    _salaryController.dispose();
    _joiningDateController.dispose();
    _tempPasswordController.dispose();
    _confirmTempPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_departmentId == null) {
      setState(() => _errorMessage = 'Please select a department.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final phoneE164 = Validators.normalizePhoneToE164(_phoneController.text);
    final res = await ref
        .read(onboardingRepositoryProvider)
        .createManagedUser(
          fullName: _fullNameController.text.trim(),
          phoneE164: phoneE164,
          employeeCode: _employeeCodeController.text.trim().toUpperCase(),
          email: Validators.normalizeEmail(_emailController.text),
          departmentId: _departmentId!,
          shiftId: _shiftId,
          designation: _designationController.text.trim(),
          joiningDate: _joiningDateController.text.trim(),
          monthlySalary: _salaryController.text.trim(),
          temporaryPassword: _tempPasswordController.text,
          operationId: _operationId,
        );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (res.success && res.data != null) {
      // Wipe temporary password controller immediately; never display it afterward.
      _tempPasswordController.clear();
      _confirmTempPasswordController.clear();
      ref.read(staffProvider.notifier).fetchStaffList();
      final created = res.data!;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('Employee Account Created'),
          content: Text(
            'Created user & staff profile ${created.employeeCode} for ${created.user.fullName}. Share the temporary password through an approved secure channel. The user will be required to change it on first sign-in.',
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context, true);
      return;
    }

    // Preserve _operationId when retryable so retrying won't duplicate Firebase/Staff records;
    // rotate only on deterministic non-retryable validation errors.
    if (!res.isRetryable && res.statusCode != null && res.statusCode! < 500) {
      _operationId = _newOperationId();
    }
    setState(() {
      _errorMessage = res.message.isNotEmpty
          ? res.message
          : 'Unable to create user account.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final departments = ref.watch(departmentProvider).departments;
    final shifts = ref.watch(shiftProvider).shifts;
    _departmentId ??= departments.isNotEmpty ? departments.first.id : null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Add User & Staff')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_errorMessage != null)
                      AuthMessageBanner(message: _errorMessage!, isError: true),
                    AuthCardContainer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CustomTextField(
                            label: 'Full Name',
                            controller: _fullNameController,
                            hint: 'e.g. Ramesh Chauhan',
                            validator: Validators.fullNameField,
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Mobile Number',
                            controller: _phoneController,
                            hint: '+919876543210 or 9876543210',
                            keyboardType: TextInputType.phone,
                            validator: Validators.phoneField,
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Email Address',
                            controller: _emailController,
                            hint: 'employee@company.com',
                            keyboardType: TextInputType.emailAddress,
                            validator: Validators.emailField,
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Employee Code',
                            controller: _employeeCodeController,
                            hint: 'e.g. EMP601',
                            validator: (v) =>
                                Validators.requiredField(v, 'Employee code'),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Department',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<int>(
                            initialValue: _departmentId,
                            items: departments
                                .map(
                                  (d) => DropdownMenuItem<int>(
                                    value: d.id,
                                    child: Text(d.name),
                                  ),
                                )
                                .toList(),
                            validator: (v) =>
                                v == null ? 'Department is required' : null,
                            onChanged: (v) => setState(() => _departmentId = v),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Shift (Optional)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<int?>(
                            initialValue: _shiftId,
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('No Shift Assigned'),
                              ),
                              ...shifts.map(
                                (s) => DropdownMenuItem<int?>(
                                  value: s.id,
                                  child: Text(s.name),
                                ),
                              ),
                            ],
                            onChanged: (v) => setState(() => _shiftId = v),
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Designation',
                            controller: _designationController,
                            hint: 'e.g. Glaze Operator',
                            validator: (v) =>
                                Validators.requiredField(v, 'Designation'),
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Joining Date (YYYY-MM-DD)',
                            controller: _joiningDateController,
                            validator: (v) =>
                                Validators.requiredField(v, 'Joining date'),
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Monthly Salary',
                            controller: _salaryController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            validator: (v) =>
                                Validators.numericField(v, 'Monthly salary'),
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Temporary Password',
                            controller: _tempPasswordController,
                            obscureText: _obscurePw,
                            hint: 'Min 8 chars, upper, lower, digit, symbol',
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePw
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                              onPressed: () =>
                                  setState(() => _obscurePw = !_obscurePw),
                            ),
                            validator: Validators.passwordField,
                          ),
                          const SizedBox(height: 14),
                          CustomTextField(
                            label: 'Confirm Temporary Password',
                            controller: _confirmTempPasswordController,
                            obscureText: _obscurePw,
                            validator: (v) => Validators.confirmPasswordField(
                              v,
                              _tempPasswordController.text,
                            ),
                          ),
                          const SizedBox(height: 20),
                          CustomButton(
                            text: _errorMessage != null
                                ? 'Retry Create User & Staff'
                                : 'Create User & Staff',
                            isLoading: _isSubmitting,
                            onPressed: _isSubmitting ? null : _submit,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
