import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Six coordinated visual identities with light/dark/system variants.
/// This layer is presentation-only; it does not access finance records.
class SadiFinanceTheme {
  SadiFinanceTheme._();

  static const String _modeKey = 'sf_app_theme_mode';
  static const String _styleKey = 'sf_visual_style_v1';
  static final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(ThemeMode.dark);
  static final ValueNotifier<int> styleIndex = ValueNotifier<int>(0);

  static const List<SadiThemePalette> palettes = <SadiThemePalette>[
    SadiThemePalette(name: 'اسپرت و مدرن', description: 'سرمه‌ای، آبی الکتریکی و سبز نئونی', lightBg: 0xFFF1F6FC, lightSurface: 0xFFFFFFFF, darkBg: 0xFF071426, darkSurface: 0xFF10233D, accent: 0xFF168BFF, secondary: 0xFF9BEA43),
    SadiThemePalette(name: 'کلاسیک و لوکس', description: 'زغالی، مشکی و طلایی', lightBg: 0xFFF5F1E8, lightSurface: 0xFFFFFDF8, darkBg: 0xFF171513, darkSurface: 0xFF26221D, accent: 0xFFC49A45, secondary: 0xFFE7C77F),
    SadiThemePalette(name: 'مینیمال و ساده', description: 'سفید، خاکستری و سبز ملایم', lightBg: 0xFFF6F7F5, lightSurface: 0xFFFFFFFF, darkBg: 0xFF171B19, darkSurface: 0xFF242A26, accent: 0xFF4F8A70, secondary: 0xFF9BC6AE),
    SadiThemePalette(name: 'زمردی و حرفه‌ای', description: 'سبز زمردی و کرم', lightBg: 0xFFF0F6F2, lightSurface: 0xFFFFFFFF, darkBg: 0xFF071F19, darkSurface: 0xFF10352A, accent: 0xFF07865E, secondary: 0xFF66D5A7),
    SadiThemePalette(name: 'جوان‌پسند و خلاق', description: 'بنفش، یاسی و مرجانی', lightBg: 0xFFF5F1FC, lightSurface: 0xFFFFFFFF, darkBg: 0xFF171027, darkSurface: 0xFF261B3D, accent: 0xFF8957E5, secondary: 0xFFFF8D9C),
    SadiThemePalette(name: 'گرم و ظریف', description: 'بژ، خاکی و رزگلد', lightBg: 0xFFF8F1EB, lightSurface: 0xFFFFFCF8, darkBg: 0xFF211916, darkSurface: 0xFF342720, accent: 0xFFB87562, secondary: 0xFFE4B69C),
  ];

  static SadiThemePalette get palette => palettes[styleIndex.value.clamp(0, palettes.length - 1).toInt()];
  static bool get isLight {
    switch (mode.value) {
      case ThemeMode.light: return true;
      case ThemeMode.dark: return false;
      case ThemeMode.system: return WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light;
    }
  }
  static Color get accent => Color(palette.accent);
  static Color get background => Color(isLight ? palette.lightBg : palette.darkBg);
  static Color get surface => Color(isLight ? palette.lightSurface : palette.darkSurface);
  static Color get muted => isLight ? const Color(0xFF667085) : const Color(0xFFADB5C2);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedMode = prefs.getInt(_modeKey) ?? ThemeMode.dark.index;
    mode.value = ThemeMode.values[savedMode.clamp(0, ThemeMode.values.length - 1).toInt()];
    styleIndex.value = (prefs.getInt(_styleKey) ?? 0).clamp(0, palettes.length - 1).toInt();
  }

  static Future<void> setMode(ThemeMode value) async {
    mode.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_modeKey, value.index);
  }

  static Future<void> setStyle(int value) async {
    styleIndex.value = value.clamp(0, palettes.length - 1).toInt();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_styleKey, styleIndex.value);
  }

  static Future<void> reset() async {
    styleIndex.value = 0;
    await setStyle(0);
    await setMode(ThemeMode.dark);
  }

  static ThemeData _build({required bool light, required Color accent}) {
    final bg = Color(light ? palette.lightBg : palette.darkBg);
    final panel = Color(light ? palette.lightSurface : palette.darkSurface);
    final foreground = light ? const Color(0xFF202631) : const Color(0xFFF4F6FA);
    final mutedText = light ? const Color(0xFF667085) : const Color(0xFFADB5C2);
    final scheme = (light ? ColorScheme.light(primary: accent, secondary: Color(palette.secondary), surface: panel, onSurface: foreground) : ColorScheme.dark(primary: accent, secondary: Color(palette.secondary), surface: panel, onSurface: foreground));
    return ThemeData(
      useMaterial3: true,
      brightness: light ? Brightness.light : Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: panel,
      cardTheme: CardThemeData(color: panel, surfaceTintColor: Colors.transparent, elevation: light ? 1 : 0),
      appBarTheme: AppBarTheme(backgroundColor: panel, foregroundColor: foreground, surfaceTintColor: Colors.transparent, elevation: 0),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: panel, indicatorColor: accent.withOpacity(.15), labelTextStyle: WidgetStatePropertyAll(TextStyle(color: foreground))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: panel,
        labelStyle: TextStyle(color: mutedText), hintStyle: TextStyle(color: mutedText.withOpacity(.8)),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: mutedText.withOpacity(.25))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: mutedText.withOpacity(.25))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: accent, width: 1.5)),
      ),
      dialogTheme: DialogThemeData(backgroundColor: panel, surfaceTintColor: Colors.transparent, titleTextStyle: TextStyle(color: foreground, fontSize: 17, fontWeight: FontWeight.w800), contentTextStyle: TextStyle(color: mutedText, fontSize: 13, height: 1.8)),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: light ? const Color(0xFF292B31) : panel, contentTextStyle: const TextStyle(color: Colors.white, fontSize: 12)),
      textTheme: (light ? ThemeData.light().textTheme : ThemeData.dark().textTheme).apply(bodyColor: foreground, displayColor: foreground),
    );
  }

  static ThemeData darkTheme({required Color accent}) => _build(light: false, accent: accent);
  static ThemeData lightTheme({required Color accent}) => _build(light: true, accent: accent);
}

class SadiThemePalette {
  const SadiThemePalette({required this.name, required this.description, required this.lightBg, required this.lightSurface, required this.darkBg, required this.darkSurface, required this.accent, required this.secondary});
  final String name, description;
  final int lightBg, lightSurface, darkBg, darkSurface, accent, secondary;
}
