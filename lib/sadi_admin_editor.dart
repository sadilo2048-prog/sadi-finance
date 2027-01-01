import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sadi_finance_theme.dart';

/// User-facing, reversible presentation settings for the contextual admin panel.
/// These settings never touch financial records, calculations, sync, or backups.
class SadiAdminEditor {
  SadiAdminEditor._();

  static const List<Color> accents = <Color>[
    Color(0xFFD6AD55),
    Color(0xFF64B5F6),
    Color(0xFF4DB6AC),
    Color(0xFFBA68C8),
    Color(0xFFE57373),
    Color(0xFF90A4AE),
  ];

  static final ValueNotifier<int> themePreset = ValueNotifier<int>(0);
  static final ValueNotifier<double> textScale = ValueNotifier<double>(1.08);
  static final ValueNotifier<bool> compactDensity = ValueNotifier<bool>(false);

  static Color get accent => SadiFinanceTheme.accent;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    themePreset.value = (prefs.getInt('sf_admin_theme_preset') ?? 0)
        .clamp(0, accents.length - 1)
        .toInt();
    textScale.value = (prefs.getDouble('sf_admin_text_scale') ?? 1.08)
        .clamp(1.0, 1.30)
        .toDouble();
    compactDensity.value = prefs.getBool('sf_admin_compact_density') ?? false;
  }

  static Future<void> reset() async {
    themePreset.value = 0;
    textScale.value = 1.08;
    compactDensity.value = false;
    await SadiFinanceTheme.reset();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('sf_admin_theme_preset');
    await prefs.remove('sf_admin_text_scale');
    await prefs.remove('sf_admin_compact_density');
  }

  static Future<void> show(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.palette_outlined, color: Color(0xFFD6AD55)),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'ویرایشگر ظاهر و چیدمان',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text(
                    'تغییرات فوراً پیش‌نمایش و روی همین دستگاه ذخیره می‌شوند. اطلاعات مالی و محاسبات تغییر نمی‌کنند.',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(.68), fontSize: 11, height: 1.7),
                  ),
                  const SizedBox(height: 18),
                  const Text('حالت نمایش برنامه', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<ThemeMode>(
                    value: SadiFinanceTheme.mode.value,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    items: const [
                      DropdownMenuItem(value: ThemeMode.system, child: Text('پیروی از تنظیمات گوشی')),
                      DropdownMenuItem(value: ThemeMode.light, child: Text('روشن')),
                      DropdownMenuItem(value: ThemeMode.dark, child: Text('تیره')),
                    ],
                    onChanged: (value) async {
                      if (value == null) return;
                      await SadiFinanceTheme.setMode(value);
                      setSheetState(() {});
                    },
                  ),
                  const SizedBox(height: 18),
                  Text('سبک ظاهری برنامه', style: TextStyle(fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.onSurface)),
                  const SizedBox(height: 10),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: SadiFinanceTheme.palettes.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 2.15),
                    itemBuilder: (context, index) {
                      final palette = SadiFinanceTheme.palettes[index];
                      final selected = SadiFinanceTheme.styleIndex.value == index;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          await SadiFinanceTheme.setStyle(index);
                          setSheetState(() {});
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Color(SadiFinanceTheme.isLight ? palette.lightSurface : palette.darkSurface),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: selected ? Color(palette.accent) : Theme.of(context).colorScheme.outlineVariant, width: selected ? 2.2 : 1),
                          ),
                          child: Row(children: [
                            Container(width: 28, height: 28, decoration: BoxDecoration(shape: BoxShape.circle, color: Color(palette.accent), border: Border.all(color: Color(palette.secondary), width: 3))),
                            const SizedBox(width: 8),
                            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(palette.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: SadiFinanceTheme.isLight ? const Color(0xFF202631) : Colors.white)),
                              Text(palette.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 8, color: SadiFinanceTheme.isLight ? const Color(0xFF667085) : const Color(0xFFADB5C2))),
                            ])),
                            if (selected) Icon(Icons.check_circle, color: Color(palette.accent), size: 18),
                          ]),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('اندازه نوشته‌ها', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Text(
                        '${(textScale.value * 100).round()}٪',
                        style: TextStyle(color: accent, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  Slider(
                    value: textScale.value,
                    min: 1.0,
                    max: 1.30,
                    divisions: 6,
                    activeColor: accent,
                    onChanged: (value) {
                      textScale.value = value;
                      setSheetState(() {});
                    },
                    onChangeEnd: (value) async {
                      await (await SharedPreferences.getInstance())
                          .setDouble('sf_admin_text_scale', value);
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeColor: accent,
                    value: compactDensity.value,
                    title: const Text('چیدمان فشرده‌تر'),
                    subtitle: Text(
                      'کاهش فاصله و تراکم بیشتر کنترل‌های استاندارد',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(.62), fontSize: 11),
                    ),
                    onChanged: (value) async {
                      compactDensity.value = value;
                      await (await SharedPreferences.getInstance())
                          .setBool('sf_admin_compact_density', value);
                      setSheetState(() {});
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await reset();
                      setSheetState(() {});
                    },
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('بازگردانی ظاهر پیش‌فرض'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
