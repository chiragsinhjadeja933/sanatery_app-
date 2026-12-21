import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../providers/user_provider.dart';

class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  void _showAddUserDialog(BuildContext context, WidgetRef ref) {
    final fullNameController = TextEditingController();
    final emailController = TextEditingController();
    final phoneController = TextEditingController();
    final firebaseUidController = TextEditingController();
    String selectedRole = 'MANAGER';
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Create User Account',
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
                    CustomTextField(
                      label: 'Full Name',
                      controller: fullNameController,
                      hint: 'e.g. Suresh Kumar',
                      validator: Validators.fullNameField,
                    ),
                    const SizedBox(height: 14),
                    CustomTextField(
                      label: 'Email Address',
                      controller: emailController,
                      hint: 'suresh@company.com',
                      keyboardType: TextInputType.emailAddress,
                      validator: Validators.emailField,
                    ),
                    const SizedBox(height: 14),
                    CustomTextField(
                      label: 'Phone Number (Optional)',
                      controller: phoneController,
                      hint: '+919876543210',
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: 14),
                    CustomTextField(
                      label: 'Firebase UID (Optional)',
                      controller: firebaseUidController,
                      hint: 'Link existing Firebase Auth UID',
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Assigned Role & Permissions',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      decoration: const InputDecoration(
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'USER',
                          child: Text('User (Self-Service)'),
                        ),
                        DropdownMenuItem(
                          value: 'MANAGER',
                          child: Text('Manager (Staff & Advances)'),
                        ),
                        DropdownMenuItem(
                          value: 'ADMIN',
                          child: Text('Administrator (Full Access)'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => selectedRole = val);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'Cancel',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                if (!(formKey.currentState?.validate() ?? false)) return;
                final rawPhone = phoneController.text.trim();
                final phoneE164 = rawPhone.isNotEmpty
                    ? Validators.normalizePhoneToE164(rawPhone)
                    : '';
                final res = await ref
                    .read(userProvider.notifier)
                    .createUser(
                      fullName: fullNameController.text.trim(),
                      email: Validators.normalizeEmail(emailController.text),
                      role: selectedRole,
                      phone: phoneE164,
                      firebaseUid: firebaseUidController.text.trim(),
                    );
                if (!context.mounted) return;
                if (res.ok) {
                  Navigator.pop(ctx);
                }
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(res.message)));
              },
              child: const Text('Create User'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRoleDialog(BuildContext context, WidgetRef ref, UserModel user) {
    String selectedRole = user.role.apiValue;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Change Role',
            style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.fullName,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedRole,
                items: const [
                  DropdownMenuItem(value: 'USER', child: Text('User')),
                  DropdownMenuItem(value: 'MANAGER', child: Text('Manager')),
                  DropdownMenuItem(value: 'ADMIN', child: Text('Admin')),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => selectedRole = val);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'Cancel',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                final res = await ref
                    .read(userProvider.notifier)
                    .updateRole(user.id, selectedRole);
                if (!context.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(res.message)));
              },
              child: const Text('Save Role'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userState = ref.watch(userProvider);
    final currentUser = ref.watch(authProvider).user;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('User & Role Management'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(userProvider.notifier).fetchUsers(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('New User'),
        onPressed: () => _showAddUserDialog(context, ref),
      ),
      body: Builder(
        builder: (context) {
          if (userState.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (userState.errorMessage != null && userState.users.isEmpty) {
            return ErrorView(
              message: userState.errorMessage!,
              onRetry: () => ref.read(userProvider.notifier).fetchUsers(),
            );
          }

          if (userState.users.isEmpty) {
            return EmptyStateView(
              title: 'No User Accounts',
              message: 'No user accounts found.',
              buttonText: 'Add User',
              onButtonPressed: () => _showAddUserDialog(context, ref),
            );
          }

          return RefreshIndicator(
            onRefresh: () => ref.read(userProvider.notifier).fetchUsers(),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: userState.users.length,
              separatorBuilder: (_, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final user = userState.users[index];
                final isSelf = currentUser?.id == user.id;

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
                          CircleAvatar(
                            radius: 21,
                            backgroundColor: AppColors.primary.withAlpha(20),
                            child: Text(
                              user.fullName.isNotEmpty
                                  ? user.fullName[0].toUpperCase()
                                  : 'U',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      user.fullName,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    StatusBadge(
                                      text: user.role.displayName,
                                      type: BadgeType.custom,
                                      customBgColor: AppColors.accent.withAlpha(
                                        25,
                                      ),
                                      customTextColor: AppColors.accentDark,
                                    ),
                                    StatusBadge(
                                      text: user.accountStatus.displayName,
                                      type: user.isOperational
                                          ? BadgeType.active
                                          : user.accountStatus ==
                                                AccountStatus.pendingApproval
                                          ? BadgeType.pending
                                          : BadgeType.inactive,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  user.email.isNotEmpty
                                      ? user.email
                                      : '@${user.username}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                if (user.phone.isNotEmpty)
                                  Text(
                                    'Phone: ${user.phone}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (!isSelf)
                            PopupMenuButton<String>(
                              onSelected: (action) async {
                                if (action == 'role') {
                                  _showRoleDialog(context, ref, user);
                                } else if (action == 'activate' ||
                                    action == 'deactivate') {
                                  final res = await ref
                                      .read(userProvider.notifier)
                                      .setUserActive(
                                        user.id,
                                        action == 'activate',
                                      );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(res.message)),
                                  );
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'role',
                                  child: Text('Change Role'),
                                ),
                                PopupMenuItem(
                                  value: user.isOperational
                                      ? 'deactivate'
                                      : 'activate',
                                  child: Text(
                                    user.isOperational
                                        ? 'Deactivate Account'
                                        : 'Activate Account',
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (user.mustChangePassword)
                            const Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                'Temp Password Pending Change',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          if (user.staffId != null)
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                'Staff #${user.staffId}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          if (user.firebaseUid != null &&
                              user.firebaseUid!.isNotEmpty)
                            const Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                'Firebase Linked',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                        ],
                      ),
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
