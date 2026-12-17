import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/finance_ledger.dart';

void main() {
  group('calculateFinanceBalances', () {
    test('calculates receivables, payables and the overall net balance', () {
      final result = calculateFinanceBalances([
        const FinanceLedgerEntry(
          id: 'r1',
          partyId: 'person-a',
          direction: FinanceEntryDirection.receivable,
          amount: 900,
          settledAmount: 100,
        ),
        const FinanceLedgerEntry(
          id: 'p1',
          partyId: 'person-b',
          direction: FinanceEntryDirection.payable,
          amount: 500,
          settledAmount: 50,
        ),
      ]);

      expect(result.receivableTotal, 800);
      expect(result.payableTotal, 450);
      expect(result.netBalance, 350);
      expect(result.tone, FinanceBalanceTone.positive);
    });

    test('keeps every person balance separate', () {
      final result = calculateFinanceBalances([
        const FinanceLedgerEntry(
          id: 'r-a',
          partyId: 'ali',
          direction: FinanceEntryDirection.receivable,
          amount: 1000,
          settledAmount: 0,
        ),
        const FinanceLedgerEntry(
          id: 'p-b',
          partyId: 'reza',
          direction: FinanceEntryDirection.payable,
          amount: 1000,
          settledAmount: 0,
        ),
      ]);

      expect(result.netBalance, 0);
      expect(result.partyBalances['ali']!.netBalance, 1000);
      expect(result.partyBalances['reza']!.netBalance, -1000);
      expect(result.partyBalances['ali']!.tone, FinanceBalanceTone.positive);
      expect(result.partyBalances['reza']!.tone, FinanceBalanceTone.negative);
    });

    test('excludes deleted, archived and fully settled entries', () {
      final result = calculateFinanceBalances([
        const FinanceLedgerEntry(
          id: 'deleted',
          partyId: 'p1',
          direction: FinanceEntryDirection.receivable,
          amount: 500,
          settledAmount: 0,
          isDeleted: true,
        ),
        const FinanceLedgerEntry(
          id: 'archived',
          partyId: 'p1',
          direction: FinanceEntryDirection.payable,
          amount: 400,
          settledAmount: 0,
          isArchived: true,
        ),
        const FinanceLedgerEntry(
          id: 'settled',
          partyId: 'p1',
          direction: FinanceEntryDirection.receivable,
          amount: 300,
          settledAmount: 300,
        ),
      ]);

      expect(result.receivableTotal, 0);
      expect(result.payableTotal, 0);
      expect(result.partyBalances, isEmpty);
      expect(result.tone, FinanceBalanceTone.neutral);
    });

    test('keeps entries without a party in an explicit unassigned total', () {
      final result = calculateFinanceBalances([
        const FinanceLedgerEntry(
          id: 'unassigned-r',
          direction: FinanceEntryDirection.receivable,
          amount: 700,
          settledAmount: 200,
        ),
        const FinanceLedgerEntry(
          id: 'unassigned-p',
          partyId: ' ',
          direction: FinanceEntryDirection.payable,
          amount: 300,
          settledAmount: 0,
        ),
      ]);

      expect(result.receivableTotal, 500);
      expect(result.payableTotal, 300);
      expect(result.unassignedReceivable, 500);
      expect(result.unassignedPayable, 300);
      expect(result.partyBalances, isEmpty);
    });

    test('reports a neutral balance when a party owes exactly what is due', () {
      final result = calculateFinanceBalances([
        const FinanceLedgerEntry(
          id: 'r1',
          partyId: 'person-a',
          direction: FinanceEntryDirection.receivable,
          amount: 600,
          settledAmount: 100,
        ),
        const FinanceLedgerEntry(
          id: 'p1',
          partyId: 'person-a',
          direction: FinanceEntryDirection.payable,
          amount: 500,
          settledAmount: 0,
        ),
      ]);

      expect(result.partyBalances['person-a']!.netBalance, 0);
      expect(
        result.partyBalances['person-a']!.tone,
        FinanceBalanceTone.neutral,
      );
    });
  });

  group('allocateDebtPayment', () {
    test('reduces debt when payment is below the remaining amount', () {
      final result = allocateDebtPayment(
        remainingDebt: 1000000,
        paymentAmount: 400000,
      );
      expect(result.debtSettledAmount, 400000);
      expect(result.receivableAmount, 0);
    });

    test('fully settles debt when payment equals the remaining amount', () {
      final result = allocateDebtPayment(
        remainingDebt: 1000000,
        paymentAmount: 1000000,
      );
      expect(result.debtSettledAmount, 1000000);
      expect(result.receivableAmount, 0);
    });

    test('turns only the excess payment into a separate receivable', () {
      final result = allocateDebtPayment(
        remainingDebt: 1000000,
        paymentAmount: 1300000,
      );
      expect(result.debtSettledAmount, 1000000);
      expect(result.receivableAmount, 300000);
    });

    test('rejects negative amounts', () {
      expect(
        () => allocateDebtPayment(remainingDebt: -1, paymentAmount: 10),
        throwsArgumentError,
      );
      expect(
        () => allocateDebtPayment(remainingDebt: 10, paymentAmount: -1),
        throwsArgumentError,
      );
    });
  });

  group('allocateReceivableCollection', () {
    test('reduces receivable when received amount is below the balance', () {
      final result = allocateReceivableCollection(
        remainingReceivable: 1000000,
        receivedAmount: 400000,
      );
      expect(result.receivableSettledAmount, 400000);
      expect(result.payableAmount, 0);
    });

    test('fully settles receivable when received amount equals the balance', () {
      final result = allocateReceivableCollection(
        remainingReceivable: 1000000,
        receivedAmount: 1000000,
      );
      expect(result.receivableSettledAmount, 1000000);
      expect(result.payableAmount, 0);
    });

    test('turns excess received amount into a new payable debt', () {
      final result = allocateReceivableCollection(
        remainingReceivable: 1000000,
        receivedAmount: 5000000,
      );
      expect(result.receivableSettledAmount, 1000000);
      expect(result.payableAmount, 4000000);
    });

    test('rejects negative amounts', () {
      expect(
        () => allocateReceivableCollection(
          remainingReceivable: -1,
          receivedAmount: 10,
        ),
        throwsArgumentError,
      );
      expect(
        () => allocateReceivableCollection(
          remainingReceivable: 10,
          receivedAmount: -1,
        ),
        throwsArgumentError,
      );
    });
  });
}
