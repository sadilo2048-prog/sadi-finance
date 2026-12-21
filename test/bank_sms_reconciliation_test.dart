import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/bank_sms_reconciliation.dart';

void main() {
  group('BankSmsReconciliation', () {
    test('matches observed balance movement to recorded SMS transactions', () {
      final result = BankSmsReconciliation.compare(
        observations: const [
          {
            'accountId': 'account-a',
            'smsId': 'sms-1',
            'balance': 100000,
            'observedAt': 1000000,
          },
          {
            'accountId': 'account-a',
            'smsId': 'sms-2',
            'balance': 95000,
            'observedAt': 2000000,
          },
        ],
        transactions: [
          {
            'accountId': 'account-a',
            'source': 'sms',
            'amount': 5000,
            'credit': false,
            'at': DateTime.fromMillisecondsSinceEpoch(2000000)
                .toIso8601String(),
          },
        ],
      );

      expect(result, hasLength(1));
      expect(result.single.observedBalanceChange, -5000);
      expect(result.single.recordedTransactionChange, -5000);
      expect(result.single.unexplainedDifference, 0);
      expect(result.single.isReconciled, isTrue);
    });

    test('reports unexplained balance movement without fabricating a transaction', () {
      final result = BankSmsReconciliation.compare(
        observations: const [
          {
            'accountId': 'account-a',
            'smsId': 'sms-1',
            'balance': 100000,
            'observedAt': 1000000,
          },
          {
            'accountId': 'account-a',
            'smsId': 'sms-2',
            'balance': 93000,
            'observedAt': 2000000,
          },
        ],
        transactions: [
          {
            'accountId': 'account-a',
            'source': 'sms',
            'amount': 5000,
            'credit': false,
            'at': DateTime.fromMillisecondsSinceEpoch(2000000)
                .toIso8601String(),
          },
          {
            'accountId': 'account-b',
            'source': 'sms',
            'amount': 2000,
            'credit': false,
            'at': DateTime.fromMillisecondsSinceEpoch(1500000)
                .toIso8601String(),
          },
        ],
      );

      expect(result, hasLength(1));
      expect(result.single.recordedTransactionChange, -5000);
      expect(result.single.observedBalanceChange, -7000);
      expect(result.single.unexplainedDifference, -2000);
      expect(result.single.isReconciled, isFalse);
    });

    test('reconciles each account independently when observations are interleaved', () {
      final result = BankSmsReconciliation.compare(
        observations: const [
          {
            'accountId': 'account-a',
            'smsId': 'a-old',
            'balance': 100000,
            'observedAt': 1000000,
          },
          {
            'accountId': 'account-b',
            'smsId': 'b-only',
            'balance': 50000,
            'observedAt': 1500000,
          },
          {
            'accountId': 'account-a',
            'smsId': 'a-new',
            'balance': 95000,
            'observedAt': 2000000,
          },
        ],
        transactions: [
          {
            'accountId': 'account-a',
            'source': 'sms',
            'amount': 5000,
            'credit': false,
            'at': DateTime.fromMillisecondsSinceEpoch(2000000)
                .toIso8601String(),
          },
        ],
      );

      expect(result, hasLength(1));
      expect(result.single.accountId, 'account-a');
      expect(result.single.unexplainedDifference, 0);
    });

    test('sorts out-of-order observations before comparing', () {
      final result = BankSmsReconciliation.compare(
        observations: const [
          {
            'accountId': 'account-a',
            'smsId': 'sms-new',
            'balance': 90000,
            'observedAt': 2000000,
          },
          {
            'accountId': 'account-a',
            'smsId': 'sms-old',
            'balance': 100000,
            'observedAt': 1000000,
          },
        ],
        transactions: const [],
      );

      expect(result, hasLength(1));
      expect(result.single.previousBalance, 100000);
      expect(result.single.currentBalance, 90000);
      expect(result.single.unexplainedDifference, -10000);
    });
  });
}
