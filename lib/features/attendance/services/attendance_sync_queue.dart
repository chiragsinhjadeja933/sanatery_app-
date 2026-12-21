import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_response.dart';
import '../models/attendance_model.dart';
import '../models/attendance_sync_operation.dart';

typedef AttendanceOperationSubmitter =
    Future<ApiResponse<dynamic>> Function(AttendanceSyncOperation operation);

class AttendanceSyncQueue {
  static const String storageKey = 'attendance_sync_queue_v1';
  static const int currentPayloadVersion = 1;
  static const int maxRetries = 5;

  final AttendanceOperationSubmitter submitOperation;
  final VoidCallback? onChanged;

  final List<AttendanceSyncOperation> _operations = [];
  bool _initialized = false;
  bool _isProcessing = false;

  AttendanceSyncQueue({required this.submitOperation, this.onChanged});

  List<AttendanceSyncOperation> get operations =>
      List.unmodifiable(_operations);
  bool get isProcessing => _isProcessing;

  int get pendingCount =>
      _operations.where((o) => o.state == SyncOperationState.pending).length;
  int get syncedCount =>
      _operations.where((o) => o.state == SyncOperationState.synced).length;
  int get needsAttentionCount => _operations
      .where((o) => o.state == SyncOperationState.needsAttention)
      .length;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _operations
          ..clear()
          ..addAll(
            decoded.map(
              (item) => AttendanceSyncOperation.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            ),
          );
      }
    } catch (_) {
      // Keep empty in-memory queue if storage payload is unreadable.
    }
    _initialized = true;
    onChanged?.call();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_operations.map((o) => o.toJson()).toList());
      await prefs.setString(storageKey, encoded);
    } catch (_) {}
  }

  static String _generateOperationId(DateTime now) {
    final rng = Random();
    final suffix = rng.nextInt(0x7fffffff).toRadixString(16).padLeft(8, '0');
    return 'att-${now.toUtc().microsecondsSinceEpoch}-$suffix';
  }

  static String buildBusinessKey(String date, List<int> staffIds) {
    final sorted = List<int>.from(staffIds)..sort();
    return 'bulk:$date:${sorted.join(",")}';
  }

  Future<AttendanceSyncOperation> enqueueBulkSubmission({
    required String date,
    required List<AttendanceRosterItem> items,
    bool includeOvertime = true,
    DateTime? now,
  }) async {
    await initialize();
    final timestamp = (now ?? DateTime.now()).toUtc();
    final staffIds = items.map((e) => e.staffId).toList()..sort();
    final businessKey = buildBusinessKey(date, staffIds);
    final payload = items
        .map((e) => e.toSubmissionJson(includeOvertime: includeOvertime))
        .toList();

    // Supersede any older still-pending operation for the exact same businessKey
    // so only the latest local intent is transmitted with a fresh operationId.
    _operations.removeWhere(
      (op) =>
          op.state == SyncOperationState.pending &&
          op.businessKey == businessKey,
    );

    final op = AttendanceSyncOperation(
      operationId: _generateOperationId(timestamp),
      payloadVersion: currentPayloadVersion,
      date: date,
      staffIds: staffIds,
      businessKey: businessKey,
      attendancesPayload: payload,
      createdAt: timestamp,
      retryCount: 0,
      state: SyncOperationState.pending,
      updatedAt: timestamp,
    );

    _operations.add(op);
    await _persist();
    onChanged?.call();
    return op;
  }

  static Duration computeBackoff(int retryCount) {
    final exponent = max(0, retryCount - 1);
    final seconds = min(600, 5 * (1 << exponent));
    return Duration(seconds: seconds);
  }

  static SyncFailureKind _classifyFailure(ApiResponse<dynamic> response) {
    final code = response.statusCode;
    final msg = '${response.message} ${response.errors ?? ''}'.toLowerCase();

    if (code == 401) return SyncFailureKind.authRequired;
    if (code == 403) return SyncFailureKind.permissionDenied;
    if (code == 409) {
      if (msg.contains('idempotency') || msg.contains('mismatch')) {
        return SyncFailureKind.payloadConflict;
      }
      return SyncFailureKind.duplicateConflict;
    }
    if (msg.contains('already exists') || msg.contains('duplicate')) {
      return SyncFailureKind.duplicateConflict;
    }
    if (code != null && code >= 400 && code < 500) {
      return SyncFailureKind.validationError;
    }
    if (response.isRetryable || code == null || code >= 500) {
      return SyncFailureKind.retryableNetwork;
    }
    return SyncFailureKind.validationError;
  }

  static String _sanitizeErrorSummary(String rawMessage, SyncFailureKind kind) {
    final trimmed = rawMessage.trim();
    if (trimmed.isEmpty) {
      switch (kind) {
        case SyncFailureKind.authRequired:
          return 'Session expired. Please sign in again to sync.';
        case SyncFailureKind.permissionDenied:
          return 'Permission denied for attendance sync.';
        case SyncFailureKind.duplicateConflict:
          return 'Duplicate attendance conflict detected on server.';
        case SyncFailureKind.payloadConflict:
          return 'Conflicting sync operation detected.';
        case SyncFailureKind.validationError:
          return 'Attendance rejected by server validation.';
        case SyncFailureKind.retryableNetwork:
          return 'Network unavailable. Will retry automatically.';
      }
    }
    return trimmed.length > 180 ? '${trimmed.substring(0, 177)}...' : trimmed;
  }

  Future<void> processQueue({bool force = false, DateTime? now}) async {
    await initialize();
    if (_isProcessing) return;

    _isProcessing = true;
    onChanged?.call();

    try {
      final currentTime = (now ?? DateTime.now()).toUtc();
      for (int i = 0; i < _operations.length; i++) {
        final op = _operations[i];
        if (op.state != SyncOperationState.pending) continue;
        if (!force &&
            op.nextRetryAt != null &&
            currentTime.isBefore(op.nextRetryAt!)) {
          continue;
        }

        final response = await submitOperation(op);
        final finishedAt = (now ?? DateTime.now()).toUtc();

        if (response.success) {
          _operations[i] = op.copyWith(
            state: SyncOperationState.synced,
            clearFailureKind: true,
            clearLastError: true,
            clearNextRetryAt: true,
            updatedAt: finishedAt,
          );
          await _persist();
          onChanged?.call();
          continue;
        }

        final kind = _classifyFailure(response);
        final safeError = _sanitizeErrorSummary(response.message, kind);

        if (kind == SyncFailureKind.retryableNetwork) {
          final nextRetryCount = op.retryCount + 1;
          if (nextRetryCount >= maxRetries) {
            _operations[i] = op.copyWith(
              retryCount: nextRetryCount,
              state: SyncOperationState.needsAttention,
              failureKind: kind,
              lastError: '$safeError (Retry limit reached)',
              clearNextRetryAt: true,
              updatedAt: finishedAt,
            );
          } else {
            _operations[i] = op.copyWith(
              retryCount: nextRetryCount,
              state: SyncOperationState.pending,
              failureKind: kind,
              lastError: safeError,
              nextRetryAt: finishedAt.add(computeBackoff(nextRetryCount)),
              updatedAt: finishedAt,
            );
          }
        } else {
          // Terminal non-retryable failure (401/403/400/409)
          _operations[i] = op.copyWith(
            state: SyncOperationState.needsAttention,
            failureKind: kind,
            lastError: safeError,
            clearNextRetryAt: true,
            updatedAt: finishedAt,
          );
        }

        await _persist();
        onChanged?.call();
      }
    } finally {
      _isProcessing = false;
      onChanged?.call();
    }
  }

  Future<void> retryNeedsAttention(String operationId) async {
    await initialize();
    final idx = _operations.indexWhere((o) => o.operationId == operationId);
    if (idx == -1) return;

    final now = DateTime.now().toUtc();
    _operations[idx] = _operations[idx].copyWith(
      state: SyncOperationState.pending,
      retryCount: 0,
      clearFailureKind: true,
      clearLastError: true,
      clearNextRetryAt: true,
      updatedAt: now,
    );
    await _persist();
    onChanged?.call();
    await processQueue(force: true);
  }

  Future<void> retryAllNeedsAttention() async {
    await initialize();
    final now = DateTime.now().toUtc();
    bool changed = false;
    for (int i = 0; i < _operations.length; i++) {
      if (_operations[i].state == SyncOperationState.needsAttention) {
        _operations[i] = _operations[i].copyWith(
          state: SyncOperationState.pending,
          retryCount: 0,
          clearFailureKind: true,
          clearLastError: true,
          clearNextRetryAt: true,
          updatedAt: now,
        );
        changed = true;
      }
    }
    if (!changed) return;
    await _persist();
    onChanged?.call();
    await processQueue(force: true);
  }

  Future<void> dismissOperation(String operationId) async {
    await initialize();
    _operations.removeWhere((o) => o.operationId == operationId);
    await _persist();
    onChanged?.call();
  }

  Future<void> clearSynced() async {
    await initialize();
    _operations.removeWhere((o) => o.state == SyncOperationState.synced);
    await _persist();
    onChanged?.call();
  }
}
