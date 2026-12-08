import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/finance_section.dart';

void main() {
  group('FinanceSection', () {
    test('provides the existing personal and work sections by default', () {
      final sections = FinanceSection.defaults();
      expect(sections.map((section) => section.name).toList(), ['شخصی', 'کاری']);
      expect(sections.map((section) => section.id).toSet().length, 2);
    });

    test('round trips stable ID, name and icon key through JSON', () {
      const section = FinanceSection(id: 'home', name: 'خانه', iconKey: 'home');
      final restored = FinanceSection.fromJson(section.toJson());
      expect(restored.id, 'home');
      expect(restored.name, 'خانه');
      expect(restored.iconKey, 'home');
    });

    test('falls back safely when an unknown icon key is loaded', () {
      final restored = FinanceSection.fromJson({
        'id': 'legacy',
        'name': 'قدیمی',
        'icon': 'not-in-catalog',
      });
      expect(restored.iconKey, 'not-in-catalog');
      expect(financeSectionIcon(restored.iconKey), Icons.category_outlined);
    });
  });
}
