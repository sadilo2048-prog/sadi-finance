import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/receivables/debt_net_position.dart';

void main() {
  group('calculateNetDebtReceivableBalance', () {
    test('returns a positive balance when receivables exceed debts', () {
      expect(
        calculateNetDebtReceivableBalance(
          debtRemaining: 1700000,
          receivableRemaining: 2000000,
        ),
        300000,
      );
    });

    test('returns a negative balance when debts exceed receivables', () {
      expect(
        calculateNetDebtReceivableBalance(
          debtRemaining: 2500000,
          receivableRemaining: 1000000,
        ),
        -1500000,
      );
    });

    test('returns zero when debts and receivables offset exactly', () {
      expect(
        calculateNetDebtReceivableBalance(
          debtRemaining: 1000000,
          receivableRemaining: 1000000,
        ),
        0,
      );
    });
  });
}
