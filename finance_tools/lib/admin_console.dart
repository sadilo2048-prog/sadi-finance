import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const _repo = 'sadilo2048-prog/sadi-finance';
const _workBranch = 'work/finance-tools-2026-12-28';
const _workflowId = 471106255;
const _protectedBranches = <String, String>{
  'main': 'd92ca934457ad467303f79f659968b50567784e1',
  'finance-tools': 'c18bdffb44ea3c6d76c5dfeaffd7ace2f629b933',
};
const _gold = Color(0xFFD4AF37);
const _panel = Color(0xFF17191F);

class _GitHubApi {
  _GitHubApi(this.token);
  final String token;

  Map<String, String> get headers => {
        'Accept': 'application/vnd.github+json',
        'Authorization': 'Bearer $token',
        'User-Agent': 'Sadi-Finance-Tools/0.3.0',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  Uri uri(String path, [Map<String, String>? query]) =>
      Uri.https('api.github.com', '/repos/$_repo/$path', query);

  Future<http.Response> get(String path, [Map<String, String>? query]) =>
      http.get(uri(path, query), headers: headers).timeout(const Duration(seconds: 30));

  Future<http.Response> send(String method, String path, Map<String, dynamic> body) async {
    final request = http.Request(method, uri(path))
      ..headers.addAll(headers)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(body);
    final streamed = await request.send().timeout(const Duration(seconds: 45));
    return http.Response.fromStream(streamed);
  }

  String message(http.Response response, String action) {
    final code = response.statusCode;
    if (code == 401) return 'توکن نامعتبر یا منقضی است (401).';
    if (code == 403) {
      final body = response.body.toLowerCase();
      if (body.contains('resource not accessible') || body.contains('permission')) {
        return 'مجوز لازم برای $action فعال نیست. برای ساخت APK مجوز Actions: Read and write لازم است (403).';
      }
      return 'GitHub درخواست $action را رد کرد؛ سطح دسترسی یا محدودیت نرخ درخواست را بررسی کن (403).';
    }
    if (code == 404) return 'مسیر یا شاخه موردنظر برای $action پیدا نشد (404).';
    if (code == 409 || code == 422) return 'تداخل یا اعتبارسنجی ناموفق هنگام $action (HTTP $code).';
    return '$action ناموفق بود (HTTP $code).';
  }
}

class AdminConsolePage extends StatefulWidget {
  const AdminConsolePage({super.key});
  @override
  State<AdminConsolePage> createState() => _AdminConsolePageState();
}

class _AdminConsolePageState extends State<AdminConsolePage> {
  final _secure = const FlutterSecureStorage();
  bool _busy = false;
  String _status = 'برای شروع، اتصال GitHub را بررسی کن.';
  String? _headSha;
  String? _permissionNote;
  Map<String, String> _referenceStatus = {};
  List<Map<String, dynamic>> _runs = [];

  Future<_GitHubApi?> _api() async {
    final token = await _secure.read(key: 'github_fine_grained_token');
    if (token == null || token.trim().isEmpty) {
      _show('توکن GitHub در تنظیمات ثبت نشده است.', error: true);
      return null;
    }
    return _GitHubApi(token.trim());
  }

  Future<void> _check() async {
    if (_busy) return;
    setState(() { _busy = true; _status = 'در حال بررسی مخزن و شاخه‌های مرجع…'; });
    try {
      final api = await _api();
      if (api == null) return;
      final repo = await api.get('');
      if (repo.statusCode != 200) throw Exception(api.message(repo, 'خواندن مخزن'));
      final ref = await api.get('git/ref/heads/$_workBranch');
      if (ref.statusCode != 200) throw Exception(api.message(ref, 'خواندن شاخه کاری'));
      final refJson = jsonDecode(ref.body) as Map<String, dynamic>;
      final sha = (refJson['object'] as Map?)?['sha']?.toString();
      final refs = <String, String>{};
      for (final name in _protectedBranches.keys) {
        final response = await api.get('git/ref/heads/${Uri.encodeComponent(name)}');
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final actual = (data['object'] as Map?)?['sha']?.toString() ?? '';
          refs[name] = actual == _protectedBranches[name] ? 'مطابق نقطه مرجع' : 'هشدار: SHA با نقطه مرجع متفاوت است';
        } else {
          refs[name] = 'قابل بررسی نیست (HTTP ${response.statusCode})';
        }
      }
      final runsResponse = await api.get('actions/runs', {'branch': _workBranch, 'per_page': '5'});
      var runs = <Map<String, dynamic>>[];
      if (runsResponse.statusCode == 200) {
        final data = jsonDecode(runsResponse.body) as Map<String, dynamic>;
        runs = (data['workflow_runs'] as List? ?? [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
      if (!mounted) return;
      setState(() {
        _headSha = sha;
        _referenceStatus = refs;
        _runs = runs;
        _permissionNote = 'خواندن مخزن و شاخه کاری موفق بود. امکان نوشتن فایل با مجوز Contents و اجرای ساخت با مجوز Actions بررسی می‌شود.';
        _status = 'اتصال برقرار است؛ شاخه کاری قابل خواندن است.';
      });
    } catch (e) {
      if (mounted) setState(() => _status = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final api = await _api();
      if (api == null) return;
      final ref = await api.get('git/ref/heads/${Uri.encodeComponent(_workBranch)}');
      if (ref.statusCode != 200) throw Exception(api.message(ref, 'خواندن commit برای بکاپ'));
      final sha = (jsonDecode(ref.body)['object'] as Map)['sha'].toString();
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[-:]'), '').replaceAll('.', '').replaceAll('Z', 'Z');
      final name = 'backup/finance-tools-$stamp';
      final response = await api.send('POST', 'git/refs', {'ref': 'refs/heads/$name', 'sha': sha});
      if (response.statusCode != 201) throw Exception(api.message(response, 'ساخت شاخه بکاپ'));
      if (mounted) _show('بکاپ مستقل ساخته شد: $name');
      await _check();
    } catch (e) {
      if (mounted) _show(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text, textDirection: TextDirection.rtl),
      backgroundColor: error ? const Color(0xFF8A3D32) : const Color(0xFF245D45),
    ));
  }

  Widget _card({required String title, required String subtitle, required IconData icon, required Widget child}) =>
      Container(
        padding: const EdgeInsets.all(15),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(icon, color: _gold), const SizedBox(width: 9), Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)))]),
          const SizedBox(height: 7),
          Text(subtitle, style: const TextStyle(color: Colors.white60, height: 1.5, fontSize: 12)),
          const SizedBox(height: 12),
          child,
        ]),
      );

  Widget _action(String title, String subtitle, IconData icon, VoidCallback? onTap) => Card(
        color: const Color(0xFF20232B),
        child: ListTile(
          onTap: onTap,
          leading: Icon(icon, color: _gold),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          subtitle: Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          trailing: const Icon(Icons.chevron_left, color: _gold),
        ),
      );

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('مرکز فرماندهی Sadi Finance', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('مدیریت کد، نسخه‌ها، تنظیمات توسعه، آزمایش و عیب‌یابی از گوشی؛ مقصد نوشتن همیشه شاخه کاری است.', style: TextStyle(color: Colors.white60, height: 1.6)),
          const SizedBox(height: 14),
          _card(
            title: 'حفاظت نسخه مرجع',
            subtitle: 'مخزن: $_repo\nشاخه مجاز نوشتن: $_workBranch',
            icon: Icons.shield_outlined,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ..._protectedBranches.keys.map((b) => Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(children: [
                  const Icon(Icons.lock_outline, color: Colors.greenAccent, size: 16),
                  const SizedBox(width: 7),
                  Expanded(child: Text('$b — ${_referenceStatus[b] ?? 'خارج از محدوده ویرایش ابزار'}', style: const TextStyle(fontSize: 11))),
                ]),
              )),
              const Text('این کنترل داخل برنامه اعمال می‌شود. حفاظت رسمی GitHub هنوز جداگانه فعال نشده است.', style: TextStyle(color: Colors.orangeAccent, fontSize: 11, height: 1.5)),
              if (_headSha != null) ...[
                const SizedBox(height: 8),
                const Text('HEAD شاخه کاری', style: TextStyle(color: Colors.white54, fontSize: 10)),
                SelectableText(_headSha!, style: const TextStyle(color: _gold, fontSize: 11)),
              ],
            ]),
          ),
          _card(
            title: 'اتصال و سلامت GitHub',
            subtitle: _status,
            icon: Icons.cloud_sync_outlined,
            child: Column(children: [
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: _busy ? null : _check,
                icon: _busy ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.health_and_safety_outlined),
                label: Text(_busy ? 'در حال بررسی…' : 'بررسی اتصال، شاخه‌ها و ساخت‌های اخیر'),
              )),
              if (_permissionNote != null) Text(_permissionNote!, style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ]),
          ),
          _card(
            title: 'بکاپ و نقاط بازگشت',
            subtitle: 'قبل از تغییرات مهم، یک شاخه مستقل از commit فعلی ساخته می‌شود؛ بکاپ‌ها حذف یا بازنویسی نمی‌شوند.',
            icon: Icons.backup_outlined,
            child: SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: _busy ? null : _backup,
              icon: const Icon(Icons.add_to_drive_outlined),
              label: const Text('ساخت بکاپ از وضعیت فعلی شاخه کاری'),
            )),
          ),
          _card(
            title: 'مدیریت کد و فایل‌ها',
            subtitle: 'مرور فایل‌های مخزن، جست‌وجو، مشاهده و ویرایش کد، پیش‌نمایش تغییر و ثبت commit روی شاخه کاری.',
            icon: Icons.code,
            child: _action('باز کردن مرورگر فایل و ویرایشگر', 'تمام پوشه‌های مخزن؛ نوشتن فقط روی شاخه کاری', Icons.folder_open, () {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RepositoryBrowserPage()));
            }),
          ),
          _card(
            title: 'ساخت، تست و گزارش CI',
            subtitle: 'اجرای ساخت آزمایشی، مشاهده وضعیت مراحل، تاریخچه اجراها و لینک دریافت APK.',
            icon: Icons.android,
            child: _action('مرکز ساخت و آزمایش APK', 'Workflow مخصوص Finance Tools؛ بدون انتشار خودکار', Icons.rocket_launch_outlined, () {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WorkflowCenterPage()));
            }),
          ),
          _card(
            title: 'شاخه‌ها و تاریخچه نسخه‌ها',
            subtitle: 'فهرست شاخه‌ها و commitهای جاری؛ شاخه‌های مرجع فقط خواندنی هستند.',
            icon: Icons.account_tree_outlined,
            child: _action('بازبینی شاخه‌ها', 'نمایش SHA و تشخیص تغییر خارج از نقطه مرجع', Icons.alt_route, () {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BranchAuditPage()));
            }),
          ),
          _card(
            title: 'قابلیت‌ها و منطق Sadi Finance',
            subtitle: 'از مرورگر کد می‌توانی فایل‌های UI، منطق تراکنش، دسته‌بندی، پیامک، همگام‌سازی، اقساط و تست‌ها را بررسی و در شاخه کاری ویرایش کنی. صفحه اقساط و نسخه مرجع همچنان محافظت‌شده‌اند.',
            icon: Icons.tune,
            child: const Text('دسترسی کد مخزن: فعال در شاخه کاری. تغییرات عملیاتی روی داده‌های واقعی برنامه: نیازمند API یا اتصال رسمی خود برنامه اصلی.', style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.5)),
          ),
          _card(
            title: 'حریم خصوصی و عملیات حساس',
            subtitle: 'هیچ پیامک خام، OTP، توکن، کلید امضا یا شماره کامل حساب از برنامه اصلی جمع‌آوری نمی‌شود. حذف فایل، حذف شاخه، merge و انتشار در این نسخه غیرفعال است.',
            icon: Icons.privacy_tip_outlined,
            child: const Text('ویرایش فایل‌ها فقط پس از پیش‌نمایش تغییر و تأیید خودت ثبت می‌شود. فایل‌های حاوی secret یا کلید خصوصی قابل نمایش/ویرایش نیستند.', style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.5)),
          ),
        ],
      );
}

class RepositoryBrowserPage extends StatefulWidget {
  const RepositoryBrowserPage({super.key});
  @override
  State<RepositoryBrowserPage> createState() => _RepositoryBrowserPageState();
}

class _RepositoryBrowserPageState extends State<RepositoryBrowserPage> {
  final _secure = const FlutterSecureStorage();
  final _search = TextEditingController();
  String _path = '';
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<_GitHubApi?> _api() async {
    final token = await _secure.read(key: 'github_fine_grained_token');
    if (token == null || token.trim().isEmpty) { _fail('توکن GitHub تنظیم نشده است.'); return null; }
    return _GitHubApi(token.trim());
  }

  void _fail(String text) { if (mounted) setState(() => _error = text); }

  String _apiPath(String path) => path.isEmpty ? 'contents' : 'contents/${path.split('/').map(Uri.encodeComponent).join('/')}';

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final api = await _api();
      if (api == null) return;
      final response = await api.get(_apiPath(_path), {'ref': _workBranch});
      if (response.statusCode != 200) throw Exception(api.message(response, 'فهرست فایل‌ها'));
      final decoded = jsonDecode(response.body);
      final list = decoded is List ? decoded : [decoded];
      final items = list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        ..sort((a,b) {
          final ad = a['type'] == 'dir' ? 0 : 1, bd = b['type'] == 'dir' ? 0 : 1;
          return ad != bd ? ad.compareTo(bd) : (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString());
        });
      if (mounted) setState(() => _items = items);
    } catch (e) { _fail(e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  bool _blocked(String path) {
    final p = path.toLowerCase();
    return p.split('/').any((part) => part == '.git' || part == '.env' || part.contains('secret') || part.contains('credential')) ||
      RegExp(r'(^|/)(id_rsa|id_ed25519|key.properties|upload-keystore|.*.(jks|keystore|p12|pfx|pem|der))$', caseSensitive: false).hasMatch(p) ||
      p.endsWith('.lock') || p.endsWith('.png') || p.endsWith('.jpg') || p.endsWith('.webp') || p.endsWith('.apk') || p.endsWith('.zip');
  }

  Future<void> _newFile() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('ساخت فایل جدید'),
      content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'نام فایل', hintText: 'example.dart')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('ادامه')),
      ],
    ));
    controller.dispose();
    if (name == null || name.isEmpty) return;
    if (name.contains('/') || name == '.' || name == '..' || _blocked('$_path/$name')) {
      _fail('نام فایل نامعتبر یا از نوع مسدودشده است.');
      return;
    }
    final path = _path.isEmpty ? name : '$_path/$name';
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RepositoryEditorPage(path: path, isNew: true)));
    _load();
  }

  void _open(Map<String, dynamic> item) {
    final name = item['name']?.toString() ?? '';
    final path = _path.isEmpty ? name : '$_path/$name';
    if (item['type'] == 'dir') {
      setState(() => _path = path);
      _load();
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => RepositoryEditorPage(path: path)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _items.where((e) => (e['name'] ?? '').toString().toLowerCase().contains(_search.text.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مرورگر کد و فایل‌ها'), actions: [
        IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        if (_path.isNotEmpty) IconButton(onPressed: () { setState(() { final parts=_path.split('/'); parts.removeLast(); _path=parts.join('/'); }); _load(); }, icon: const Icon(Icons.arrow_upward)),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _newFile, icon: const Icon(Icons.note_add_outlined), label: const Text('فایل جدید')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('شاخه ثابت: $_workBranch', style: const TextStyle(color: _gold, fontSize: 11)),
          const SizedBox(height: 5),
          Text(_path.isEmpty ? '/' : '/$_path', style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 8),
          TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جست‌وجوی نام فایل یا پوشه')),
        ])),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
        Expanded(child: RefreshIndicator(onRefresh: _load, child: ListView.builder(
          itemCount: filtered.length,
          itemBuilder: (context,index) {
            final item=filtered[index], isDir=item['type']=='dir', path=_path.isEmpty ? item['name'].toString() : '$_path/${item['name']}';
            final blocked=_blocked(path);
            return ListTile(
              leading: Icon(isDir ? Icons.folder_outlined : Icons.description_outlined, color: isDir ? _gold : Colors.white70),
              title: Text(item['name']?.toString() ?? ''),
              subtitle: Text(blocked ? 'فایل حساس/باینری — دسترسی مسدود' : (isDir ? 'پوشه' : 'فایل متنی'), style: TextStyle(color: blocked ? Colors.orangeAccent : Colors.white54, fontSize: 10)),
              trailing: Icon(blocked ? Icons.lock : Icons.chevron_left, color: blocked ? Colors.orangeAccent : _gold),
              onTap: blocked ? null : () => _open(item),
            );
          },
        ))),
      ]),
    );
  }
}

class RepositoryEditorPage extends StatefulWidget {
  const RepositoryEditorPage({super.key, required this.path, this.isNew = false});
  final String path;
  final bool isNew;
  @override
  State<RepositoryEditorPage> createState() => _RepositoryEditorPageState();
}

class _RepositoryEditorPageState extends State<RepositoryEditorPage> {
  final _secure = const FlutterSecureStorage();
  final _editor = TextEditingController();
  String? _sha;
  String? _error;
  bool _loading = true, _saving = false;
  String _original = '';

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _editor.dispose(); super.dispose(); }

  Future<_GitHubApi?> _api() async {
    final token = await _secure.read(key: 'github_fine_grained_token');
    if (token == null || token.trim().isEmpty) { setState(() => _error = 'توکن GitHub تنظیم نشده است.'); return null; }
    return _GitHubApi(token.trim());
  }

  bool _blockedPath(String p) {
    final lower=p.toLowerCase();
    return lower.split('/').any((part)=>part=='.env'||part.contains('secret')||part.contains('credential')) ||
      RegExp(r'(^|/)(id_rsa|id_ed25519|key.properties|upload-keystore|.*.(jks|keystore|p12|pfx|pem|der))$',caseSensitive:false).hasMatch(lower) ||
      lower.endsWith('.lock') || lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.webp') || lower.endsWith('.apk') || lower.endsWith('.zip');
  }

  Future<void> _load() async {
    if (widget.isNew) {
      _original = '';
      _editor.text = '';
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (_blockedPath(widget.path)) { setState(() { _error='این نوع فایل برای جلوگیری از افشای کلید یا داده باینری مسدود است.'; _loading=false; }); return; }
    try {
      final api=await _api(); if(api==null)return;
      final path=widget.path.split('/').map(Uri.encodeComponent).join('/');
      final response=await api.get('contents/$path',{'ref':_workBranch});
      if(response.statusCode!=200) throw Exception(api.message(response,'خواندن فایل'));
      final data=jsonDecode(response.body) as Map<String,dynamic>;
      if(data['encoding']!='base64'||data['content']==null) throw Exception('محتوای فایل متنی یا قابل ویرایش نیست.');
      final content=utf8.decode(base64Decode((data['content'] as String).replaceAll('\n','')));
      if(content.length>350000) throw Exception('فایل بزرگ‌تر از سقف امن ویرایشگر است (۳۵۰ کیلوبایت).');
      if(mounted)setState(()=>_sha=data['sha']?.toString());
      _original=content; _editor.text=content;
    } catch(e) { if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ','')); }
    finally { if(mounted)setState(()=>_loading=false); }
  }

  Future<void> _save() async {
    if(_saving||(!widget.isNew&&_sha==null)||_editor.text==_original)return;
    final oldLines=_original.split('\n').length, newLines=_editor.text.split('\n').length;
    final approved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(widget.isNew && _sha == null ? 'تأیید ساخت فایل' : 'تأیید ثبت تغییر'),
      content:Text('فایل: ${widget.path}\nشاخه مقصد: $_workBranch\nتعداد خطوط: $oldLines ← $newLines\n\nاین تغییر فقط در شاخه کاری ثبت می‌شود. نسخه مرجع تغییر نمی‌کند.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('بازگشت')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('ثبت commit'))],
    ));
    if(approved!=true)return;
    setState(()=>_saving=true);
    try{
      final api=await _api();if(api==null)return;
      final path=widget.path.split('/').map(Uri.encodeComponent).join('/');
      final response=await api.send('PUT','contents/$path',{
        'message':'admin: ${_sha == null ? 'create' : 'update'} ${widget.path}',
        'content':base64Encode(utf8.encode(_editor.text)),
        if (_sha != null) 'sha':_sha,
        'branch':_workBranch,
      });
      if(response.statusCode!=200 && response.statusCode!=201)throw Exception(api.message(response,'ثبت تغییر فایل'));
      final data=jsonDecode(response.body) as Map<String,dynamic>;
      final content=data['content'] as Map<String,dynamic>?;
      if(mounted){
        setState(()=>_sha=content?['sha']?.toString()??_sha);
        _original=_editor.text;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تغییر در شاخه کاری ثبت شد.')));
      }
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ','')),backgroundColor:Colors.red.shade800));}
    finally{if(mounted)setState(()=>_saving=false);}
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('ویرایشگر فایل'),actions:[IconButton(onPressed:_loading?null:_load,icon:const Icon(Icons.refresh)),IconButton(onPressed:_saving?null:_save,icon:_saving?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.save_outlined))]),
    body:_loading?const Center(child:CircularProgressIndicator()):_error!=null?Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(_error!,textAlign:TextAlign.center,style:const TextStyle(color:Colors.orangeAccent)))):Column(children:[
      Container(width:double.infinity,padding:const EdgeInsets.all(10),color:_panel,child:Text('${widget.path}\n$_workBranch',style:const TextStyle(fontSize:11,color:_gold))),
      Expanded(child:TextField(controller:_editor, onChanged:(_) => setState(() {}), expands:true,minLines:null,maxLines:null,keyboardType:TextInputType.multiline, textAlignVertical:TextAlignVertical.top,style:const TextStyle(fontFamily:'monospace',fontSize:12,height:1.35),decoration:const InputDecoration(contentPadding:EdgeInsets.all(12),border:InputBorder.none, hintText:'کد یا متن فایل'))),
      SafeArea(top:false,child:Padding(padding:const EdgeInsets.all(8),child:SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:_saving||_editor.text==_original?null:_save,icon:const Icon(Icons.save),label:Text(_saving?'در حال ثبت…':'پیش‌نمایش و ثبت تغییر'))))),
    ]),
  );
}

class WorkflowCenterPage extends StatefulWidget {
  const WorkflowCenterPage({super.key});
  @override
  State<WorkflowCenterPage> createState()=>_WorkflowCenterPageState();
}

class _WorkflowCenterPageState extends State<WorkflowCenterPage>{
  final _secure=const FlutterSecureStorage();
  bool _loading=false,_dispatching=false;
  String? _error;
  List<Map<String,dynamic>> _runs=[];

  Future<_GitHubApi?> _api() async {
    final token=await _secure.read(key:'github_fine_grained_token');
    if(token==null||token.trim().isEmpty){setState(()=>_error='توکن GitHub تنظیم نشده است.');return null;}
    return _GitHubApi(token.trim());
  }
  Future<void> _load() async{
    setState(()=>_loading=true);
    try{
      final api=await _api();if(api==null)return;
      final response=await api.get('actions/runs',{'branch':_workBranch,'per_page':'20'});
      if(response.statusCode!=200)throw Exception(api.message(response,'خواندن تاریخچه ساخت‌ها'));
      final data=jsonDecode(response.body) as Map<String,dynamic>;
      if(mounted)setState(()=>_runs=(data['workflow_runs'] as List? ??[]).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _dispatch() async{
    if(_dispatching)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('اجرای ساخت آزمایشی'),
      content:const Text('فقط workflow مخصوص Sadi Finance Tools روی شاخه کاری اجرا می‌شود. این کار نسخه مرجع را منتشر یا تغییر نمی‌دهد.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('شروع ساخت'))],
    ));
    if(ok!=true)return;
    setState(()=>_dispatching=true);
    try{
      final api=await _api();if(api==null)return;
      final response=await api.send('POST','actions/workflows/$_workflowId/dispatches',{'ref':_workBranch});
      if(response.statusCode!=204)throw Exception(api.message(response,'اجرای workflow'));
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('درخواست ساخت به GitHub ارسال شد.')));
      await Future.delayed(const Duration(seconds:2));
      await _load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString().replaceFirst('Exception: ','')),backgroundColor:Colors.red.shade800));}
    finally{if(mounted)setState(()=>_dispatching=false);}
  }
  Color _statusColor(String s)=>s=='success'?Colors.greenAccent:s=='failure'?Colors.redAccent:s=='in_progress'?Colors.orangeAccent:Colors.white60;
  @override
  void initState(){super.initState();_load();}
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('ساخت و آزمایش APK'),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh))]),
    body:Column(children:[
      Padding(padding:const EdgeInsets.all(12),child:Column(children:[
        const Text('Workflow: Build Sadi Finance Tools APK',style:TextStyle(fontWeight:FontWeight.bold)),
        const SizedBox(height:5),
        const Text('شاخه ثابت: work/finance-tools-2026-12-28',style:TextStyle(color:_gold,fontSize:11)),
        const SizedBox(height:10),
        SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:_dispatching?null:_dispatch,icon:_dispatching?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.play_arrow),label:Text(_dispatching?'در حال ارسال درخواست…':'اجرای ساخت و تست'))),
        const Text('نیازمند Fine-grained token با Actions: Read and write و Contents: Read-only یا Read and write.',style:TextStyle(color:Colors.white54,fontSize:10)),
      ])),
      if(_loading)const LinearProgressIndicator(),
      if(_error!=null)Padding(padding:const EdgeInsets.all(10),child:Text(_error!,style:const TextStyle(color:Colors.orangeAccent))),
      Expanded(child:ListView.builder(itemCount:_runs.length,itemBuilder:(context,index){
        final run=_runs[index],status=(run['conclusion']??run['status']??'unknown').toString(),url=run['html_url']?.toString();
        return Card(color:_panel,child:ListTile(
          leading:Icon(Icons.circle,size:12,color:_statusColor(status)),
          title:Text('${run['name']??'Workflow'} · #${run['run_number']??''}',style:const TextStyle(fontSize:13)),
          subtitle:Text('$status · ${run['created_at']??''}',style:const TextStyle(color:Colors.white54,fontSize:10)),
          trailing:const Icon(Icons.open_in_new,color:_gold),
          onTap:url==null?null:()=>launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication),
        ));
      })),
    ]),
  );
}

class BranchAuditPage extends StatefulWidget {
  const BranchAuditPage({super.key});
  @override
  State<BranchAuditPage> createState()=>_BranchAuditPageState();
}
class _BranchAuditPageState extends State<BranchAuditPage>{
  final _secure=const FlutterSecureStorage();
  bool _loading=true;
  String? _error;
  List<Map<String,dynamic>> _branches=[];
  @override
  void initState(){super.initState();_load();}
  Future<void> _load() async{
    setState(()=>_loading=true);
    try{
      final token=await _secure.read(key:'github_fine_grained_token');
      if(token==null||token.trim().isEmpty)throw Exception('توکن GitHub تنظیم نشده است.');
      final api=_GitHubApi(token.trim());
      final response=await api.get('branches',{'per_page':'100'});
      if(response.statusCode!=200)throw Exception(api.message(response,'فهرست شاخه‌ها'));
      final data=jsonDecode(response.body) as List;
      if(mounted)setState(()=>_branches=data.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('شاخه‌ها و نسخه‌ها'),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh))]),
    body:_loading?const Center(child:CircularProgressIndicator()):_error!=null?Center(child:Text(_error!,style:const TextStyle(color:Colors.orangeAccent))):ListView.builder(
      itemCount:_branches.length,
      itemBuilder:(context,index){
        final b=_branches[index],name=b['name'].toString(),commit=(b['commit'] as Map?)?['sha']?.toString()??'';
        final protected=_protectedBranches.containsKey(name),matches=_protectedBranches[name]==commit;
        return Card(color:_panel,child:ListTile(
          leading:Icon(protected?Icons.lock_outline:Icons.account_tree_outlined,color:protected?(matches?Colors.greenAccent:Colors.orangeAccent):_gold),
          title:Text(name,style:const TextStyle(fontSize:12,fontWeight:FontWeight.bold)),
          subtitle:Text(protected?(matches?'مرجع سالم و مطابق SHA ثبت‌شده':'هشدار: SHA با نقطه مرجع متفاوت است'):commit,style:const TextStyle(color:Colors.white54,fontSize:10)),
          trailing:protected?const Text('فقط خواندنی',style:TextStyle(color:Colors.greenAccent,fontSize:10)):null,
        ));
      },
    ),
  );
}
