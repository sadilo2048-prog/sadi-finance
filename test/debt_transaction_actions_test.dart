import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/debt_transaction_actions.dart';

void main() {
  group('simple debt transaction actions', () {
    test('editing a plain debt payment updates its item balance and transaction', () {
      final item = <String, dynamic>{'amount': 1000, 'paid': 300};
      final payment = <String, dynamic>{
        'amount': 300,
        'current_applied_amount': 300,
        'date': '2026-12-10T09:00:00.000',
        'reversed_at': null,
        'allocations': <dynamic>[],
        'unallocated_amount': 0,
        'event_type': 'payment',
      };

      final changed = editSimpleDebtTransaction(
        item: item,
        payment: payment,
        newAmount: 450,
        newDate: DateTime(2026, 12, 19, 10),
      );

      expect(changed, isTrue);
      expect(item['paid'], 450);
      expect(payment['amount'], 450);
      expect(payment['current_applied_amount'], 450);
      expect(payment['date'], '2026-12-19T10:00:00.000');
    });

    test('editing cannot increase a payment beyond the case amount', () {
      final item = <String, dynamic>{'amount': 1000, 'paid': 800};
      final payment = <String, dynamic>{
        'amount': 300,
        'current_applied_amount': 300,
        'reversed_at': null,
        'allocations': <dynamic>[],
        'unallocated_amount': 0,
        'event_type': 'collection',
      };

      final changed = editSimpleDebtTransaction(
        item: item,
        payment: payment,
        newAmount: 501,
        newDate: DateTime(2026, 12, 19),
      );

      expect(changed, isFalse);
      expect(item['paid'], 800);
      expect(payment['amount'], 300);
    });

    test('editing rejects reversed and overpayment transactions', () {
      final item = <String, dynamic>{'amount': 1000, 'paid': 300};
      final reversed = <String, dynamic>{
        'amount': 300,
        'current_applied_amount': 300,
        'reversed_at': '2026-12-11T00:00:00.000',
        'allocations': <dynamic>[],
        'unallocated_amount': 0,
        'event_type': 'payment',
      };
      final overpayment = <String, dynamic>{
        'amount': 400,
        'current_applied_amount': 300,
        'reversed_at': null,
        'allocations': <dynamic>[],
        'unallocated_amount': 100,
        'event_type': 'overpayment',
      };

      expect(editSimpleDebtTransaction(
        item: item,
        payment: reversed,
        newAmount: 200,
        newDate: DateTime(2026, 12, 19),
      ), isFalse);
      expect(editSimpleDebtTransaction(
        item: item,
        payment: overpayment,
        newAmount: 200,
        newDate: DateTime(2026, 12, 19),
      ), isFalse);
      expect(item['paid'], 300);
    });

    test('returning a plain collection reduces paid amount and preserves the history row', () {
      final item = <String, dynamic>{'amount': 1000, 'paid': 650};
      final payment = <String, dynamic>{
        'amount': 250,
        'current_applied_amount': 250,
        'reversed_at': null,
        'allocations': <dynamic>[],
        'unallocated_amount': 0,
        'event_type': 'collection',
      };

      final changed = reverseSimpleDebtTransaction(
        item: item,
        payment: payment,
        reversedAt: DateTime(2026, 12, 19, 12),
      );

      expect(changed, isTrue);
      expect(item['paid'], 400);
      expect(payment['reversed_at'], '2026-12-19T12:00:00.000');
      expect(payment['amount'], 250);
    });

    test('returning rejects a transaction if the balance no longer covers it', () {
      final item = <String, dynamic>{'amount': 1000, 'paid': 100};
      final payment = <String, dynamic>{
        'amount': 250,
        'current_applied_amount': 250,
        'reversed_at': null,
        'allocations': <dynamic>[],
        'unallocated_amount': 0,
        'event_type': 'payment',
      };

      final changed = reverseSimpleDebtTransaction(
        item: item,
        payment: payment,
        reversedAt: DateTime(2026, 12, 19),
      );

      expect(changed, isFalse);
      expect(item['paid'], 100);
      expect(payment['reversed_at'], isNull);
    });
  });
}
