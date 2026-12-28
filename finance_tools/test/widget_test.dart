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

  testWidgets('GitHub tab offers a manual connection diagnostic', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadiFinanceToolsApp());
    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();

    expect(find.text('آزمایش اتصال و مجوزهای GitHub'), findsOneWidget);
    expect(find.text('توکن هنوز تنظیم نشده'), findsOneWidget);
  });
}
