import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/receivables/debt_ledger_case.dart';

void main() {
  final now = DateTime.utc(2026, 12, 17, 10);

  DebtLedgerCase makeCase({
    String id = 'case-ali',
    String partyId = 'party-ali',
    DateTime? archivedAt,
  }) =>
      DebtLedgerCase(
        id: id,
        partyClientId: partyId,
        partyName: 'علی',
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
        archivedAt: archivedAt,
      );

  group('debt case archive lifecycle', () {
    test('archives only when all debt and receivable entries are settled', () {
      final result = archiveDebtCaseIfSettled(
        debtCase: makeCase(),
        entries: const [
          DebtLedgerEntry(
            id: 'debt-1',
            caseId: 'case-ali',
            direction: DebtLedgerDirection.payable,
            amount: 1000,
            settledAmount: 1000,
          ),
          DebtLedgerEntry(
            id: 'receivable-1',
            caseId: 'case-ali',
            direction: DebtLedgerDirection.receivable,
            amount: 300,
            settledAmount: 300,
          ),
        ],
        now: now,
      );

      expect(result.isArchived, isTrue);
      expect(result.archivedAt, now);
    });

    test('does not net opposing unpaid balances to zero and archive', () {
      final result = archiveDebtCaseIfSettled(
        debtCase: makeCase(),
        entries: const [
          DebtLedgerEntry(
            id: 'debt-1',
            caseId: 'case-ali',
            direction: DebtLedgerDirection.payable,
            amount: 1000,
            settledAmount: 0,
          ),
          DebtLedgerEntry(
            id: 'receivable-1',
            caseId: 'case-ali',
            direction: DebtLedgerDirection.receivable,
            amount: 1000,
            settledAmount: 0,
          ),
        ],
        now: now,
      );

      expect(result.isArchived, isFalse);
      expect(result.archivedAt, isNull);
    });

    test('does not archive an empty case', () {
      final original = makeCase();
      final result = archiveDebtCaseIfSettled(
        debtCase: original,
        entries: const [],
        now: now,
      );
      expect(result.isArchived, isFalse);
      expect(result.id, original.id);
    });

    test('reopens the same archived case for the same stable party id', () {
      final archived = makeCase(archivedAt: DateTime.utc(2026, 12, 10));
      final result = resolveDebtCaseForParty(
        partyClientId: 'party-ali',
        partyName: 'علی',
        existingCases: [archived],
        newCaseId: 'should-not-be-used',
        now: now,
      );

      expect(result.created, isFalse);
      expect(result.debtCase.id, 'case-ali');
      expect(result.debtCase.partyClientId, 'party-ali');
      expect(result.debtCase.isArchived, isFalse);
      expect(result.debtCase.createdAt, archived.createdAt);
      expect(result.debtCase.updatedAt, now);
    });

    test('creates a case only when the party has no reusable case', () {
      final result = resolveDebtCaseForParty(
        partyClientId: 'party-new',
        partyName: 'رضا',
        existingCases: [makeCase()],
        newCaseId: 'case-reza',
        now: now,
      );

      expect(result.created, isTrue);
      expect(result.debtCase.id, 'case-reza');
      expect(result.debtCase.partyClientId, 'party-new');
      expect(result.debtCase.isArchived, isFalse);
    });

    test('round-trips case and entry fields through cloud rows', () {
      final originalCase = makeCase(archivedAt: DateTime.utc(2026, 12, 10));
      final restoredCase = DebtLedgerCase.fromCloudRow({
        ...originalCase.toCloudRow(),
        'created_at': originalCase.createdAt.toIso8601String(),
        'updated_at': originalCase.updatedAt.toIso8601String(),
      });
      expect(restoredCase.id, originalCase.id);
      expect(restoredCase.partyClientId, originalCase.partyClientId);
      expect(restoredCase.isArchived, isTrue);

      final originalEntry = DebtLedgerEntry(
        id: 'entry-1',
        caseId: originalCase.id,
        direction: DebtLedgerDirection.payable,
        title: 'قرض',
        amount: 800,
        settledAmount: 300,
        createdAt: now,
        updatedAt: now,
      );
      final restoredEntry = DebtLedgerEntry.fromCloudRow({
        ...originalEntry.toCloudRow(),
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      });
      expect(restoredEntry.id, originalEntry.id);
      expect(restoredEntry.caseId, originalEntry.caseId);
      expect(restoredEntry.direction, DebtLedgerDirection.payable);
      expect(restoredEntry.remainingAmount, 500);
    });

    test('rejects a missing stable party identity', () {
      expect(
        () => resolveDebtCaseForParty(
          partyClientId: ' ',
          partyName: 'علی',
          existingCases: const [],
          newCaseId: 'case-new',
          now: now,
        ),
        throwsArgumentError,
      );
    });
  });
}


