import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/finance_sync_classification.dart';

void main() {
  group('debt ledger classification', () {
    test('includes debt and receivable records only', () {
      expect(isDebtLedgerItemType('بدهی'), isTrue);
      expect(isDebtLedgerItemType('طلب'), isTrue);
    });

    test('never includes installment records', () {
      expect(isDebtLedgerItemType('قسط'), isFalse);
      expect(isDebtLedgerItemType('اقساط'), isFalse);
      expect(isDebtLedgerItemType(null), isFalse);
      expect(isDebtLedgerItemType('سایر'), isFalse);
    });

    test('legacy mirror preserves installment type explicitly', () {
      expect(legacyFinanceItemType('قسط'), 'قسط');
      expect(legacyFinanceItemType('بدهی'), 'بدهی');
      expect(legacyFinanceItemType('طلب'), 'بدهی');
      expect(() => legacyFinanceItemType('نامشخص'), throwsArgumentError);
    });
  });
}
