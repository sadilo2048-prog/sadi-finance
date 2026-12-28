import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _repo = 'sadilo2048-prog/sadi-finance';
const _workBranch = 'work/finance-tools-2026-12-28';
const _protectedBranches = ['main', 'finance-tools'];

class AdminConsolePage extends StatefulWidget {
  const AdminConsolePage({super.key});
  @override
  State<AdminConsolePage> createState() => _AdminConsolePageState();
}

class _AdminConsolePageState extends State<AdminConsolePage> {
  final _secure = const FlutterSecureStorage();
  bool _checking = false;
  String _status = 'برای بررسی اتصال، دکمه زیر را لمس کن.';
  String? _commit;
  String? _permission;
  DateTime? _checkedAt;

  Future<void> _checkAccess() async {
    if (_checking) return;
    setState(() { _checking = true; _status = 'در حال بررسی دسترسی مخزن و شاخه کاری…'; _commit = null; _permission = null; });
    try {
      final token = await _secure.read(key: 'github_fine_grained_token');
      if (token == null || token.trim().isEmpty) {
        setState(() => _status = 'توکن GitHub در حافظه امن این دستگاه پیدا نشد. ابتدا آن را در تنظیمات ثبت کن.');
        return;
      }
      final headers = {
        'Accept': 'application/vnd.github+json',
        'Authorization': 'Bearer $token',
        'User-Agent': 'Sadi-Finance-Tools/0.2.0',
        'X-GitHub-Api-Version': '2022-11-28',
      };
      final repoResponse = await http.get(Uri.parse('https://api.github.com/repos/$_repo'), headers: headers).timeout(const Duration(seconds: 20));
      if (repoResponse.statusCode != 200) {
        setState(() => _status = _httpMessage(repoResponse.statusCode, 'خواندن مشخصات مخزن'));
        return;
      }
      final refResponse = await http.get(Uri.parse('https://api.github.com/repos/$_repo/git/ref/heads/$_workBranch'), headers: headers).timeout(const Duration(seconds: 20));
      if (refResponse.statusCode != 200) {
        setState(() => _status = _httpMessage(refResponse.statusCode, 'خواندن شاخه کاری'));
        return;
      }
      final refData = jsonDecode(refResponse.body) as Map<String, dynamic>;
      final object = refData['object'] as Map<String, dynamic>? ?? {};
      final sha = object['sha']?.toString();
      final scopes = repoResponse.headers['x-oauth-scopes'];
      setState(() {
        _commit = sha;
        _permission = scopes == null || scopes.isEmpty
            ? 'توکن Fine-grained: سطح دسترسی دقیق از پاسخ عمومی API قابل تشخیص کامل نیست.'
            : 'دامنه‌های توکن: $scopes';
        _checkedAt = DateTime.now();
        _status = sha == null ? 'اتصال برقرار شد، اما شناسه commit شاخه کاری دریافت نشد.' : 'اتصال موفق است. مخزن و شاخه کاری قابل خواندن هستند.';
      });
    } catch (_) {
      setState(() => _status = 'خطا در ارتباط با GitHub: اتصال اینترنت یا محدودیت شبکه را بررسی کن.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _httpMessage(int code, String action) {
    if (code == 401) return 'توکن نامعتبر یا منقضی است؛ $action انجام نشد (401).';
    if (code == 403) return 'GitHub دسترسی را رد کرد؛ مجوز لازم یا محدودیت نرخ درخواست را بررسی کن (403).';
    if (code == 404) return '$action انجام نشد؛ مخزن یا شاخه کاری پیدا نشد یا توکن به آن دسترسی ندارد (404).';
    return '$action ناموفق بود (HTTP $code).';
  }

  Widget _panel({required String title, required String subtitle, required IconData icon, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16), margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: const Color(0xFF17191F), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(icon, color: const Color(0xFFD4AF37)), const SizedBox(width: 9), Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)))]),
        const SizedBox(height: 7), Text(subtitle, style: const TextStyle(color: Colors.white60, height: 1.5, fontSize: 12)),
        const SizedBox(height: 12), child,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      const Text('جعبه‌ابزار مدیریتی', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      const Text('مدیریت توسعه، بررسی دسترسی و کنترل نسخه‌ها؛ همه عملیات نوشتن فقط روی شاخه کاری انجام می‌شود.', style: TextStyle(color: Colors.white60, height: 1.6)),
      const SizedBox(height: 16),
      _panel(title: 'مقصد امن تغییرات', subtitle: 'مخزن: $_repo\nشاخه مجاز نوشتن: $_workBranch', icon: Icons.verified_user_outlined, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ..._protectedBranches.map((b) => Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(children: [const Icon(Icons.lock, color: Colors.greenAccent, size: 16), const SizedBox(width: 7), Text('$b — در ابزار، مقصد نوشتن نیست', style: const TextStyle(fontSize: 12))]))),
        const SizedBox(height: 4), const Text('این محدودیت در خود ابزار اعمال می‌شود؛ حفاظت رسمی GitHub هنوز فعال نشده است. هیچ ادغام، انتشار یا تغییر داده تولیدی از این صفحه انجام نمی‌شود.', style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.5)),
      ])),
      _panel(title: 'سلامت اتصال GitHub', subtitle: _status, icon: Icons.cloud_sync_outlined, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _checking ? null : _checkAccess, icon: _checking ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.health_and_safety_outlined), label: Text(_checking ? 'در حال بررسی…' : 'بررسی دسترسی مخزن و شاخه کاری'))),
        if (_commit != null) ...[const SizedBox(height: 12), const Text('آخرین commit شاخه کاری', style: TextStyle(color: Colors.white60, fontSize: 11)), SelectableText(_commit!, style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 12))],
        if (_permission != null) ...[const SizedBox(height: 8), Text(_permission!, style: const TextStyle(color: Colors.white60, fontSize: 11))],
        if (_checkedAt != null) Text('زمان بررسی: ' + _checkedAt!.toLocal().toString(), style: const TextStyle(color: Colors.white38, fontSize: 10)),
      ])),
      _panel(title: 'مدیریت کد و فایل‌ها', subtitle: 'مرور فایل‌ها، ویرایشگر کد، نمایش اختلاف تغییرات و ثبت commit روی شاخه کاری در مرحله بعدی فعال می‌شود.', icon: Icons.code, child: const _StatusLine(label: 'در حال آماده‌سازی', detail: 'پس از تکمیل مرورگر کد و پشتیبان‌گیری خودکار')),
      _panel(title: 'ساخت و آزمایش APK', subtitle: 'نمایش اجرای GitHub Actions، وضعیت تست‌ها و لینک APK؛ اجرای workflow نیازمند مجوز Actions است.', icon: Icons.android, child: const _StatusLine(label: 'نیازمند اتصال ماژول CI', detail: 'هیچ workflow یا انتشار فروشگاهی از این نسخه اجرا نمی‌شود.')),
      _panel(title: 'تنظیمات قابلیت‌ها و داده‌ها', subtitle: 'تنظیمات برنامه و عیب‌یابی همگام‌سازی/SMS فقط از رابط رسمی و با حداقل‌سازی داده حساس متصل می‌شوند.', icon: Icons.tune, child: const _StatusLine(label: 'فقط تشخیص‌گر امن در نقشه راه', detail: 'هیچ پیامک خام، رمز یک‌بارمصرف یا شماره کامل حساب جمع‌آوری نمی‌شود.')),
      _panel(title: 'عملیات حساس', subtitle: 'حذف، تغییر شاخه مرجع، ادغام، انتشار و تغییر داده تولیدی در این جعبه‌ابزار قفل می‌ماند و تأیید جداگانه می‌خواهد.', icon: Icons.gpp_maybe_outlined, child: const _StatusLine(label: 'محدودیت عملیاتی فعال', detail: 'این محدودیت نرم‌افزاری است؛ حفاظت رسمی GitHub هنوز تنظیم نشده است.')),
    ],
  );
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.label, required this.detail});
  final String label;
  final String detail;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Icon(Icons.hourglass_top, color: Color(0xFFD4AF37), size: 17), const SizedBox(width: 8),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)), const SizedBox(height: 3),
      Text(detail, style: const TextStyle(color: Colors.white54, fontSize: 11, height: 1.4)),
    ])),
  ]);
}
