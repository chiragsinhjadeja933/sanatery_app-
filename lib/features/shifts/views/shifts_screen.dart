import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/shift_model.dart';
import '../providers/shift_provider.dart';

class ShiftsScreen extends ConsumerStatefulWidget {
  const ShiftsScreen({super.key});

  @override
  ConsumerState<ShiftsScreen> createState() => _ShiftsScreenState();
}

class _ShiftsScreenState extends ConsumerState<ShiftsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(shiftProvider.notifier).fetchShifts();
      }
    });
  }

  Future<void> _showAddEditShiftDialog([ShiftModel? shift]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ShiftFormDialog(shift: shift),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(shift == null ? 'Shift created' : 'Shift updated'),
        ),
      );
    }
  }

  Future<void> _confirmDelete(ShiftModel shift) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete Shift',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to delete "${shift.name}"? '
          'Shifts assigned to existing staff cannot be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final ok = await ref.read(shiftProvider.notifier).deleteShift(shift.id);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Shift "${shift.name}" deleted')),
      );
    } else {
      final err =
          ref.read(shiftProvider).lastActionError ?? 'Unable to delete shift.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.danger),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shiftState = ref.watch(shiftProvider);
    final authState = ref.watch(authProvider);
    final canManage = authState.user?.isManagerOrAdmin ?? false;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Work Shifts'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Shifts',
            onPressed: () => ref.read(shiftProvider.notifier).fetchShifts(),
          ),
        ],
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              heroTag: 'fab_add_shift',
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add Shift'),
              onPressed: () => _showAddEditShiftDialog(),
            )
          : null,
      body: Builder(
        builder: (context) {
          if (shiftState.isLoading && shiftState.shifts.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          if (shiftState.errorMessage != null && shiftState.shifts.isEmpty) {
            return ErrorView(
              message: shiftState.errorMessage!,
              onRetry: () => ref.read(shiftProvider.notifier).fetchShifts(),
            );
          }

          if (shiftState.shifts.isEmpty) {
            return EmptyStateView(
              title: 'No Shifts Configured',
              message: canManage
                  ? 'Set up working shift hours (Morning, Evening, Night).'
                  : 'No work shifts have been configured yet. Please ask a Manager or Administrator to add shifts.',
              buttonText: canManage ? 'Add Shift' : null,
              onButtonPressed: canManage ? () => _showAddEditShiftDialog() : null,
            );
          }

          return RefreshIndicator(
            onRefresh: () => ref.read(shiftProvider.notifier).fetchShifts(),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: shiftState.shifts.length,
              separatorBuilder: (_, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final shift = shiftState.shifts[index];
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.purple.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.access_time_filled_rounded,
                          color: AppColors.purple,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    shift.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusBadge(
                                  text: shift.isActive ? 'Active' : 'Inactive',
                                  type: shift.isActive
                                      ? BadgeType.active
                                      : BadgeType.inactive,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Timing: ${shift.formattedSchedule}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (canManage) ...[
                        IconButton(
                          icon: const Icon(
                            Icons.edit_outlined,
                            color: AppColors.textSecondary,
                          ),
                          tooltip: 'Edit Shift',
                          onPressed: () => _showAddEditShiftDialog(shift),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                          tooltip: 'Delete Shift',
                          onPressed: () => _confirmDelete(shift),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ShiftFormDialog extends ConsumerStatefulWidget {
  final ShiftModel? shift;

  const _ShiftFormDialog({this.shift});

  @override
  ConsumerState<_ShiftFormDialog> createState() => _ShiftFormDialogState();
}

class _ShiftFormDialogState extends ConsumerState<_ShiftFormDialog> {
  static final RegExp _timeRegex =
      RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?$');

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _startTimeController;
  late final TextEditingController _endTimeController;
  late bool _isActive;
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.shift?.name ?? '');
    _startTimeController = TextEditingController(
      text: _displayTime(widget.shift?.startTime ?? '08:00:00'),
    );
    _endTimeController = TextEditingController(
      text: _displayTime(widget.shift?.endTime ?? '16:00:00'),
    );
    _isActive = widget.shift?.isActive ?? true;
    _startTimeController.addListener(_onTimeChanged);
    _endTimeController.addListener(_onTimeChanged);
  }

  void _onTimeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _startTimeController.removeListener(_onTimeChanged);
    _endTimeController.removeListener(_onTimeChanged);
    _nameController.dispose();
    _startTimeController.dispose();
    _endTimeController.dispose();
    super.dispose();
  }

  static String _displayTime(String raw) {
    final trimmed = raw.trim();
    final match = _timeRegex.firstMatch(trimmed);
    if (match == null) return trimmed;
    final hh = match.group(1)!.padLeft(2, '0');
    final mm = match.group(2)!;
    return '$hh:$mm';
  }

  static String? _normalizeToApiTime(String raw) {
    final match = _timeRegex.firstMatch(raw.trim());
    if (match == null) return null;
    final hh = match.group(1)!.padLeft(2, '0');
    final mm = match.group(2)!;
    final ss = match.group(3) ?? '00';
    return '$hh:$mm:$ss';
  }

  static TimeOfDay _parseTimeOrDefault(String raw, TimeOfDay fallback) {
    final match = _timeRegex.firstMatch(raw.trim());
    if (match == null) return fallback;
    return TimeOfDay(
      hour: int.parse(match.group(1)!),
      minute: int.parse(match.group(2)!),
    );
  }

  String? _validateTime(String? value, String label) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required';
    }
    if (_normalizeToApiTime(value) == null) {
      return 'Use 24h HH:MM (e.g. 08:00)';
    }
    return null;
  }

  String? _computeDurationLabel() {
    final sMatch = _timeRegex.firstMatch(_startTimeController.text.trim());
    final eMatch = _timeRegex.firstMatch(_endTimeController.text.trim());
    if (sMatch == null || eMatch == null) return null;
    final startMin =
        int.parse(sMatch.group(1)!) * 60 + int.parse(sMatch.group(2)!);
    var endMin = int.parse(eMatch.group(1)!) * 60 + int.parse(eMatch.group(2)!);
    final isOvernight = endMin <= startMin;
    if (isOvernight) endMin += 24 * 60;
    final hours = (endMin - startMin) / 60.0;
    return isOvernight
        ? 'Duration: ${hours.toStringAsFixed(1)} hrs (overnight)'
        : 'Duration: ${hours.toStringAsFixed(1)} hrs';
  }

  Future<void> _pickTime(TextEditingController controller, TimeOfDay fallback) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _parseTimeOrDefault(controller.text, fallback),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null && mounted) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      controller.text = '$hh:$mm';
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final startApi = _normalizeToApiTime(_startTimeController.text)!;
    final endApi = _normalizeToApiTime(_endTimeController.text)!;

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final notifier = ref.read(shiftProvider.notifier);
    final isEdit = widget.shift != null;
    final ok = isEdit
        ? await notifier.updateShift(
            id: widget.shift!.id,
            name: _nameController.text.trim(),
            startTime: startApi,
            endTime: endApi,
            isActive: _isActive,
          )
        : await notifier.createShift(
            name: _nameController.text.trim(),
            startTime: startApi,
            endTime: endApi,
          );

    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _isSubmitting = false;
        _errorText = ref.read(shiftProvider).lastActionError ??
            'Unable to save shift. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.shift != null;
    final durationLabel = _computeDurationLabel();

    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        isEdit ? 'Edit Shift Schedule' : 'Add Shift Schedule',
        style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
      ),
      content: Form(
        key: _formKey,
        child: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CustomTextField(
                  label: 'Shift Name',
                  controller: _nameController,
                  hint: 'e.g. Morning Shift, Night Shift',
                  validator: (v) => Validators.requiredField(v, 'Shift Name'),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: CustomTextField(
                        label: 'Start Time (24h)',
                        controller: _startTimeController,
                        hint: '08:00',
                        keyboardType: TextInputType.datetime,
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.access_time_rounded, size: 18),
                          tooltip: 'Pick Start Time',
                          onPressed: _isSubmitting
                              ? null
                              : () => _pickTime(
                                    _startTimeController,
                                    const TimeOfDay(hour: 8, minute: 0),
                                  ),
                        ),
                        validator: (v) => _validateTime(v, 'Start Time'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: CustomTextField(
                        label: 'End Time (24h)',
                        controller: _endTimeController,
                        hint: '16:00',
                        keyboardType: TextInputType.datetime,
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.access_time_rounded, size: 18),
                          tooltip: 'Pick End Time',
                          onPressed: _isSubmitting
                              ? null
                              : () => _pickTime(
                                    _endTimeController,
                                    const TimeOfDay(hour: 16, minute: 0),
                                  ),
                        ),
                        validator: (v) => _validateTime(v, 'End Time'),
                      ),
                    ),
                  ],
                ),
                if (durationLabel != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    durationLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                if (isEdit) ...[
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Is Active',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    value: _isActive,
                    activeThumbColor: AppColors.success,
                    onChanged: _isSubmitting
                        ? null
                        : (val) => setState(() => _isActive = val),
                  ),
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _errorText!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.dangerDark,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context, false),
          child: const Text(
            'Cancel',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        ElevatedButton(
          onPressed: _isSubmitting ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(isEdit ? 'Save Changes' : 'Create'),
        ),
      ],
    );
  }
}
