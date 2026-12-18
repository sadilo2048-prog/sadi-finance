import 'package:flutter_test/flutter_test.dart';
import '../lib/financial_calendar.dart';

void main() {
  group('buildFinancialCalendarEvents', () {
    final today = DateTime(2026, 12, 18, 12);

    test('creates a due event and a payment event for an active installment', () {
      final items = <Map<String, dynamic>>[
        {
          'id': 'installment-1',
          'title': 'قسط اول',
          'type': 'قسط',
          'amount': 1000,
          'paid': 300,
          'due': DateTime(2026, 12, 20).toIso8601String(),
          'bank': 'بانک ملت',
          'caseId': 'case-1',
          'caseTitle': 'پرونده خودرو',
        },
      ];
      final history = <Map<String, dynamic>>[
        {
          'id': 'installment-1',
          'title': 'پرداخت قسط اول',
          'amount': 300,
          'date': DateTime(2026, 12, 10).toIso8601String(),
        },
      ];

      final events = buildFinancialCalendarEvents(items: items, history: history, now: today);

      expect(events, hasLength(2));
      expect(events.where((event) => event.kind == 'due').single.remaining, 700);
      expect(events.where((event) => event.kind == 'payment').single.amount, 300);
      expect(events.first.bank, 'بانک ملت');
      expect(events.first.caseId, 'case-1');
    });

    test('marks past unpaid items overdue and fully paid items settled', () {
      expect(
        financialCalendarDueStatus(
          dueDate: DateTime(2026, 12, 17),
          amount: 100,
          paid: 20,
          today: today,
        ),
        'overdue',
      );
      expect(
        financialCalendarDueStatus(
          dueDate: DateTime(2026, 12, 17),
          amount: 100,
          paid: 100,
          today: today,
        ),
        'paid',
      );
    });


    test('keeps receivable due dates separate from payable items', () {
      final items = <Map<String, dynamic>>[
        {'id': 'credit-1', 'title': 'طلب از مشتری', 'type': 'بدهی', 'direction': 'receivable', 'amount': 500, 'paid': 100, 'due': '2026-12-22'},
      ];
      final history = <Map<String, dynamic>>[
        {'id': 'credit-1', 'amount': 100, 'date': '2026-12-12', 'direction': 'receivable', 'event_type': 'collection'},
      ];

      final events = buildFinancialCalendarEvents(items: items, history: history, now: today);

      expect(events.where((event) => event.kind == 'due').single.flow, 'receivable');
      expect(events.where((event) => event.kind == 'payment').single.flow, 'receivable');
    });

    test('ignores reversed payments and payments for inactive items', () {
      final items = <Map<String, dynamic>>[
        {'id': 'active', 'title': 'بدهی', 'amount': 100, 'paid': 0, 'due': '2026-12-22'},
      ];
      final history = <Map<String, dynamic>>[
        {'id': 'active', 'amount': 20, 'date': '2026-12-10', 'reversed_at': '2026-12-11'},
        {'id': 'deleted', 'amount': 40, 'date': '2026-12-10'},
      ];

      final events = buildFinancialCalendarEvents(items: items, history: history, now: today);

      expect(events.where((event) => event.kind == 'payment'), isEmpty);
      expect(events.where((event) => event.kind == 'due'), hasLength(1));
    });
  });
}
