import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../../departments/providers/department_provider.dart';
import '../../shifts/providers/shift_provider.dart';
import '../models/auth_models.dart';
import '../providers/onboarding_provider.dart';

class RegistrationApprovalsScreen extends ConsumerStatefulWidget {
  const RegistrationApprovalsScreen({super.key});

  @override
  ConsumerState<RegistrationApprovalsScreen> createState() =>
      _RegistrationApprovalsScreenState();
}

class _RegistrationApprovalsScreenState
    extends ConsumerState<RegistrationApprovalsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(registrationApprovalsProvider.notifier).fetchRequests();
      ref.read(departmentProvider.notifier).fetchDepartments();
      ref.read(shiftProvider.notifier).fetchShifts();
    });
  }

  void _openApproveDialog(RegistrationRequestModel req) {
    final formKey = GlobalKey<FormState>();
    final codeController = TextEditingController();
    final designationController = TextEditingController();
    final salaryController = TextEditingController(text: '15000');
    final notesController = TextEditingController();
    final departments = ref.read(departmentProvider).departments;
    final shifts = ref.read(shiftProvider).shifts;
    int? selectedDepartmentId = departments.isNotEmpty
        ? departments.first.id
        : null;
    int? selectedShiftId = shifts.isNotEmpty ? shifts.first.id : null;
    String? submitError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isSubmitting = ref
              .watch(registrationApprovalsProvider)
              .isSubmitting;
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: Text(
              'Approve Registration',
              style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
            ),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: SizedBox(
                  width: 420,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${req.fullName} (${req.email})',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (submitError != null) ...[
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.dangerLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            submitError!,
                            style: const TextStyle(
                              color: AppColors.dangerDark,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      CustomTextField(
                        label: 'Employee Code',
                        controller: codeController,
                        hint: 'e.g. EMP105',
                        validator: (v) =>
                            Validators.requiredField(v, 'Employee code'),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Department',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int>(
                        initialValue: selectedDepartmentId,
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
                        onChanged: (val) =>
                            setDialogState(() => selectedDepartmentId = val),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Shift (Optional)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int?>(
                        initialValue: selectedShiftId,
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
                        onChanged: (val) =>
                            setDialogState(() => selectedShiftId = val),
                      ),
                      const SizedBox(height: 12),
                      CustomTextField(
                        label: 'Designation',
                        controller: designationController,
                        hint: 'e.g. Casting Operator',
                        validator: (v) =>
                            Validators.requiredField(v, 'Designation'),
                      ),
                      const SizedBox(height: 12),
                      CustomTextField(
                        label: 'Monthly Salary',
                        controller: salaryController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) =>
                            Validators.numericField(v, 'Monthly salary'),
                      ),
                      const SizedBox(height: 12),
                      CustomTextField(
                        label: 'Internal Manager Notes (Optional)',
                        controller: notesController,
                        hint: 'Hidden from employee account',
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (!(formKey.currentState?.validate() ?? false)) {
                          return;
                        }
                        if (selectedDepartmentId == null) {
                          setDialogState(
                            () => submitError = 'Please select a department.',
                          );
                          return;
                        }
                        final res = await ref
                            .read(registrationApprovalsProvider.notifier)
                            .approve(
                              registrationId: req.id,
                              employeeCode: codeController.text,
                              departmentId: selectedDepartmentId!,
                              shiftId: selectedShiftId,
                              designation: designationController.text,
                              monthlySalary: salaryController.text,
                              managerNotes: notesController.text,
                            );
                        if (!context.mounted) return;
                        if (res.ok) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(res.message)));
                        } else {
                          setDialogState(() => submitError = res.message);
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Approve & Link Staff'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openRejectDialog(RegistrationRequestModel req) {
    final notesController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Reject Registration',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Decline access request for ${req.fullName}?'),
            const SizedBox(height: 12),
            CustomTextField(
              label: 'Internal Reason / Notes (Not shown to applicant)',
              controller: notesController,
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              final res = await ref
                  .read(registrationApprovalsProvider.notifier)
                  .reject(
                    registrationId: req.id,
                    managerNotes: notesController.text,
                  );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (!mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(res.message)));
            },
            child: const Text('Reject Request'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(registrationApprovalsProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Registration Approvals'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => ref
                .read(registrationApprovalsProvider.notifier)
                .fetchRequests(),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: ['PENDING', 'APPROVED', 'REJECTED'].map((statusKey) {
                final selected = state.statusFilter == statusKey;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(statusKey),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                    onSelected: (_) => ref
                        .read(registrationApprovalsProvider.notifier)
                        .fetchRequests(statusFilter: statusKey),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                if (state.isLoading && state.requests.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (state.errorMessage != null && state.requests.isEmpty) {
                  return ErrorView(
                    message: state.errorMessage!,
                    onRetry: () => ref
                        .read(registrationApprovalsProvider.notifier)
                        .fetchRequests(),
                  );
                }
                if (state.requests.isEmpty) {
                  return EmptyStateView(
                    title: 'No ${state.statusFilter.toLowerCase()} requests',
                    message: 'Self-registration requests will appear here.',
                    icon: Icons.how_to_reg_outlined,
                    buttonText: 'Refresh',
                    onButtonPressed: () => ref
                        .read(registrationApprovalsProvider.notifier)
                        .fetchRequests(),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: state.requests.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final req = state.requests[index];
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  req.fullName,
                                  style: GoogleFonts.outfit(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              StatusBadge(
                                text: req.status,
                                type: req.isApproved
                                    ? BadgeType.active
                                    : req.isPending
                                    ? BadgeType.pending
                                    : BadgeType.inactive,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Email: ${req.email}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          Text(
                            'Phone: ${req.phone}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          if (req.approvedEmployeeCode.isNotEmpty)
                            Text(
                              'Assigned Staff: ${req.approvedEmployeeCode} (${req.departmentName ?? ''})',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.successDark,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          if (req.isPending) ...[
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                OutlinedButton(
                                  onPressed: state.isSubmitting
                                      ? null
                                      : () => _openRejectDialog(req),
                                  child: const Text(
                                    'Reject',
                                    style: TextStyle(color: AppColors.danger),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                ElevatedButton(
                                  onPressed: state.isSubmitting
                                      ? null
                                      : () => _openApproveDialog(req),
                                  child: const Text('Approve'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
