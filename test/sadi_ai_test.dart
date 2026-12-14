import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/sadi_ai.dart';

void main() {
  group('SadiAiEngine offline analysis', () {
    final today = DateTime.now();
    final dueSoon = DateTime(today.year, today.month, today.day + 3).toIso8601String();
    final overdueDate = DateTime(today.year, today.month, today.day - 4).toIso8601String();

    late SadiAiEngine engine;
    setUp(() {
      engine = SadiAiEngine(
        items: [
          {'id': '1', 'title': 'قسط خودرو', 'type': 'قسط', 'amount': 1000000, 'paid': 200000, 'due': dueSoon, 'bank': 'بانک ملت'},
          {'id': '2', 'title': 'بدهی فروشگاه', 'type': 'بدهی', 'amount': 500000, 'paid': 0, 'due': overdueDate, 'bank': 'بانک ملی'},
          {'id': '3', 'title': 'تسویه‌شده', 'type': 'قسط', 'amount': 300000, 'paid': 300000, 'due': dueSoon, 'bank': 'بانک ملت'},
        ],
        history: [
          {'id': '1', 'title': 'پرداخت قسط', 'amount': 100000, 'date': DateTime(today.year, today.month, 2).toIso8601String()},
          {'id': '1', 'title': 'پرداخت قسط', 'amount': 250000, 'date': DateTime(today.year, today.month - 1, 2).toIso8601String()},
        ],
      );
    });

    test('calculates remaining balance without counting paid amount twice', () {
      expect(engine.totalRemaining, 1300000);
      expect(engine.installmentRemaining, 800000);
      expect(engine.debtRemaining, 500000);
    });

    test('detects overdue and near-due records', () {
      expect(engine.overdue.length, 1);
      expect(engine.dueSoon.length, 1);
      expect(engine.nextThirtyDaysAmount, 800000);
    });

    test('answers balance and priority questions in Persian', () {
      expect(engine.answer('مانده کل بدهی من چقدر است؟'), contains('۱.۳۰۰.۰۰۰'));
      expect(engine.answer('کدام را اول پرداخت کنم؟'), contains('بدهی فروشگاه'));
      expect(engine.answer('کدام موارد تأخیر دارند؟'), contains('تعداد موارد دارای تأخیر: ۱'));
    });

    test('monthly payment totals use payment history dates', () {
      expect(engine.currentMonthPayments, 100000);
      expect(engine.previousMonthPayments, 250000);
    });
  });
}
