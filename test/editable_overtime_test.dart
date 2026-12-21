import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanatery_app/features/attendance/models/attendance_model.dart';
import 'package:sanatery_app/features/attendance/views/attendance_edit_modal.dart';
import 'package:sanatery_app/features/payroll/models/payroll_model.dart';
import 'package:sanatery_app/features/payroll/views/payslip_detail_modal.dart';

void main() {
  group('Editable Overtime Payment Flutter Tests', () {
    test(
      'parses overtime_hours and overtime_payment_amount separately in roster, record, and payroll',
      () {
        final rosterItem = AttendanceRosterItem.fromJson({
          'staff_id': 7,
          'employee_code': 'EMP007',
          'full_name': 'Kiran Mehta',
          'department_id': 2,
          'department_name': 'Packing',
          'shift_name': 'Day',
          'is_marked': true,
          'is_payroll_finalized': false,
          'attendance_id': 55,
          'status': 'PRESENT',
          'overtime_hours': '2.00',
          'overtime_payment_amount': '100.00',
          'remarks': 'Urgent dispatch',
        });
        expect(rosterItem.overtimeHours, 2.0);
        expect(rosterItem.overtimePaymentAmount, 100.0);
        expect(rosterItem.isPayrollFinalized, false);

        final submissionWithOt = rosterItem.toSubmissionJson(
          includeOvertime: true,
        );
        expect(submissionWithOt['overtime_hours'], '2.00');
        expect(submissionWithOt['overtime_payment_amount'], '100.00');

        final submissionWithoutOt = rosterItem.toSubmissionJson(
          includeOvertime: false,
        );
        expect(submissionWithoutOt.containsKey('overtime_hours'), false);
        expect(
          submissionWithoutOt.containsKey('overtime_payment_amount'),
          false,
        );

        final record = AttendanceRecordModel.fromJson({
          'id': 55,
          'staff': 7,
          'employee_code': 'EMP007',
          'staff_name': 'Kiran Mehta',
          'department_name': 'Packing',
          'date': '2026-10-02',
          'status': 'PRESENT',
          'overtime_hours': '2.00',
          'overtime_payment_amount': '200.00',
          'paid_day_weight': '1.0',
          'is_payroll_finalized': true,
          'remarks': 'Kiln repair',
        });
        expect(record.overtimeHours, 2.0);
        expect(record.overtimePaymentAmount, 200.0);
        expect(record.isPayrollFinalized, true);

        final payroll = PayrollModel.fromJson({
          'id': 1,
          'staff': 7,
          'employee_code': 'EMP007',
          'staff_name': 'Kiran Mehta',
          'department_name': 'Packing',
          'shift_name': 'Day',
          'month': 10,
          'year': 2026,
          'total_working_days': 30,
          'days_present': '2.0',
          'days_half_day': '0.0',
          'days_absent': '0.0',
          'days_leave': '0.0',
          'paid_days': '2.00',
          'overtime_hours': '4.00',
          'overtime_amount': '300.00',
          'overtime_payment_amount': '300.00',
          'base_salary': '30000.00',
          'base_payable': '2000.00',
          'calculated_earned_salary': '2000.00',
          'attendance_deduction': '28000.00',
          'other_bonuses': '0.00',
          'advance_deduction': '0.00',
          'other_deductions': '0.00',
          'gross_salary': '2300.00',
          'net_salary': '2300.00',
          'status': 'DRAFT',
          'is_finalized': false,
        });
        expect(payroll.overtimeHours, 4.0);
        expect(payroll.overtimePaymentAmount, 300.0);
        expect(payroll.overtimeAmount, 300.0);
      },
    );

    testWidgets(
      'AttendanceEditModal keeps payment independent from hours, allows zero, rejects negative, and saves edits',
      (tester) async {
        double? savedHours;
        double? savedPayment;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AttendanceEditModal(
                staffName: 'Kiran Mehta',
                employeeCode: 'EMP007',
                dateLabel: '01 Oct 2026',
                initialStatus: 'PRESENT',
                initialOvertimeHours: 2.0,
                initialOvertimePaymentAmount: 100.0,
                initialRemarks: '',
                isPayrollFinalized: false,
                canEditOvertime: true,
                onSave:
                    ({
                      required String status,
                      required double overtimeHours,
                      required double overtimePaymentAmount,
                      required String remarks,
                    }) async {
                      savedHours = overtimeHours;
                      savedPayment = overtimePaymentAmount;
                      return null;
                    },
              ),
            ),
          ),
        );

        final hoursField = find.byKey(const Key('overtime_hours_input'));
        final paymentField = find.byKey(const Key('overtime_payment_input'));
        expect(hoursField, findsOneWidget);
        expect(paymentField, findsOneWidget);

        // Change hours to 4 -> payment must stay 100 (never auto-calculated)
        await tester.enterText(hoursField, '4');
        await tester.pump();
        expect(
          tester.widget<TextFormField>(paymentField).controller?.text,
          '100',
        );

        // Negative payment is rejected with validation error
        await tester.enterText(paymentField, '-25');
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(
          find.text('Overtime payment amount cannot be negative'),
          findsOneWidget,
        );
        expect(savedPayment, isNull);

        // Zero values are accepted
        await tester.enterText(hoursField, '0');
        await tester.enterText(paymentField, '0');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(savedHours, 0.0);
        expect(savedPayment, 0.0);
      },
    );

    testWidgets(
      'AttendanceEditModal locks inputs when payroll finalized and hides payment for unauthorized roles',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AttendanceEditModal(
                staffName: 'Kiran Mehta',
                employeeCode: 'EMP007',
                dateLabel: '01 Oct 2026',
                initialStatus: 'PRESENT',
                initialOvertimeHours: 2.0,
                initialOvertimePaymentAmount: 200.0,
                initialRemarks: 'Locked',
                isPayrollFinalized: true,
                canEditOvertime: true,
                onSave:
                    ({
                      required String status,
                      required double overtimeHours,
                      required double overtimePaymentAmount,
                      required String remarks,
                    }) async => null,
              ),
            ),
          ),
        );

        expect(find.textContaining('Payroll finalized'), findsOneWidget);
        expect(find.text('Save'), findsNothing);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('overtime_hours_input')),
              )
              .enabled,
          false,
        );
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('overtime_payment_input')),
              )
              .enabled,
          false,
        );

        // Unauthorized role (supervisor)
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AttendanceEditModal(
                staffName: 'Kiran Mehta',
                employeeCode: 'EMP007',
                dateLabel: '02 Oct 2026',
                initialStatus: 'PRESENT',
                initialOvertimeHours: 2.0,
                initialOvertimePaymentAmount: 0.0,
                initialRemarks: '',
                isPayrollFinalized: false,
                canEditOvertime: false,
                onSave:
                    ({
                      required String status,
                      required double overtimeHours,
                      required double overtimePaymentAmount,
                      required String remarks,
                    }) async => null,
              ),
            ),
          ),
        );

        expect(find.byKey(const Key('overtime_payment_input')), findsNothing);
        expect(
          find.textContaining('only Admin or Manager can edit overtime'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'PayslipDetailModal displays Overtime Hours (Reporting) and Overtime Payment Total separately',
      (tester) async {
        final payroll = PayrollModel.fromJson({
          'id': 1,
          'staff': 7,
          'employee_code': 'EMP007',
          'staff_name': 'Kiran Mehta',
          'department_name': 'Packing',
          'shift_name': 'Day',
          'month': 10,
          'year': 2026,
          'total_working_days': 30,
          'days_present': '2.0',
          'days_half_day': '0.0',
          'days_absent': '0.0',
          'days_leave': '0.0',
          'paid_days': '2.00',
          'overtime_hours': '4.00',
          'overtime_amount': '300.00',
          'overtime_payment_amount': '300.00',
          'base_salary': '30000.00',
          'base_payable': '2000.00',
          'calculated_earned_salary': '2000.00',
          'attendance_deduction': '28000.00',
          'other_bonuses': '0.00',
          'advance_deduction': '0.00',
          'other_deductions': '0.00',
          'gross_salary': '2300.00',
          'net_salary': '2300.00',
          'status': 'DRAFT',
          'is_finalized': false,
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PayslipDetailModal(payroll: payroll)),
          ),
        );

        expect(find.text('Overtime Hours (Reporting)'), findsOneWidget);
        expect(find.text('4.0 hrs'), findsOneWidget);
        expect(find.text('Overtime Payment Total (+)'), findsOneWidget);
        expect(find.text('₹300'), findsOneWidget);
        expect(find.textContaining('₹999/hr'), findsNothing);
      },
    );
  });
}
