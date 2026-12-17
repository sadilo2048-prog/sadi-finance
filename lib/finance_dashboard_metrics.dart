class FinanceDashboardMetrics {
  const FinanceDashboardMetrics({
    required this.remainingBalance,
    required this.paidTotal,
    required this.currentMonthInstallmentRemaining,
    required this.currentMonthInstallmentCount,
    required this.nearestDueItem,
    required this.nearestDueDate,
    required this.nearestDueIsOverdue,
    required this.largestCommitmentItem,
    required this.largestCommitmentRemaining,
  });

  final int remainingBalance;
  final int paidTotal;
  final int currentMonthInstallmentRemaining;
  final int currentMonthInstallmentCount;
  final Map<String, dynamic>? nearestDueItem;
  final DateTime? nearestDueDate;
  final bool nearestDueIsOverdue;
  final Map<String, dynamic>? largestCommitmentItem;
  final int largestCommitmentRemaining;

  static int _number(dynamic value) {
    if (value is num) return value.round();
    var raw = value?.toString().trim() ?? '';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      raw = raw.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
    }
    raw = raw.replaceAll(RegExp(r'[.,٬،\\s\\u00A0\\u202F]'), '');
    return int.tryParse(raw) ?? 0;
  }

  static DateTime? _date(dynamic value) {
    if (value is DateTime) return value;
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  static bool _isReceivable(Map<String, dynamic> item) =>
      item['direction'] == 'receivable' ||
      item['kind'] == 'طلب' ||
      item['type'] == 'طلب';

  static int _remaining(Map<String, dynamic> item) {
    if (_isReceivable(item)) return 0;
    return (_number(item['amount']) - _number(item['paid']))
        .clamp(0, 1 << 60)
        .toInt();
  }

  static List<Map<String, dynamic>> upcomingOpenItems({
    required List<Map<String, dynamic>> items,
    required DateTime today,
    int days = 3,
  }) {
    final start = DateTime(today.year, today.month, today.day);
    final end = start.add(Duration(days: days));
    final result = items.where((item) {
      if (_remaining(item) <= 0) return false;
      final due = _date(item['due']);
      if (due == null) return false;
      final day = DateTime(due.year, due.month, due.day);
      return !day.isBefore(start) && !day.isAfter(end);
    }).toList();
    result.sort((a, b) => _date(a['due'])!.compareTo(_date(b['due'])!));
    return result;
  }

  factory FinanceDashboardMetrics.calculate({
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> paymentHistory,
    required DateTime monthStart,
    required DateTime nextMonthStart,
    required DateTime today,
  }) {
    final activeIds = items
        .map((item) => item['id']?.toString())
        .whereType<String>()
        .toSet();
    final openItems = items.where((item) => _remaining(item) > 0).toList();
    final remainingBalance = openItems.fold<int>(0, (sum, item) => sum + _remaining(item));
    final paidTotal = paymentHistory.fold<int>(0, (sum, payment) {
      final id = payment['id']?.toString();
      final isReceivableEvent = payment['direction'] == 'receivable' ||
          payment['event_type'] == 'collection' ||
          payment['event_type'] == 'receivableCreated';
      return id != null && activeIds.contains(id) && !isReceivableEvent
          ? sum + _number(payment['amount'])
          : sum;
    });

    final monthStartDate = DateTime(monthStart.year, monthStart.month, monthStart.day);
    final nextMonthDate = DateTime(nextMonthStart.year, nextMonthStart.month, nextMonthStart.day);
    final monthInstallments = openItems.where((item) {
      if (item['type'] != 'قسط') return false;
      final due = _date(item['due']);
      if (due == null) return false;
      final day = DateTime(due.year, due.month, due.day);
      return !day.isBefore(monthStartDate) && day.isBefore(nextMonthDate);
    }).toList();

    final normalizedToday = DateTime(today.year, today.month, today.day);
    final datedOpenItems = openItems
        .map((item) => (item: item, due: _date(item['due'])))
        .where((entry) {
          if (entry.due == null) return false;
          final day = DateTime(entry.due!.year, entry.due!.month, entry.due!.day);
          return !day.isBefore(normalizedToday);
        })
        .toList()
      ..sort((a, b) {
        final dateCompare = a.due!.compareTo(b.due!);
        if (dateCompare != 0) return dateCompare;
        return _remaining(b.item).compareTo(_remaining(a.item));
      });

    final largest = openItems.isEmpty
        ? null
        : (List<Map<String, dynamic>>.from(openItems)
            ..sort((a, b) {
              final amountCompare = _remaining(b).compareTo(_remaining(a));
              if (amountCompare != 0) return amountCompare;
              final ad = _date(a['due']);
              final bd = _date(b['due']);
              if (ad == null && bd == null) return 0;
              if (ad == null) return 1;
              if (bd == null) return -1;
              return ad.compareTo(bd);
            }))
            .first;

    final nearestEntry = datedOpenItems.isEmpty ? null : datedOpenItems.first;
    final nearestDay = nearestEntry?.due == null
        ? null
        : DateTime(nearestEntry!.due!.year, nearestEntry.due!.month, nearestEntry.due!.day);

    return FinanceDashboardMetrics(
      remainingBalance: remainingBalance,
      paidTotal: paidTotal,
      currentMonthInstallmentRemaining: monthInstallments.fold<int>(0, (sum, item) => sum + _remaining(item)),
      currentMonthInstallmentCount: monthInstallments.length,
      nearestDueItem: nearestEntry?.item,
      nearestDueDate: nearestDay,
      nearestDueIsOverdue: nearestDay != null && nearestDay.isBefore(normalizedToday),
      largestCommitmentItem: largest,
      largestCommitmentRemaining: largest == null ? 0 : _remaining(largest),
    );
  }
}
