import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/main.dart';

void main() {
  group('DonutBreakdown regression', () {
    testWidgets('keeps same-title cases separate and opens the selected case ID', (tester) async {
      final selected = <String>[];
      const sharedLabel = 'پرونده همنام • بانک ملت';

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DonutBreakdown(
            values: const {'case-101': 1200, 'case-202': 800},
            labels: const {'case-101': sharedLabel, 'case-202': sharedLabel},
            colors: const {'case-101': Colors.blue, 'case-202': Colors.orange},
            onSelect: selected.add,
          ),
        ),
      ));

      expect(find.text(sharedLabel), findsNWidgets(2));
      await tester.tap(find.text(sharedLabel).first);
      await tester.pump();
      await tester.tap(find.text(sharedLabel).last);
      await tester.pump();

      expect(selected, ['case-101', 'case-202']);
      expect(find.text('مجموع مانده'), findsOneWidget);
    });

    testWidgets('ignores settled entries and shows a safe empty state', (tester) async {
      var selected = '';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DonutBreakdown(
            values: const {'settled-case': 0, 'negative-case': -50},
            labels: const {'settled-case': 'تسویه‌شده'},
            onSelect: (id) => selected = id,
          ),
        ),
      ));

      expect(find.text('اطلاعاتی برای نمایش نمودار وجود ندارد.'), findsOneWidget);
      expect(find.text('مجموع مانده'), findsNothing);
      expect(selected, isEmpty);
    });

    testWidgets('responds to repeated taps without losing case identity', (tester) async {
      final selected = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DonutBreakdown(
            values: const {'case-a': 500, 'case-b': 300},
            labels: const {'case-a': 'پرونده الف', 'case-b': 'پرونده ب'},
            onSelect: selected.add,
          ),
        ),
      ));

      final first = find.text('پرونده الف');
      await tester.tap(first);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(first);
      await tester.pump(const Duration(milliseconds: 50));

      expect(selected, ['case-a', 'case-a']);
    });
  });
}
