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

  testWidgets('Settings explain feedback-only GitHub permissions', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadiFinanceToolsApp());
    await tester.tap(find.text('تنظیمات'));
    await tester.pumpAndSettle();

    expect(find.text('تنظیم ارسال بازخورد'), findsOneWidget);
    expect(find.textContaining('Contents: Read and write'), findsOneWidget);
    expect(find.textContaining('Issues، Actions و Secrets لازم نیست'), findsOneWidget);
    expect(find.text('توکن هنوز تنظیم نشده'), findsOneWidget);
  });
}
