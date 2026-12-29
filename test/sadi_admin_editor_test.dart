import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sadi_finance/sadi_admin_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SadiAdminEditor.themePreset.value = 0;
    SadiAdminEditor.textScale.value = 1.08;
    SadiAdminEditor.compactDensity.value = false;
  });

  test('loads persisted appearance settings with safe bounds', () async {
    SharedPreferences.setMockInitialValues({
      'sf_admin_theme_preset': 99,
      'sf_admin_text_scale': 1.8,
      'sf_admin_compact_density': true,
    });

    await SadiAdminEditor.load();

    expect(SadiAdminEditor.themePreset.value, SadiAdminEditor.accents.length - 1);
    expect(SadiAdminEditor.textScale.value, 1.30);
    expect(SadiAdminEditor.compactDensity.value, isTrue);
  });

  test('reset restores defaults and clears persisted appearance settings', () async {
    SharedPreferences.setMockInitialValues({
      'sf_admin_theme_preset': 2,
      'sf_admin_text_scale': 1.2,
      'sf_admin_compact_density': true,
    });
    await SadiAdminEditor.load();

    await SadiAdminEditor.reset();

    expect(SadiAdminEditor.themePreset.value, 0);
    expect(SadiAdminEditor.textScale.value, 1.08);
    expect(SadiAdminEditor.compactDensity.value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('sf_admin_theme_preset'), isFalse);
    expect(prefs.containsKey('sf_admin_text_scale'), isFalse);
    expect(prefs.containsKey('sf_admin_compact_density'), isFalse);
  });
}
