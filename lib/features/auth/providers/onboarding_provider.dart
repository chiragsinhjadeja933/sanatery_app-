import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/auth_models.dart';
import '../repositories/onboarding_repository.dart';

class NotificationsState {
  final List<AppNotificationModel> notifications;
  final bool isLoading;
  final String? errorMessage;

  const NotificationsState({
    this.notifications = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  int get unreadCount => notifications.where((n) => !n.isRead).length;

  NotificationsState copyWith({
    List<AppNotificationModel>? notifications,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return NotificationsState(
      notifications: notifications ?? this.notifications,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class NotificationsNotifier extends StateNotifier<NotificationsState> {
  final OnboardingRepository _repository;

  NotificationsNotifier(this._repository) : super(const NotificationsState());

  Future<void> fetchNotifications() async {
    state = state.copyWith(isLoading: true, clearError: true);
    final res = await _repository.getNotifications();
    if (res.success && res.data != null) {
      state = state.copyWith(notifications: res.data!, isLoading: false);
    } else {
      state = state.copyWith(isLoading: false, errorMessage: res.message);
    }
  }

  Future<void> markRead(int id) async {
    final res = await _repository.markNotificationRead(id);
    if (res.success && res.data != null) {
      final updated = state.notifications
          .map((item) => item.id == id ? res.data! : item)
          .toList();
      state = state.copyWith(notifications: updated);
    }
  }

  Future<void> markAllRead() async {
    final res = await _repository.markAllNotificationsRead();
    if (res.success) {
      await fetchNotifications();
    }
  }
}

class RegistrationApprovalsState {
  final List<RegistrationRequestModel> requests;
  final bool isLoading;
  final bool isSubmitting;
  final String statusFilter;
  final String? errorMessage;

  const RegistrationApprovalsState({
    this.requests = const [],
    this.isLoading = false,
    this.isSubmitting = false,
    this.statusFilter = 'PENDING',
    this.errorMessage,
  });

  RegistrationApprovalsState copyWith({
    List<RegistrationRequestModel>? requests,
    bool? isLoading,
    bool? isSubmitting,
    String? statusFilter,
    String? errorMessage,
    bool clearError = false,
  }) {
    return RegistrationApprovalsState(
      requests: requests ?? this.requests,
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      statusFilter: statusFilter ?? this.statusFilter,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class RegistrationApprovalsNotifier
    extends StateNotifier<RegistrationApprovalsState> {
  final OnboardingRepository _repository;

  RegistrationApprovalsNotifier(this._repository)
    : super(const RegistrationApprovalsState());

  Future<void> fetchRequests({String? statusFilter}) async {
    final filter = statusFilter ?? state.statusFilter;
    state = state.copyWith(
      isLoading: true,
      statusFilter: filter,
      clearError: true,
    );
    final res = await _repository.getRegistrations(statusFilter: filter);
    if (res.success && res.data != null) {
      state = state.copyWith(requests: res.data!, isLoading: false);
    } else {
      state = state.copyWith(isLoading: false, errorMessage: res.message);
    }
  }

  Future<({bool ok, String message})> approve({
    required int registrationId,
    required String employeeCode,
    required int departmentId,
    int? shiftId,
    required String designation,
    required String monthlySalary,
    String? joiningDate,
    String? phone,
    String managerNotes = '',
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true);
    final res = await _repository.approveRegistration(
      registrationId: registrationId,
      employeeCode: employeeCode,
      departmentId: departmentId,
      shiftId: shiftId,
      designation: designation,
      monthlySalary: monthlySalary,
      joiningDate: joiningDate,
      phone: phone,
      managerNotes: managerNotes,
    );
    state = state.copyWith(isSubmitting: false);
    if (res.success) {
      await fetchRequests();
      return (ok: true, message: res.message);
    }
    return (
      ok: false,
      message: res.message.isNotEmpty ? res.message : 'Approval failed.',
    );
  }

  Future<({bool ok, String message})> reject({
    required int registrationId,
    String managerNotes = '',
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true);
    final res = await _repository.rejectRegistration(
      registrationId: registrationId,
      managerNotes: managerNotes,
    );
    state = state.copyWith(isSubmitting: false);
    if (res.success) {
      await fetchRequests();
      return (ok: true, message: res.message);
    }
    return (
      ok: false,
      message: res.message.isNotEmpty ? res.message : 'Rejection failed.',
    );
  }
}

final onboardingRepositoryProvider = Provider<OnboardingRepository>((ref) {
  return OnboardingRepository();
});

final notificationsProvider =
    StateNotifierProvider<NotificationsNotifier, NotificationsState>((ref) {
      final repo = ref.watch(onboardingRepositoryProvider);
      return NotificationsNotifier(repo);
    });

final registrationApprovalsProvider =
    StateNotifierProvider<
      RegistrationApprovalsNotifier,
      RegistrationApprovalsState
    >((ref) {
      final repo = ref.watch(onboardingRepositoryProvider);
      return RegistrationApprovalsNotifier(repo);
    });
