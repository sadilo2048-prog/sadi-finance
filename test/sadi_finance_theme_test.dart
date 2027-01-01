import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sadi_finance/sadi_finance_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SadiFinanceTheme.mode.value = ThemeMode.dark;
    SadiFinanceTheme.styleIndex.value = 0;
  });

  test('provides six distinct visual identities', () {
    expect(SadiFinanceTheme.palettes, hasLength(6));
    expect(SadiFinanceTheme.palettes.map((p) => p.name).toSet(), hasLength(6));
    expect(SadiFinanceTheme.palettes.map((p) => p.accent).toSet(), hasLength(6));
  });

  test('persists selected style and display mode', () async {
    await SadiFinanceTheme.setStyle(4);
    await SadiFinanceTheme.setMode(ThemeMode.light);
    SadiFinanceTheme.styleIndex.value = 0;
    SadiFinanceTheme.mode.value = ThemeMode.dark;
    await SadiFinanceTheme.load();
    expect(SadiFinanceTheme.styleIndex.value, 4);
    expect(SadiFinanceTheme.mode.value, ThemeMode.light);
    expect(SadiFinanceTheme.isLight, isTrue);
  });

  test('light and dark themes use selected palette surfaces', () async {
    await SadiFinanceTheme.setStyle(3);
    final light = SadiFinanceTheme.lightTheme(accent: SadiFinanceTheme.accent);
    final dark = SadiFinanceTheme.darkTheme(accent: SadiFinanceTheme.accent);
    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(light.scaffoldBackgroundColor, Color(SadiFinanceTheme.palette.lightBg));
    expect(dark.scaffoldBackgroundColor, Color(SadiFinanceTheme.palette.darkBg));
    expect(light.colorScheme.primary, SadiFinanceTheme.accent);
    expect(dark.colorScheme.primary, SadiFinanceTheme.accent);
  });
}
