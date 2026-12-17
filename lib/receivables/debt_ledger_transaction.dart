import 'package:shamsi_date/shamsi_date.dart';

/// Immutable history event for the independent debt/receivable ledger.
///
/// Store the instant in UTC and also retain the timezone name and offset that
/// were active when the user recorded the event. The offset preserves the
/// original local calendar date and weekday on every synced device.
enum DebtLedgerEventType {
  debtCreated,
  receivableCreated,
  payment,
  collection,
  overpayment,
  reversal,
  adjustment,
}

class DebtLedgerTransaction {
  const DebtLedgerTransaction({
    required this.id,
    required this.caseId,
    required this.type,
    required this.amount,
    required this.occurredAtUtc,
    required this.timeZoneName,
    required this.utcOffsetMinutes,
    this.entryId,
    this.note = '',
    this.reversesTransactionId,
  })  : assert(amount > 0),
        assert(utcOffsetMinutes >= -840 && utcOffsetMinutes <= 840);

  final String id;
  final String caseId;
  final String? entryId;
  final DebtLedgerEventType type;
  final int amount;
  final DateTime occurredAtUtc;
  final String timeZoneName;
  final int utcOffsetMinutes;
  final String note;
  final String? reversesTransactionId;

  /// Wall-clock time at the location where the transaction was recorded.
  /// It is intentionally reconstructed from the stored offset, not the
  /// viewing device's current timezone.
  DateTime get recordedLocalTime {
    final utc = occurredAtUtc.toUtc();
    return DateTime.utc(
      utc.year,
      utc.month,
      utc.day,
      utc.hour,
      utc.minute,
      utc.second,
      utc.millisecond,
      utc.microsecond,
    ).add(Duration(minutes: utcOffsetMinutes));
  }

  String get weekdayName {
    const names = <String>[
      'دوشنبه',
      'سه‌شنبه',
      'چهارشنبه',
      'پنجشنبه',
      'جمعه',
      'شنبه',
      'یکشنبه',
    ];
    return names[recordedLocalTime.weekday - DateTime.monday];
  }

  String get jalaliDate {
    final date = Jalali.fromDateTime(recordedLocalTime);
    return _toPersianDigits(
      '${date.year.toString().padLeft(4, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.day.toString().padLeft(2, '0')}',
    );
  }

  String get recordedTime {
    final local = recordedLocalTime;
    return _toPersianDigits(
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}:'
      '${local.second.toString().padLeft(2, '0')}',
    );
  }

  String get displayDateTime => '$weekdayName، $jalaliDate - $recordedTime';

  Map<String, dynamic> toCloudRow() => <String, dynamic>{
        'client_id': id,
        'case_client_id': caseId,
        'entry_client_id': entryId,
        'transaction_type': type.name,
        'amount': amount,
        'occurred_at': occurredAtUtc.toUtc().toIso8601String(),
        'occurred_timezone': timeZoneName,
        'occurred_offset_minutes': utcOffsetMinutes,
        'note': note,
        'reverses_transaction_client_id': reversesTransactionId,
      };

  static DebtLedgerTransaction fromCloudRow(Map<String, dynamic> row) {
    final rawType = row['transaction_type']?.toString() ?? '';
    final type = DebtLedgerEventType.values.firstWhere(
      (value) => value.name == rawType,
      orElse: () => throw FormatException('Unknown debt event type: $rawType'),
    );
    final rawDate = row['occurred_at']?.toString();
    if (rawDate == null || rawDate.isEmpty) {
      throw const FormatException('A debt event must include occurred_at.');
    }
    return DebtLedgerTransaction(
      id: row['client_id'].toString(),
      caseId: row['case_client_id'].toString(),
      entryId: row['entry_client_id']?.toString(),
      type: type,
      amount: (row['amount'] as num).round(),
      occurredAtUtc: DateTime.parse(rawDate).toUtc(),
      timeZoneName: (row['occurred_timezone'] ?? 'UTC').toString(),
      utcOffsetMinutes:
          (row['occurred_offset_minutes'] as num?)?.round() ?? 0,
      note: (row['note'] ?? '').toString(),
      reversesTransactionId:
          row['reverses_transaction_client_id']?.toString(),
    );
  }
}

String _toPersianDigits(String value) {
  const latin = '0123456789';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  return value.split('').map((character) {
    final index = latin.indexOf(character);
    return index < 0 ? character : persian[index];
  }).join();
}
