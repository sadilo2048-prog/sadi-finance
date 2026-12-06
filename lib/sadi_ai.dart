import 'package:flutter/material.dart';

const _aiGold = Color(0xFFD6AD55);
const _aiBg = Color(0xFF101010);
const _aiPanel = Color(0xFF1B1B1B);
const _aiMuted = Color(0xFF9B9B9B);

int _number(dynamic value) => value is num ? value.round() : int.tryParse(value?.toString() ?? '') ?? 0;
DateTime? _date(dynamic value) => value == null ? null : DateTime.tryParse(value.toString());
int _left(Map<String, dynamic> item) => (_number(item['amount']) - _number(item['paid'])).clamp(0, 1 << 60).toInt();

String _fa(String value) {
  const latin = '0123456789';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  for (var i = 0; i < 10; i++) {
    value = value.replaceAll(latin[i], persian[i]);
  }
  return value;
}

String _money(num value) {
  final raw = value.round().toString();
  final out = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    out.write(raw[i]);
    final remaining = raw.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) out.write('.');
  }
  return _fa(out.toString()) + ' تومان';
}

String _dayLabel(int days) {
  if (days < 0) return _fa((-days).toString()) + ' روز تأخیر';
  if (days == 0) return 'امروز';
  if (days == 1) return 'فردا';
  return _fa(days.toString()) + ' روز دیگر';
}

class _AiMessage {
  final String text;
  final bool fromUser;
  const _AiMessage(this.text, this.fromUser);
}

class _AiInsight {
  final String title;
  final String detail;
  final IconData icon;
  final Color color;
  const _AiInsight(this.title, this.detail, this.icon, this.color);
}

/// Fully offline, deterministic financial assistant. No network or AI API calls.
class SadiAiEngine {
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> history;
  SadiAiEngine({required this.items, required this.history});

  DateTime get today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  List<Map<String, dynamic>> get openItems =>
      items.where((x) => _left(x) > 0).toList();

  int get totalRemaining => openItems.fold(0, (s, x) => s + _left(x));
  int get installmentRemaining => openItems
      .where((x) => x['type'] == 'قسط')
      .fold(0, (s, x) => s + _left(x));
  int get debtRemaining => openItems
      .where((x) => x['type'] != 'قسط')
      .fold(0, (s, x) => s + _left(x));

  List<Map<String, dynamic>> get overdue => openItems.where((x) {
        final due = _date(x['due']);
        return due != null && due.isBefore(today);
      }).toList()
        ..sort((a, b) => _date(a['due'])!.compareTo(_date(b['due'])!));

  List<Map<String, dynamic>> get dueSoon => openItems.where((x) {
        final due = _date(x['due']);
        if (due == null) return false;
        final days = DateTime(due.year, due.month, due.day).difference(today).inDays;
        return days >= 0 && days <= 7;
      }).toList()
        ..sort((a, b) => _date(a['due'])!.compareTo(_date(b['due'])!));

  List<Map<String, dynamic>> get nextThirtyDays => openItems.where((x) {
        final due = _date(x['due']);
        if (due == null) return false;
        final days = DateTime(due.year, due.month, due.day).difference(today).inDays;
        return days >= 0 && days <= 30;
      }).toList()
        ..sort((a, b) => _date(a['due'])!.compareTo(_date(b['due'])!));

  int get nextThirtyDaysAmount =>
      nextThirtyDays.fold(0, (s, x) => s + _left(x));

  List<Map<String, dynamic>> get priorities {
    final rows = List<Map<String, dynamic>>.from(openItems);
    rows.sort((a, b) {
      final ad = _date(a['due']);
      final bd = _date(b['due']);
      if (ad == null && bd == null) return _left(b).compareTo(_left(a));
      if (ad == null) return 1;
      if (bd == null) return -1;
      final dayCompare = ad.compareTo(bd);
      if (dayCompare != 0) return dayCompare;
      return _left(b).compareTo(_left(a));
    });
    return rows;
  }

  int paymentsInMonth(DateTime month) => history.fold(0, (sum, row) {
        final date = _date(row['date']);
        if (date == null || date.year != month.year || date.month != month.month) {
          return sum;
        }
        return sum + _number(row['amount']);
      });

  int get currentMonthPayments => paymentsInMonth(today);
  int get previousMonthPayments =>
      paymentsInMonth(DateTime(today.year, today.month - 1));

  List<_AiInsight> get insights {
    final result = <_AiInsight>[];
    if (overdue.isNotEmpty) {
      result.add(_AiInsight(
        'موارد دارای تأخیر',
        _fa(overdue.length.toString()) + ' پرونده با مانده ' +
            _money(overdue.fold(0, (s, x) => s + _left(x))) +
            ' از سررسید عبور کرده‌اند.',
        Icons.warning_amber_rounded,
        Colors.redAccent,
      ));
    }
    if (dueSoon.isNotEmpty) {
      result.add(_AiInsight(
        'سررسیدهای هفت روز آینده',
        _fa(dueSoon.length.toString()) + ' پرونده به مبلغ ' +
            _money(dueSoon.fold(0, (s, x) => s + _left(x))) +
            ' در هفته پیش رو سررسید می‌شوند.',
        Icons.event_busy_rounded,
        Colors.orangeAccent,
      ));
    }
    if (nextThirtyDays.isNotEmpty) {
      result.add(_AiInsight(
        'فشار پرداخت ۳۰ روز آینده',
        'بر اساس تاریخ‌های ثبت‌شده، مانده پرونده‌های سررسیدشونده در ۳۰ روز آینده ' +
            _money(nextThirtyDaysAmount) + ' است.',
        Icons.trending_up_rounded,
        _aiGold,
      ));
    }
    if (currentMonthPayments < previousMonthPayments) {
      result.add(_AiInsight(
        'مقایسه پرداخت ماهانه',
        'پرداخت ثبت‌شده این ماه تاکنون کمتر از ماه قبل است؛ این مقایسه بر اساس سوابق پرداخت ذخیره‌شده است.',
        Icons.insights_rounded,
        Colors.lightBlueAccent,
      ));
    } else if (currentMonthPayments > previousMonthPayments) {
      result.add(_AiInsight(
        'روند پرداخت ماهانه',
        'مبلغ پرداخت‌های ثبت‌شده این ماه از ماه قبل بیشتر شده است.',
        Icons.insights_rounded,
        Colors.greenAccent,
      ));
    }
    if (result.isEmpty) {
      result.add(const _AiInsight(
        'وضعیت آرام',
        'در داده‌های فعلی سررسید عقب‌افتاده یا نزدیک شناسایی نشد. ثبت تاریخ سررسید دقیق، تحلیل را بهتر می‌کند.',
        Icons.check_circle_outline,
        Colors.greenAccent,
      ));
    }
    return result;
  }

  String answer(String rawQuestion) {
    final q = rawQuestion.trim().replaceAll('ي', 'ی').replaceAll('ك', 'ک');
    if (q.isEmpty) return 'سؤالت را بنویس تا بر اساس اطلاعات همین برنامه بررسی کنم.';
    if (q.contains('تأخیر') || q.contains('عقب افتاده') || q.contains('معوق')) {
      if (overdue.isEmpty) return 'در اطلاعات فعلی مورد دارای تأخیر پیدا نکردم.';
      return 'تعداد موارد دارای تأخیر: ' + _fa(overdue.length.toString()) +
          '\nمانده مجموع: ' + _money(overdue.fold(0, (s, x) => s + _left(x))) +
          '\nاولویت اول: ' + _title(priorities.first);
    }
    if (q.contains('۳۰ روز') || q.contains('30 روز') || q.contains('ماه آینده') || q.contains('فشار پرداخت')) {
      return 'برآورد مانده پرونده‌هایی که در ۳۰ روز آینده سررسید می‌شوند: ' +
          _money(nextThirtyDaysAmount) + '\nتعداد پرونده‌ها: ' +
          _fa(nextThirtyDays.length.toString()) +
          '\nاین برآورد از مانده و تاریخ سررسید ثبت‌شده محاسبه شده و بودجه واقعی یا درآمد شما را فرض نمی‌کند.';
    }
    if (q.contains('اولویت') || q.contains('اول پرداخت') || q.contains('کدام را')) {
      if (priorities.isEmpty) return 'پرونده باز و دارای مانده‌ای ثبت نشده است.';
      final top = priorities.take(3).map((x) {
        final due = _date(x['due']);
        final days = due == null ? 99999 : due.difference(today).inDays;
        return '• ' + _title(x) + ' — ' + _money(_left(x)) +
            (due == null ? ' — بدون تاریخ سررسید' : ' — ' + _dayLabel(days));
      }).join('\n');
      return 'اولویت‌بندی پیشنهادی بر اساس نزدیک‌ترین سررسید و سپس مبلغ مانده:\n' + top +
          '\nاین فهرست پیشنهاد محاسباتی است؛ جریمه دیرکرد یا نرخ سود ثبت‌نشده در نظر گرفته نشده است.';
    }
    if (q.contains('قسط')) {
      return 'مانده اقساط: ' + _money(installmentRemaining) +
          '\nتعداد پرونده‌های قسط باز: ' +
          _fa(openItems.where((x) => x['type'] == 'قسط').length.toString()) +
          '\nسررسیدهای نزدیک: ' + _fa(dueSoon.where((x) => x['type'] == 'قسط').length.toString());
    }
    if (q.contains('پرداخت') || q.contains('خرج') || q.contains('هزینه')) {
      return 'پرداخت ثبت‌شده این ماه: ' + _money(currentMonthPayments) +
          '\nپرداخت ماه قبل: ' + _money(previousMonthPayments) +
          '\nتعداد کل تراکنش‌های ثبت‌شده: ' + _fa(history.length.toString());
    }
    if (q.contains('بانک')) {
      final totals = <String, int>{};
      for (final item in openItems) {
        final bank = (item['bank'] ?? 'بدون بانک').toString();
        totals[bank] = (totals[bank] ?? 0) + _left(item);
      }
      if (totals.isEmpty) return 'مانده بازی برای تفکیک بانکی وجود ندارد.';
      final sorted = totals.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return 'بیشترین مانده‌ها بر اساس بانک:\n' +
          sorted.take(5).map((e) => '• ' + e.key + ': ' + _money(e.value)).join('\n');
    }
    if (q.contains('کل') || q.contains('مانده') || q.contains('بدهی')) {
      return 'مانده کل پرونده‌های باز: ' + _money(totalRemaining) +
          '\nمانده اقساط: ' + _money(installmentRemaining) +
          '\nمانده بدهی‌های عادی: ' + _money(debtRemaining) +
          '\nاین ارقام وضعیت فعلی پرونده‌ها هستند، نه مانده تاریخی در گذشته.';
    }
    return 'می‌توانم درباره مانده کل، اقساط، بدهی‌ها، پرداخت‌های ماهانه، بانک‌ها، موارد دارای تأخیر، سررسیدهای نزدیک و اولویت پرداخت پاسخ بدهم. از پیشنهادهای آماده پایین صفحه هم استفاده کن.';
  }

  String _title(Map<String, dynamic> item) =>
      (item['title'] ?? 'پرونده بدون عنوان').toString();
}

class SadiAiScreen extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> history;
  const SadiAiScreen({super.key, required this.items, required this.history});

  @override
  State<SadiAiScreen> createState() => _SadiAiScreenState();
}

class _SadiAiScreenState extends State<SadiAiScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final List<_AiMessage> _messages = [
    const _AiMessage(
      'سلام! من دستیار مالی آفلاین Sadi AI هستم. اطلاعات مالی فقط روی همین گوشی تحلیل می‌شود. می‌توانی درباره بدهی‌ها، اقساط، سررسیدها و پرداخت‌ها سؤال کنی.',
      false,
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  SadiAiEngine get _engine =>
      SadiAiEngine(items: widget.items, history: widget.history);

  void _ask([String? suggestion]) {
    final question = (suggestion ?? _controller.text).trim();
    if (question.isEmpty) return;
    final answer = _engine.answer(question);
    setState(() {
      _messages.add(_AiMessage(question, true));
      _messages.add(_AiMessage(answer, false));
      _controller.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    final insights = engine.insights;
    return Scaffold(
      backgroundColor: _aiBg,
      appBar: AppBar(
        backgroundColor: _aiPanel,
        title: const Row(children: [
          Icon(Icons.auto_awesome, color: _aiGold),
          SizedBox(width: 9),
          Text('Sadi AI', style: TextStyle(color: _aiGold, fontWeight: FontWeight.bold)),
        ]),
        actions: [
          IconButton(
            tooltip: 'اطلاعات و حریم خصوصی',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                backgroundColor: _aiPanel,
                title: const Text('دستیار رایگان و آفلاین'),
                content: const Text(
                  'این نسخه از موتور تحلیل داخلی و قواعد مالی استفاده می‌کند. هیچ درخواست OpenAI یا API پولی ارسال نمی‌شود. پاسخ‌ها بر اساس داده‌های ثبت‌شده‌اند و جایگزین مشاور مالی نیستند.',
                  style: TextStyle(height: 1.7),
                ),
                actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('متوجه شدم'))],
              ),
            ),
            icon: const Icon(Icons.shield_outlined, color: _aiMuted),
          ),
        ],
      ),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _aiGold.withOpacity(.28)),
              gradient: const LinearGradient(
                colors: [Color(0xFF302719), Color(0xFF191714)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('تحلیل هوشمند مالی', style: TextStyle(color: _aiGold, fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text('موتور داخلی • بدون اینترنت • بدون هزینه API', style: TextStyle(color: _aiMuted, fontSize: 11)),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: _metric('مانده کل', _money(engine.totalRemaining))),
                const SizedBox(width: 8),
                Expanded(child: _metric('سررسید ۳۰ روز', _money(engine.nextThirtyDaysAmount))),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _metric('دارای تأخیر', _fa(engine.overdue.length.toString()) + ' مورد')),
                const SizedBox(width: 8),
                Expanded(child: _metric('پرداخت این ماه', _money(engine.currentMonthPayments))),
              ]),
            ]),
          ),
          const SizedBox(height: 18),
          const Text('هشدارها و بینش‌های مالی', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 9),
          ...insights.map((insight) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: _aiPanel, borderRadius: BorderRadius.circular(14)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(insight.icon, color: insight.color, size: 23),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(insight.title, style: TextStyle(color: insight.color, fontWeight: FontWeight.bold, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(insight.detail, style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.7)),
                  ])),
                ]),
              )),
          const SizedBox(height: 10),
          const Text('اولویت پیشنهادی پرداخت', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (engine.priorities.isEmpty)
            _empty('پرونده بازی برای اولویت‌بندی وجود ندارد.')
          else
            ...engine.priorities.take(4).map((item) {
              final due = _date(item['due']);
              final days = due == null ? 99999 : DateTime(due.year, due.month, due.day).difference(engine.today).inDays;
              final color = days < 0 ? Colors.redAccent : days <= 7 ? Colors.orangeAccent : _aiGold;
              return Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(color: _aiPanel, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Icon(days < 0 ? Icons.error_outline : Icons.schedule, color: color),
                  const SizedBox(width: 9),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text((item['title'] ?? 'پرونده').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text(due == null ? 'بدون تاریخ سررسید' : _dayLabel(days), style: TextStyle(color: color, fontSize: 10)),
                  ])),
                  Text(_money(_left(item)), style: const TextStyle(color: _aiGold, fontSize: 11)),
                ]),
              );
            }),
          const SizedBox(height: 16),
          const Text('گزارش پرداخت ماهانه', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _monthlyReport(engine),
          const SizedBox(height: 18),
          Row(children: [
            const Expanded(child: Text('گفت‌وگو با Sadi AI', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
            TextButton(
              onPressed: () => setState(() => _messages
                ..clear()
                ..add(const _AiMessage('گفت‌وگو پاک شد. اطلاعات مالی برنامه تغییری نکرد.', false))),
              child: const Text('پاک‌کردن گفت‌وگو', style: TextStyle(color: _aiMuted, fontSize: 10)),
            ),
          ]),
          Wrap(spacing: 7, runSpacing: 7, children: [
            'مانده کل بدهی من چقدر است؟',
            'کدام پرداخت را اول انجام بدهم؟',
            'در ۳۰ روز آینده چقدر سررسید دارم؟',
            'کدام موارد تأخیر دارند؟',
            'پرداخت‌های این ماه چقدر بوده؟',
            'وضعیت اقساط من چیست؟',
            'مانده هر بانک چقدر است؟',
          ].map((q) => ActionChip(
                label: Text(q, style: const TextStyle(fontSize: 10)),
                backgroundColor: _aiPanel,
                side: BorderSide(color: _aiGold.withOpacity(.25)),
                onPressed: () => _ask(q),
              )).toList()),
          const SizedBox(height: 10),
          ..._messages.map((m) => Align(
                alignment: m.fromUser ? Alignment.centerLeft : Alignment.centerRight,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 330),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: m.fromUser ? const Color(0xFF302719) : _aiPanel,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: m.fromUser ? _aiGold.withOpacity(.25) : Colors.white10),
                  ),
                  child: Text(m.text, style: const TextStyle(fontSize: 12, height: 1.8)),
                ),
              )),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _ask(),
                decoration: InputDecoration(
                  hintText: 'سؤال مالی خود را بنویس…',
                  filled: true,
                  fillColor: _aiPanel,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: _aiGold, foregroundColor: _aiBg),
              onPressed: () => _ask(),
              icon: const Icon(Icons.send_rounded),
            ),
          ]),
          const SizedBox(height: 12),
          const Text(
            'نکته: پیش‌بینی فشار پرداخت از مبلغ مانده و تاریخ سررسید پرونده‌های ثبت‌شده محاسبه می‌شود؛ درآمد، جریمه، سود و هزینه‌های ثبت‌نشده در آن لحاظ نمی‌شوند.',
            style: TextStyle(color: _aiMuted, fontSize: 10, height: 1.7),
          ),
        ],
      ),
    );
  }

  Widget _metric(String title, String value) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: _aiMuted, fontSize: 10)),
          const SizedBox(height: 5),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _aiGold, fontSize: 11, fontWeight: FontWeight.bold)),
        ]),
      );

  Widget _empty(String text) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: _aiPanel, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: const TextStyle(color: _aiMuted, fontSize: 11)),
      );

  Widget _monthlyReport(SadiAiEngine engine) {
    final now = DateTime.now();
    final months = List.generate(6, (i) => DateTime(now.year, now.month - 5 + i));
    final totals = months.map(engine.paymentsInMonth).toList();
    final maxValue = totals.fold<int>(1, (a, b) => a > b ? a : b);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _aiPanel, borderRadius: BorderRadius.circular(14)),
      child: Column(children: List.generate(months.length, (i) {
        final month = months[i];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            SizedBox(width: 58, child: Text(_fa(month.month.toString().padLeft(2, '0') + '/' + month.year.toString()), style: const TextStyle(color: _aiMuted, fontSize: 9))),
            Expanded(child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: totals[i] / maxValue, minHeight: 9, backgroundColor: Colors.white10, color: _aiGold),
            )),
            const SizedBox(width: 8),
            SizedBox(width: 88, child: Text(_money(totals[i]), textAlign: TextAlign.end, style: const TextStyle(color: _aiGold, fontSize: 9))),
          ]),
        );
      })),
    );
  }
}
