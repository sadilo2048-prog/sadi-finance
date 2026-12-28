import 'dart:convert';

import 'package:flutter/material.dart';

import 'github_diagnostics.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const _repo = 'sadilo2048-prog/sadi-finance';
const _branch = 'finance-tools';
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
  bool _githubVerified = false;
  String? _connectionResult;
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
    setState(() {
      _hasToken = token.trim().isNotEmpty;
      _githubVerified = false;
      _connectionResult = null;
    });
  }

  Future<void> _checkGitHubConnection() async {
    if (_busy) return;
    final token = await _secure.read(key: 'github_fine_grained_token');
    if (token == null || token.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _githubVerified = false;
        _connectionResult = 'ابتدا توکن را در همین صفحه ذخیره کن.';
      });
      _message('توکنی برای آزمایش وجود ندارد.', warning: true);
      return;
    }

    setState(() {
      _busy = true;
      _progress = .12;
      _stage = 'آماده‌سازی آزمایش امن';
      _connectionResult = null;
    });
    try {
      setState(() {
        _progress = .3;
        _stage = 'بررسی اعتبار توکن و حساب GitHub';
      });
      final result = await GitHubDiagnostics().check(token: token);
      if (!mounted) return;
      setState(() {
        _githubVerified = result.isConnected;
        _progress = 1;
        _stage = result.isConnected ? 'آزمایش اتصال موفق بود' : 'آزمایش اتصال ناموفق بود';
        _connectionResult = result.message;
      });
      _message(result.message, warning: !result.isConnected);
    } catch (error) {
      if (!mounted) return;
      final message = GitHubDiagnostics.describeException(error);
      setState(() {
        _githubVerified = false;
        _stage = 'خطا در آزمایش اتصال';
        _connectionResult = message;
      });
      _message(message, warning: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendFeedback(Map<String, dynamic> item) async {
    if (_busy) return;
    final token = await _secure.read(key: 'github_fine_grained_token');
    if (token == null || token.isEmpty) {
      _message('ابتدا اتصال امن GitHub را در بخش اتصال تنظیم کن.', warning: true);
      setState(() => _tab = 3);
      return;
    }

    setState(() {
      _busy = true;
      _progress = .08;
      _stage = 'بررسی اطلاعات و حذف داده‌های حساس';
      _lastResult = null;
    });

    try {
      // Only the user's written summary and non-sensitive screen metadata are sent.
      // Original bank SMS text, OTPs, screenshots and local files are never uploaded.
      final safeBody = [
        '## گزارش اصلاح Sadi Finance',
        '',
        '**نوع:** ${item['category']}',
        '**صفحه/بخش:** ${item['screen']}',
        '**محل دقیق:** ${item['location']}',
        '**شاخه مقصد:** `$_branch`',
        '**نسخه ابزار:** 0.1.1+2',
        '',
        '## شرح درخواست',
        item['description'],
        '',
        '## حریم خصوصی',
        'این گزارش از Finance Tools ارسال شده است. متن خام پیامک، رمز یک‌بارمصرف، تصویر صفحه و فایل محلی در این درخواست قرار نگرفته‌اند.',
        '',
        '> این Issue فقط درخواست بررسی است؛ هیچ کدی در نسخه مرجع تغییر نمی‌کند.'
      ].join('\n');

      setState(() {
        _progress = .25;
        _stage = 'آماده‌سازی گزارش امن';
      });
      await Future<void>.delayed(const Duration(milliseconds: 250));

      setState(() {
        _progress = .48;
        _stage = 'اتصال به GitHub';
      });

      final response = await http.post(
        Uri.parse('https://api.github.com/repos/$_repo/issues'),
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Sadi-Finance-Tools/0.1.1',
          'Authorization': 'Bearer $token',
          'X-GitHub-Api-Version': '2022-11-28',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'title': '[Finance Tools] ${item['title']}',
          'body': safeBody,
        }),
      ).timeout(const Duration(seconds: 25));

      setState(() {
        _progress = .82;
        _stage = 'دریافت نتیجه از GitHub';
      });

      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final url = data['html_url'] as String?;
        item['status'] = 'sent';
        item['githubUrl'] = url;
        item['githubNumber'] = data['number'];
        await _persistQueue();
        setState(() {
          _progress = 1;
          _stage = 'ارسال با موفقیت تأیید شد';
          _lastResult = url;
        });
        _message('بازخورد با موفقیت در GitHub ثبت شد.');
      } else {
        final message = GitHubDiagnostics.describeResponse(response);
        setState(() {
          _githubVerified = false;
          _stage = 'ارسال ناموفق';
          _lastResult = message;
        });
        _message(message, warning: true);
      }
    } catch (error) {
      final message = GitHubDiagnostics.describeException(error);
      setState(() {
        _githubVerified = false;
        _stage = 'خطا در ارتباط';
        _lastResult = message;
      });
      _message('$message گزارش در گوشی باقی ماند.', warning: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
      _feedbackPage(),
      _smsPage(),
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
                  child: const Text('0.1.1', style: TextStyle(color: _gold, fontSize: 11)),
                ),
              ),
            )
          ],
        ),
        body: SafeArea(child: pages[_tab]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (v) => setState(() => _tab = v),
          backgroundColor: const Color(0xFF111319),
          indicatorColor: _gold.withOpacity(.16),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'خانه'),
            NavigationDestination(icon: Icon(Icons.edit_note), label: 'بازخورد'),
            NavigationDestination(icon: Icon(Icons.sms_outlined), label: 'پیامک'),
            NavigationDestination(icon: Icon(Icons.link), label: 'GitHub'),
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
          _actionTile(Icons.edit_location_alt_outlined, 'ثبت اصلاح در Sadi Finance', 'ثبت ایراد، تغییر ظاهر یا پیشنهاد قابلیت', () => setState(() => _tab = 1)),
          _actionTile(Icons.sms_failed_outlined, 'آزمایش و اصلاح Parser پیامک', 'بررسی تفسیر پیامک بدون تغییر متن اصلی', () => setState(() => _tab = 2)),
          _actionTile(Icons.cloud_upload_outlined, 'اتصال امن به GitHub', _githubVerified ? 'اتصال آزمایش و تأیید شده' : _hasToken ? 'توکن ذخیره شده؛ نیازمند آزمایش' : 'برای ارسال بازخورد نیاز به اتصال دارد', () => setState(() => _tab = 3)),
          const SizedBox(height: 18),
          _notice('حفاظت نسخه مرجع', 'این نسخه ابزار فقط به شاخه آزمایشی `$_branch` گزارش می‌فرستد. ادغام یا انتشار نسخه مرجع خودکار نیست.'),
          const SizedBox(height: 12),
          _notice('حفاظت پیامک‌ها', 'متن اصلی پیامک، رمزهای یک‌بارمصرف و تصویرهای صفحه از گوشی خارج نمی‌شوند.'),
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
          Text('ابزار همراه Sadi Finance برای ثبت بازخورد و پیگیری تغییرات آزمایشی.', style: TextStyle(color: Colors.white70, height: 1.6)),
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

  Widget _smsPage() => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _sectionTitle('آزمایشگاه پیامک بانکی'),
          _notice('اصل پیامک محفوظ می‌ماند', 'اصلاح فقط روی خروجی Parser و نمونه آزمایشی انجام می‌شود. هیچ متن خام یا OTP به GitHub فرستاده نخواهد شد.'),
          const SizedBox(height: 14),
          _actionTile(Icons.phone_android, 'خواندن صندوق پیامک', 'اتصال مستقیم SMS هنوز در مرحله بعدی توسعه و اخذ مجوز است.', () => _message('ماژول دسترسی SMS هنوز فعال نشده است.', warning: true)),
          _actionTile(Icons.rule_folder_outlined, 'تست Parser با نمونه دستی', 'در نسخه بعدی: ورود نمونه پاک‌سازی‌شده و مقایسه نتیجه Parser.', () => _message('آزمایشگاه Parser در مرحله بعدی پیاده‌سازی می‌شود.', warning: true)),
          _actionTile(Icons.history, 'سوابق اصلاح Parser', 'بازبینی اصلاحات تأییدشده و تست‌های رگرسیون.', () => _message('هنوز سابقه اصلاح Parser ثبت نشده است.')),
        ],
      );

  Widget _githubPage() => ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _sectionTitle('اتصال امن GitHub'),
          _notice('مجوز محدود لازم است', 'یک Fine-grained Personal Access Token فقط برای مخزن $_repo بساز؛ دسترسی Contents لازم نیست. فقط Metadata: Read و Issues: Read and write را فعال کن.'),
          const SizedBox(height: 16),
          TokenEditor(
            onSave: _saveToken,
            connected: _githubVerified,
            hasToken: _hasToken,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _checkGitHubConnection,
              icon: const Icon(Icons.network_check),
              label: const Text('آزمایش اتصال و مجوزهای GitHub'),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            Text(_stage, style: const TextStyle(color: _gold)),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _progress, minHeight: 8),
            const SizedBox(height: 4),
            Text('${(_progress * 100).round()}٪',
                textAlign: TextAlign.left,
                style: const TextStyle(color: Colors.white60)),
          ],
          if (_connectionResult != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _githubVerified
                    ? const Color(0xFF173B2D)
                    : const Color(0xFF3B2A1D),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _githubVerified ? Colors.greenAccent : _gold,
                ),
              ),
              child: SelectableText(
                _connectionResult!,
                style: const TextStyle(height: 1.6),
              ),
            ),
          ],
          const SizedBox(height: 14),
          _actionTile(Icons.open_in_new, 'بازکردن تنظیمات توکن GitHub', 'ساخت توکن محدود برای همین مخزن', () => launchUrl(Uri.parse('https://github.com/settings/personal-access-tokens/new'), mode: LaunchMode.externalApplication)),
          _actionTile(Icons.open_in_new, 'مشاهده شاخه آزمایشی', _branch, () => launchUrl(Uri.parse('https://github.com/$_repo/tree/$_branch'), mode: LaunchMode.externalApplication)),
          _actionTile(Icons.open_in_new, 'مشاهده نسخه مرجع', 'فقط مشاهده؛ هیچ عملیات نوشتن انجام نمی‌شود.', () => launchUrl(Uri.parse('https://github.com/$_repo/tree/main'), mode: LaunchMode.externalApplication)),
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
          const Text('محل اصلاح را مشخص کن؛ درخواست ابتدا محلی ذخیره می‌شود و بعد با تأیید تو به GitHub ارسال می‌شود.', style: TextStyle(color: Colors.white60, height: 1.6)),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: _category,
            decoration: const InputDecoration(labelText: 'نوع درخواست'),
            items: const ['رابط کاربری', 'عملکرد دکمه', 'منطق محاسبات', 'باگ / خطا', 'قابلیت جدید', 'Parser پیامک'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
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
                    tooltip: 'ارسال به GitHub',
                    icon: const Icon(Icons.cloud_upload_outlined, color: _gold),
                    onPressed: widget.busy || item['status'] == 'sent' ? null : () => widget.onSend(item),
                  ),
                ),
              )),
        ],
      );
}

class TokenEditor extends StatefulWidget {
  const TokenEditor({super.key, required this.onSave, required this.connected, required this.hasToken});
  final Future<void> Function(String) onSave;
  final bool connected;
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
            Icon(widget.connected ? Icons.verified_user : Icons.lock_outline, color: widget.connected ? Colors.greenAccent : _gold),
            const SizedBox(width: 8),
            Expanded(child: Text(
              widget.connected
                  ? 'اتصال GitHub آزمایش و تأیید شده'
                  : widget.hasToken
                      ? 'توکن ذخیره شده؛ اتصال هنوز آزمایش نشده'
                      : 'توکن هنوز تنظیم نشده',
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
