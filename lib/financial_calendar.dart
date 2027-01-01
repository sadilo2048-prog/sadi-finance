import 'package:flutter/material.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'sadi_finance_theme.dart';

const Color _calendarGold = Color(0xFFD6AD55);
const Color _calendarBg = Color(0xFF101010);
const Color _calendarPanel = Color(0xFF1B1B1B);
const Color _calendarMuted = Color(0xFF9B9B9B);

String _calendarFa(String value) {
  const latin = '0123456789';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(latin[i], persian[i]);
  }
  return value;
}

String _calendarCash(num value) {
  final raw = value.round().toString();
  final grouped = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    grouped.write(raw[i]);
    final remaining = raw.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) grouped.write('.');
  }
  return _calendarFa(grouped.toString()) + ' تومان';
}

DateTime _calendarDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime? _calendarParseDate(Object? value) {
  if (value is DateTime) return value.toLocal();
  if (value == null) return null;
  return DateTime.tryParse(value.toString())?.toLocal();
}

class FinancialCalendarEvent {
  const FinancialCalendarEvent({
    required this.kind,
    required this.date,
    required this.title,
    required this.amount,
    required this.remaining,
    required this.status,
    required this.flow,
    required this.bank,
    required this.caseId,
    required this.caseTitle,
    required this.item,
  });

  final String kind;
  final DateTime date;
  final String title;
  final int amount;
  final int remaining;
  final String status;
  final String flow;
  final String bank;
  final String caseId;
  final String caseTitle;
  final Map<String, dynamic> item;
}

bool _calendarIsReceivable(Map<String, dynamic> item) =>
    item['direction'] == 'receivable' || item['kind'] == 'طلب' || item['type'] == 'طلب';

String financialCalendarDueStatus({
  required DateTime dueDate,
  required num amount,
  required num paid,
  required DateTime today,
}) {
  if (amount <= 0 || paid >= amount) return 'paid';
  if (_calendarDay(dueDate).isBefore(_calendarDay(today))) return 'overdue';
  return 'open';
}

List<FinancialCalendarEvent> buildFinancialCalendarEvents({
  required List<Map<String, dynamic>> items,
  required List<Map<String, dynamic>> history,
  DateTime? now,
}) {
  final today = _calendarDay(now ?? DateTime.now());
  final activeItems = <String, Map<String, dynamic>>{};
  final events = <FinancialCalendarEvent>[];

  for (final item in items) {
    final id = (item['id'] ?? '').toString();
    if (id.isEmpty) continue;
    activeItems[id] = item;

    final dueDate = _calendarParseDate(item['due']);
    if (dueDate == null) continue;
    final amount = item['amount'] is num ? (item['amount'] as num) : 0;
    final paid = item['paid'] is num ? (item['paid'] as num) : 0;
    final remaining = (amount - paid).round().clamp(0, 1 << 60).toInt();
    final status = financialCalendarDueStatus(
      dueDate: dueDate,
      amount: amount,
      paid: paid,
      today: today,
    );
    final title = (item['title'] ?? 'پرونده مالی').toString();
    events.add(FinancialCalendarEvent(
      kind: 'due',
      date: dueDate,
      title: title,
      amount: amount.round(),
      remaining: remaining,
      status: status,
      flow: _calendarIsReceivable(item) ? 'receivable' : 'payable',
      bank: (item['bank'] ?? 'بدون بانک').toString(),
      caseId: (item['caseId'] ?? '').toString(),
      caseTitle: (item['caseTitle'] ?? item['bankTitle'] ?? title).toString(),
      item: item,
    ));
  }

  for (final entry in history) {
    if (entry['reversed_at'] != null) continue;
    if (entry['event_type'] == 'receivableCreated') continue;
    final amount = entry['amount'] is num ? (entry['amount'] as num).round() : 0;
    if (amount <= 0) continue;
    final itemId = (entry['id'] ?? entry['item_id'] ?? entry['source_entry_id'] ?? '').toString();
    final item = activeItems[itemId];
    if (item == null) continue;
    final date = _calendarParseDate(entry['date']);
    if (date == null) continue;
    final title = (entry['title'] ?? item['title'] ?? 'پرداخت').toString();
    events.add(FinancialCalendarEvent(
      kind: 'payment',
      date: date,
      title: title,
      amount: amount,
      remaining: 0,
      status: 'paid',
      flow: entry['direction'] == 'receivable' || _calendarIsReceivable(item) || entry['event_type'] == 'collection' ? 'receivable' : 'payable',
      bank: (item['bank'] ?? 'بدون بانک').toString(),
      caseId: (item['caseId'] ?? '').toString(),
      caseTitle: (item['caseTitle'] ?? item['bankTitle'] ?? item['title'] ?? title).toString(),
      item: item,
    ));
  }

  events.sort((a, b) {
    final dateOrder = a.date.compareTo(b.date);
    if (dateOrder != 0) return dateOrder;
    if (a.kind == b.kind) return a.title.compareTo(b.title);
    return a.kind == 'due' ? -1 : 1;
  });
  return events;
}

class FinancialCalendarPage extends StatefulWidget {
  const FinancialCalendarPage({
    super.key,
    required this.items,
    required this.history,
    required this.onOpenItem,
  });

  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> history;
  final ValueChanged<Map<String, dynamic>> onOpenItem;

  @override
  State<FinancialCalendarPage> createState() => _FinancialCalendarPageState();
}

class _FinancialCalendarPageState extends State<FinancialCalendarPage> {
  static const _monthNames = [
    'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
    'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
  ];
  static const _weekDays = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج'];

  late Jalali _visibleMonth;
  late DateTime _selectedDate;
  String _bankFilter = '*';
  String _caseFilter = '*';
  String _statusFilter = 'all';
  late List<FinancialCalendarEvent> _events;

  @override
  void initState() {
    super.initState();
    _selectedDate = _calendarDay(DateTime.now());
    final today = Jalali.fromDateTime(_selectedDate);
    _visibleMonth = Jalali(today.year, today.month, 1);
    _events = buildFinancialCalendarEvents(items: widget.items, history: widget.history);
  }

  @override
  void didUpdateWidget(covariant FinancialCalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items) || !identical(oldWidget.history, widget.history)) {
      _events = buildFinancialCalendarEvents(items: widget.items, history: widget.history);
    }
  }

  List<FinancialCalendarEvent> get _allEvents => _events;

  List<FinancialCalendarEvent> get _monthEvents => _allEvents.where((event) {
    final date = Jalali.fromDateTime(event.date);
    return date.year == _visibleMonth.year && date.month == _visibleMonth.month;
  }).where((event) {
    if (_bankFilter != '*' && event.bank != _bankFilter) return false;
    if (_caseFilter != '*' && event.caseId != _caseFilter) return false;
    if (_statusFilter == 'open' && !(event.kind == 'due' && event.status == 'open')) return false;
    if (_statusFilter == 'overdue' && !(event.kind == 'due' && event.status == 'overdue')) return false;
    if (_statusFilter == 'paid' && event.status != 'paid') return false;
    return true;
  }).toList();

  List<String> get _banks => _allEvents.map((e) => e.bank).toSet().toList()..sort();

  List<String> get _cases {
    final byId = <String, String>{};
    for (final event in _allEvents) {
      final key = event.caseId.isEmpty ? event.caseTitle : event.caseId;
      byId.putIfAbsent(key, () => event.caseTitle);
    }
    return byId.keys.toList()..sort((a, b) => byId[a]!.compareTo(byId[b]!));
  }

  String _caseLabel(String id) {
    for (final event in _allEvents) {
      final key = event.caseId.isEmpty ? event.caseTitle : event.caseId;
      if (key == id) return event.caseTitle;
    }
    return id;
  }

  void _changeMonth(int delta) {
    setState(() {
      _visibleMonth = _visibleMonth.addMonths(delta);
      final start = _visibleMonth.toDateTime();
      final next = _visibleMonth.addMonths(1).toDateTime();
      final length = next.difference(start).inDays;
      final selectedJalali = Jalali.fromDateTime(_selectedDate);
      final day = selectedJalali.day.clamp(1, length).toInt();
      _selectedDate = Jalali(_visibleMonth.year, _visibleMonth.month, day).toDateTime();
    });
  }

  Color _statusColor(FinancialCalendarEvent event) {
    if (event.status == 'overdue') return const Color(0xFFFF7777);
    if (event.status == 'paid') return const Color(0xFF91D5A5);
    return _calendarGold;
  }

  String _statusLabel(FinancialCalendarEvent event) {
    if (event.kind == 'payment') return event.flow == 'receivable' ? 'دریافت ثبت‌شده' : 'پرداخت ثبت‌شده';
    if (event.status == 'paid') return 'تسویه‌شده';
    if (event.status == 'overdue') return 'عقب‌افتاده';
    return event.flow == 'receivable' ? 'در انتظار دریافت' : 'در انتظار پرداخت';
  }

  Widget _glassCard(Widget child, {EdgeInsets padding = const EdgeInsets.all(13)}) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xD9332B1D), Color(0xD91B1D22), Color(0xE5101216)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _calendarGold.withOpacity(.25)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.28), blurRadius: 18, offset: const Offset(0, 7)),
          BoxShadow(color: _calendarGold.withOpacity(.045), blurRadius: 14),
        ],
      ),
      child: child,
    );
  }

  Widget _summaryCard(String title, String value, IconData icon, Color color) {
    return Expanded(child: _glassCard(Row(children: [
      Icon(icon, color: color, size: 22),
      const SizedBox(width: 8),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: _calendarMuted, fontSize: 9)),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(value, maxLines: 1, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w900)),
        ),
      ])),
    ])));
  }

  Widget _buildFilters() {
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          _statusChip('همه', 'all'),
          _statusChip('باز', 'open'),
          _statusChip('عقب‌افتاده', 'overdue'),
          _statusChip('پرداخت‌شده', 'paid'),
        ]),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _filterDropdown(
          value: _bankFilter,
          hint: 'همه بانک‌ها',
          options: _banks.map((value) => DropdownMenuItem(value: value, child: Text(value, overflow: TextOverflow.ellipsis))).toList(),
          onChanged: (value) => setState(() => _bankFilter = value ?? '*'),
        )),
        const SizedBox(width: 8),
        Expanded(child: _filterDropdown(
          value: _caseFilter,
          hint: 'همه پرونده‌ها',
          options: _cases.map((value) => DropdownMenuItem(value: value, child: Text(_caseLabel(value), overflow: TextOverflow.ellipsis))).toList(),
          onChanged: (value) => setState(() => _caseFilter = value ?? '*'),
        )),
      ]),
    ]);
  }

  Widget _filterDropdown({
    required String value,
    required String hint,
    required List<DropdownMenuItem<String>> options,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      value: value == '*' || !options.any((option) => option.value == value) ? null : value,
      isExpanded: true,
      decoration: InputDecoration(
        filled: true,
        fillColor: _calendarPanel,
        labelText: hint,
        labelStyle: const TextStyle(color: _calendarMuted, fontSize: 10),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _calendarGold.withOpacity(.2))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _calendarGold)),
      ),
      dropdownColor: _calendarPanel,
      style: const TextStyle(color: Colors.white, fontSize: 10),
      items: [DropdownMenuItem<String>(value: '*', child: Text(hint, style: const TextStyle(color: _calendarMuted))), ...options],
      onChanged: onChanged,
    );
  }

  Widget _statusChip(String label, String value) {
    final selected = _statusFilter == value;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(label, style: TextStyle(fontSize: 10, color: selected ? Colors.black : Colors.white70)),
        selected: selected,
        selectedColor: _calendarGold,
        backgroundColor: _calendarPanel,
        side: BorderSide(color: selected ? _calendarGold : Colors.white24),
        onSelected: (_) => setState(() => _statusFilter = value),
      ),
    );
  }

  Widget _buildMonthGrid(List<FinancialCalendarEvent> monthEvents) {
    final firstDate = _visibleMonth.toDateTime();
    final nextMonth = _visibleMonth.addMonths(1).toDateTime();
    final monthLength = nextMonth.difference(firstDate).inDays;
    final leadingDays = (firstDate.weekday + 1) % 7;
    final cellCount = leadingDays + monthLength;
    final today = _calendarDay(DateTime.now());
    final eventsByDay = <DateTime, List<FinancialCalendarEvent>>{};
    for (final event in monthEvents) {
      eventsByDay.putIfAbsent(_calendarDay(event.date), () => <FinancialCalendarEvent>[]).add(event);
    }

    return _glassCard(Column(children: [
      Row(children: _weekDays.map((day) => Expanded(child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Text(day, style: const TextStyle(color: _calendarMuted, fontSize: 10, fontWeight: FontWeight.bold)),
        ),
      ))).toList()),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: cellCount,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          childAspectRatio: .95,
        ),
        itemBuilder: (context, index) {
          if (index < leadingDays) return const SizedBox.shrink();
          final day = index - leadingDays + 1;
          final date = Jalali(_visibleMonth.year, _visibleMonth.month, day).toDateTime();
          final selected = _calendarDay(date) == _calendarDay(_selectedDate);
          final isToday = _calendarDay(date) == today;
          final dayEvents = eventsByDay[_calendarDay(date)] ?? const <FinancialCalendarEvent>[];
          final hasOverdue = dayEvents.any((event) => event.status == 'overdue');
          final hasPaid = dayEvents.any((event) => event.status == 'paid');
          final hasOpen = dayEvents.any((event) => event.status == 'open');
          return Padding(
            padding: const EdgeInsets.all(2),
            child: Material(
              color: selected ? _calendarGold : (isToday ? _calendarGold.withOpacity(.13) : Colors.transparent),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () => setState(() => _selectedDate = _calendarDay(date)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(_calendarFa(day.toString()), style: TextStyle(
                    color: selected ? Colors.black : isToday ? _calendarGold : Colors.white,
                    fontWeight: selected || isToday ? FontWeight.w900 : FontWeight.w500,
                    fontSize: 11,
                  )),
                  const SizedBox(height: 3),
                  if (dayEvents.isNotEmpty)
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (hasOverdue) _marker(const Color(0xFFFF7777)),
                      if (hasOpen) _marker(_calendarGold),
                      if (hasPaid && !hasOverdue && !hasOpen) _marker(const Color(0xFF91D5A5)),
                    ]),
                ]),
              ),
            ),
          );
        },
      ),
    ]));
  }

  Widget _marker(Color color) => Container(
    width: 4, height: 4, margin: const EdgeInsets.symmetric(horizontal: 1),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  Widget _eventTile(FinancialCalendarEvent event) {
    final color = _statusColor(event);
    final isPayment = event.kind == 'payment';
    final isReceivable = event.flow == 'receivable';
    final amount = isPayment ? event.amount : event.remaining;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => widget.onOpenItem(event.item),
          child: _glassCard(Row(children: [
            Container(
              width: 39, height: 39,
              decoration: BoxDecoration(color: color.withOpacity(.13), borderRadius: BorderRadius.circular(12)),
              child: Icon(isPayment ? (isReceivable ? Icons.savings_rounded : Icons.payments_rounded) : Icons.event_note_rounded, color: color, size: 21),
            ),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(event.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(event.caseTitle + ' • ' + event.bank, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _calendarMuted, fontSize: 8)),
              const SizedBox(height: 4),
              Text(_statusLabel(event), style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w800)),
            ])),
            const SizedBox(width: 6),
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(_calendarCash(amount), style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900)))),
          ]), padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final firstDate = _visibleMonth.toDateTime();
    final nextMonth = _visibleMonth.addMonths(1).toDateTime();
    final monthLength = nextMonth.difference(firstDate).inDays;
    final selectedJalali = Jalali.fromDateTime(_selectedDate);
    final monthEvents = _monthEvents;
    final selectedDayEvents = monthEvents.where((event) => _calendarDay(event.date) == _calendarDay(_selectedDate)).toList();
    final monthPayable = monthEvents.where((event) => event.kind == 'due' && event.flow == 'payable' && event.status != 'paid').fold<int>(0, (sum, event) => sum + event.remaining);
    final monthReceivable = monthEvents.where((event) => event.kind == 'due' && event.flow == 'receivable' && event.status != 'paid').fold<int>(0, (sum, event) => sum + event.remaining);
    final monthPayments = monthEvents.where((event) => event.kind == 'payment' && event.flow == 'payable').fold<int>(0, (sum, event) => sum + event.amount);
    final monthCollections = monthEvents.where((event) => event.kind == 'payment' && event.flow == 'receivable').fold<int>(0, (sum, event) => sum + event.amount);
    final monthCount = monthEvents.length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _calendarBg,
        appBar: AppBar(
          backgroundColor: _calendarPanel,
          elevation: 0,
          title: const Text('تقویم مالی شمسی', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded, color: _calendarGold), onPressed: () => Navigator.of(context).pop()),
        ),
        body: SafeArea(child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
          children: [
            Row(children: [
              const Icon(Icons.calendar_month_rounded, color: _calendarGold, size: 23),
              const SizedBox(width: 8),
              Expanded(child: Text(_monthNames[_visibleMonth.month - 1] + ' ' + _calendarFa(_visibleMonth.year.toString()), style: const TextStyle(color: _calendarGold, fontSize: 16, fontWeight: FontWeight.w900))),
              IconButton(tooltip: 'ماه قبل', onPressed: () => _changeMonth(-1), icon: const Icon(Icons.chevron_right_rounded, color: _calendarGold)),
              IconButton(tooltip: 'ماه بعد', onPressed: () => _changeMonth(1), icon: const Icon(Icons.chevron_left_rounded, color: _calendarGold)),
              TextButton(onPressed: () => setState(() {
                _selectedDate = _calendarDay(DateTime.now());
                final today = Jalali.fromDateTime(_selectedDate);
                _visibleMonth = Jalali(today.year, today.month, 1);
              }), child: const Text('امروز', style: TextStyle(color: _calendarGold, fontSize: 10))),
            ]),
            Column(children: [
              Row(children: [
                _summaryCard('پرداختنی این ماه', _calendarCash(monthPayable), Icons.outbox_rounded, _calendarGold),
                const SizedBox(width: 8),
                _summaryCard('دریافتنی این ماه', _calendarCash(monthReceivable), Icons.move_to_inbox_rounded, const Color(0xFF91D5A5)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                _summaryCard('پرداخت ثبت‌شده', _calendarCash(monthPayments), Icons.payments_outlined, _calendarGold),
                const SizedBox(width: 8),
                _summaryCard('دریافت ثبت‌شده', _calendarCash(monthCollections), Icons.savings_outlined, const Color(0xFF91D5A5)),
              ]),
            ]),
            const SizedBox(height: 8),
            _glassCard(Row(children: [
              const Icon(Icons.event_available_outlined, color: _calendarGold, size: 18),
              const SizedBox(width: 7),
              Expanded(child: Text(_calendarFa(monthCount.toString()) + ' رویداد مالی در این ماه', style: const TextStyle(color: Colors.white70, fontSize: 10))),
            ]), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
            const SizedBox(height: 12),
            _buildFilters(),
            const SizedBox(height: 12),
            _buildMonthGrid(monthEvents),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Text('رویدادهای ' + _calendarFa(selectedJalali.day.toString()) + ' ' + _monthNames[selectedJalali.month - 1], style: const TextStyle(color: _calendarGold, fontSize: 13, fontWeight: FontWeight.w900))),
              Text(_calendarFa(selectedDayEvents.length.toString()) + ' مورد', style: const TextStyle(color: _calendarMuted, fontSize: 9)),
            ]),
            const SizedBox(height: 9),
            if (selectedDayEvents.isEmpty)
              _glassCard(const Row(children: [
                Icon(Icons.event_busy_rounded, color: _calendarMuted, size: 20),
                SizedBox(width: 9),
                Expanded(child: Text('برای این روز رویداد مالی ثبت نشده است.', style: TextStyle(color: _calendarMuted, fontSize: 10))),
              ]))
            else
              ...selectedDayEvents.map(_eventTile),
            const SizedBox(height: 8),
            Text('نمایش ' + _calendarFa(monthLength.toString()) + ' روز ماه • تاریخ‌ها بر اساس تقویم شمسی', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 8)),
          ],
        )),
      ),
    );
  }
}
