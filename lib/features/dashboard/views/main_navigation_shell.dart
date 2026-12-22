import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/status_badge.dart';
import '../../advances/views/advances_list_screen.dart';
import '../../attendance/views/daily_roster_screen.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/onboarding_provider.dart';
import '../../auth/views/manager_add_user_screen.dart';
import '../../auth/views/notifications_screen.dart';
import '../../auth/views/registration_approvals_screen.dart';
import '../../auth/views/users_screen.dart';
import '../../departments/views/departments_screen.dart';
import '../../employee/views/employee_self_service_screens.dart';
import '../../payroll/providers/payroll_provider.dart';
import '../../payroll/views/payroll_list_screen.dart';
import '../../shifts/views/shifts_screen.dart';
import '../../staff/views/staff_list_screen.dart';
import 'dashboard_screen.dart';

class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  int _currentIndex = 0;

  void _onTabTapped(int index) {
    setState(() => _currentIndex = index);
    final isManagerOrAdmin =
        ref.read(authProvider).user?.isManagerOrAdmin ?? false;
    if (isManagerOrAdmin && index == 4) {
      ref.read(payrollProvider.notifier).loadPayrollData();
    }
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Sign Out',
          style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Are you sure you want to log out of the Sanitary Factory ERP?',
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
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(authProvider.notifier).logout();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final user = authState.user;
    final isManagerOrAdmin = user?.isManagerOrAdmin ?? false;
    final notifState = ref.watch(notificationsProvider);
    final unreadCount = notifState.notifications.isNotEmpty
        ? notifState.unreadCount
        : (user?.unreadNotificationsCount ?? 0);

    final pages = isManagerOrAdmin
        ? <Widget>[
            DashboardScreen(onNavigateTab: _onTabTapped),
            const StaffListScreen(),
            const DailyRosterScreen(),
            const AdvancesListScreen(),
            const PayrollListScreen(),
          ]
        : <Widget>[
            EmployeeDashboardScreen(onNavigateTab: _onTabTapped),
            const EmployeeAttendanceScreen(),
            const EmployeePayrollScreen(),
            const EmployeeAdvancesScreen(),
            const EmployeeProfileScreen(),
          ];

    final visibleNavItems = isManagerOrAdmin
        ? const <BottomNavigationBarItem>[
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard_rounded),
              label: 'Dashboard',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.people_outline_rounded),
              activeIcon: Icon(Icons.people_rounded),
              label: 'Staff',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.fact_check_outlined),
              activeIcon: Icon(Icons.fact_check_rounded),
              label: 'Roster',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.request_quote_outlined),
              activeIcon: Icon(Icons.request_quote_rounded),
              label: 'Advances',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.payments_outlined),
              activeIcon: Icon(Icons.payments_rounded),
              label: 'Payroll',
            ),
          ]
        : const <BottomNavigationBarItem>[
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard_rounded),
              label: 'My Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.fact_check_outlined),
              activeIcon: Icon(Icons.fact_check_rounded),
              label: 'Attendance',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.payments_outlined),
              activeIcon: Icon(Icons.payments_rounded),
              label: 'Payslips',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.request_quote_outlined),
              activeIcon: Icon(Icons.request_quote_rounded),
              label: 'Advances',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline_rounded),
              activeIcon: Icon(Icons.person_rounded),
              label: 'My Profile',
            ),
          ];

    final safeIndex = _currentIndex.clamp(0, pages.length - 1);

    return Scaffold(
      drawer: Drawer(
        backgroundColor: Colors.white,
        child: Column(
          children: [
            UserAccountsDrawerHeader(
              decoration: const BoxDecoration(color: AppColors.primary),
              currentAccountPicture: CircleAvatar(
                backgroundColor: AppColors.accent,
                child: Text(
                  user?.fullName.isNotEmpty == true
                      ? user!.fullName[0].toUpperCase()
                      : 'U',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              accountName: Text(
                user?.fullName ?? 'Factory User',
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              accountEmail: Row(
                children: [
                  StatusBadge(
                    text: user?.role.displayName ?? 'User',
                    type: BadgeType.custom,
                    customBgColor: AppColors.accent.withAlpha(50),
                    customTextColor: AppColors.accentLight,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    user?.phone ?? '',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (isManagerOrAdmin) ...[
                    ListTile(
                      leading: const Icon(
                        Icons.dashboard_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'Overview Dashboard',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 0,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 0);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.people_outline,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'Staff Directory',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 1,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 1);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.fact_check_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'Daily Roster Sheet',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 2,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 2);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.request_quote_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'Salary Advances',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 3,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 3);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.payments_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'Factory Payroll',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 4,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 4);
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(
                        Icons.domain_outlined,
                        color: AppColors.textSecondary,
                      ),
                      title: const Text('Departments Configuration'),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DepartmentsScreen(),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.schedule_outlined,
                        color: AppColors.textSecondary,
                      ),
                      title: const Text('Work Shift Schedules'),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ShiftsScreen(),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.manage_accounts_outlined,
                        color: AppColors.textSecondary,
                      ),
                      title: const Text('User & Role Accounts'),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const UsersScreen(),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.how_to_reg_outlined,
                        color: AppColors.primary,
                      ),
                      title: const Text('Pending Approvals'),
                      trailing: unreadCount > 0
                          ? StatusBadge(
                              text: '$unreadCount',
                              type: BadgeType.pending,
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                const RegistrationApprovalsScreen(),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.person_add_alt_1_outlined,
                        color: AppColors.primary,
                      ),
                      title: const Text('Add User & Staff'),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ManagerAddUserScreen(),
                          ),
                        );
                      },
                    ),
                  ] else ...[
                    ListTile(
                      leading: const Icon(
                        Icons.dashboard_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'My Dashboard',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 0,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 0);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.fact_check_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'My Attendance',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 1,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 1);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.payments_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'My Payslips',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 2,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 2);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.request_quote_outlined,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'My Advances',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 3,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 3);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.person_outline,
                        color: AppColors.textPrimary,
                      ),
                      title: const Text(
                        'My Profile',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      selected: safeIndex == 4,
                      onTap: () {
                        Navigator.pop(context);
                        setState(() => _currentIndex = 4);
                      },
                    ),
                  ],
                ],
              ),
            ),

            const Divider(),

            ListTile(
              leading: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(
                    Icons.notifications_outlined,
                    color: AppColors.textPrimary,
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: -4,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.danger,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              title: const Text(
                'Notifications',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const NotificationsScreen(),
                  ),
                );
              },
            ),

            ListTile(
              leading: const Icon(
                Icons.logout_rounded,
                color: AppColors.danger,
              ),
              title: const Text(
                'Log Out',
                style: TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () {
                Navigator.pop(context);
                _confirmLogout();
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
      body: IndexedStack(index: safeIndex, children: pages),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: safeIndex,
        onTap: _onTabTapped,
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.textTertiary,
        selectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 11,
        ),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 11,
        ),
        items: visibleNavItems,
      ),
    );
  }
}
