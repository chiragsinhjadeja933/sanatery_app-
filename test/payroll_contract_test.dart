import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanatery_app/features/payroll/models/payroll_model.dart';
import 'package:sanatery_app/features/payroll/views/payslip_detail_modal.dart';

void main() {
  group('Canonical Payroll Contract Tests', () {
    late Map<String, dynamic> fixture;

    setUp(() {
      final raw = File(
        'test/fixtures/payroll_contract.json',
      ).readAsStringSync();
      fixture = jsonDecode(raw) as Map<String, dynamic>;
    });

    test('parses shared canonical payroll JSON fixture accurately', () {
      final payroll = PayrollModel.fromJson(fixture);

      expect(payroll.id, 1);
      expect(payroll.staffId, 1);
      expect(payroll.employeeCode, 'PAY001');
      expect(payroll.staffName, 'Rahul Patel');
      expect(payroll.totalWorkingDays, 30);
      expect(payroll.daysPresent, 26.0);
      expect(payroll.daysHalfDay, 1.0);
      expect(payroll.daysAbsent, 1.0);
      expect(payroll.daysLeave, 2.0);
      expect(payroll.paidDays, 26.5);
      expect(payroll.baseSalary, 32000.0);
      expect(payroll.basePayable, 28266.67);
      expect(payroll.calculatedEarnedSalary, 28266.67);
      expect(payroll.attendanceDeduction, 3733.33);
      expect(payroll.overtimeHours, 10.0);
      expect(payroll.overtimeAmount, 1500.0);
      expect(payroll.otherBonuses, 500.0);
      expect(payroll.grossSalary, 30266.67);
      expect(payroll.advanceDeduction, 2000.0);
      expect(payroll.otherDeductions, 250.0);
      expect(payroll.netSalary, 28016.67);
      expect(payroll.status, 'FINALIZED');
      expect(payroll.isFinalized, true);
      expect(payroll.finalizedAt, '2026-09-30T18:30:00Z');
    });

    test(
      'fails predictably instead of defaulting to 0 when required fields are omitted',
      () {
        const requiredFinancialKeys = [
          'days_present',
          'days_half_day',
          'days_absent',
          'days_leave',
          'paid_days',
          'base_salary',
          'attendance_deduction',
          'overtime_hours',
          'other_bonuses',
          'advance_deduction',
          'other_deductions',
          'gross_salary',
          'net_salary',
          'is_finalized',
        ];

        for (final key in requiredFinancialKeys) {
          final broken = Map<String, dynamic>.from(fixture)..remove(key);
          expect(
            () => PayrollModel.fromJson(broken),
            throwsA(isA<FormatException>()),
            reason:
                'Omitting $key must throw FormatException instead of defaulting to 0/false',
          );
        }

        final missingEarned = Map<String, dynamic>.from(fixture)
          ..remove('base_payable')
          ..remove('calculated_earned_salary');
        expect(
          () => PayrollModel.fromJson(missingEarned),
          throwsA(isA<FormatException>()),
        );

        final missingOvertimePayment = Map<String, dynamic>.from(fixture)
          ..remove('overtime_amount')
          ..remove('overtime_payment_amount');
        expect(
          () => PayrollModel.fromJson(missingOvertimePayment),
          throwsA(isA<FormatException>()),
        );
      },
    );

    testWidgets(
      'PayslipDetailModal distinguishes contractual, earned, gross, and net pay',
      (tester) async {
        final payroll = PayrollModel.fromJson(fixture);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PayslipDetailModal(payroll: payroll)),
          ),
        );

        expect(find.text('Contractual Monthly Base Salary'), findsOneWidget);
        expect(find.textContaining('Earned Base Pay'), findsOneWidget);
        expect(find.textContaining('Gross Earned Pay'), findsOneWidget);
        expect(find.text('NET TAKE-HOME PAYABLE'), findsOneWidget);
      },
    );
  });
}
