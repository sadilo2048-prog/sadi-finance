import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamsi_date/shamsi_date.dart';

const _ncGold = Color(0xFFE7C77F);
const _ncBg = Color(0xFF0B0D10);
const _ncPanel = Color(0xFF171A20);
const _ncMuted = Color(0xFF9A9DA5);

class NotificationCenterPage extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>>? onOpenItem;
  final VoidCallback? onSettings;
  final bool remindersEnabled;
  final int reminderHour;
  final int reminderMinute;

  const NotificationCenterPage({
    super.key,
    required this.items,
    this.onOpenItem,
    this.onSettings,
    this.remindersEnabled = true,
    this.reminderHour = 9,
    this.reminderMinute = 0,
  });

  @override
  State<NotificationCenterPage> createState() => _NotificationCenterPageState();
}

class _NotificationCenterPageState extends State<NotificationCenterPage> {
  Set<String> _readIds = {};
  Set<String> _hiddenIds = {};
  int _view = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _readIds = (prefs.getStringList('sf_notification_read_ids') ?? <String>[]).toSet();
      _hiddenIds = (prefs.getStringList('sf_notification_hidden_ids') ?? <String>[]).toSet();
      _loading = false;
    });
  }

  DateTime _dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

  String _eventId(Map<String, dynamic> item, DateTime due) {
    final itemId = (item['id'] ?? item['caseId'] ?? item['title'] ?? 'item').toString();
    final date = '${due.year}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}';
    return 'due_${itemId}_$date';
  }

  List<_FinanceNotice> get _allNotices {
    final today = _dateOnly(DateTime.now());
    final notices = <_FinanceNotice>[];
    for (final item in widget.items) {
      final amount = item['amount'] is num ? (item['amount'] as num).toDouble() : double.tryParse(item['amount']?.toString() ?? '') ?? 0;
      final paid = item['paid'] is num ? (item['paid'] as num).toDouble() : double.tryParse(item['paid']?.toString() ?? '') ?? 0;
      final remaining = amount - paid;
      if (remaining <= 0 || item['due'] == null) continue;
      final parsed = DateTime.tryParse(item['due'].toString());
      if (parsed == null) continue;
      final due = _dateOnly(parsed);
      final days = due.difference(today).inDays;
      if (days > 30) continue;
      final id = _eventId(item, due);
      final type = (item['type'] ?? '').toString();
      final title = (item['title'] ?? item['caseTitle'] ?? 'پرونده مالی').toString();
      notices.add(_FinanceNotice(
        id: id,
        item: item,
        title: title,
        remaining: remaining,
        due: due,
        days: days,
        kind: type == 'قسط' ? 'قسط' : 'بدهی / طلب',
      ));
    }
    notices.sort((a, b) => a.days.compareTo(b.days));
    return notices;
  }

  List<_FinanceNotice> get _visibleNotices {
    return _allNotices.where((notice) {
      final hidden = _hiddenIds.contains(notice.id);
      final read = _readIds.contains(notice.id);
      if (_view == 1) return !hidden && !read;
      if (_view == 2) return hidden;
      return !hidden;
    }).toList();
  }

  int get _unreadCount => _allNotices.where((n) => !_readIds.contains(n.id) && !_hiddenIds.contains(n.id)).length;

  String _fa(String value) {
    const latin = '0123456789';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < latin.length; i++) {
      value = value.replaceAll(latin[i], persian[i]);
    }
    return value;
  }

  String _dateLabel(DateTime date) {
    final j = Jalali.fromDateTime(date);
    return _fa('${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}');
  }

  String _amountLabel(double value) {
    final raw = value.round().abs().toString();
    final grouped = raw.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    return _fa(grouped);
  }

  String _relativeLabel(int days) {
    if (days < 0) return '${_fa((-days).toString())} روز تأخیر';
    if (days == 0) return 'سررسید امروز';
    if (days == 1) return 'سررسید فردا';
    return '${_fa(days.toString())} روز تا سررسید';
  }

  Color _noticeColor(int days) {
    if (days < 0) return const Color(0xFFFF8585);
    if (days <= 1) return const Color(0xFFFFD477);
    return const Color(0xFF8EC7E8);
  }

  IconData _noticeIcon(int days) {
    if (days < 0) return Icons.warning_amber_rounded;
    if (days == 0) return Icons.event_busy_rounded;
    if (days == 1) return Icons.notifications_active_rounded;
    return Icons.event_available_rounded;
  }

  Future<void> _saveIds() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('sf_notification_read_ids', _readIds.toList());
    await prefs.setStringList('sf_notification_hidden_ids', _hiddenIds.toList());
  }

  Future<void> _markRead(_FinanceNotice notice) async {
    setState(() => _readIds.add(notice.id));
    await _saveIds();
  }

  Future<void> _hide(_FinanceNotice notice) async {
    setState(() => _hiddenIds.add(notice.id));
    await _saveIds();
  }

  Future<void> _restore(_FinanceNotice notice) async {
    setState(() => _hiddenIds.remove(notice.id));
    await _saveIds();
  }

  Future<void> _markAllRead() async {
    setState(() {
      _readIds.addAll(_allNotices.where((n) => !_hiddenIds.contains(n.id)).map((n) => n.id));
    });
    await _saveIds();
  }

  Widget _glass({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: _ncPanel.withOpacity(.88),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: _ncGold.withOpacity(.20)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(.22), blurRadius: 16, offset: const Offset(0, 7))],
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final notices = _visibleNotices;
    final overdue = _allNotices.where((n) => n.days < 0 && !_hiddenIds.contains(n.id)).length;
    final urgent = _allNotices.where((n) => n.days >= 0 && n.days <= 1 && !_hiddenIds.contains(n.id)).length;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _ncBg,
        appBar: AppBar(
          backgroundColor: _ncPanel,
          elevation: 0,
          title: const Text('مرکز اعلان‌ها', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded, color: _ncGold), onPressed: () => Navigator.of(context).pop()),
          actions: [
            if (widget.onSettings != null)
              IconButton(tooltip: 'تنظیمات یادآوری', onPressed: widget.onSettings, icon: const Icon(Icons.tune_rounded, color: _ncGold)),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _ncGold))
              : ListView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(15, 15, 15, 28),
                  children: [
                    _glass(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const Icon(Icons.notifications_active_rounded, color: _ncGold, size: 22),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('نمای کلی پیگیری‌ها', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                          Text('${_fa(_unreadCount.toString())} خوانده‌نشده', style: const TextStyle(color: _ncGold, fontSize: 9, fontWeight: FontWeight.w800)),
                        ]),
                        const SizedBox(height: 13),
                        Row(children: [
                          _summary('عقب‌افتاده', overdue, const Color(0xFFFF8585)),
                          const SizedBox(width: 8),
                          _summary('امروز و فردا', urgent, const Color(0xFFFFD477)),
                          const SizedBox(width: 8),
                          _summary('کل موارد', _allNotices.where((n) => !_hiddenIds.contains(n.id)).length, const Color(0xFF8EC7E8)),
                        ]),
                        const SizedBox(height: 12),
                        Row(children: [
                          Icon(widget.remindersEnabled ? Icons.notifications_active_outlined : Icons.notifications_off_outlined, color: widget.remindersEnabled ? const Color(0xFF9ED7B0) : _ncMuted, size: 15),
                          const SizedBox(width: 6),
                          Expanded(child: Text(
                            widget.remindersEnabled
                                ? 'یادآوری دستگاه فعال است • ساعت ${_fa(widget.reminderHour.toString().padLeft(2, '0'))}:${_fa(widget.reminderMinute.toString().padLeft(2, '0'))}'
                                : 'یادآوری دستگاه خاموش است',
                            style: const TextStyle(color: _ncMuted, fontSize: 9),
                          )),
                        ]),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      const Expanded(child: Text('فهرست اعلان‌ها', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900))),
                      if (_view != 2 && _unreadCount > 0)
                        TextButton.icon(
                          onPressed: _markAllRead,
                          icon: const Icon(Icons.done_all_rounded, size: 15),
                          label: const Text('خواندن همه', style: TextStyle(fontSize: 10)),
                          style: TextButton.styleFrom(foregroundColor: _ncGold),
                        ),
                    ]),
                    const SizedBox(height: 5),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('همه'), icon: Icon(Icons.notifications_none_rounded)),
                        ButtonSegment(value: 1, label: Text('خوانده‌نشده'), icon: Icon(Icons.mark_email_unread_outlined)),
                        ButtonSegment(value: 2, label: Text('پنهان‌شده'), icon: Icon(Icons.archive_outlined)),
                      ],
                      selected: {_view},
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        foregroundColor: _ncMuted,
                        selectedForegroundColor: _ncGold,
                        selectedBackgroundColor: _ncGold.withOpacity(.13),
                        side: BorderSide(color: _ncGold.withOpacity(.18)),
                        textStyle: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700),
                      ),
                      onSelectionChanged: (value) => setState(() => _view = value.first),
                    ),
                    const SizedBox(height: 13),
                    if (notices.isEmpty)
                      _glass(
                        child: Column(children: [
                          Icon(_view == 2 ? Icons.inventory_2_outlined : Icons.verified_rounded, color: const Color(0xFF9ED7B0), size: 30),
                          const SizedBox(height: 9),
                          Text(
                            _view == 2 ? 'اعلان پنهان‌شده‌ای وجود ندارد' : _view == 1 ? 'اعلان خوانده‌نشده‌ای نداری' : 'در حال حاضر سررسید فوری یا نزدیک ثبت نشده است',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.7),
                          ),
                          const SizedBox(height: 4),
                          const Text('با ثبت یا به‌روزرسانی سررسیدها، این فهرست به‌روز می‌شود.', textAlign: TextAlign.center, style: TextStyle(color: _ncMuted, fontSize: 9)),
                        ]),
                      )
                    else
                      ...notices.map(_noticeCard),
                    const SizedBox(height: 12),
                    const Text('این فهرست از اطلاعات مالی ذخیره‌شده در برنامه ساخته می‌شود. خواندن یا پنهان‌کردن اعلان‌ها هیچ پرونده یا سابقه پرداختی را حذف نمی‌کند.', style: TextStyle(color: _ncMuted, fontSize: 9, height: 1.7)),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _summary(String label, int value, Color color) {
    return Expanded(child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
      decoration: BoxDecoration(color: color.withOpacity(.08), borderRadius: BorderRadius.circular(13), border: Border.all(color: color.withOpacity(.20))),
      child: Column(children: [
        Text(_fa(value.toString()), style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 3),
        Text(label, style: const TextStyle(color: _ncMuted, fontSize: 8), textAlign: TextAlign.center),
      ]),
    ));
  }

  Widget _noticeCard(_FinanceNotice notice) {
    final color = _noticeColor(notice.days);
    final read = _readIds.contains(notice.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: _glass(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 38, height: 38, decoration: BoxDecoration(color: color.withOpacity(.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withOpacity(.25))), child: Icon(_noticeIcon(notice.days), color: color, size: 20)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(notice.days < 0 ? 'سررسید عقب‌افتاده' : notice.days == 0 ? 'سررسید امروز' : 'سررسید نزدیک', style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900))),
                if (!read) Container(width: 6, height: 6, decoration: const BoxDecoration(color: _ncGold, shape: BoxShape.circle)),
                if (read) const Text('خوانده‌شده', style: TextStyle(color: _ncMuted, fontSize: 8)),
              ]),
              const SizedBox(height: 4),
              Text(notice.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('${notice.kind} • ${_dateLabel(notice.due)} • ${_relativeLabel(notice.days)}', style: const TextStyle(color: _ncMuted, fontSize: 9)),
            ])),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            const Text('مانده باز', style: TextStyle(color: _ncMuted, fontSize: 9)),
            const SizedBox(width: 6),
            Text(_amountLabel(notice.remaining), style: const TextStyle(color: _ncGold, fontSize: 11, fontWeight: FontWeight.w900)),
            const Spacer(),
            if (widget.onOpenItem != null)
              TextButton(onPressed: () => widget.onOpenItem!(notice.item), child: const Text('جزئیات', style: TextStyle(fontSize: 9))),
            IconButton(
              tooltip: read ? 'علامت‌گذاری به‌عنوان خوانده‌نشده' : 'علامت‌گذاری به‌عنوان خوانده‌شده',
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                setState(() {
                  if (read) { _readIds.remove(notice.id); } else { _readIds.add(notice.id); }
                });
                await _saveIds();
              },
              icon: Icon(read ? Icons.mark_email_unread_outlined : Icons.done_rounded, color: _ncGold, size: 18),
            ),
            IconButton(
              tooltip: _view == 2 ? 'بازگرداندن به فهرست' : 'پنهان‌کردن اعلان',
              visualDensity: VisualDensity.compact,
              onPressed: () => _view == 2 ? _restore(notice) : _hide(notice),
              icon: Icon(_view == 2 ? Icons.unarchive_outlined : Icons.archive_outlined, color: _ncMuted, size: 18),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _FinanceNotice {
  final String id;
  final Map<String, dynamic> item;
  final String title;
  final double remaining;
  final DateTime due;
  final int days;
  final String kind;

  const _FinanceNotice({
    required this.id,
    required this.item,
    required this.title,
    required this.remaining,
    required this.due,
    required this.days,
    required this.kind,
  });
}
