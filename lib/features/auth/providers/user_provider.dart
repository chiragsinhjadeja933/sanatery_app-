import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user_model.dart';
import '../repositories/user_repository.dart';

class UserState {
  final List<UserModel> users;
  final bool isLoading;
  final String? errorMessage;

  UserState({
    required this.users,
    required this.isLoading,
    this.errorMessage,
  });

  factory UserState.initial() {
    return UserState(
      users: [],
      isLoading: false,
      errorMessage: null,
    );
  }

  UserState copyWith({
    List<UserModel>? users,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return UserState(
      users: users ?? this.users,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class UserNotifier extends StateNotifier<UserState> {
  final UserRepository _repository;

  UserNotifier(this._repository) : super(UserState.initial()) {
    fetchUsers();
  }

  Future<void> fetchUsers() async {
    state = state.copyWith(isLoading: true, clearError: true);
    final response = await _repository.getUsers();

    if (response.success && response.data != null) {
      state = state.copyWith(
        users: response.data!,
        isLoading: false,
      );
    } else {
      state = state.copyWith(
        isLoading: false,
        errorMessage: response.message,
      );
    }
  }

  Future<({bool ok, String message})> createUser({
    required String fullName,
    required String email,
    required String role,
    String phone = '',
    String? firebaseUid,
  }) async {
    final response = await _repository.createUser(
      fullName: fullName,
      email: email,
      role: role,
      phone: phone,
      firebaseUid: firebaseUid,
    );
    if (response.success) {
      await fetchUsers();
      return (ok: true, message: 'User account created successfully.');
    }
    return (ok: false, message: response.message);
  }

  Future<({bool ok, String message})> updateRole(int id, String role) async {
    final response = await _repository.updateUserRole(id: id, role: role);
    if (response.success) {
      await fetchUsers();
      return (ok: true, message: response.message);
    }
    return (ok: false, message: response.message);
  }

  Future<({bool ok, String message})> setUserActive(int id, bool active) async {
    final response = await _repository.setUserActive(id: id, active: active);
    if (response.success) {
      await fetchUsers();
      return (ok: true, message: response.message);
    }
    return (ok: false, message: response.message);
  }

  Future<bool> updateUser(int id, Map<String, dynamic> data) async {
    final response = await _repository.updateUser(id: id, data: data);
    if (response.success) {
      await fetchUsers();
      return true;
    }
    return false;
  }

  Future<bool> deleteUser(int id) async {
    final response = await _repository.deleteUser(id);
    if (response.success) {
      await fetchUsers();
      return true;
    }
    return false;
  }
}

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository();
});

final userProvider = StateNotifierProvider<UserNotifier, UserState>((ref) {
  final repository = ref.watch(userRepositoryProvider);
  return UserNotifier(repository);
});
