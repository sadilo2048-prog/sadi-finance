import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/finance_section.dart';
import 'package:sadi_finance/finance_sections_manager.dart';

void main() {
  testWidgets('adds a section and saves its selected icon', (tester) async {
    List<FinanceSection>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FinanceSectionsManager(
          initialSections: FinanceSection.defaults(),
          onSave: (sections) async => saved = sections,
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('add-finance-section')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('finance-section-name')), 'خانه');
    await tester.tap(find.byKey(const ValueKey('finance-section-icon-home')));
    await tester.tap(find.byKey(const ValueKey('confirm-finance-section')));
    await tester.pumpAndSettle();
    expect(find.text('خانه'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('save-finance-sections')));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.last.name, 'خانه');
    expect(saved!.last.iconKey, 'home');
  });

  testWidgets('renames a section without changing its stable ID', (tester) async {
    List<FinanceSection>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FinanceSectionsManager(
          initialSections: FinanceSection.defaults(),
          onSave: (sections) async => saved = sections,
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('edit-personal')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('finance-section-name')), 'خانواده');
    await tester.tap(find.byKey(const ValueKey('finance-section-icon-family')));
    await tester.tap(find.byKey(const ValueKey('confirm-finance-section')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-finance-sections')));
    await tester.pumpAndSettle();

    final renamed = saved!.singleWhere((section) => section.id == 'personal');
    expect(renamed.name, 'خانواده');
    expect(renamed.iconKey, 'family');
  });

  testWidgets('reorders sections and keeps the new order when saved', (tester) async {
    List<FinanceSection>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FinanceSectionsManager(
          initialSections: FinanceSection.defaults(),
          onSave: (sections) async => saved = sections,
        ),
      ),
    ));

    await tester.drag(find.byKey(const ValueKey('drag-work')), const Offset(0, -100));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-finance-sections')));
    await tester.pumpAndSettle();
    expect(saved!.first.id, 'work');
    expect(saved!.last.id, 'personal');
  });
}
