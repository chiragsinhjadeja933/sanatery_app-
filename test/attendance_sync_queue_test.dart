import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sanatery_app/core/network/api_response.dart';
import 'package:sanatery_app/features/attendance/models/attendance_model.dart';
import 'package:sanatery_app/features/attendance/models/attendance_sync_operation.dart';
import 'package:sanatery_app/features/attendance/services/attendance_sync_queue.dart';

AttendanceRosterItem _sampleItem({int staffId = 1, String status = 'PRESENT'}) {
  return AttendanceRosterItem(
    staffId: staffId,
    employeeCode: 'STF00$staffId',
    fullName: 'Worker $staffId',
    departmentId: 1,
    departmentName: 'Moulding',
    shiftName: 'Morning',
    isMarked: true,
    status: status,
    overtimeHours: 1.5,
    remarks: 'Shift note',
  );
}

void main() {
  group('AttendanceSyncQueue Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test(
      'enqueues offline operation durably and restores across app restart',
      () async {
        final queue1 = AttendanceSyncQueue(
          submitOperation: (_) async => ApiResponse.error(
            'Cannot connect to server',
            statusCode: null,
            isRetryable: true,
          ),
        );
        await queue1.initialize();

        final op = await queue1.enqueueBulkSubmission(
          date: '2026-09-10',
          items: [_sampleItem(staffId: 1)],
        );

        expect(op.operationId, isNotEmpty);
        expect(op.payloadVersion, AttendanceSyncQueue.currentPayloadVersion);
        expect(op.businessKey, 'bulk:2026-09-10:1');
        expect(op.state, SyncOperationState.pending);
        expect(op.retryCount, 0);

        // Process offline -> stays pending with retryCount 1
        await queue1.processQueue(
          force: true,
          now: DateTime.utc(2026, 9, 10, 10, 0),
        );
        expect(queue1.pendingCount, 1);
        expect(queue1.operations.first.retryCount, 1);
        expect(queue1.operations.first.state, SyncOperationState.pending);

        // Simulate app restart with a fresh AttendanceSyncQueue instance
        final queue2 = AttendanceSyncQueue(
          submitOperation: (_) async => ApiResponse.success({'saved_count': 1}),
        );
        await queue2.initialize();

        expect(queue2.operations.length, 1);
        expect(queue2.operations.first.operationId, op.operationId);
        expect(queue2.operations.first.retryCount, 1);
        expect(queue2.operations.first.state, SyncOperationState.pending);
      },
    );

    test(
      'retries with same operation_id and transitions to synced on retry success',
      () async {
        final sentOperationIds = <String>[];
        int attempt = 0;

        final queue = AttendanceSyncQueue(
          submitOperation: (op) async {
            sentOperationIds.add(op.operationId);
            attempt++;
            if (attempt == 1) {
              return ApiResponse.error(
                'Timeout',
                statusCode: 503,
                isRetryable: true,
              );
            }
            return ApiResponse.success({
              'saved_count': 1,
              'idempotent_replay': true,
            });
          },
        );
        await queue.initialize();

        final t0 = DateTime.utc(2026, 9, 10, 10, 0, 0);
        await queue.enqueueBulkSubmission(
          date: '2026-09-10',
          items: [_sampleItem()],
        );

        await queue.processQueue(now: t0);
        expect(queue.pendingCount, 1);
        expect(queue.operations.first.retryCount, 1);

        // Before backoff window expires, non-forced processQueue does not spam retries
        await queue.processQueue(now: t0.add(const Duration(seconds: 1)));
        expect(attempt, 1);

        // After backoff window expires, retry runs with the exact same operation_id
        await queue.processQueue(now: t0.add(const Duration(seconds: 10)));
        expect(attempt, 2);
        expect(sentOperationIds.length, 2);
        expect(sentOperationIds[0], sentOperationIds[1]);
        expect(queue.pendingCount, 0);
        expect(queue.syncedCount, 1);
        expect(queue.operations.first.state, SyncOperationState.synced);
      },
    );

    test(
      'validation failure (400) transitions immediately to terminal needsAttention without retry',
      () async {
        int attempts = 0;
        final queue = AttendanceSyncQueue(
          submitOperation: (_) async {
            attempts++;
            return ApiResponse.error(
              'Attendance for September 2026 is locked. Payroll has already been finalized.',
              statusCode: 400,
              isRetryable: false,
            );
          },
        );
        await queue.initialize();

        await queue.enqueueBulkSubmission(
          date: '2026-09-10',
          items: [_sampleItem()],
        );
        await queue.processQueue(force: true);

        expect(attempts, 1);
        expect(queue.pendingCount, 0);
        expect(queue.needsAttentionCount, 1);
        expect(queue.operations.first.state, SyncOperationState.needsAttention);
        expect(
          queue.operations.first.failureKind,
          SyncFailureKind.validationError,
        );

        // Subsequent automatic processQueue must not retry terminal validation failures
        await queue.processQueue(force: true);
        expect(attempts, 1);
      },
    );

    test(
      'duplicate conflict (409) and auth/permission errors transition to terminal needsAttention',
      () async {
        final queue = AttendanceSyncQueue(
          submitOperation: (op) async {
            if (op.date == '2026-09-11') {
              return ApiResponse.error(
                'Attendance already exists for this staff and date.',
                statusCode: 409,
                isRetryable: false,
              );
            }
            if (op.date == '2026-09-12') {
              return ApiResponse.error(
                'Unauthorized',
                statusCode: 401,
                isRetryable: false,
              );
            }
            return ApiResponse.error(
              'Forbidden',
              statusCode: 403,
              isRetryable: false,
            );
          },
        );
        await queue.initialize();

        await queue.enqueueBulkSubmission(
          date: '2026-09-11',
          items: [_sampleItem()],
        );
        await queue.enqueueBulkSubmission(
          date: '2026-09-12',
          items: [_sampleItem()],
        );
        await queue.enqueueBulkSubmission(
          date: '2026-09-13',
          items: [_sampleItem()],
        );
        await queue.processQueue(force: true);

        expect(queue.needsAttentionCount, 3);
        expect(
          queue.operations[0].failureKind,
          SyncFailureKind.duplicateConflict,
        );
        expect(queue.operations[1].failureKind, SyncFailureKind.authRequired);
        expect(
          queue.operations[2].failureKind,
          SyncFailureKind.permissionDenied,
        );
      },
    );

    test(
      'bounded retry policy moves operation to needsAttention after maxRetries',
      () async {
        var now = DateTime.utc(2026, 9, 10, 10, 0, 0);
        final queue = AttendanceSyncQueue(
          submitOperation: (_) async => ApiResponse.error(
            'Server unavailable',
            statusCode: 503,
            isRetryable: true,
          ),
        );
        await queue.initialize();

        await queue.enqueueBulkSubmission(
          date: '2026-09-14',
          items: [_sampleItem()],
        );

        for (int i = 0; i < AttendanceSyncQueue.maxRetries; i++) {
          await queue.processQueue(force: true, now: now);
          now = now.add(const Duration(minutes: 10));
        }

        expect(queue.pendingCount, 0);
        expect(queue.needsAttentionCount, 1);
        expect(
          queue.operations.first.retryCount,
          AttendanceSyncQueue.maxRetries,
        );
        expect(queue.operations.first.state, SyncOperationState.needsAttention);
      },
    );
  });
}
