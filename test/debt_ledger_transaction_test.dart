import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/receivables/debt_ledger_transaction.dart';

void main() {
  group('DebtLedgerTransaction history date', () {
    test('keeps the original weekday when UTC crosses local midnight', () {
      final transaction = DebtLedgerTransaction(
        id: 'tx-1',
        caseId: 'case-1',
        type: DebtLedgerEventType.payment,
        amount: 125000,
        occurredAtUtc: DateTime.utc(2026, 12, 16, 21, 30, 45),
        timeZoneName: 'Asia/Tehran',
        utcOffsetMinutes: 210,
      );

      expect(transaction.weekdayName, 'پنجشنبه');
      expect(transaction.jalaliDate, '۱۴۰۵/۰۹/۲۶');
      expect(transaction.recordedTime, '۰۱:۰۰:۴۵');
      expect(transaction.displayDateTime, 'پنجشنبه، ۱۴۰۵/۰۹/۲۶ - ۰۱:۰۰:۴۵');
    });

    test('serializes the timestamp, timezone and offset for cloud sync', () {
      final transaction = DebtLedgerTransaction(
        id: 'tx-2',
        caseId: 'case-2',
        entryId: 'entry-2',
        type: DebtLedgerEventType.reversal,
        amount: 50000,
        occurredAtUtc: DateTime.utc(2026, 12, 17, 8),
        timeZoneName: 'Europe/Zurich',
        utcOffsetMinutes: 60,
        note: 'اصلاح پرداخت',
        reversesTransactionId: 'tx-original',
      );

      final row = transaction.toCloudRow();
      final restored = DebtLedgerTransaction.fromCloudRow(row);

      expect(row['occurred_timezone'], 'Europe/Zurich');
      expect(row['occurred_offset_minutes'], 60);
      expect(restored.id, transaction.id);
      expect(restored.caseId, transaction.caseId);
      expect(restored.entryId, transaction.entryId);
      expect(restored.type, DebtLedgerEventType.reversal);
      expect(restored.amount, 50000);
      expect(restored.occurredAtUtc, transaction.occurredAtUtc);
      expect(restored.weekdayName, transaction.weekdayName);
      expect(restored.displayDateTime, transaction.displayDateTime);
      expect(restored.reversesTransactionId, 'tx-original');
      expect(restored.note, 'اصلاح پرداخت');
    });

    test('rejects unknown event types instead of silently changing history', () {
      expect(
        () => DebtLedgerTransaction.fromCloudRow({
          'client_id': 'tx-3',
          'case_client_id': 'case-3',
          'transaction_type': 'unknown',
          'amount': 100,
          'occurred_at': '2026-12-17T08:00:00Z',
        }),
        throwsFormatException,
      );
    });
  });
}
