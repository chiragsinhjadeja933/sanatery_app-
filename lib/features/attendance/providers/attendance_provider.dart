import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/formatters.dart';
import '../models/attendance_model.dart';
import '../models/attendance_sync_operation.dart';
import '../repositories/attendance_repository.dart';
import '../services/attendance_sync_queue.dart';

class AttendanceState {
  final DateTime selectedDate;
  final int? selectedDepartmentId;
  final List<AttendanceRosterItem> roster;
  final AttendanceSummaryModel? summary;
  final bool isLoading;
  final bool isSaving;
  final String? errorMessage;
  final bool hasUnsavedChanges;
  final List<AttendanceSyncOperation> syncOperations;
  final bool isSyncing;

  AttendanceState({
    required this.selectedDate,
    this.selectedDepartmentId,
    required this.roster,
    this.summary,
    required this.isLoading,
    required this.isSaving,
    this.errorMessage,
    required this.hasUnsavedChanges,
    this.syncOperations = const [],
    this.isSyncing = false,
  });

  int get pendingSyncCount =>
      syncOperations.where((o) => o.state == SyncOperationState.pending).length;
  int get syncedCount =>
      syncOperations.where((o) => o.state == SyncOperationState.synced).length;
  int get needsAttentionCount => syncOperations
      .where((o) => o.state == SyncOperationState.needsAttention)
      .length;

  factory AttendanceState.initial() {
    return AttendanceState(
      selectedDate: DateTime.now(),
      selectedDepartmentId: null,
      roster: [],
      summary: null,
      isLoading: false,
      isSaving: false,
      errorMessage: null,
      hasUnsavedChanges: false,
      syncOperations: const [],
      isSyncing: false,
    );
  }

  AttendanceState copyWith({
    DateTime? selectedDate,
    int? selectedDepartmentId,
    bool clearDepartment = false,
    List<AttendanceRosterItem>? roster,
    AttendanceSummaryModel? summary,
    bool? isLoading,
    bool? isSaving,
    String? errorMessage,
    bool clearError = false,
    bool? hasUnsavedChanges,
    List<AttendanceSyncOperation>? syncOperations,
    bool? isSyncing,
  }) {
    return AttendanceState(
      selectedDate: selectedDate ?? this.selectedDate,
      selectedDepartmentId: clearDepartment
          ? null
          : (selectedDepartmentId ?? this.selectedDepartmentId),
      roster: roster ?? this.roster,
      summary: summary ?? this.summary,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      hasUnsavedChanges: hasUnsavedChanges ?? this.hasUnsavedChanges,
      syncOperations: syncOperations ?? this.syncOperations,
      isSyncing: isSyncing ?? this.isSyncing,
    );
  }
}

class AttendanceNotifier extends StateNotifier<AttendanceState> {
  final AttendanceRepository _repository;
  late final AttendanceSyncQueue _syncQueue;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  AppLifecycleListener? _lifecycleListener;

  AttendanceNotifier(
    this._repository, {
    AttendanceSyncQueue? syncQueue,
    bool enablePlatformListeners = true,
  }) : super(AttendanceState.initial()) {
    _syncQueue =
        syncQueue ??
        AttendanceSyncQueue(
          submitOperation: (op) => _repository.submitBulkPayload(
            date: op.date,
            attendancesPayload: op.attendancesPayload,
            operationId: op.operationId,
            payloadVersion: op.payloadVersion,
          ),
          onChanged: _syncQueueStateUpdated,
        );
    _initSyncAndLoad(enablePlatformListeners: enablePlatformListeners);
  }

  Future<void> _initSyncAndLoad({required bool enablePlatformListeners}) async {
    await _syncQueue.initialize();
    _syncQueueStateUpdated();

    if (enablePlatformListeners) {
      try {
        _connectivitySub = Connectivity().onConnectivityChanged.listen((
          results,
        ) {
          final hasConnection = results.any(
            (r) => r != ConnectivityResult.none,
          );
          if (hasConnection && _syncQueue.pendingCount > 0) {
            processSyncQueue();
          }
        });
      } catch (_) {}

      try {
        _lifecycleListener = AppLifecycleListener(
          onResume: () {
            if (_syncQueue.pendingCount > 0) {
              processSyncQueue();
            }
          },
        );
      } catch (_) {}
    }

    await _syncQueue.processQueue();
    await loadRosterAndSummary();
  }

  void _syncQueueStateUpdated() {
    if (!mounted) return;
    state = state.copyWith(
      syncOperations: _syncQueue.operations,
      isSyncing: _syncQueue.isProcessing,
    );
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _lifecycleListener?.dispose();
    super.dispose();
  }

  Future<void> loadRosterAndSummary() async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      hasUnsavedChanges: false,
    );
    final dateStr = Formatters.formatApiDate(state.selectedDate);
    await _syncQueue.initialize();

    final rosterFuture = _repository.getDailyRoster(
      date: dateStr,
      departmentId: state.selectedDepartmentId,
    );
    final summaryFuture = _repository.getAttendanceSummary(dateStr);

    final results = await Future.wait([rosterFuture, summaryFuture]);
    final rosterRes = results[0] as dynamic;
    final summaryRes = results[1] as dynamic;

    if (rosterRes.success) {
      List<AttendanceRosterItem> rosterList = List.from(
        rosterRes.data as List<AttendanceRosterItem>,
      );
      await _cacheRoster(dateStr, rosterList);

      // Foreground network opportunity succeeded -> flush any pending queued operations
      if (_syncQueue.pendingCount > 0) {
        await _syncQueue.processQueue();
        final refreshed = await _repository.getDailyRoster(
          date: dateStr,
          departmentId: state.selectedDepartmentId,
        );
        if (refreshed.success && refreshed.data != null) {
          rosterList = List.from(refreshed.data!);
          await _cacheRoster(dateStr, rosterList);
        }
      }

      rosterList = _overlayPendingOperations(dateStr, rosterList);

      state = state.copyWith(
        roster: rosterList,
        summary: summaryRes.success
            ? summaryRes.data as AttendanceSummaryModel
            : state.summary,
        isLoading: false,
        syncOperations: _syncQueue.operations,
      );
    } else {
      final cachedRoster = await _loadCachedRoster(dateStr);
      if (cachedRoster.isNotEmpty) {
        final overlaid = _overlayPendingOperations(dateStr, cachedRoster);
        state = state.copyWith(
          roster: overlaid,
          isLoading: false,
          errorMessage: '${rosterRes.message} (Showing cached offline roster)',
          syncOperations: _syncQueue.operations,
        );
      } else {
        state = state.copyWith(
          isLoading: false,
          errorMessage: rosterRes.message,
          syncOperations: _syncQueue.operations,
        );
      }
    }
  }

  Future<void> _cacheRoster(
    String dateStr,
    List<AttendanceRosterItem> items,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'attendance_roster_cache_$dateStr',
        jsonEncode(items.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<List<AttendanceRosterItem>> _loadCachedRoster(String dateStr) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('attendance_roster_cache_$dateStr');
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (item) => AttendanceRosterItem.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  List<AttendanceRosterItem> _overlayPendingOperations(
    String dateStr,
    List<AttendanceRosterItem> baseRoster,
  ) {
    final activeOps = _syncQueue.operations.where(
      (op) =>
          op.date == dateStr &&
          (op.state == SyncOperationState.pending ||
              op.state == SyncOperationState.needsAttention),
    );
    if (activeOps.isEmpty) return baseRoster;

    final pendingMap = <int, Map<String, dynamic>>{};
    for (final op in activeOps) {
      for (final item in op.attendancesPayload) {
        final staffId = (item['staff_id'] as num?)?.toInt();
        if (staffId != null) pendingMap[staffId] = item;
      }
    }

    return baseRoster.map((item) {
      final pending = pendingMap[item.staffId];
      if (pending == null) return item;
      return item.copyWith(
        status: pending['status'] as String?,
        overtimeHours: pending.containsKey('overtime_hours')
            ? (double.tryParse(pending['overtime_hours']?.toString() ?? '0') ??
                  item.overtimeHours)
            : item.overtimeHours,
        overtimePaymentAmount: pending.containsKey('overtime_payment_amount')
            ? (double.tryParse(
                    pending['overtime_payment_amount']?.toString() ?? '0',
                  ) ??
                  item.overtimePaymentAmount)
            : item.overtimePaymentAmount,
        remarks: pending['remarks'] as String? ?? item.remarks,
        isMarked: true,
        isDirty: true,
      );
    }).toList();
  }

  void changeDate(DateTime newDate) {
    state = state.copyWith(selectedDate: newDate);
    loadRosterAndSummary();
  }

  void changeDepartment(int? deptId) {
    state = state.copyWith(
      selectedDepartmentId: deptId,
      clearDepartment: deptId == null,
    );
    loadRosterAndSummary();
  }

  void setStaffStatus(int staffId, String status) {
    final updatedList = state.roster.map((item) {
      if (item.staffId == staffId && !item.isPayrollFinalized) {
        return item.copyWith(status: status, isMarked: true, isDirty: true);
      }
      return item;
    }).toList();

    state = state.copyWith(roster: updatedList, hasUnsavedChanges: true);
  }

  void addOvertimeHours(int staffId, double hours) {
    final updatedList = state.roster.map((item) {
      if (item.staffId == staffId && !item.isPayrollFinalized) {
        final newOt = (item.overtimeHours + hours).clamp(0.0, 12.0);
        return item.copyWith(overtimeHours: newOt, isDirty: true);
      }
      return item;
    }).toList();

    state = state.copyWith(roster: updatedList, hasUnsavedChanges: true);
  }

  void setOvertimeDetails(
    int staffId, {
    required String status,
    required double overtimeHours,
    required double overtimePaymentAmount,
    required String remarks,
  }) {
    final updatedList = state.roster.map((item) {
      if (item.staffId == staffId && !item.isPayrollFinalized) {
        return item.copyWith(
          status: status,
          isMarked: true,
          overtimeHours: overtimeHours.clamp(0.0, 12.0),
          overtimePaymentAmount: overtimePaymentAmount < 0
              ? 0.0
              : overtimePaymentAmount,
          remarks: remarks,
          isDirty: true,
        );
      }
      return item;
    }).toList();

    state = state.copyWith(roster: updatedList, hasUnsavedChanges: true);
  }

  void setRemarks(int staffId, String remarks) {
    final updatedList = state.roster.map((item) {
      if (item.staffId == staffId && !item.isPayrollFinalized) {
        return item.copyWith(remarks: remarks, isDirty: true);
      }
      return item;
    }).toList();

    state = state.copyWith(roster: updatedList, hasUnsavedChanges: true);
  }

  void markAllPresent() {
    final updatedList = state.roster.map((item) {
      if (item.isPayrollFinalized) return item;
      return item.copyWith(status: 'PRESENT', isMarked: true, isDirty: true);
    }).toList();

    state = state.copyWith(roster: updatedList, hasUnsavedChanges: true);
  }

  Future<bool> saveAttendance({bool includeOvertime = true}) async {
    final markedItems = state.roster
        .where((e) => e.status != null && !e.isPayrollFinalized)
        .toList();
    if (markedItems.isEmpty) return true;

    state = state.copyWith(isSaving: true, clearError: true);
    final dateStr = Formatters.formatApiDate(state.selectedDate);

    final op = await _syncQueue.enqueueBulkSubmission(
      date: dateStr,
      items: markedItems,
      includeOvertime: includeOvertime,
    );
    await _syncQueue.processQueue(force: true);

    final updatedOp = _syncQueue.operations
        .where((o) => o.operationId == op.operationId)
        .firstOrNull;

    state = state.copyWith(
      isSaving: false,
      hasUnsavedChanges: false,
      syncOperations: _syncQueue.operations,
    );

    if (updatedOp?.state == SyncOperationState.synced) {
      await loadRosterAndSummary();
      return true;
    }

    if (updatedOp?.state == SyncOperationState.needsAttention) {
      state = state.copyWith(
        errorMessage:
            updatedOp?.lastError ?? 'Attendance submission requires attention.',
      );
      return false;
    }

    state = state.copyWith(
      errorMessage:
          'Network unavailable. Queued offline for automatic sync (Pending).',
    );
    return false;
  }

  Future<void> processSyncQueue() async {
    await _syncQueue.processQueue(force: true);
    _syncQueueStateUpdated();
  }

  Future<void> retryOperation(String operationId) async {
    await _syncQueue.retryNeedsAttention(operationId);
    _syncQueueStateUpdated();
    if (_syncQueue.pendingCount == 0 && _syncQueue.needsAttentionCount == 0) {
      await loadRosterAndSummary();
    }
  }

  Future<void> retryAllNeedsAttention() async {
    await _syncQueue.retryAllNeedsAttention();
    _syncQueueStateUpdated();
    if (_syncQueue.pendingCount == 0 && _syncQueue.needsAttentionCount == 0) {
      await loadRosterAndSummary();
    }
  }

  Future<void> dismissOperation(String operationId) async {
    await _syncQueue.dismissOperation(operationId);
    _syncQueueStateUpdated();
  }

  Future<void> clearSyncedOperations() async {
    await _syncQueue.clearSynced();
    _syncQueueStateUpdated();
  }
}

final attendanceRepositoryProvider = Provider<AttendanceRepository>((ref) {
  return AttendanceRepository();
});

final attendanceProvider =
    StateNotifierProvider<AttendanceNotifier, AttendanceState>((ref) {
      final repository = ref.watch(attendanceRepositoryProvider);
      return AttendanceNotifier(repository);
    });
