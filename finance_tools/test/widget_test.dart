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

  testWidgets('Global test feedback button stays visible on every main tab', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadiFinanceToolsApp());
    expect(find.text('گزارش تست'), findsOneWidget);

    for (final tab in ['مدیریت', 'بازخورد', 'تنظیمات', 'خانه']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(find.text('گزارش تست'), findsOneWidget, reason: 'Missing on $tab tab');
    }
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
    expect(find.text('بررسی اتصال، شاخه‌ها و ساخت‌های اخیر'), findsOneWidget);

    // These actions are lower in the admin ListView and may not be built
    // until the test scrolls them into the viewport.
    final repositoryBrowser = find.text('باز کردن مرورگر فایل و ویرایشگر');
    await tester.scrollUntilVisible(repositoryBrowser, 240);
    expect(repositoryBrowser, findsOneWidget);

    final workflowCenter = find.text('مرکز ساخت و آزمایش APK');
    await tester.scrollUntilVisible(workflowCenter, 240);
    expect(workflowCenter, findsOneWidget);
  });

  testWidgets('Settings retain secure token configuration', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadiFinanceToolsApp());
    await tester.tap(find.text('تنظیمات'));
    await tester.pumpAndSettle();

    expect(find.text('اتصال GitHub'), findsOneWidget);
    expect(find.textContaining('Contents: Read and write'), findsOneWidget);
    expect(find.text('توکن هنوز تنظیم نشده'), findsOneWidget);
  });
}
