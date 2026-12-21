import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/auth_models.dart';
import '../models/user_model.dart';
import '../repositories/user_repository.dart';

class UserState {
  final List<UserModel> users;
  final UserSummaryStats summary;
  final bool isLoading;
  final String? errorMessage;
  final String searchQuery;
  final String roleFilter;
  final String statusFilter;

  UserState({
    required this.users,
    required this.summary,
    required this.isLoading,
    this.errorMessage,
    this.searchQuery = '',
    this.roleFilter = 'ALL',
    this.statusFilter = 'ALL',
  });

  factory UserState.initial() {
    return UserState(
      users: [],
      summary: const UserSummaryStats(),
      isLoading: false,
    );
  }

  UserState copyWith({
    List<UserModel>? users,
    UserSummaryStats? summary,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    String? searchQuery,
    String? roleFilter,
    String? statusFilter,
  }) {
    return UserState(
      users: users ?? this.users,
      summary: summary ?? this.summary,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      searchQuery: searchQuery ?? this.searchQuery,
      roleFilter: roleFilter ?? this.roleFilter,
      statusFilter: statusFilter ?? this.statusFilter,
    );
  }
}

class UserNotifier extends StateNotifier<UserState> {
  final UserRepository _repository;

  UserNotifier(this._repository) : super(UserState.initial()) {
    fetchAll();
  }

  Future<void> fetchAll() async {
    state = state.copyWith(isLoading: true, clearError: true);
    final results = await Future.wait([
      _repository.getUsers(
        search: state.searchQuery,
        role: state.roleFilter,
        accountStatus: state.statusFilter,
      ),
      _repository.getSummary(),
    ]);

    final usersRes = results[0];
    final summaryRes = results[1];

    state = state.copyWith(
      users: usersRes.success && usersRes.data != null
          ? usersRes.data as List<UserModel>
          : state.users,
      summary: summaryRes.success && summaryRes.data != null
          ? summaryRes.data as UserSummaryStats
          : state.summary,
      isLoading: false,
      errorMessage: usersRes.success ? null : usersRes.message,
    );
  }

  Future<void> fetchUsers() => fetchAll();

  Future<void> applyFilters({String? search, String? role, String? status}) async {
    state = state.copyWith(
      searchQuery: search ?? state.searchQuery,
      roleFilter: role ?? state.roleFilter,
      statusFilter: status ?? state.statusFilter,
    );
    await fetchAll();
  }

  Future<({bool ok, String message})> promoteToManager(int id) async {
    final res = await _repository.promoteToManager(id);
    if (res.success) await fetchAll();
    return (ok: res.success, message: res.message);
  }

  Future<({bool ok, String message})> demoteToUser(int id) async {
    final res = await _repository.demoteToUser(id);
    if (res.success) await fetchAll();
    return (ok: res.success, message: res.message);
  }

  Future<({bool ok, String message})> setUserStatus(int id, String action) async {
    final res = await _repository.setUserStatus(id: id, action: action);
    if (res.success) await fetchAll();
    return (ok: res.success, message: res.message);
  }

  Future<({bool ok, String message})> initiatePasswordReset(int id) async {
    final res = await _repository.initiatePasswordReset(id);
    return (ok: res.success, message: res.message);
  }

  Future<({bool ok, String message})> linkStaffProfile(int userId, int? staffId) async {
    final res = await _repository.linkStaffProfile(userId: userId, staffId: staffId);
    if (res.success) await fetchAll();
    return (ok: res.success, message: res.message);
  }

  Future<List<AuditLogEntry>> getUserAuditLogs(int userId) async {
    final res = await _repository.getUserAuditLogs(userId);
    return res.success && res.data != null ? res.data! : const [];
  }
}

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository();
});

final userProvider = StateNotifierProvider<UserNotifier, UserState>((ref) {
  final repository = ref.watch(userRepositoryProvider);
  return UserNotifier(repository);
});
