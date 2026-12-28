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

    expect(find.text('مرکز فرماندهی Sadi Finance'), findsOneWidget);
    expect(find.textContaining('work/finance-tools-2026-12-28'), findsOneWidget);
    expect(find.textContaining('main — خارج از محدوده ویرایش ابزار'), findsOneWidget);
    expect(find.textContaining('finance-tools — خارج از محدوده ویرایش ابزار'), findsOneWidget);
    expect(find.text('بررسی اتصال، شاخه‌ها و ساخت‌های اخیر'), findsOneWidget);\n    expect(find.text('باز کردن مرورگر فایل و ویرایشگر'), findsOneWidget);\n    expect(find.text('مرکز ساخت و آزمایش APK'), findsOneWidget);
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
