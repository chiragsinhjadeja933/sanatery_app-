import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../../staff/models/staff_model.dart';
import '../../staff/providers/staff_provider.dart';
import '../../staff/views/staff_form_screen.dart';
import '../models/auth_models.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../providers/user_provider.dart';

class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showAuditHistorySheet(UserModel user) async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        expand: false,
        builder: (_, scrollController) => FutureBuilder<List<AuditLogEntry>>(
          future: ref.read(userProvider.notifier).getUserAuditLogs(user.id),
          builder: (context, snapshot) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Audit History — ${user.fullName}',
                          style: GoogleFonts.outfit(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Expanded(child: Center(child: CircularProgressIndicator()))
                  else if ((snapshot.data ?? []).isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text(
                          'No audit events recorded yet for this account.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        controller: scrollController,
                        itemCount: snapshot.data!.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          final entry = snapshot.data![index];
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.cardBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.action.replaceAll('_', ' '),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'By: ${entry.actorName}${entry.actorEmail.isNotEmpty ? " (${entry.actorEmail})" : ""}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                if (entry.previousValue.isNotEmpty || entry.newValue.isNotEmpty)
                                  Text(
                                    '${entry.previousValue} → ${entry.newValue}',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textTertiary),
                                  ),
                                Text(
                                  entry.createdAt,
                                  style: const TextStyle(fontSize: 11, color: AppColors.textTertiary),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _showLinkStaffDialog(UserModel user) async {
    final staffRes = await ref.read(staffRepositoryProvider).getStaffList(pageSize: 200);
    if (!mounted) return;
    if (!staffRes.success || staffRes.data == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(staffRes.message.isNotEmpty ? staffRes.message : 'Unable to load staff list.')),
      );
      return;
    }

    final staffList = staffRes.data!;
    int? selectedStaffId = user.staffId;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Link Employee Profile', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  user.fullName,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  user.email.isNotEmpty ? user.email : '@${user.username}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: staffList.any((s) => s.id == selectedStaffId) ? selectedStaffId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Employee Record',
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('None (Unlinked)'),
                    ),
                    ...staffList.map(
                      (StaffModel s) => DropdownMenuItem<int?>(
                        value: s.id,
                        child: Text('${s.employeeCode} — ${s.fullName}'),
                      ),
                    ),
                  ],
                  onChanged: (val) => setState(() => selectedStaffId = val),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
            ),
            ElevatedButton(
              onPressed: () async {
                final res = await ref.read(userProvider.notifier).linkStaffProfile(user.id, selectedStaffId);
                if (!context.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(res.message)),
                );
              },
              child: const Text('Save Link'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleAction(UserModel user, String action) async {
    final notifier = ref.read(userProvider.notifier);
    late final ({bool ok, String message}) result;

    if (action == 'promote') {
      result = await notifier.promoteToManager(user.id);
    } else if (action == 'demote') {
      result = await notifier.demoteToUser(user.id);
    } else if (action == 'add_to_staff') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StaffFormScreen(
            linkedUserId: user.id,
            initialFullName: user.fullName,
            initialPhone: user.phone,
          ),
        ),
      );
      if (mounted) await notifier.fetchAll();
      return;
    } else if (action == 'link_staff') {
      await _showLinkStaffDialog(user);
      return;
    } else if (action == 'reset_password') {
      result = await notifier.initiatePasswordReset(user.id);
    } else if (action == 'audit') {
      await _showAuditHistorySheet(user);
      return;
    } else {
      result = await notifier.setUserStatus(user.id, action);
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userState = ref.watch(userProvider);
    final currentUser = ref.watch(authProvider).user;
    final stats = userState.summary;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('User & Manager Management'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(userProvider.notifier).fetchAll(),
          ),
        ],
      ),
      body: Column(
        children: [
          // Admin KPI Summary Strip
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                _summaryTile('Users', '${stats.totalUsers}', AppColors.infoDark),
                const SizedBox(width: 8),
                _summaryTile('Managers', '${stats.totalManagers}', AppColors.accentDark),
                const SizedBox(width: 8),
                _summaryTile('Active', '${stats.activeAccounts}', AppColors.successDark),
                const SizedBox(width: 8),
                _summaryTile('Suspended', '${stats.suspendedAccounts}', AppColors.dangerDark),
              ],
            ),
          ),
          // Search Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search by name, email, or phone...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          ref.read(userProvider.notifier).applyFilters(search: '');
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onSubmitted: (val) => ref.read(userProvider.notifier).applyFilters(search: val),
            ),
          ),
          // Role & Status Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                _filterChip('All', userState.roleFilter == 'ALL' && userState.statusFilter == 'ALL', () {
                  ref.read(userProvider.notifier).applyFilters(role: 'ALL', status: 'ALL');
                }),
                const SizedBox(width: 8),
                _filterChip('Users', userState.roleFilter == 'USER', () {
                  ref.read(userProvider.notifier).applyFilters(role: 'USER', status: 'ALL');
                }),
                const SizedBox(width: 8),
                _filterChip('Managers', userState.roleFilter == 'MANAGER', () {
                  ref.read(userProvider.notifier).applyFilters(role: 'MANAGER', status: 'ALL');
                }),
                const SizedBox(width: 8),
                _filterChip('Admins', userState.roleFilter == 'ADMIN', () {
                  ref.read(userProvider.notifier).applyFilters(role: 'ADMIN', status: 'ALL');
                }),
                const SizedBox(width: 8),
                _filterChip('Suspended', userState.statusFilter == 'SUSPENDED', () {
                  ref.read(userProvider.notifier).applyFilters(role: 'ALL', status: 'SUSPENDED');
                }),
              ],
            ),
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                if (userState.isLoading && userState.users.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (userState.errorMessage != null && userState.users.isEmpty) {
                  return ErrorView(
                    message: userState.errorMessage!,
                    onRetry: () => ref.read(userProvider.notifier).fetchAll(),
                  );
                }

                if (userState.users.isEmpty) {
                  return const EmptyStateView(
                    title: 'No Matching Accounts',
                    message: 'Registered users will appear here once they complete sign-up.',
                  );
                }

                return RefreshIndicator(
                  onRefresh: () => ref.read(userProvider.notifier).fetchAll(),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: userState.users.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final user = userState.users[index];
                      final isSelf = currentUser?.id == user.id;
                      final isAdmin = currentUser?.isAdmin ?? false;
                      return _userCard(user, isSelf: isSelf, isAdmin: isAdmin);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryTile(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: color),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected ? Colors.white : AppColors.textPrimary)),
      selected: selected,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      side: const BorderSide(color: AppColors.cardBorder),
      onSelected: (_) => onTap(),
    );
  }

  Widget _userCard(
    UserModel user, {
    required bool isSelf,
    required bool isAdmin,
  }) {
    final canManageTarget = isAdmin || user.isUser;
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
                  user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'U',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          user.fullName,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                        ),
                        StatusBadge(
                          text: user.role.displayName,
                          type: BadgeType.custom,
                          customBgColor: user.isAdmin
                              ? AppColors.primary.withAlpha(25)
                              : user.isManager
                                  ? AppColors.accent.withAlpha(30)
                                  : AppColors.infoLight,
                          customTextColor: user.isAdmin
                              ? AppColors.primary
                              : user.isManager
                                  ? AppColors.accentDark
                                  : AppColors.infoDark,
                        ),
                        StatusBadge(
                          text: user.accountStatus.displayName,
                          type: user.isOperational
                              ? BadgeType.active
                              : user.accountStatus == AccountStatus.pendingVerification
                                  ? BadgeType.pending
                                  : BadgeType.inactive,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.email.isNotEmpty ? user.email : '@${user.username}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    if (user.phone.isNotEmpty)
                      Text(
                        'Phone: ${user.phone}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (action) => _handleAction(user, action),
                itemBuilder: (_) => [
                  if (isAdmin && !isSelf && user.isUser)
                    const PopupMenuItem(value: 'promote', child: Text('Promote to Manager')),
                  if (isAdmin && !isSelf && user.isManager)
                    const PopupMenuItem(value: 'demote', child: Text('Demote to User')),
                  if (canManageTarget && user.staffId == null)
                    const PopupMenuItem(value: 'add_to_staff', child: Text('Add to Staff Directory')),
                  if (canManageTarget)
                    const PopupMenuItem(value: 'link_staff', child: Text('Link Employee Profile')),
                  if (canManageTarget && !isSelf && !user.isOperational)
                    const PopupMenuItem(value: 'activate', child: Text('Activate Account')),
                  if (canManageTarget && !isSelf && user.accountStatus != AccountStatus.suspended)
                    const PopupMenuItem(value: 'suspend', child: Text('Suspend Account')),
                  if (canManageTarget && !isSelf && user.accountStatus != AccountStatus.disabled)
                    const PopupMenuItem(value: 'deactivate', child: Text('Deactivate Account')),
                  if (canManageTarget && user.email.isNotEmpty)
                    const PopupMenuItem(value: 'reset_password', child: Text('Initiate Password Reset')),
                  const PopupMenuItem(value: 'audit', child: Text('View Audit History')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _verificationChip('Email', user.emailVerified),
              _verificationChip('Phone', user.phoneVerified),
              if (user.staffId != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.infoLight,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.info.withAlpha(80)),
                  ),
                  child: Text(
                    'Staff #${user.staffId}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.infoDark),
                  ),
                ),
              if (user.firebaseUid != null && user.firebaseUid!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: const Text(
                    'Firebase Linked',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _verificationChip(String label, bool verified) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: verified ? AppColors.successLight : AppColors.background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: verified ? AppColors.success.withAlpha(80) : AppColors.cardBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            verified ? Icons.verified_outlined : Icons.pending_outlined,
            size: 13,
            color: verified ? AppColors.successDark : AppColors.textTertiary,
          ),
          const SizedBox(width: 4),
          Text(
            '$label ${verified ? "Verified" : "Unverified"}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: verified ? AppColors.successDark : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
