import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/receivables/debt_net_position.dart';

void main() {
  group('Net debt and receivable balance', () {
    test('positive balance means net receivable', () {
      expect(
        calculateNetDebtReceivableBalance(
          debtRemaining: 1700000,
          receivableRemaining: 2000000,
        ),
        300000,
      );
    });

    test('negative balance means net debt', () {
      expect(
        calculateNetDebtReceivableBalance(
          debtRemaining: 2500000,
          receivableRemaining: 1000000,
        ),
        -1500000,
      );
    });

    test('equal debt and receivable produce zero net balance', () {
      expect(
        calculateNetDebtReceivableBalance(
          debtRemaining: 900000,
          receivableRemaining: 900000,
        ),
        0,
      );
    });
  });
}
