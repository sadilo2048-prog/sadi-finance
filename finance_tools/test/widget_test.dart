import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sadi_finance_tools/main.dart';

void main() {
  testWidgets('Sadi Finance Tools dashboard loads', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadiFinanceToolsApp());
    expect(find.text('Sadi Finance Tools'), findsOneWidget);
    expect(find.text('مرکز کنترل توسعه'), findsOneWidget);
  });

  testWidgets('Admin console shows the fixed work target and protected refs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadiFinanceToolsApp());
    await tester.tap(find.text('مدیریت'));
    await tester.pumpAndSettle();

    expect(find.text('جعبه‌ابزار مدیریتی'), findsOneWidget);
    expect(find.textContaining('work/finance-tools-2026-12-28'), findsOneWidget);
    expect(find.textContaining('main — در ابزار، مقصد نوشتن نیست'), findsOneWidget);
    expect(find.textContaining('finance-tools — در ابزار، مقصد نوشتن نیست'), findsOneWidget);
    expect(find.text('بررسی دسترسی مخزن و شاخه کاری'), findsOneWidget);
  });

  testWidgets('Settings retain secure token configuration', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadiFinanceToolsApp());
    await tester.tap(find.text('تنظیمات'));
    await tester.pumpAndSettle();

    expect(find.text('تنظیم ارسال بازخورد'), findsOneWidget);
    expect(find.textContaining('Contents: Read and write'), findsOneWidget);
    expect(find.text('توکن هنوز تنظیم نشده'), findsOneWidget);
  });
}
