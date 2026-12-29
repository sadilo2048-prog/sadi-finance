import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SadiAdminAccessLevel { observe, manage, developer }
enum SadiAdminModuleStatus { available, protected, planned }

class SadiAdminModule {
  const SadiAdminModule({required this.id, required this.title, required this.description, required this.group, required this.status, this.tabIndex, this.developerOnly = false, this.actionLabel});
  final String id, title, description, group;
  final SadiAdminModuleStatus status;
  final int? tabIndex;
  final bool developerOnly;
  final String? actionLabel;
}

class SadiAdminRegistry {
  SadiAdminRegistry._();
  static const List<SadiAdminModule> modules = [
    SadiAdminModule(id: 'dashboard', title: 'داشبورد', description: 'ورود به مرکز وضعیت مالی و کارت‌های خلاصه', group: 'ماژول‌های اصلی', status: SadiAdminModuleStatus.available, tabIndex: 0),
    SadiAdminModule(id: 'installments', title: 'اقساط', description: 'مشاهده صفحه اقساط؛ این بخش در پنل مدیریت محافظت شده است.', group: 'ماژول‌های اصلی', status: SadiAdminModuleStatus.protected, tabIndex: 1),
    SadiAdminModule(id: 'debts', title: 'بدهی‌ها و طلب‌ها', description: 'ورود به فهرست پرونده‌ها و عملیات موجود برنامه', group: 'ماژول‌های اصلی', status: SadiAdminModuleStatus.available, tabIndex: 2),
    SadiAdminModule(id: 'reports', title: 'گزارش‌ها', description: 'ورود به گزارش‌های مالی موجود', group: 'ماژول‌های اصلی', status: SadiAdminModuleStatus.available, tabIndex: 3),
    SadiAdminModule(id: 'sadi-ai', title: 'Sadi AI', description: 'دسترسی به دستیار و تحلیل‌های فعلی برنامه', group: 'ماژول‌های اصلی', status: SadiAdminModuleStatus.available, tabIndex: 4),
    SadiAdminModule(id: 'banks-cards', title: 'بانک‌ها و کارت‌ها', description: 'مدیریت حساب‌ها، کارت‌ها، هویت حساب و تنظیمات بانکی از پنل مرکزی', group: 'مدیریت مالی', status: SadiAdminModuleStatus.planned),
    SadiAdminModule(id: 'bank-sms', title: 'پیامک بانکی', description: 'صندوق پیامک، قواعد فرستنده، تشخیص تراکنش، تعارض و آزمون Parser', group: 'مدیریت مالی', status: SadiAdminModuleStatus.planned),
    SadiAdminModule(id: 'sync-backup', title: 'همگام‌سازی و پشتیبان‌گیری', description: 'سلامت Sync، تعارض داده، تهیه نسخه پشتیبان و بازیابی کنترل‌شده', group: 'سیستم', status: SadiAdminModuleStatus.planned),
    SadiAdminModule(id: 'notifications', title: 'اعلان‌ها', description: 'تنظیم اعلان‌ها، زمان‌بندی و عیب‌یابی تحویل', group: 'سیستم', status: SadiAdminModuleStatus.planned),
    SadiAdminModule(id: 'floating-control', title: 'تنظیمات دکمه شناور', description: 'موقعیت و رنگ دکمه ورود به مرکز مدیریت', group: 'ورودی و دسترسی', status: SadiAdminModuleStatus.available),
    SadiAdminModule(id: 'appearance', title: 'ظاهر و چیدمان برنامه', description: 'رنگ تأکیدی، اندازه نوشته، تراکم رابط و بازنشانی تنظیمات ظاهری', group: 'شخصی‌سازی', status: SadiAdminModuleStatus.available),
    SadiAdminModule(id: 'diagnostics', title: 'عیب‌یابی و سلامت برنامه', description: 'گزارش خطاها، وضعیت اجزا و بررسی سلامت عملکرد', group: 'توسعه‌دهنده', status: SadiAdminModuleStatus.planned, developerOnly: true),
    SadiAdminModule(id: 'tools', title: 'Sadi Finance Tools', description: 'ثبت بازخورد، بررسی درخواست‌ها و انتقال امن گزارش به GitHub', group: 'توسعه‌دهنده', status: SadiAdminModuleStatus.available),
    SadiAdminModule(id: 'developer', title: 'مرکز توسعه GitHub', description: 'شاخه آزمایشی، بکاپ، تست، CI و گردش‌کار ساخت APK؛ بدون ویرایش کد درون APK', group: 'توسعه‌دهنده', status: SadiAdminModuleStatus.planned, developerOnly: true),
  ];

  static String? contextModuleId(String environment) {
    final value = environment.toLowerCase();
    if (value.contains('قسط') || value.contains('اقساط')) return 'installments';
    if (value.contains('بدهی') || value.contains('طلب')) return 'debts';
    if (value.contains('گزارش')) return 'reports';
    if (value.contains('sadi ai') || value.contains('هوش مصنوعی')) return 'sadi-ai';
    if (value.contains('خانه') || value.contains('داشبورد')) return 'dashboard';
    return null;
  }

  static List<SadiAdminModule> search(String query, {required SadiAdminAccessLevel level}) {
    final normalized = query.trim().toLowerCase();
    return modules.where((module) {
      if (module.developerOnly && level != SadiAdminAccessLevel.developer) return false;
      if (normalized.isEmpty) return true;
      return '${module.title} ${module.description} ${module.group} ${module.id}'.toLowerCase().contains(normalized);
    }).toList(growable: false);
  }
}

class SadiGlobalAdmin extends StatefulWidget {
  const SadiGlobalAdmin({super.key, required this.environment, required this.onNavigateToTab, required this.onOpenAppearance, required this.onOpenFeedback, required this.onOpenTools, required this.onOpenDeveloper, required this.buttonOnLeft, required this.buttonColorIndex, required this.onButtonSideChanged, required this.onButtonColorChanged});
  final String environment;
  final ValueChanged<int> onNavigateToTab;
  final VoidCallback onOpenAppearance, onOpenFeedback, onOpenTools, onOpenDeveloper;
  final bool buttonOnLeft;\n  final int buttonColorIndex;\n  final ValueChanged<bool> onButtonSideChanged;\n  final ValueChanged<int> onButtonColorChanged;

  @override
  State<SadiGlobalAdmin> createState() => _SadiGlobalAdminState();
}

class _SadiGlobalAdminState extends State<SadiGlobalAdmin> {
  static const _levelKey = 'sf_global_admin_access_level';
  final _search = TextEditingController();
  SadiAdminAccessLevel _level = SadiAdminAccessLevel.observe;
  String? _selectedContextModuleId;

  @override
  void initState() {
    super.initState();
    _selectedContextModuleId = SadiAdminRegistry.contextModuleId(widget.environment);
    _loadLevel();
  }

  Future<void> _loadLevel() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(_levelKey) ?? 0;
    if (!mounted) return;
    setState(() => _level = SadiAdminAccessLevel.values[saved.clamp(0, 2).toInt()]);
  }

  Future<void> _setLevel(SadiAdminAccessLevel value) async {
    setState(() => _level = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_levelKey, value.index);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openModule(SadiAdminModule module) {
    if (module.tabIndex != null) {
      Navigator.of(context).pop();
      widget.onNavigateToTab(module.tabIndex!);
      return;
    }
    if (module.id == 'appearance' && _level != SadiAdminAccessLevel.observe) {
      Navigator.of(context).pop();
      widget.onOpenAppearance();
      return;
    }
    if (module.id == 'floating-control') {
      _showFloatingControlSettings();
      return;
    }\n    if (module.id == 'tools') {
      Navigator.of(context).pop();
      widget.onOpenTools();
      return;
    }
    if (module.id == 'developer' && _level == SadiAdminAccessLevel.developer) {
      Navigator.of(context).pop();
      widget.onOpenDeveloper();
      return;
    }
    _showPlanned(module);
  }

  void _showFloatingControlSettings() {
    var onLeft = widget.buttonOnLeft;
    var colorIndex = widget.buttonColorIndex.clamp(0, 3).toInt();
    const colorNames = ['طلایی', 'آبی', 'فیروزه‌ای', 'بنفش'];
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF202020),
          title: const Text('تنظیمات دکمه شناور'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: onLeft,
                title: const Text('نمایش در سمت چپ'),
                subtitle: Text(onLeft ? 'پایین صفحه، سمت چپ' : 'پایین صفحه، سمت راست'),
                onChanged: (value) {
                  setDialogState(() => onLeft = value);
                  widget.onButtonSideChanged(value);
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: colorIndex,
                decoration: const InputDecoration(labelText: 'رنگ دکمه'),
                dropdownColor: const Color(0xFF252525),
                items: List.generate(4, (index) => DropdownMenuItem(
                  value: index,
                  child: Text(colorNames[index]),
                )),
                onChanged: (value) {
                  if (value == null) return;
                  setDialogState(() => colorIndex = value);
                  widget.onButtonColorChanged(value);
                },
              ),
            ],
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('بستن'))],
        ),
      ),
    );
  }

  void _showPlanned(SadiAdminModule module) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202020),
        title: Text(module.title),
        content: Text(
          module.id == 'appearance' && _level == SadiAdminAccessLevel.observe
              ? 'برای اجرای تنظیمات ظاهری، حالت «مدیریت» را انتخاب کن. این تغییرات فقط روی همین دستگاه ذخیره می‌شوند.'
              : module.status == SadiAdminModuleStatus.protected
                  ? 'این بخش در پنل مدیریت فقط برای مشاهده باز می‌شود. منطق و چیدمان اقساط بدون اجازه جداگانه تغییر نخواهد کرد.'
              : 'این قابلیت در نقشه راه پنل مدیریت ثبت شده، اما هنوز به‌صورت عملیاتی فعال نشده است. تا زمان پیاده‌سازی و آزمون، هیچ تغییری در این بخش انجام نمی‌شود.\n\n${module.description}',
          style: const TextStyle(height: 1.7),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('متوجه شدم'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final modules = SadiAdminRegistry.search(_search.text, level: _level);
    final grouped = <String, List<SadiAdminModule>>{};
    for (final module in modules) {
      grouped.putIfAbsent(module.group, () => []).add(module);
    }
    return Material(
      color: const Color(0xFF171717),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(8)))),
                  const SizedBox(height: 14),
                  Row(children: [
                    const Icon(Icons.admin_panel_settings_outlined, color: Color(0xFFD6AD55), size: 25),
                    const SizedBox(width: 9),
                    const Expanded(child: Text('مرکز مدیریت Sadi Finance', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17))),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                  ]),
                  Text('محیط شناسایی‌شده: ${widget.environment}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: _selectedContextModuleId,
                          hint: const Text('انتخاب دستی ماژول'),
                          dropdownColor: const Color(0xFF252525),
                          items: SadiAdminRegistry.modules
                              .where((module) => module.tabIndex != null)
                              .map((module) => DropdownMenuItem<String>(
                                    value: module.id,
                                    child: Text(module.title, overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(growable: false),
                          onChanged: (value) => setState(() => _selectedContextModuleId = value),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _selectedContextModuleId == null
                            ? null
                            : () {
                                final module = SadiAdminRegistry.modules.firstWhere(
                                  (item) => item.id == _selectedContextModuleId,
                                );
                                _openModule(module);
                              },
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('ورود'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<SadiAdminAccessLevel>(
                    segments: const [
                      ButtonSegment(value: SadiAdminAccessLevel.observe, label: Text('مشاهده'), icon: Icon(Icons.visibility_outlined)),
                      ButtonSegment(value: SadiAdminAccessLevel.manage, label: Text('مدیریت'), icon: Icon(Icons.tune)),
                      ButtonSegment(value: SadiAdminAccessLevel.developer, label: Text('توسعه‌دهنده'), icon: Icon(Icons.code)),
                    ],
                    selected: {_level},
                    onSelectionChanged: (value) => _setLevel(value.first),
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(foregroundColor: Colors.white70, selectedForegroundColor: const Color(0xFFD6AD55), selectedBackgroundColor: const Color(0xFF3A3020)),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'جست‌وجو در همه بخش‌ها و ابزارها',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty ? null : IconButton(onPressed: () { _search.clear(); setState(() {}); }, icon: const Icon(Icons.close)),
                      filled: true,
                      fillColor: Colors.white.withOpacity(.05),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 9),
                  const Text('این پنل مرکز ورود و کنترل قابلیت‌هاست. حالت‌های مشاهده/مدیریت/توسعه‌دهنده، سطح نمایش ابزارها را تعیین می‌کنند و جایگزین احراز هویت نیستند. عملیات حساس مالی نیازمند تأیید جداگانه‌اند؛ موارد پیاده‌سازی‌نشده غیرفعال‌اند.', style: TextStyle(color: Colors.white54, fontSize: 10, height: 1.6)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
                children: [
                  for (final entry in grouped.entries) ...[
                    Padding(padding: const EdgeInsets.only(top: 12, bottom: 7), child: Text(entry.key, style: const TextStyle(color: Color(0xFFD6AD55), fontWeight: FontWeight.w800, fontSize: 12))),
                    for (final module in entry.value) _moduleTile(module),
                  ],
                  if (modules.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('موردی با این عبارت پیدا نشد.', style: TextStyle(color: Colors.white54)))),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(onPressed: () { Navigator.pop(context); widget.onOpenFeedback(); }, icon: const Icon(Icons.feedback_outlined), label: const Text('ثبت بازخورد درباره هر بخش')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moduleTile(SadiAdminModule module) {
    final protected = module.status == SadiAdminModuleStatus.protected;
    final planned = module.status == SadiAdminModuleStatus.planned;
    final enabled = !planned && (!module.developerOnly || _level == SadiAdminAccessLevel.developer);
    final icon = switch (module.id) {
      'dashboard' => Icons.dashboard_outlined,
      'installments' => Icons.event_note,
      'debts' => Icons.account_balance_wallet_outlined,
      'reports' => Icons.bar_chart,
      'sadi-ai' => Icons.auto_awesome,
      'banks-cards' => Icons.credit_card,
      'bank-sms' => Icons.sms_outlined,
      'sync-backup' => Icons.cloud_sync_outlined,
      'notifications' => Icons.notifications_outlined,
      'appearance' => Icons.palette_outlined,
      'floating-control' => Icons.control_camera_outlined,
      'diagnostics' => Icons.health_and_safety_outlined,
      'tools' => Icons.build_circle_outlined,
      _ => Icons.code,
    };
    final status = protected ? 'محافظت‌شده' : planned ? 'در نقشه راه' : module.id == 'tools' ? 'قابل دسترسی' : 'ورود به بخش';
    return Card(
      color: const Color(0xFF222222),
      margin: const EdgeInsets.only(bottom: 7),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: protected ? Colors.orangeAccent.withOpacity(.28) : Colors.white.withOpacity(.06))),
      child: ListTile(
        enabled: enabled || protected,
        onTap: () => _openModule(module),
        leading: Icon(icon, color: protected ? Colors.orangeAccent : const Color(0xFFD6AD55)),
        title: Text(module.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        subtitle: Text('${module.description}\n$status', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 10, height: 1.5)),
        isThreeLine: true,
        trailing: Icon(planned ? Icons.lock_outline : Icons.chevron_left, color: Colors.white38, size: 19),
      ),
    );
  }
}
