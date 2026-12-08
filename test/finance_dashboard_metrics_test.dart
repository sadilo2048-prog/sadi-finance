import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:sadi_finance/finance_dashboard_metrics.dart';
import 'package:sadi_finance/finance_dashboard_summary.dart';

void main() {
  group('FinanceDashboardMetrics', () {
    final monthStart = DateTime(2026, 12, 1);
    final nextMonthStart = DateTime(2027, 1, 1);
    final today = DateTime(2026, 12, 8);

    test('calculates balances and counts only unpaid installments inside Jalali month bounds', () {
      final metrics = FinanceDashboardMetrics.calculate(
        items: [
          {'id': 'a', 'type': 'قسط', 'amount': 1000, 'paid': 200, 'due': '2026-12-10T00:00:00.000'},
          {'id': 'b', 'type': 'قسط', 'amount': 2000, 'paid': 500, 'due': '2027-01-01T00:00:00.000'},
          {'id': 'c', 'type': 'بدهی', 'amount': 600, 'paid': 100, 'due': '2026-12-05T00:00:00.000'},
          {'id': 'd', 'type': 'قسط', 'amount': 1000, 'paid': 1000, 'due': '2026-12-10T00:00:00.000'},
        ],
        paymentHistory: [
          {'id': 'a', 'amount': 200},
          {'id': 'b', 'amount': 500},
          {'id': 'c', 'amount': 100},
          {'id': 'd', 'amount': 1000},
          {'id': 'deleted-record', 'amount': 9000},
        ],
        monthStart: monthStart,
        nextMonthStart: nextMonthStart,
        today: today,
      );

      expect(metrics.remainingBalance, 2800);
      expect(metrics.paidTotal, 1800);
      expect(metrics.currentMonthInstallmentRemaining, 800);
      expect(metrics.currentMonthInstallmentCount, 1);
      expect(metrics.nearestDueItem?['id'], 'c');
      expect(metrics.nearestDueIsOverdue, isTrue);
      expect(metrics.largestCommitmentItem?['id'], 'b');
      expect(metrics.largestCommitmentRemaining, 1500);
    });

    test('returns empty-safe metrics when there are no open records', () {
      final metrics = FinanceDashboardMetrics.calculate(
        items: [
          {'id': 'paid', 'type': 'قسط', 'amount': 500, 'paid': 500, 'due': '2026-12-10T00:00:00.000'},
        ],
        paymentHistory: [
          {'id': 'paid', 'amount': 500},
          {'id': 'orphan', 'amount': 700},
        ],
        monthStart: monthStart,
        nextMonthStart: nextMonthStart,
        today: today,
      );

      expect(metrics.remainingBalance, 0);
      expect(metrics.paidTotal, 500);
      expect(metrics.currentMonthInstallmentRemaining, 0);
      expect(metrics.nearestDueItem, isNull);
      expect(metrics.largestCommitmentItem, isNull);
      expect(metrics.largestCommitmentRemaining, 0);
      expect(metrics.nearestDueIsOverdue, isFalse);
    });
  });

  testWidgets('renders monthly installments, overdue nearest due and largest commitment', (tester) async {
    final metrics = FinanceDashboardMetrics.calculate(
      items: [
        {'id': 'a', 'title': 'قسط ماه جاری', 'type': 'قسط', 'amount': 1000, 'paid': 200, 'due': '2026-12-10T00:00:00.000'},
        {'id': 'b', 'title': 'قسط خودرو', 'type': 'قسط', 'amount': 2000, 'paid': 500, 'due': '2027-01-01T00:00:00.000'},
        {'id': 'c', 'title': 'بدهی فروشگاه', 'type': 'بدهی', 'amount': 600, 'paid': 100, 'due': '2026-12-05T00:00:00.000'},
      ],
      paymentHistory: const [],
      monthStart: DateTime(2026, 12, 1),
      nextMonthStart: DateTime(2027, 1, 1),
      today: DateTime(2026, 12, 8),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FinanceDashboardSummary(
            metrics: metrics,
            formatMoney: (value) => '${value.toInt()} تومان',
            formatDate: (_) => '۱۴۰۵/۰۹/۰۵',
            formatDigits: (value) => value.replaceAll('1', '۱'),
          ),
        ),
      ),
    ));

    expect(find.text('اقساط ماه جاری'), findsOneWidget);
    expect(find.text('۸۰۰ تومان'), findsOneWidget);
    expect(find.text('۱ قسط باز'), findsOneWidget);
    expect(find.text('بدهی فروشگاه'), findsOneWidget);
    expect(find.text('۱۴۰۵/۰۹/۰۵ • عقب‌افتاده'), findsOneWidget);
    expect(find.text('قسط خودرو'), findsOneWidget);
    expect(find.text('۱۵۰۰ تومان'), findsOneWidget);
  });
}
