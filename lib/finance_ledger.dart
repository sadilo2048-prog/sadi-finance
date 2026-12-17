enum FinanceEntryDirection { payable, receivable }

enum FinanceBalanceTone { positive, negative, neutral }

class FinanceLedgerEntry {
  const FinanceLedgerEntry({
    required this.id,
    required this.direction,
    required this.amount,
    required this.settledAmount,
    this.partyId,
    this.isDeleted = false,
    this.isArchived = false,
  })  : assert(amount >= 0),
        assert(settledAmount >= 0);

  final String id;
  final FinanceEntryDirection direction;
  final int amount;
  final int settledAmount;
  final String? partyId;
  final bool isDeleted;
  final bool isArchived;

  int get remainingAmount =>
      (amount - settledAmount).clamp(0, 1 << 62).toInt();

  bool get isActive => !isDeleted && !isArchived && remainingAmount > 0;
}

class FinancePartyBalance {
  const FinancePartyBalance({
    required this.partyId,
    required this.receivableTotal,
    required this.payableTotal,
  });

  final String partyId;
  final int receivableTotal;
  final int payableTotal;

  int get netBalance => receivableTotal - payableTotal;

  FinanceBalanceTone get tone {
    if (netBalance > 0) return FinanceBalanceTone.positive;
    if (netBalance < 0) return FinanceBalanceTone.negative;
    return FinanceBalanceTone.neutral;
  }
}

class FinanceBalanceSummary {
  const FinanceBalanceSummary({
    required this.receivableTotal,
    required this.payableTotal,
    required this.unassignedReceivable,
    required this.unassignedPayable,
    required this.partyBalances,
  });

  final int receivableTotal;
  final int payableTotal;
  final int unassignedReceivable;
  final int unassignedPayable;
  final Map<String, FinancePartyBalance> partyBalances;

  int get netBalance => receivableTotal - payableTotal;

  FinanceBalanceTone get tone {
    if (netBalance > 0) return FinanceBalanceTone.positive;
    if (netBalance < 0) return FinanceBalanceTone.negative;
    return FinanceBalanceTone.neutral;
  }
}

FinanceBalanceSummary calculateFinanceBalances(
  Iterable<FinanceLedgerEntry> entries,
) {
  var receivableTotal = 0;
  var payableTotal = 0;
  var unassignedReceivable = 0;
  var unassignedPayable = 0;
  final partyReceivables = <String, int>{};
  final partyPayables = <String, int>{};

  for (final entry in entries) {
    if (!entry.isActive) continue;
    final remaining = entry.remainingAmount;
    final partyId = entry.partyId?.trim() ?? '';

    if (entry.direction == FinanceEntryDirection.receivable) {
      receivableTotal += remaining;
      if (partyId.isEmpty) {
        unassignedReceivable += remaining;
      } else {
        partyReceivables.update(
          partyId,
          (current) => current + remaining,
          ifAbsent: () => remaining,
        );
      }
    } else {
      payableTotal += remaining;
      if (partyId.isEmpty) {
        unassignedPayable += remaining;
      } else {
        partyPayables.update(
          partyId,
          (current) => current + remaining,
          ifAbsent: () => remaining,
        );
      }
    }
  }

  final partyIds = <String>{
    ...partyReceivables.keys,
    ...partyPayables.keys,
  };
  final partyBalances = <String, FinancePartyBalance>{
    for (final partyId in partyIds)
      partyId: FinancePartyBalance(
        partyId: partyId,
        receivableTotal: partyReceivables[partyId] ?? 0,
        payableTotal: partyPayables[partyId] ?? 0,
      ),
  };

  return FinanceBalanceSummary(
    receivableTotal: receivableTotal,
    payableTotal: payableTotal,
    unassignedReceivable: unassignedReceivable,
    unassignedPayable: unassignedPayable,
    partyBalances: Map.unmodifiable(partyBalances),
  );
}

/// The result of applying a payment to a debt-only record.
/// Any amount above the remaining debt becomes a separate receivable;
/// this helper is intentionally independent from installment allocation.
class DebtPaymentAllocation {
  const DebtPaymentAllocation({
    required this.debtSettledAmount,
    required this.receivableAmount,
  });

  final int debtSettledAmount;
  final int receivableAmount;
}

DebtPaymentAllocation allocateDebtPayment({
  required int remainingDebt,
  required int paymentAmount,
}) {
  if (remainingDebt < 0 || paymentAmount < 0) {
    throw ArgumentError('Debt and payment amounts must not be negative.');
  }

  final settled = paymentAmount < remainingDebt
      ? paymentAmount
      : remainingDebt;
  return DebtPaymentAllocation(
    debtSettledAmount: settled,
    receivableAmount: paymentAmount - settled,
  );
}


/// The result of receiving money against an existing receivable.
/// Any excess becomes a new payable debt, never a negative receivable.
class ReceivableCollectionAllocation {
  const ReceivableCollectionAllocation({
    required this.receivableSettledAmount,
    required this.payableAmount,
  });

  final int receivableSettledAmount;
  final int payableAmount;
}

ReceivableCollectionAllocation allocateReceivableCollection({
  required int remainingReceivable,
  required int receivedAmount,
}) {
  if (remainingReceivable < 0 || receivedAmount < 0) {
    throw ArgumentError('Receivable and received amounts must not be negative.');
  }

  final settled = receivedAmount < remainingReceivable
      ? receivedAmount
      : remainingReceivable;
  return ReceivableCollectionAllocation(
    receivableSettledAmount: settled,
    payableAmount: receivedAmount - settled,
  );
}
