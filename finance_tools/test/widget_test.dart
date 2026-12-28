import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance_tools/main.dart';

void main() {
  testWidgets('Sadi Finance Tools dashboard loads', (tester) async {
    await tester.pumpWidget(const SadiFinanceToolsApp());
    expect(find.text('Sadi Finance Tools'), findsOneWidget);
    expect(find.text('مرکز کنترل توسعه'), findsOneWidget);
  });
}
