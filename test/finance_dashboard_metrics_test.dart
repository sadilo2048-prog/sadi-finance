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
      expect(metrics.nearestDueItem?['id'], 'a');
      expect(metrics.nearestDueIsOverdue, isFalse);
      expect(metrics.largestCommitmentItem?['id'], 'b');
      expect(metrics.largestCommitmentRemaining, 1500);
    });


    test('lists only unpaid items due today through the next three days', () {
      final rows = FinanceDashboardMetrics.upcomingOpenItems(
        items: [
          {'id': 'late', 'amount': 100, 'paid': 0, 'due': '2026-12-07T00:00:00.000'},
          {'id': 'today', 'amount': 100, 'paid': 0, 'due': '2026-12-08T00:00:00.000'},
          {'id': 'three-days', 'amount': 100, 'paid': 0, 'due': '2026-12-11T00:00:00.000'},
          {'id': 'four-days', 'amount': 100, 'paid': 0, 'due': '2026-12-12T00:00:00.000'},
          {'id': 'paid', 'amount': 100, 'paid': 100, 'due': '2026-12-09T00:00:00.000'},
        ],
        today: today,
      );
      expect(rows.map((row) => row['id']).toList(), ['today', 'three-days']);
    });

    test('keeps receivable credits out of payable balances and payment totals', () {
      final metrics = FinanceDashboardMetrics.calculate(
        items: [
          {'id': 'debt', 'type': 'بدهی', 'amount': 1000, 'paid': 100, 'due': '2026-12-10T00:00:00.000'},
          {'id': 'credit', 'type': 'طلب', 'direction': 'receivable', 'kind': 'طلب', 'amount': 300, 'paid': 0, 'due': '2026-12-09T00:00:00.000'},
        ],
        paymentHistory: [
          {'id': 'debt', 'amount': 100},
          {'id': 'credit', 'amount': 300, 'direction': 'receivable', 'event_type': 'receivableCreated'},
          {'id': 'credit', 'amount': 50, 'direction': 'receivable', 'event_type': 'collection'},
        ],
        monthStart: monthStart,
        nextMonthStart: nextMonthStart,
        today: today,
      );

      expect(metrics.remainingBalance, 900);
      expect(metrics.paidTotal, 100);
      expect(metrics.nearestDueItem?['id'], 'debt');
      expect(metrics.largestCommitmentItem?['id'], 'debt');
      expect(
        FinanceDashboardMetrics.upcomingOpenItems(
          items: [
            {'id': 'credit', 'direction': 'receivable', 'amount': 300, 'paid': 0, 'due': '2026-12-09T00:00:00.000'},
          ],
          today: today,
        ),
        isEmpty,
      );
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

  testWidgets('renders monthly installments, next future due and largest commitment', (tester) async {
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
    expect(find.text('800 تومان'), findsOneWidget);
    expect(find.text('۱ قسط باز'), findsOneWidget);
    expect(find.text('قسط ماه جاری'), findsOneWidget);
    expect(find.text('۱۴۰۵/۰۹/۰۵ • سررسید بعدی'), findsOneWidget);
    expect(find.text('قسط خودرو'), findsOneWidget);
    expect(find.text('1500 تومان'), findsOneWidget);
  });
}
