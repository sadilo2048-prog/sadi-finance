import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/finance_case_risk.dart';

void main() {
  group('calculateThirdOverdueRisks', () {
    final today = DateTime(2026, 12, 8);
    List<Map<String, dynamic>> baseCase({
      int overdue = 2,
      int nextDueIn = 3,
      String bank = 'بانک ملت',
    }) {
      final rows = <Map<String, dynamic>>[];
      for (var i = 0; i < overdue; i++) {
        rows.add({
          'id': 'late-$i',
          'caseId': 'case-1',
          'caseTitle': 'خودرو',
          'type': 'قسط',
          'bank': bank,
          'amount': 100,
          'paid': 0,
          'due': DateTime(2026, 12, 1 + i).toIso8601String(),
        });
      }
      rows.add({
        'id': 'next',
        'caseId': 'case-1',
        'caseTitle': 'خودرو',
        'type': 'قسط',
        'bank': bank,
        'amount': 100,
        'paid': 0,
        'due': today.add(Duration(days: nextDueIn)).toIso8601String(),
      });
      return rows;
    }

    test('warns three days before the third unpaid installment becomes overdue', () {
      final risks = calculateThirdOverdueRisks(items: baseCase(), today: today);
      expect(risks, hasLength(1));
      expect(risks.single.caseId, 'case-1');
      expect(risks.single.overdueCount, 2);
      expect(risks.single.daysUntilThirdDue, 3);
      expect(risks.single.alreadyAtThreshold, isFalse);
    });

    test('does not warn when fewer than two installments are overdue', () {
      expect(calculateThirdOverdueRisks(items: baseCase(overdue: 1), today: today), isEmpty);
    });

    test('does not warn when the next installment is more than three days away', () {
      expect(calculateThirdOverdueRisks(items: baseCase(nextDueIn: 4), today: today), isEmpty);
    });

    test('warns immediately when three installments are already overdue', () {
      final risks = calculateThirdOverdueRisks(items: baseCase(overdue: 3), today: today);
      expect(risks, hasLength(1));
      expect(risks.single.alreadyAtThreshold, isTrue);
      expect(risks.single.overdueCount, 3);
    });

    test('ignores paid installments and cases without a selected bank', () {
      final paid = baseCase()..[0]['paid'] = 100;
      expect(calculateThirdOverdueRisks(items: paid, today: today), isEmpty);
      expect(calculateThirdOverdueRisks(items: baseCase(bank: 'بدون بانک'), today: today), isEmpty);
    });

    test('keeps different case IDs separate even when bank and title match', () {
      final second = baseCase().map((row) => Map<String, dynamic>.from(row)
        ..['id'] = 'other-' + row['id'].toString()
        ..['caseId'] = 'case-2').toList();
      final risks = calculateThirdOverdueRisks(items: [...baseCase(), ...second], today: today);
      expect(risks.map((risk) => risk.caseId).toSet(), {'case-1', 'case-2'});
    });
  });
}
