import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SadiAiScreen extends StatefulWidget {
  const SadiAiScreen({
    super.key,
    required this.items,
    required this.history,
    this.onRequireSignIn,
  });

  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> history;
  final VoidCallback? onRequireSignIn;

  @override
  State<SadiAiScreen> createState() => _SadiAiScreenState();
}

class _SadiAiScreenState extends State<SadiAiScreen> {
  static const _gold = Color(0xFFD6AD55);
  static const _bg = Color(0xFF101010);
  static const _panel = Color(0xFF1B1B1B);
  static const _muted = Color(0xFF9B9B9B);
  static const _historyKey = 'sadi_ai_messages_v1';
  static const _consentKey = 'sadi_ai_financial_data_consent_v2';

  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final List<Map<String, String>> _messages = [];
  bool _busy = false;
  bool _consent = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _restoreLocalState();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _restoreLocalState() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_historyKey);
    final rawMessages = saved == null ? null : jsonDecode(saved);
    if (rawMessages is List) {
      for (final entry in rawMessages.take(40)) {
        if (entry is Map) {
          final role = entry['role'] == 'assistant' ? 'assistant' : 'user';
          final content = entry['content'];
          if (content is String && content.isNotEmpty) {
            _messages.add({'role': role, 'content': content});
          }
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _consent = prefs.getBool(_consentKey) ?? false;
      _loaded = true;
    });
  }

  Future<void> _saveLocalState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_historyKey, jsonEncode(_messages.skip(_messages.length > 40 ? _messages.length - 40 : 0).toList()));
  }

  Future<void> _setConsent(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_consentKey, value);
    if (mounted) setState(() => _consent = value);
  }

  Map<String, dynamic> _buildFinancialSnapshot() {
    final now = DateTime.now();
    var totalAmount = 0;
    var totalPaid = 0;
    var outstanding = 0;
    var overdue = 0;
    var dueInSevenDays = 0;
    var installmentCount = 0;
    var debtCount = 0;
    final records = <Map<String, dynamic>>[];

    for (final item in widget.items) {
      final amount = (item['amount'] as num?)?.round() ?? 0;
      final paid = (item['paid'] as num?)?.round() ?? 0;
      final remaining = (amount - paid).clamp(0, amount).toInt();
      final due = DateTime.tryParse(item['due']?.toString() ?? '');
      final type = item['type'] == 'قسط' ? 'قسط' : 'بدهی';
      totalAmount += amount;
      totalPaid += paid;
      outstanding += remaining;
      if (type == 'قسط') {
        installmentCount++;
      } else {
        debtCount++;
      }
      if (remaining > 0 && due != null) {
        final dueDay = DateTime(due.year, due.month, due.day);
        final today = DateTime(now.year, now.month, now.day);
        if (dueDay.isBefore(today)) overdue++;
        if (!dueDay.isBefore(today) && dueDay.difference(today).inDays <= 7) {
          dueInSevenDays++;
        }
        records.add({
          'type': type,
          'amount': amount,
          'paid': paid,
          'remaining': remaining,
          'due_date': due.toIso8601String().split('T').first,
          'bank': (item['bank'] ?? 'بدون بانک').toString(),
          'category': (item['category'] ?? 'شخصی').toString(),
        });
      }
    }

    records.sort((a, b) => (a['due_date'] as String).compareTo(b['due_date'] as String));
    final payments = widget.history.take(30).map((payment) => {
      'amount': (payment['amount'] as num?)?.round() ?? 0,
      'date': (payment['date'] ?? '').toString(),
    }).toList();

    return {
      'currency': 'تومان',
      'as_of': now.toIso8601String(),
      'current_status': {
        'total_registered_amount': totalAmount,
        'paid_amount_in_item_records': totalPaid,
        'current_outstanding': outstanding,
        'installment_files': installmentCount,
        'debt_files': debtCount,
        'overdue_files': overdue,
        'due_within_7_days': dueInSevenDays,
      },
      'open_records_without_names_or_ids': records.take(50).toList(),
      'recent_payments_without_titles_or_ids': payments,
      'data_note': 'مبلغ پرداخت‌شده در پرونده‌ها و تاریخچه پرداخت، دو منبع مستقل هستند و نباید برای یک شاخص با هم جمع شوند.',
    };
  }

  Future<void> _send({String? prompt, String task = 'chat'}) async {
    final text = (prompt ?? _controller.text).trim();
    if (text.isEmpty || _busy) return;
    if (!_consent) {
      _showMessage('برای ارسال خلاصه مالی به OpenAI، ابتدا تأیید حریم خصوصی را فعال کن.');
      return;
    }
    if (Supabase.instance.client.auth.currentUser == null) {
      _showMessage('برای استفاده از Sadi AI ابتدا با حساب Google وارد شو.');
      widget.onRequireSignIn?.call();
      return;
    }

    _controller.clear();
    setState(() {
      _messages.add({'role': 'user', 'content': text});
      _busy = true;
    });
    await _saveLocalState();
    _scrollToBottom();

    try {
      final requestMessages = _messages
          .skip(_messages.length > 12 ? _messages.length - 12 : 0)
          .map((m) => {'role': m['role'], 'content': m['content']})
          .toList();
      final response = await Supabase.instance.client.functions.invoke(
        'sadi-ai',
        body: {
          'task': task,
          'messages': requestMessages,
          'financial_context': _buildFinancialSnapshot(),
        },
      );
      final data = Map<String, dynamic>.from(response.data as Map);
      final answer = data['answer']?.toString().trim() ?? '';
      if (answer.isEmpty) throw Exception(_friendlyError(data['error']?.toString() ?? ''));
      if (!mounted) return;
      setState(() => _messages.add({'role': 'assistant', 'content': answer}));
      await _saveLocalState();
    } on FunctionException catch (error) {
      _showMessage(_friendlyError(error.toString()));
    } catch (error) {
      _showMessage('ارتباط با دستیار برقرار نشد. اتصال اینترنت و ورود حساب را بررسی کن.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _scrollToBottom();
      }
    }
  }

  String _friendlyError(String code) {
    if (code.contains('openai_key_not_configured')) return 'کلید OpenAI هنوز در تنظیمات امن سرور ثبت نشده است.';
    if (code.contains('ai_rate_limited')) return 'محدودیت موقت درخواست‌های هوش مصنوعی فعال شده؛ کمی بعد دوباره تلاش کن.';
    if (code.contains('ai_timeout')) return 'پاسخ هوش مصنوعی طول کشید. دوباره تلاش کن.';
    if (code.contains('unauthorized') || code.contains('401')) return 'نشست ورود منقضی شده است؛ دوباره وارد حساب Google شو.';
    if (code.contains('503') || code.contains('backend_not_configured')) return 'سرویس Sadi AI هنوز کامل راه‌اندازی نشده است.';
    return 'در حال حاضر پاسخ دریافت نشد. کمی بعد دوباره تلاش کن.';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 5)),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _managePrivacy() async {
    final disable = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _panel,
        title: const Text('تنظیمات حریم خصوصی'),
        content: const Text('با لغو اجازه، ارسال خلاصه مالی به OpenAI متوقف می‌شود. تاریخچه فعلی گفتگو روی گوشی باقی می‌ماند تا در صورت تمایل جداگانه پاکش کنی.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('بازگشت')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: _bg),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('لغو اجازه ارسال'),
          ),
        ],
      ),
    );
    if (disable == true) {
      await _setConsent(false);
      _showMessage('اجازه ارسال اطلاعات مالی لغو شد.');
    }
  }

  Future<void> _clearConversation() async {
    if (_busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _panel,
        title: const Text('پاک‌کردن گفتگو'),
        content: const Text('تمام پیام‌های ذخیره‌شده روی این گوشی پاک شوند؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: _bg),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('پاک شود'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(_messages.clear);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey);
  }

  Widget _quickAction(String label, IconData icon, String task, String prompt) {
    return ActionChip(
      avatar: Icon(icon, size: 16, color: _gold),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      backgroundColor: _panel,
      side: BorderSide(color: _gold.withOpacity(.24)),
      onPressed: _busy ? null : () => _send(task: task, prompt: prompt),
    );
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = Supabase.instance.client.auth.currentUser != null;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFF0D18B), _gold, Color(0xFF80602C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [BoxShadow(color: _gold.withOpacity(.18), blurRadius: 16)],
                ),
                child: const Icon(Icons.auto_awesome, color: _bg, size: 25),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('SADI AI', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: 2)),
                    Text('دستیار هوشمند مالی', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('تحلیل • پیش‌بینی • برنامه‌ریزی', style: TextStyle(color: _muted, fontSize: 10)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'حریم خصوصی',
                onPressed: _managePrivacy,
                icon: const Icon(Icons.privacy_tip_outlined, color: _muted),
              ),
              IconButton(
                tooltip: 'پاک‌کردن گفتگو',
                onPressed: _clearConversation,
                icon: const Icon(Icons.delete_sweep_outlined, color: _muted),
              ),
            ],
          ),
        ),
        if (!_consent)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _gold.withOpacity(.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('حریم خصوصی و اطلاعات مالی', style: TextStyle(color: _gold, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                const Text(
                  'با فعال‌کردن این گزینه، متن سؤال‌ها و پیام‌های گفتگو به‌همراه خلاصه‌ای از مبالغ، سررسیدها، نوع پرونده‌ها، نام بانک و دسته‌بندی برای تحلیل به سرویس OpenAI ارسال می‌شود. نام پرونده‌ها، شناسه رکوردها و مشخصات حساب حذف می‌شوند؛ بااین‌حال اطلاعات مالی و متن پیام‌ها ممکن است حاوی جزئیات شخصی باشند. تاریخچه گفتگو فقط روی همین گوشی ذخیره می‌شود. با لغو اجازه، ارسال‌های بعدی متوقف می‌شوند.',
                  style: TextStyle(color: _muted, fontSize: 11, height: 1.6),
                ),
                CheckboxListTile(
                  value: _consent,
                  onChanged: (v) => _setConsent(v ?? false),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeColor: _gold,
                  title: const Text('ارسال این خلاصه مالی برای تحلیل را می‌پذیرم', style: TextStyle(fontSize: 11)),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
          )
        else ...[
          if (!signedIn)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              child: OutlinedButton.icon(
                onPressed: widget.onRequireSignIn,
                icon: const Icon(Icons.login),
                label: const Text('ورود با Google برای فعال‌سازی هوش مصنوعی'),
              ),
            ),
          SizedBox(
            height: 43,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              children: [
                _quickAction('تحلیل ریسک', Icons.insights, 'analysis', 'وضعیت بدهی‌ها و اقساط من را از نظر ریسک دیرکرد تحلیل و اولویت‌بندی کن.'),
                const SizedBox(width: 7),
                _quickAction('پیش‌بینی پرداخت', Icons.trending_up, 'forecast', 'فشار پرداخت‌های پیش‌رو را برای هفته‌ها و ماه آینده پیش‌بینی کن.'),
                const SizedBox(width: 7),
                _quickAction('برنامه تسویه', Icons.event_available, 'payment_plan', 'با توجه به سررسیدها و مانده‌ها، یک برنامه پیشنهادی برای تسویه بدهی‌ها طراحی کن.'),
                const SizedBox(width: 7),
                _quickAction('گزارش ماهانه', Icons.calendar_month, 'monthly_review', 'یک گزارش مالی ماهانه از پرداخت‌ها و وضعیت فعلی پرونده‌ها تهیه کن.'),
              ],
            ),
          ),
        ],
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator(color: _gold))
              : _messages.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.auto_awesome, size: 48, color: _gold.withOpacity(.8)),
                            const SizedBox(height: 12),
                            const Text('از وضعیت مالی‌ات سؤال کن', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 7),
                            const Text(
                              'Sadi AI می‌تواند اقساط پرریسک را شناسایی کند، فشار پرداخت را پیش‌بینی کند و برای مدیریت بدهی‌ها پیشنهاد بدهد.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: _muted, fontSize: 12, height: 1.7),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                      itemCount: _messages.length + (_busy ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _messages.length) {
                          return const Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _gold)),
                            ),
                          );
                        }
                        final message = _messages[index];
                        final isAssistant = message['role'] == 'assistant';
                        return Align(
                          alignment: isAssistant ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .86),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: isAssistant ? _panel : const Color(0xFF302719),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: isAssistant ? _gold.withOpacity(.16) : _gold.withOpacity(.32)),
                            ),
                            child: SelectableText(
                              message['content'] ?? '',
                              style: const TextStyle(fontSize: 13, height: 1.65),
                            ),
                          ),
                        );
                      },
                    ),
        ),
        if (_consent)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 5, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.newline,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'سؤالت را درباره وضعیت مالی بنویس...',
                        hintStyle: const TextStyle(color: _muted, fontSize: 12),
                        filled: true,
                        fillColor: _panel,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 48,
                    width: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: _bg, padding: EdgeInsets.zero),
                      onPressed: _busy ? null : () => _send(),
                      child: _busy
                          ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: _bg))
                          : const Icon(Icons.arrow_upward_rounded),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
