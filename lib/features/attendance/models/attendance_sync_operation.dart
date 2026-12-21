enum SyncOperationState {
  pending,
  synced,
  needsAttention;

  String get label {
    switch (this) {
      case SyncOperationState.pending:
        return 'Pending';
      case SyncOperationState.synced:
        return 'Synced';
      case SyncOperationState.needsAttention:
        return 'Needs Attention';
    }
  }

  static SyncOperationState fromName(String? value) {
    return SyncOperationState.values.firstWhere(
      (e) => e.name == value,
      orElse: () => SyncOperationState.pending,
    );
  }
}

enum SyncFailureKind {
  retryableNetwork,
  authRequired,
  permissionDenied,
  validationError,
  duplicateConflict,
  payloadConflict;

  static SyncFailureKind? fromName(String? value) {
    if (value == null) return null;
    for (final v in SyncFailureKind.values) {
      if (v.name == value) return v;
    }
    return null;
  }
}

class AttendanceSyncOperation {
  final String operationId;
  final int payloadVersion;
  final String date;
  final List<int> staffIds;
  final String businessKey;
  final List<Map<String, dynamic>> attendancesPayload;
  final DateTime createdAt;
  final int retryCount;
  final SyncOperationState state;
  final SyncFailureKind? failureKind;
  final String? lastError;
  final DateTime? nextRetryAt;
  final DateTime updatedAt;

  AttendanceSyncOperation({
    required this.operationId,
    required this.payloadVersion,
    required this.date,
    required this.staffIds,
    required this.businessKey,
    required this.attendancesPayload,
    required this.createdAt,
    required this.retryCount,
    required this.state,
    this.failureKind,
    this.lastError,
    this.nextRetryAt,
    required this.updatedAt,
  });

  AttendanceSyncOperation copyWith({
    int? retryCount,
    SyncOperationState? state,
    SyncFailureKind? failureKind,
    bool clearFailureKind = false,
    String? lastError,
    bool clearLastError = false,
    DateTime? nextRetryAt,
    bool clearNextRetryAt = false,
    DateTime? updatedAt,
  }) {
    return AttendanceSyncOperation(
      operationId: operationId,
      payloadVersion: payloadVersion,
      date: date,
      staffIds: staffIds,
      businessKey: businessKey,
      attendancesPayload: attendancesPayload,
      createdAt: createdAt,
      retryCount: retryCount ?? this.retryCount,
      state: state ?? this.state,
      failureKind: clearFailureKind ? null : (failureKind ?? this.failureKind),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      nextRetryAt: clearNextRetryAt ? null : (nextRetryAt ?? this.nextRetryAt),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'operation_id': operationId,
      'payload_version': payloadVersion,
      'date': date,
      'staff_ids': staffIds,
      'business_key': businessKey,
      'attendances': attendancesPayload,
      'created_at': createdAt.toUtc().toIso8601String(),
      'retry_count': retryCount,
      'state': state.name,
      'failure_kind': failureKind?.name,
      'last_error': lastError,
      'next_retry_at': nextRetryAt?.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory AttendanceSyncOperation.fromJson(Map<String, dynamic> json) {
    final staffList = (json['staff_ids'] as List? ?? [])
        .map((e) => (e as num).toInt())
        .toList();
    final attendances = (json['attendances'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return AttendanceSyncOperation(
      operationId: json['operation_id'] as String,
      payloadVersion: (json['payload_version'] as num?)?.toInt() ?? 1,
      date: json['date'] as String,
      staffIds: staffList,
      businessKey: json['business_key'] as String,
      attendancesPayload: attendances,
      createdAt: DateTime.parse(json['created_at'] as String),
      retryCount: (json['retry_count'] as num?)?.toInt() ?? 0,
      state: SyncOperationState.fromName(json['state'] as String?),
      failureKind: SyncFailureKind.fromName(json['failure_kind'] as String?),
      lastError: json['last_error'] as String?,
      nextRetryAt: json['next_retry_at'] != null
          ? DateTime.parse(json['next_retry_at'] as String)
          : null,
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}
