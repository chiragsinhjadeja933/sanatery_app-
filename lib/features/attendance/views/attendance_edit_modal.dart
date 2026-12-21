import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/custom_button.dart';

typedef AttendanceSaveCallback =
    Future<String?> Function({
      required String status,
      required double overtimeHours,
      required double overtimePaymentAmount,
      required String remarks,
    });

class AttendanceEditModal extends StatefulWidget {
  final String staffName;
  final String employeeCode;
  final String dateLabel;
  final String initialStatus;
  final double initialOvertimeHours;
  final double initialOvertimePaymentAmount;
  final String initialRemarks;
  final bool isPayrollFinalized;
  final bool canEditOvertime;
  final AttendanceSaveCallback onSave;

  const AttendanceEditModal({
    super.key,
    required this.staffName,
    required this.employeeCode,
    required this.dateLabel,
    required this.initialStatus,
    required this.initialOvertimeHours,
    required this.initialOvertimePaymentAmount,
    required this.initialRemarks,
    required this.isPayrollFinalized,
    required this.canEditOvertime,
    required this.onSave,
  });

  @override
  State<AttendanceEditModal> createState() => _AttendanceEditModalState();
}

class _AttendanceEditModalState extends State<AttendanceEditModal> {
  final _formKey = GlobalKey<FormState>();
  late String _status;
  late final TextEditingController _otHoursController;
  late final TextEditingController _otPaymentController;
  late final TextEditingController _remarksController;
  bool _isSaving = false;
  String? _submitError;

  static String _formatDecimalInput(double value) {
    if (value == value.truncateToDouble()) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(2);
  }

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    _otHoursController = TextEditingController(
      text: _formatDecimalInput(widget.initialOvertimeHours),
    );
    _otPaymentController = TextEditingController(
      text: _formatDecimalInput(widget.initialOvertimePaymentAmount),
    );
    _remarksController = TextEditingController(text: widget.initialRemarks);
  }

  @override
  void dispose() {
    _otHoursController.dispose();
    _otPaymentController.dispose();
    _remarksController.dispose();
    super.dispose();
  }

  String? _validateOvertimeHours(String? val) {
    if (val == null || val.trim().isEmpty) {
      return 'Overtime hours is required (enter 0 if none)';
    }
    final parsed = double.tryParse(val.trim());
    if (parsed == null) {
      return 'Enter valid overtime hours';
    }
    if (parsed < 0) {
      return 'Overtime hours cannot be negative';
    }
    if (parsed > 12) {
      return 'Overtime hours cannot exceed 12.00';
    }
    return null;
  }

  String? _validateOvertimePayment(String? val) {
    if (val == null || val.trim().isEmpty) {
      return 'Overtime payment amount is required (enter 0 if none)';
    }
    final parsed = double.tryParse(val.trim());
    if (parsed == null) {
      return 'Enter a valid overtime payment amount';
    }
    if (parsed < 0) {
      return 'Overtime payment amount cannot be negative';
    }
    return null;
  }

  Future<void> _handleSave() async {
    if (widget.isPayrollFinalized) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSaving = true;
      _submitError = null;
    });

    final hours = widget.canEditOvertime
        ? (double.tryParse(_otHoursController.text.trim()) ?? 0.0)
        : widget.initialOvertimeHours;
    final payment = widget.canEditOvertime
        ? (double.tryParse(_otPaymentController.text.trim()) ?? 0.0)
        : widget.initialOvertimePaymentAmount;

    final err = await widget.onSave(
      status: _status,
      overtimeHours: hours,
      overtimePaymentAmount: payment,
      remarks: _remarksController.text.trim(),
    );

    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _isSaving = false;
        _submitError = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLocked = widget.isPayrollFinalized;
    final canEditOt = widget.canEditOvertime && !isLocked;

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.staffName,
                            style: GoogleFonts.outfit(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${widget.employeeCode} • ${widget.dateLabel}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context, false),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (isLocked) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.warningLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.warningDark.withAlpha(60),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.lock_outline,
                          color: AppColors.warningDark,
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Payroll finalized — attendance, overtime hours, and overtime payment are locked.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.warningDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                if (_submitError != null) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _submitError!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.dangerDark,
                      ),
                    ),
                  ),
                ],

                const Text(
                  'Attendance Status',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'PRESENT', child: Text('Present')),
                    DropdownMenuItem(
                      value: 'HALF_DAY',
                      child: Text('Half Day'),
                    ),
                    DropdownMenuItem(value: 'ABSENT', child: Text('Absent')),
                    DropdownMenuItem(value: 'LEAVE', child: Text('Leave')),
                  ],
                  onChanged: isLocked
                      ? null
                      : (val) {
                          if (val != null) setState(() => _status = val);
                        },
                ),
                const SizedBox(height: 14),

                TextFormField(
                  key: const Key('overtime_hours_input'),
                  controller: _otHoursController,
                  readOnly: !canEditOt,
                  enabled: !isLocked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Overtime Hours',
                    hintText: 'e.g. 2',
                    helperText: widget.canEditOvertime
                        ? 'Duration for reporting only (0 to 12 hrs)'
                        : 'Read-only: only Admin or Manager can edit overtime',
                  ),
                  validator: canEditOt ? _validateOvertimeHours : null,
                ),

                if (widget.canEditOvertime) ...[
                  const SizedBox(height: 14),
                  TextFormField(
                    key: const Key('overtime_payment_input'),
                    controller: _otPaymentController,
                    readOnly: !canEditOt,
                    enabled: !isLocked,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Overtime Payment Amount (₹)',
                      hintText: 'e.g. 100 or 200',
                      helperText:
                          'Editable daily payout (not auto-calculated from hours)',
                    ),
                    validator: canEditOt ? _validateOvertimePayment : null,
                  ),
                ],

                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('attendance_remarks_input'),
                  controller: _remarksController,
                  readOnly: isLocked,
                  enabled: !isLocked,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Remarks',
                    hintText: 'Optional floor note',
                  ),
                ),

                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: CustomButton(
                        text: isLocked ? 'Close' : 'Cancel',
                        isOutlined: true,
                        onPressed: () => Navigator.pop(context, false),
                      ),
                    ),
                    if (!isLocked) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: CustomButton(
                          text: 'Save',
                          isLoading: _isSaving,
                          onPressed: _handleSave,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
