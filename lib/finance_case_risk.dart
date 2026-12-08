class ThirdOverdueRisk {
  const ThirdOverdueRisk({
    required this.caseId,
    required this.caseTitle,
    required this.bank,
    required this.overdueCount,
    required this.thirdDueItem,
    required this.thirdDueDate,
    required this.daysUntilThirdDue,
    required this.alreadyAtThreshold,
  });

  final String caseId;
  final String caseTitle;
  final String bank;
  final int overdueCount;
  final Map<String, dynamic>? thirdDueItem;
  final DateTime? thirdDueDate;
  final int daysUntilThirdDue;
  final bool alreadyAtThreshold;
}

int _riskRemaining(Map<String, dynamic> item) {
  final amount = item['amount'];
  final paid = item['paid'];
  if (amount is! num || paid is! num) return 0;
  return (amount - paid).clamp(0, 1 << 60).toInt();
}

DateTime? _riskDate(dynamic value) {
  if (value is DateTime) return value;
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}

/// Finds bank installment cases approaching or already at the third overdue
/// unpaid installment. Two overdue installments plus the next due within
/// [warningDays] days is considered high risk.
List<ThirdOverdueRisk> calculateThirdOverdueRisks({
  required List<Map<String, dynamic>> items,
  required DateTime today,
  int warningDays = 3,
}) {
  final start = DateTime(today.year, today.month, today.day);
  final end = start.add(Duration(days: warningDays));
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final item in items) {
    if (item['type'] != 'قسط' || _riskRemaining(item) <= 0) continue;
    final bank = (item['bank'] ?? 'بدون بانک').toString();
    if (bank == 'بدون بانک') continue;
    final caseId = item['caseId']?.toString() ?? '';
    if (caseId.isEmpty) continue;
    groups.putIfAbsent(caseId, () => <Map<String, dynamic>>[]).add(item);
  }

  final risks = <ThirdOverdueRisk>[];
  for (final entry in groups.entries) {
    final group = entry.value;
    final first = group.first;
    final bank = (first['bank'] ?? 'بدون بانک').toString();
    final title = (first['caseTitle'] ?? first['bankTitle'] ?? first['title'] ?? 'پرونده').toString();
    final overdue = group.where((item) {
      final due = _riskDate(item['due']);
      if (due == null) return false;
      final day = DateTime(due.year, due.month, due.day);
      return day.isBefore(start);
    }).toList()
      ..sort((a, b) => _riskDate(a['due'])!.compareTo(_riskDate(b['due'])!));

    if (overdue.length >= 3) {
      risks.add(ThirdOverdueRisk(
        caseId: entry.key,
        caseTitle: title,
        bank: bank,
        overdueCount: overdue.length,
        thirdDueItem: overdue[2],
        thirdDueDate: _riskDate(overdue[2]['due']),
        daysUntilThirdDue: 0,
        alreadyAtThreshold: true,
      ));
      continue;
    }
    if (overdue.length != 2) continue;

    final upcoming = group.where((item) {
      final due = _riskDate(item['due']);
      if (due == null) return false;
      final day = DateTime(due.year, due.month, due.day);
      return !day.isBefore(start) && !day.isAfter(end);
    }).toList()
      ..sort((a, b) => _riskDate(a['due'])!.compareTo(_riskDate(b['due'])!));
    if (upcoming.isEmpty) continue;

    final due = _riskDate(upcoming.first['due'])!;
    final dueDay = DateTime(due.year, due.month, due.day);
    risks.add(ThirdOverdueRisk(
      caseId: entry.key,
      caseTitle: title,
      bank: bank,
      overdueCount: overdue.length,
      thirdDueItem: upcoming.first,
      thirdDueDate: dueDay,
      daysUntilThirdDue: dueDay.difference(start).inDays,
      alreadyAtThreshold: false,
    ));
  }
  risks.sort((a, b) => a.daysUntilThirdDue.compareTo(b.daysUntilThirdDue));
  return risks;
}
