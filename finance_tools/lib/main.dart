import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'admin_console.dart';

const _repo = 'sadilo2048-prog/sadi-finance';
const _branch = 'work/finance-tools-2026-12-28';
const _gold = Color(0xFFD4AF37);
const _bg = Color(0xFF090A0D);
const _card = Color(0xFF17191F);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SadiFinanceToolsApp());
}

class SadiFinanceToolsApp extends StatelessWidget {
  const SadiFinanceToolsApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Sadi Finance Tools',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: _bg,
          colorScheme: const ColorScheme.dark(
            primary: _gold,
            secondary: _gold,
            surface: _card,
          ),
          useMaterial3: true,
          fontFamily: 'Roboto',
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFF20232B),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: Colors.white.withOpacity(.07)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: _gold),
            ),
          ),
        ),
        home: const ToolsHomePage(),
      );
}

class ToolsHomePage extends StatefulWidget {
  const ToolsHomePage({super.key});

  @override
  State<ToolsHomePage> createState() => _ToolsHomePageState();
}

class _ToolsHomePageState extends State<ToolsHomePage> {
  int _tab = 0;
  final _secure = const FlutterSecureStorage();
  bool _hasToken = false;
  bool _busy = false;
  double _progress = 0;
  String _stage = 'آماده';
  String? _lastResult;
  List<Map<String, dynamic>> _feedback = [];

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('feedback_queue_v1');
      String? token;
      try {
        token = await _secure.read(key: 'github_fine_grained_token');
      } catch (_) {
        // Secure storage may be unavailable in widget tests or restricted devices.
      }
      if (!mounted) return;
      setState(() {
        _hasToken = token != null && token.isNotEmpty;
        if (raw != null) {
          _feedback = (jsonDecode(raw) as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      });
    } catch (_) {
      // Keep the dashboard usable if local storage is unavailable.
    }
  }

  Future<void> _saveFeedback(Map<String, dynamic> item) async {
    _feedback.insert(0, item);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('feedback_queue_v1', jsonEncode(_feedback));
    if (mounted) setState(() {});
  }

  Future<void> _saveToken(String token) async {
    await _secure.write(key: 'github_fine_grained_token', value: token.trim());
    if (!mounted) return;
    setState(() => _hasToken = token.trim().isNotEmpty);
  }

  Future<void> _sendFeedback(Map<String, dynamic> item) async {
    if (_busy) return;
    final token = await _secure.read(key: 'github_fine_grained_token');
    if (token == null || token.trim().isEmpty) {
      _message('ابتدا توکن ارسال بازخورد را در تنظیمات ذخیره کن.', warning: true);
      setState(() => _tab = 2);
      return;
    }

    setState(() {
      _busy = true;
      _progress = .08;
      _stage = 'آماده‌سازی بازخورد';
      _lastResult = null;
    });

    try {
      // Only user-authored feedback metadata is uploaded; never attach SMS, OTPs,
      // screenshots, local files, credentials, or application database contents.
      final safeBody = [
        '# ${item['title']}',
        '',
        '**نوع درخواست:** ${item['category']}',
        '**صفحه/بخش:** ${item['screen']}',
        '**محل دقیق:** ${item['location']}',
        '**زمان ثبت:** ${item['createdAt']}',
        '**نسخه ابزار:** 0.3.0',
        '',
        '## شرح بازخورد',
        item['description'],
        '',
        '## حریم خصوصی',
        'این فایل فقط شامل متن بازخورد و مشخصات غیرحساس واردشده توسط کاربر است. پیامک خام، رمز یک‌بارمصرف، تصویر صفحه، فایل محلی، توکن و اطلاعات حساب ارسال نشده‌اند.',
        '',
        '## گردش کار',
        'این فایل برای بررسی توسط دستیار ذخیره شده است. برنامه هیچ Issue ایجاد نمی‌کند و هیچ کدی را تغییر نمی‌دهد.'
      ].join('\n');

      setState(() {
        _progress = .3;
        _stage = 'ارسال فایل به پوشه بازخوردها';
      });

      final path = 'feedback/inbox/${item['id']}.md';
      final response = await http.put(
        Uri.parse('https://api.github.com/repos/$_repo/contents/$path'),
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Sadi-Finance-Tools/0.3.0',
          'Authorization': 'Bearer $token',
          'X-GitHub-Api-Version': '2022-11-28',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'message': 'feedback: ${item['title']}',
          'content': base64Encode(utf8.encode(safeBody)),
          'branch': _branch,
        }),
      ).timeout(const Duration(seconds: 25));

      setState(() {
        _progress = .82;
        _stage = 'تأیید ذخیره فایل';
      });

      if (response.statusCode == 201 || response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final content = data['content'] as Map<String, dynamic>?;
        final url = content?['html_url'] as String? ??
            'https://github.com/$_repo/blob/$_branch/$path';
        item['status'] = 'sent';
        item['githubUrl'] = url;
        item.remove('githubNumber');
        await _persistQueue();
        setState(() {
          _progress = 1;
          _stage = 'بازخورد در پوشه مخزن ذخیره شد';
          _lastResult = url;
        });
        _message('بازخورد در پوشه feedback/inbox ذخیره شد.');
      } else {
        final status = response.statusCode;
        final body = response.body.toLowerCase();
        final message = status == 401
            ? 'توکن GitHub نامعتبر یا منقضی است (401).'
            : status == 403 && (body.contains('rate limit') || response.headers['x-ratelimit-remaining'] == '0')
                ? 'محدودیت درخواست GitHub فعال است؛ کمی بعد دوباره تلاش کن.'
                : status == 403
                    ? 'مجوز Contents: Read and write برای این مخزن لازم است (403).'
                    : status == 404
                        ? 'مخزن یا شاخه مقصد پیدا نشد (404).'
                        : status == 409
                            ? 'تداخل در ذخیره فایل رخ داد؛ دوباره تلاش کن (409).'
                            : 'ذخیره بازخورد ناموفق بود (HTTP $status).';
        setState(() {
          _stage = 'ارسال ناموفق';
          _lastResult = message;
        });
        _message('$message بازخورد در گوشی باقی ماند.', warning: true);
      }
    } catch (_) {
      const message = 'ارتباط با GitHub برقرار نشد. بازخورد در گوشی باقی ماند؛ اینترنت را بررسی و دوباره تلاش کن.';
      setState(() {
        _stage = 'خطا در ارتباط';
        _lastResult = message;
      });
      _message(message, warning: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openQuickFeedback() async {
    if (_busy) return;
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    const pageNames = ['خانه', 'مدیریت', 'بازخورد', 'تنظیمات'];
    final currentPage = pageNames[_tab];

    final item = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('گزارش سریع تست'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('صفحه فعلی: $currentPage',
                      style: const TextStyle(color: _gold, fontSize: 12)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'عنوان ایراد یا پیشنهاد',
                    hintText: 'مثلاً دکمه واکنش نشان نمی‌دهد',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descriptionController,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'شرح و مراحل تکرار مشکل',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'گزارش فقط به‌صورت متن در feedback/inbox ذخیره می‌شود؛ تصویر، پیامک و اطلاعات حساب ارسال نمی‌شود.',
                  style: TextStyle(color: Colors.white60, fontSize: 11, height: 1.5),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف'),
            ),
            FilledButton.icon(
              onPressed: () {
                final title = titleController.text.trim();
                final description = descriptionController.text.trim();
                if (title.isEmpty || description.isEmpty) return;
                Navigator.pop(dialogContext, {
                  'id': DateTime.now().microsecondsSinceEpoch.toString(),
                  'title': title,
                  'description': description,
                  'category': 'باگ / خطا',
                  'screen': currentPage,
                  'location': 'ثبت‌شده با دکمه شناور گزارش تست',
                  'markMode': 'دکمه شناور همه صفحات',
                  'status': 'local',
                  'createdAt': DateTime.now().toIso8601String(),
                });
              },
              icon: const Icon(Icons.send_outlined),
              label: const Text('ثبت و ارسال گزارش'),
            ),
          ],
        ),
      ),
    );

    titleController.dispose();
    descriptionController.dispose();
    if (item == null || !mounted) return;
    await _saveFeedback(item);
    if (!mounted) return;
    await _sendFeedback(item);
  }

  Future<void> _persistQueue() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('feedback_queue_v1', jsonEncode(_feedback));
  }

  void _message(String value, {bool warning = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value, textDirection: TextDirection.rtl),
        backgroundColor: warning ? const Color(0xFF8A4A16) : const Color(0xFF245D45),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _dashboard(),
      const AdminConsolePage(),
      _feedbackPage(),
      _githubPage(),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _bg,
          title: const Row(
            children: [
              Icon(Icons.build_circle_outlined, color: _gold),
              SizedBox(width: 10),
              Text('Sadi Finance Tools', style: TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 14),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    border: Border.all(color: _gold.withOpacity(.5)),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text('0.3.0', style: TextStyle(color: _gold, fontSize: 11)),
                ),
              ),
            )
          ],
        ),
        body: SafeArea(child: pages[_tab]),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'global-test-feedback',
          onPressed: _busy ? null : _openQuickFeedback,
          backgroundColor: _gold,
          foregroundColor: Colors.black,
          icon: const Icon(Icons.bug_report_outlined),
          label: const Text('گزارش تست'),
          tooltip: 'ثبت ایراد یا پیشنهاد از هر صفحه',
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (v) => setState(() => _tab = v),
          backgroundColor: const Color(0xFF111319),
          indicatorColor: _gold.withOpacity(.16),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'خانه'),
            NavigationDestination(icon: Icon(Icons.build_circle_outlined), label: 'مدیریت'),
            NavigationDestination(icon: Icon(Icons.edit_note), label: 'بازخورد'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'تنظیمات'),
          ],
        ),
      ),
    );
  }

  Widget _dashboard() => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _hero(),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: _metric('بازخوردهای محلی', '${_feedback.length}', Icons.inbox_outlined)),
            const SizedBox(width: 12),
            Expanded(child: _metric('ارسال‌شده', '${_feedback.where((e) => e['status'] == 'sent').length}', Icons.cloud_done_outlined)),
          ]),
          const SizedBox(height: 18),
          _sectionTitle('ابزارهای اصلی'),
          _actionTile(Icons.edit_location_alt_outlined, 'ثبت اصلاح در Sadi Finance', 'ثبت ایراد، تغییر ظاهر یا پیشنهاد قابلیت', () => setState(() => _tab = 2)),
          _actionTile(Icons.cloud_upload_outlined, 'تنظیم ارسال بازخورد', _hasToken ? 'توکن ذخیره شده؛ آماده ارسال پس از ثبت بازخورد' : 'برای ارسال بازخورد، توکن GitHub را ذخیره کن', () => setState(() => _tab = 3)),
          const SizedBox(height: 18),
          _notice('حفاظت نسخه مرجع', 'این ابزار فقط به شاخه کاری `$_branch` می‌نویسد. شاخه‌های main و finance-tools مقصد نوشتن نیستند.'),
          const SizedBox(height: 12),
          _notice('مرکز مدیریت', 'مرور و ویرایش کد، ساخت بکاپ، بررسی شاخه‌ها و اجرای ساخت آزمایشی از صفحه مدیریت در دسترس است. تمام نوشتن‌ها به شاخه کاری محدود هستند.'),
        ],
      );

  Widget _hero() => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF29251A), Color(0xFF17191F), Color(0xFF101116)],
          ),
          border: Border.all(color: _gold.withOpacity(.45)),
          boxShadow: [BoxShadow(color: _gold.withOpacity(.08), blurRadius: 24, spreadRadius: 1)],
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('مرکز کنترل توسعه', style: TextStyle(color: _gold, fontSize: 13)),
          SizedBox(height: 10),
          Text('اصلاح دقیق.\nآزمایش امن.\nبدون دست‌کاری نسخه مرجع.', style: TextStyle(fontSize: 24, height: 1.45, fontWeight: FontWeight.w800)),
          SizedBox(height: 12),
          Text('مرکز کنترل همراه Sadi Finance برای مدیریت کد، نسخه‌ها، آزمایش و بازخورد روی شاخه کاری.', style: TextStyle(color: Colors.white70, height: 1.6)),
        ]),
      );

  Widget _metric(String label, String value, IconData icon) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: _gold),
          const SizedBox(height: 10),
          Text(value, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
          Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        ]),
      );

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );

  Widget _actionTile(IconData icon, String title, String subtitle, VoidCallback onTap) => Card(
        color: _card,
        margin: const EdgeInsets.only(bottom: 9),
        child: ListTile(
          onTap: onTap,
          leading: Icon(icon, color: _gold, size: 27),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 12)),
          trailing: const Icon(Icons.chevron_left, color: _gold),
        ),
      );

  Widget _notice(String title, String text) => Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(color: const Color(0xFF171A20), borderRadius: BorderRadius.circular(16), border: Border.all(color: _gold.withOpacity(.18))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Icon(Icons.shield_outlined, color: _gold, size: 18), const SizedBox(width: 8), Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: _gold))]),
          const SizedBox(height: 7),
          Text(text, style: const TextStyle(color: Colors.white70, height: 1.6, fontSize: 12)),
        ]),
      );

  Widget _feedbackPage() => FeedbackForm(onSave: (item) async {
        await _saveFeedback(item);
        if (!mounted) return;
        _message('بازخورد در گوشی ذخیره شد؛ برای ارسال به GitHub آن را انتخاب کن.');
      }, onSend: _sendFeedback, feedback: _feedback, busy: _busy, progress: _progress, stage: _stage, result: _lastResult);

  Widget _githubPage() => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _sectionTitle('اتصال GitHub'),
          _notice('مجوزهای لازم برای مدیریت', 'Fine-grained token را فقط برای مخزن $_repo بساز. مجوزها: Metadata: Read، Contents: Read and write، Actions: Read and write. دسترسی Secrets لازم نیست.'),
          const SizedBox(height: 16),
          TokenEditor(
            onSave: _saveToken,
            hasToken: _hasToken,
          ),
          const SizedBox(height: 14),
          _actionTile(
            Icons.open_in_new,
            'ساخت یا مدیریت توکن GitHub',
            'توکن فقط روی همین دستگاه و در حافظه امن ذخیره می‌شود؛ هرگز در مخزن یا گزارش‌ها قرار نمی‌گیرد.',
            () => launchUrl(
              Uri.parse('https://github.com/settings/personal-access-tokens/new'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          const SizedBox(height: 10),
          _notice('مقصد بازخوردها', 'feedback/inbox در شاخه work/finance-tools-2026-12-28'),
          _notice('محدودیت‌های ایمنی', 'ویرایش کد و اجرای ساخت فقط روی شاخه کاری انجام می‌شود. دسترسی به Secrets، حذف فایل/شاخه، merge، انتشار و تغییر داده تولیدی فعال نیست.'),
        ],
      );
}

class FeedbackForm extends StatefulWidget {
  const FeedbackForm({super.key, required this.onSave, required this.onSend, required this.feedback, required this.busy, required this.progress, required this.stage, this.result});
  final Future<void> Function(Map<String, dynamic>) onSave;
  final Future<void> Function(Map<String, dynamic>) onSend;
  final List<Map<String, dynamic>> feedback;
  final bool busy;
  final double progress;
  final String stage;
  final String? result;

  @override
  State<FeedbackForm> createState() => _FeedbackFormState();
}

class _FeedbackFormState extends State<FeedbackForm> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _screen = TextEditingController();
  final _location = TextEditingController();
  String _category = 'رابط کاربری';
  String _markMode = 'هر دو روش';

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _screen.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _description.text.trim().isEmpty) return;
    final item = <String, dynamic>{
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'category': _category,
      'screen': _screen.text.trim().isEmpty ? 'نامشخص' : _screen.text.trim(),
      'location': _location.text.trim().isEmpty ? 'نیازمند تعیین محل' : _location.text.trim(),
      'markMode': _markMode,
      'status': 'local',
      'createdAt': DateTime.now().toIso8601String(),
    };
    await widget.onSave(item);
    _title.clear();
    _description.clear();
    _screen.clear();
    _location.clear();
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('ثبت درخواست اصلاح', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('بازخورد ابتدا روی گوشی ذخیره می‌شود؛ با لمس ارسال، فقط یک فایل در پوشه بازخوردهای مخزن ثبت خواهد شد.', style: TextStyle(color: Colors.white60, height: 1.6)),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: _category,
            decoration: const InputDecoration(labelText: 'نوع درخواست'),
            items: const ['رابط کاربری', 'عملکرد دکمه', 'منطق محاسبات', 'باگ / خطا', 'قابلیت جدید'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => _category = v ?? _category),
          ),
          const SizedBox(height: 12),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'عنوان کوتاه')),
          const SizedBox(height: 12),
          TextField(controller: _screen, decoration: const InputDecoration(labelText: 'صفحه یا بخش موردنظر')),
          const SizedBox(height: 12),
          TextField(controller: _location, decoration: const InputDecoration(labelText: 'محل دقیق اصلاح (دکمه، کارت، ردیف...)')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _markMode,
            decoration: const InputDecoration(labelText: 'روش علامت‌گذاری'),
            items: const ['دکمه شناور داخل برنامه', 'تصویر صفحه و علامت‌گذاری', 'هر دو روش'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => _markMode = v ?? _markMode),
          ),
          const SizedBox(height: 12),
          TextField(controller: _description, minLines: 4, maxLines: 7, decoration: const InputDecoration(labelText: 'شرح دقیق اصلاح', alignLabelWithHint: true)),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save_outlined), label: const Text('ذخیره بازخورد در گوشی')),
          const SizedBox(height: 22),
          if (widget.busy) ...[
            Text(widget.stage, style: const TextStyle(color: _gold)),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: widget.progress, minHeight: 8, borderRadius: BorderRadius.circular(20)),
            const SizedBox(height: 5),
            Text('${(widget.progress * 100).round()}٪', textAlign: TextAlign.left, style: const TextStyle(color: Colors.white60)),
          ],
          if (widget.result != null) SelectableText(widget.result!, style: const TextStyle(color: _gold)),
          const SizedBox(height: 10),
          const Text('صف بازخوردها', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
          const SizedBox(height: 8),
          if (widget.feedback.isEmpty) const Text('هنوز بازخوردی ثبت نشده است.', style: TextStyle(color: Colors.white54)),
          ...widget.feedback.map((item) => Card(
                color: _card,
                child: ListTile(
                  title: Text(item['title']?.toString() ?? ''),
                  subtitle: Text('${item['category']} • ${item['screen']}\nوضعیت: ${item['status'] == 'sent' ? 'ارسال‌شده' : 'ذخیره محلی'}'),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: 'ارسال بازخورد به پوشه مخزن',
                    icon: const Icon(Icons.cloud_upload_outlined, color: _gold),
                    onPressed: widget.busy || item['status'] == 'sent' ? null : () => widget.onSend(item),
                  ),
                ),
              )),
        ],
      );
}

class TokenEditor extends StatefulWidget {
  const TokenEditor({super.key, required this.onSave, required this.hasToken});
  final Future<void> Function(String) onSave;
  final bool hasToken;

  @override
  State<TokenEditor> createState() => _TokenEditorState();
}

class _TokenEditorState extends State<TokenEditor> {
  final _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(widget.hasToken ? Icons.lock : Icons.lock_outline, color: _gold),
            const SizedBox(width: 8),
            Expanded(child: Text(
              widget.hasToken ? 'توکن روی این دستگاه ذخیره شده' : 'توکن هنوز تنظیم نشده',
              style: const TextStyle(fontWeight: FontWeight.bold),
            )),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            obscureText: _obscure,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Fine-grained token',
              suffixIcon: IconButton(icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _obscure = !_obscure)),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton(
            onPressed: () async {
              if (_controller.text.trim().isEmpty) return;
              await widget.onSave(_controller.text);
              _controller.clear();
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('توکن در حافظه امن دستگاه ذخیره شد.')));
            },
            child: const Text('ذخیره امن توکن'),
          )),
          const SizedBox(height: 6),
          const Text('توکن در سورس کد یا APK ثابت قرار نمی‌گیرد و فقط روی همین دستگاه نگهداری می‌شود.', style: TextStyle(color: Colors.white54, fontSize: 11)),
        ]),
      );
}
