/// Returns the person's net position: positive means money is owed to the user,
/// negative means the user owes money to the person.
int calculateNetDebtReceivableBalance({
  required int debtRemaining,
  required int receivableRemaining,
}) => receivableRemaining - debtRemaining;
