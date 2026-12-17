/// Calculates the net position between open receivables and open debts.
/// Positive means the person owes money to the user; negative means the user owes money.
int calculateNetDebtReceivableBalance({
  required int debtRemaining,
  required int receivableRemaining,
}) => receivableRemaining - debtRemaining;
