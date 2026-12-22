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
import '../models/department_model.dart';
import '../providers/department_provider.dart';

class DepartmentsScreen extends ConsumerStatefulWidget {
  const DepartmentsScreen({super.key});

  @override
  ConsumerState<DepartmentsScreen> createState() => _DepartmentsScreenState();
}

class _DepartmentsScreenState extends ConsumerState<DepartmentsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(departmentProvider.notifier).fetchDepartments();
      }
    });
  }

  Future<void> _showAddEditDepartmentDialog([DepartmentModel? department]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DepartmentFormDialog(department: department),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            department == null ? 'Department created' : 'Department updated',
          ),
        ),
      );
    }
  }

  Future<void> _confirmDelete(DepartmentModel department) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete Department',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Are you sure you want to delete "${department.name}"? '
          'Departments assigned to existing staff cannot be deleted.',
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
    final ok = await ref
        .read(departmentProvider.notifier)
        .deleteDepartment(department.id);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Department "${department.name}" deleted')),
      );
    } else {
      final err = ref.read(departmentProvider).lastActionError ??
          'Unable to delete department.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.danger),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final deptState = ref.watch(departmentProvider);
    final authState = ref.watch(authProvider);
    final canManage = authState.user?.isManagerOrAdmin ?? false;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Factory Departments'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Departments',
            onPressed: () =>
                ref.read(departmentProvider.notifier).fetchDepartments(),
          ),
        ],
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              heroTag: 'fab_add_department',
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add Department'),
              onPressed: () => _showAddEditDepartmentDialog(),
            )
          : null,
      body: Builder(
        builder: (context) {
          if (deptState.isLoading && deptState.departments.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          if (deptState.errorMessage != null && deptState.departments.isEmpty) {
            return ErrorView(
              message: deptState.errorMessage!,
              onRetry: () =>
                  ref.read(departmentProvider.notifier).fetchDepartments(),
            );
          }

          if (deptState.departments.isEmpty) {
            return EmptyStateView(
              title: 'No Departments Found',
              message: canManage
                  ? 'Get started by creating the first factory floor department.'
                  : 'No departments have been configured yet. Please ask a Manager or Administrator to add departments.',
              buttonText: canManage ? 'Add Department' : null,
              onButtonPressed:
                  canManage ? () => _showAddEditDepartmentDialog() : null,
            );
          }

          return RefreshIndicator(
            onRefresh: () =>
                ref.read(departmentProvider.notifier).fetchDepartments(),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: deptState.departments.length,
              separatorBuilder: (_, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final dept = deptState.departments[index];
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
                          color: AppColors.accent.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.domain_rounded,
                          color: AppColors.accentDark,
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
                                    dept.name,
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
                                  text: dept.isActive ? 'Active' : 'Inactive',
                                  type: dept.isActive
                                      ? BadgeType.active
                                      : BadgeType.inactive,
                                ),
                              ],
                            ),
                            if (dept.description.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                dept.description,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (canManage) ...[
                        IconButton(
                          icon: const Icon(
                            Icons.edit_outlined,
                            color: AppColors.textSecondary,
                          ),
                          tooltip: 'Edit Department',
                          onPressed: () => _showAddEditDepartmentDialog(dept),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                          tooltip: 'Delete Department',
                          onPressed: () => _confirmDelete(dept),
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

class _DepartmentFormDialog extends ConsumerStatefulWidget {
  final DepartmentModel? department;

  const _DepartmentFormDialog({this.department});

  @override
  ConsumerState<_DepartmentFormDialog> createState() =>
      _DepartmentFormDialogState();
}

class _DepartmentFormDialogState extends ConsumerState<_DepartmentFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late bool _isActive;
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.department?.name ?? '');
    _descController =
        TextEditingController(text: widget.department?.description ?? '');
    _isActive = widget.department?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final notifier = ref.read(departmentProvider.notifier);
    final isEdit = widget.department != null;
    final ok = isEdit
        ? await notifier.updateDepartment(
            id: widget.department!.id,
            name: _nameController.text.trim(),
            description: _descController.text.trim(),
            isActive: _isActive,
          )
        : await notifier.createDepartment(
            name: _nameController.text.trim(),
            description: _descController.text.trim(),
          );

    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _isSubmitting = false;
        _errorText = ref.read(departmentProvider).lastActionError ??
            'Unable to save department. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.department != null;
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        isEdit ? 'Edit Department' : 'Add New Department',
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
                  label: 'Department Name',
                  controller: _nameController,
                  hint: 'e.g. Production Floor, QC, Packaging',
                  validator: (v) =>
                      Validators.requiredField(v, 'Department Name'),
                ),
                const SizedBox(height: 16),
                CustomTextField(
                  label: 'Description',
                  controller: _descController,
                  hint: 'Operational details and scope',
                  maxLines: 3,
                ),
                if (isEdit) ...[
                  const SizedBox(height: 16),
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
