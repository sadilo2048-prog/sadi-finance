import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sadi_finance/sadi_finance_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('theme mode defaults to dark for existing installations', () async {
    await SadiFinanceTheme.load();
    expect(SadiFinanceTheme.mode.value, ThemeMode.dark);
  });

  test('selected theme mode is persisted and restored', () async {
    await SadiFinanceTheme.setMode(ThemeMode.light);
    expect(SadiFinanceTheme.mode.value, ThemeMode.light);

    SadiFinanceTheme.mode.value = ThemeMode.dark;
    await SadiFinanceTheme.load();

    expect(SadiFinanceTheme.mode.value, ThemeMode.light);
  });

  test('reset restores the original dark appearance', () async {
    await SadiFinanceTheme.setMode(ThemeMode.system);
    await SadiFinanceTheme.reset();
    expect(SadiFinanceTheme.mode.value, ThemeMode.dark);
  });

  test('light and dark Material themes expose the expected brightness', () {
    const accent = Color(0xFFD6AD55);
    expect(SadiFinanceTheme.lightTheme(accent: accent).brightness, Brightness.light);
    expect(SadiFinanceTheme.darkTheme(accent: accent).brightness, Brightness.dark);
  });
}
