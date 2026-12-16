enum DebtLedgerDirection { payable, receivable }

DateTime? _optionalUtcDate(Object? value) {
  if (value == null || value.toString().isEmpty) return null;
  return DateTime.parse(value.toString()).toUtc();
}

class DebtLedgerEntry {
  const DebtLedgerEntry({
    required this.id,
    required this.caseId,
    required this.direction,
    required this.amount,
    required this.settledAmount,
    this.title = '',
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  })  : assert(amount > 0),
        assert(settledAmount >= 0),
        assert(settledAmount <= amount);

  final String id;
  final String caseId;
  final DebtLedgerDirection direction;
  final String title;
  final int amount;
  final int settledAmount;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;
  int get remainingAmount => amount - settledAmount;
  bool get isOpen => !isDeleted && remainingAmount > 0;

  Map<String, dynamic> toCloudRow() => <String, dynamic>{
        'client_id': id,
        'case_client_id': caseId,
        'direction': direction.name,
        'title': title,
        'amount': amount,
        'settled_amount': settledAmount,
        if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
        if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
        'deleted_at': deletedAt?.toUtc().toIso8601String(),
      };

  static DebtLedgerEntry fromCloudRow(Map<String, dynamic> row) {
    final rawDirection = row['direction']?.toString() ?? '';
    final direction = DebtLedgerDirection.values.firstWhere(
      (value) => value.name == rawDirection,
      orElse: () => throw FormatException('Unknown debt direction: $rawDirection'),
    );
    return DebtLedgerEntry(
      id: row['client_id'].toString(),
      caseId: row['case_client_id'].toString(),
      direction: direction,
      title: (row['title'] ?? '').toString(),
      amount: (row['amount'] as num).round(),
      settledAmount: (row['settled_amount'] as num?)?.round() ?? 0,
      createdAt: _optionalUtcDate(row['created_at']),
      updatedAt: _optionalUtcDate(row['updated_at']),
      deletedAt: _optionalUtcDate(row['deleted_at']),
    );
  }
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

  Map<String, dynamic> toCloudRow() => <String, dynamic>{
        'client_id': id,
        'party_client_id': partyClientId,
        'party_name': partyName,
        'status': isArchived ? 'archived' : 'active',
        'archived_at': archivedAt?.toUtc().toIso8601String(),
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'deleted_at': deletedAt?.toUtc().toIso8601String(),
      };

  static DebtLedgerCase fromCloudRow(Map<String, dynamic> row) {
    final createdAt = _optionalUtcDate(row['created_at']);
    final updatedAt = _optionalUtcDate(row['updated_at']);
    if (createdAt == null || updatedAt == null) {
      throw const FormatException('A debt case must include created_at and updated_at.');
    }
    return DebtLedgerCase(
      id: row['client_id'].toString(),
      partyClientId: row['party_client_id'].toString(),
      partyName: row['party_name'].toString(),
      createdAt: createdAt,
      updatedAt: updatedAt,
      archivedAt: _optionalUtcDate(row['archived_at']),
      deletedAt: _optionalUtcDate(row['deleted_at']),
    );
  }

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
