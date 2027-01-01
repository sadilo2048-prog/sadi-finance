import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-wide appearance mode and Material theme definitions.
/// Financial data, calculations, installment logic and synchronization are unaffected.
class SadiFinanceTheme {
  SadiFinanceTheme._();

  static const String _modeKey = 'sf_app_theme_mode';
  static final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(ThemeMode.dark);

  static bool get isLight {
    switch (mode.value) {
      case ThemeMode.light:
        return true;
      case ThemeMode.dark:
        return false;
      case ThemeMode.system:
        return WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light;
    }
  }

  static Color get background => isLight ? const Color(0xFFF3F1EA) : const Color(0xFF101010);
  static Color get surface => isLight ? const Color(0xFFFFFFFF) : const Color(0xFF1B1B1B);
  static Color get muted => isLight ? const Color(0xFF667085) : const Color(0xFF9B9B9B);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(_modeKey) ?? ThemeMode.dark.index;
    mode.value = ThemeMode.values[saved.clamp(0, ThemeMode.values.length - 1).toInt()];
  }

  static Future<void> setMode(ThemeMode value) async {
    mode.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_modeKey, value.index);
  }

  static Future<void> reset() => setMode(ThemeMode.dark);

  static ThemeData darkTheme({required Color accent}) => ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101010),
        colorScheme: ColorScheme.dark(
          primary: accent,
          secondary: accent,
          surface: const Color(0xFF1B1B1B),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1B1B1B),
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: const CardThemeData(
          color: Color(0xFF1B1B1B),
          surfaceTintColor: Colors.transparent,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF1B1B1B),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xF21B1B1B),
          contentTextStyle: const TextStyle(color: Colors.white, fontSize: 12, height: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
            side: BorderSide(color: accent.withOpacity(.34), width: 1),
          ),
          elevation: 12,
          insetPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF1B1B1B),
          surfaceTintColor: Colors.transparent,
          elevation: 18,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: accent.withOpacity(.28), width: 1),
          ),
          titleTextStyle: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
          contentTextStyle: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.8),
          actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        ),
        visualDensity: VisualDensity.standard,
        useMaterial3: true,
      );

  static ThemeData lightTheme({required Color accent}) => ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF3F1EA),
        colorScheme: ColorScheme.light(
          primary: accent,
          secondary: accent,
          surface: Colors.white,
          onSurface: const Color(0xFF202124),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFFFFFFF),
          foregroundColor: Color(0xFF202124),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        cardTheme: const CardThemeData(
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          labelStyle: const TextStyle(color: Color(0xFF667085)),
          hintStyle: const TextStyle(color: Color(0xFF98A2B3)),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFD0D5DD)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFD0D5DD)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent, width: 1.5),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF292B31),
          contentTextStyle: const TextStyle(color: Colors.white, fontSize: 12, height: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
            side: BorderSide(color: accent.withOpacity(.34), width: 1),
          ),
          elevation: 12,
          insetPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 18,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: accent.withOpacity(.28), width: 1),
          ),
          titleTextStyle: const TextStyle(color: Color(0xFF202124), fontSize: 17, fontWeight: FontWeight.w800),
          contentTextStyle: const TextStyle(color: Color(0xFF475467), fontSize: 13, height: 1.8),
          actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        ),
        textTheme: ThemeData.light().textTheme.apply(
          bodyColor: const Color(0xFF202124),
          displayColor: const Color(0xFF202124),
        ),
        visualDensity: VisualDensity.standard,
        useMaterial3: true,
      );
}
