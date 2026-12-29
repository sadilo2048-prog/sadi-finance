import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/sadi_global_admin.dart';

void main() {
  group('SadiAdminRegistry', () {
    test('exposes main application modules to observe mode', () {
      final modules = SadiAdminRegistry.search('', level: SadiAdminAccessLevel.observe);
      final ids = modules.map((module) => module.id).toSet();
      expect(ids, containsAll(['dashboard', 'installments', 'debts', 'reports', 'sadi-ai']));
      expect(ids, isNot(contains('developer')));
      expect(ids, isNot(contains('diagnostics')));
    });

    test('global search finds bank SMS module', () {
      final modules = SadiAdminRegistry.search('پیامک', level: SadiAdminAccessLevel.manage);
      expect(modules.map((module) => module.id), contains('bank-sms'));
    });

    test('developer-only modules appear only in developer mode', () {
      final observe = SadiAdminRegistry.search('مرکز توسعه', level: SadiAdminAccessLevel.observe);
      final developer = SadiAdminRegistry.search('مرکز توسعه', level: SadiAdminAccessLevel.developer);
      expect(observe, isEmpty);
      expect(developer.map((module) => module.id), contains('developer'));
    });

    test('installments module remains explicitly protected', () {
      final module = SadiAdminRegistry.modules.firstWhere((item) => item.id == 'installments');
      expect(module.status, SadiAdminModuleStatus.protected);
      expect(module.tabIndex, 1);
    });
  });
}
