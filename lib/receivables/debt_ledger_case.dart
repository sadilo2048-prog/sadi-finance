enum DebtLedgerDirection { payable, receivable }

class DebtLedgerEntry {
  const DebtLedgerEntry({
    required this.id,
    required this.caseId,
    required this.direction,
    required this.amount,
    required this.settledAmount,
    this.isDeleted = false,
  })  : assert(amount > 0),
        assert(settledAmount >= 0),
        assert(settledAmount <= amount);

  final String id;
  final String caseId;
  final DebtLedgerDirection direction;
  final int amount;
  final int settledAmount;
  final bool isDeleted;

  int get remainingAmount => amount - settledAmount;
  bool get isOpen => !isDeleted && remainingAmount > 0;
}

class DebtLedgerCase {
  const DebtLedgerCase({
    required this.id,
    required this.partyClientId,
    required this.partyName,
    required this.createdAt,
    required this.updatedAt,
    this.archivedAt,
    this.deletedAt,
  });

  final String id;
  final String partyClientId;
  final String partyName;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? archivedAt;
  final DateTime? deletedAt;

  bool get isArchived => archivedAt != null;
  bool get isDeleted => deletedAt != null;

  DebtLedgerCase copyWith({
    String? partyName,
    DateTime? updatedAt,
    DateTime? archivedAt,
    bool clearArchivedAt = false,
  }) {
    return DebtLedgerCase(
      id: id,
      partyClientId: partyClientId,
      partyName: partyName ?? this.partyName,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      archivedAt: clearArchivedAt ? null : (archivedAt ?? this.archivedAt),
      deletedAt: deletedAt,
    );
  }
}

class DebtLedgerCaseResolution {
  const DebtLedgerCaseResolution({
    required this.debtCase,
    required this.created,
  });

  final DebtLedgerCase debtCase;
  final bool created;
}

/// Resolves by the stable party identity. An archived case is reopened rather
/// than creating a second history for the same person.
DebtLedgerCaseResolution resolveDebtCaseForParty({
  required String partyClientId,
  required String partyName,
  required Iterable<DebtLedgerCase> existingCases,
  required String newCaseId,
  required DateTime now,
}) {
  final stablePartyId = partyClientId.trim();
  if (stablePartyId.isEmpty) {
    throw ArgumentError('شناسه پایدار طرف حساب الزامی است.');
  }

  for (final existing in existingCases) {
    if (existing.partyClientId != stablePartyId || existing.isDeleted) {
      continue;
    }
    final reopened = existing.copyWith(
      partyName: partyName,
      updatedAt: now.toUtc(),
      clearArchivedAt: true,
    );
    return DebtLedgerCaseResolution(debtCase: reopened, created: false);
  }

  final createdCase = DebtLedgerCase(
    id: newCaseId,
    partyClientId: stablePartyId,
    partyName: partyName,
    createdAt: now.toUtc(),
    updatedAt: now.toUtc(),
  );
  return DebtLedgerCaseResolution(debtCase: createdCase, created: true);
}

/// Archives only when every non-deleted entry is fully settled.
/// Opposing unpaid balances are never netted automatically.
DebtLedgerCase archiveDebtCaseIfSettled({
  required DebtLedgerCase debtCase,
  required Iterable<DebtLedgerEntry> entries,
  required DateTime now,
}) {
  final caseEntries = entries
      .where((entry) => entry.caseId == debtCase.id && !entry.isDeleted)
      .toList(growable: false);
  if (caseEntries.isEmpty ||
      caseEntries.any((entry) => entry.remainingAmount > 0)) {
    return debtCase;
  }
  if (debtCase.isArchived) return debtCase;
  return debtCase.copyWith(
    archivedAt: now.toUtc(),
    updatedAt: now.toUtc(),
  );
}
