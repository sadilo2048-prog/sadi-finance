/// Explicit classification shared by the legacy cloud mirror and the
/// independent debt/receivable ledger.
///
/// The legacy finance_items schema has only two item_type values. Receivables
/// are mirrored there as debt for backward compatibility; their true direction
/// is stored separately in debt_case_entries.direction.
bool isDebtLedgerItemType(Object? rawType) {
  final type = rawType?.toString();
  return type == 'بدهی' || type == 'طلب';
}

String legacyFinanceItemType(Object? rawType) {
  switch (rawType?.toString()) {
    case 'قسط':
      return 'قسط';
    case 'بدهی':
    case 'طلب':
      return 'بدهی';
    default:
      throw ArgumentError.value(rawType, 'type', 'نوع پرونده برای همگام‌سازی معتبر نیست.');
  }
}
