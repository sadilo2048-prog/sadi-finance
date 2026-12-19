bool isSimpleDebtTransaction(Map<String, dynamic> payment) {
  if (payment['reversed_at'] != null) return false;
  if (payment['created_entry_id'] != null) return false;
  if (payment['event_type'] == 'overpayment') return false;

  final amount = (payment['amount'] as num?)?.round() ?? 0;
  final applied =
      (payment['current_applied_amount'] as num?)?.round() ?? amount;
  final unallocated =
      (payment['unallocated_amount'] as num?)?.round() ?? 0;
  final allocations = payment['allocations'];
  if (amount <= 0 || applied != amount || unallocated != 0) return false;
  if (allocations is List && allocations.isNotEmpty) return false;
  return true;
}

bool editSimpleDebtTransaction({
  required Map<String, dynamic> item,
  required Map<String, dynamic> payment,
  required int newAmount,
  required DateTime newDate,
}) {
  if (!isSimpleDebtTransaction(payment) || newAmount <= 0) return false;

  final itemAmount = (item['amount'] as num?)?.round() ?? 0;
  final currentPaid = (item['paid'] as num?)?.round() ?? 0;
  final oldApplied =
      (payment['current_applied_amount'] as num?)?.round() ??
      (payment['amount'] as num).round();
  final maximumAllowed = itemAmount - currentPaid + oldApplied;

  if (newAmount > maximumAllowed) return false;

  item['paid'] = currentPaid - oldApplied + newAmount;
  payment['amount'] = newAmount;
  payment['current_applied_amount'] = newAmount;
  payment['date'] = newDate.toIso8601String();
  return true;
}

bool reverseSimpleDebtTransaction({
  required Map<String, dynamic> item,
  required Map<String, dynamic> payment,
  required DateTime reversedAt,
}) {
  if (!isSimpleDebtTransaction(payment)) return false;

  final currentPaid = (item['paid'] as num?)?.round() ?? 0;
  final applied =
      (payment['current_applied_amount'] as num?)?.round() ??
      (payment['amount'] as num).round();
  if (currentPaid < applied) return false;

  item['paid'] = currentPaid - applied;
  payment['reversed_at'] = reversedAt.toIso8601String();
  return true;
}
