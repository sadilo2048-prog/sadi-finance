import 'package:supabase_flutter/supabase_flutter.dart';

/// Cloud gateway for the standalone debt/receivable ledger.
///
/// This class touches only debt_cases, debt_case_entries and
/// debt_case_transactions. It never accesses installment or legacy finance
/// tables. Parent rows must be uploaded before their child rows.
class DebtLedgerCloudStore {
  DebtLedgerCloudStore(this._client);

  final SupabaseClient _client;

  String get _userId {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('برای همگام‌سازی بدهی و طلب ابتدا وارد حساب شوید.');
    }
    return user.id;
  }

  Future<void> uploadCases(List<Map<String, dynamic>> source) async {
    if (source.isEmpty) return;
    final userId = _userId;
    final rows = source.map((item) {
      final row = Map<String, dynamic>.from(item);
      _requireId(row, 'client_id');
      _requireId(row, 'party_client_id');
      row['user_id'] = userId;
      return row;
    }).toList(growable: false);
    await _upsertBatches('debt_cases', rows);
  }

  Future<void> uploadEntries(List<Map<String, dynamic>> source) async {
    if (source.isEmpty) return;
    final userId = _userId;
    final rows = source.map((item) {
      final row = Map<String, dynamic>.from(item);
      _requireId(row, 'client_id');
      _requireId(row, 'case_client_id');
      row['user_id'] = userId;
      return row;
    }).toList(growable: false);
    await _upsertBatches('debt_case_entries', rows);
  }

  /// History events are immutable. Repeated sync uploads are idempotent and
  /// must never overwrite the original amount, timestamp or timezone.
  Future<void> uploadTransactions(List<Map<String, dynamic>> source) async {
    if (source.isEmpty) return;
    final userId = _userId;
    final rows = source.map((item) {
      final row = Map<String, dynamic>.from(item);
      _requireId(row, 'client_id');
      _requireId(row, 'case_client_id');
      final occurredAt = row['occurred_at']?.toString() ?? '';
      if (occurredAt.isEmpty) {
        throw ArgumentError('هر رویداد مالی باید زمان دقیق occurred_at داشته باشد.');
      }
      final offset = (row['occurred_offset_minutes'] as num?)?.round() ?? 0;
      if (offset < -840 || offset > 840) {
        throw ArgumentError('اختلاف ساعت ثبت تراکنش معتبر نیست.');
      }
      final zone = row['occurred_timezone']?.toString().trim() ?? '';
      if (zone.isEmpty) {
        throw ArgumentError('منطقه زمانی ثبت تراکنش الزامی است.');
      }
      row['user_id'] = userId;
      return row;
    }).toList(growable: false);

    for (var start = 0; start < rows.length; start += 100) {
      final end = (start + 100 < rows.length) ? start + 100 : rows.length;
      await _client.from('debt_case_transactions').upsert(
            rows.sublist(start, end),
            onConflict: 'user_id,client_id',
            ignoreDuplicates: true,
          );
    }
  }

  Future<void> _upsertBatches(
    String table,
    List<Map<String, dynamic>> rows,
  ) async {
    for (var start = 0; start < rows.length; start += 100) {
      final end = (start + 100 < rows.length) ? start + 100 : rows.length;
      await _client.from(table).upsert(
            rows.sublist(start, end),
            onConflict: 'user_id,client_id',
          );
    }
  }

  Future<List<Map<String, dynamic>>> downloadCases() =>
      _download('debt_cases');

  Future<List<Map<String, dynamic>>> downloadEntries() =>
      _download('debt_case_entries');

  Future<List<Map<String, dynamic>>> downloadTransactions() =>
      _download('debt_case_transactions');

  Future<List<Map<String, dynamic>>> _download(String table) async {
    final rows = await _client
        .from(table)
        .select()
        .eq('user_id', _userId)
        .order('updated_at');
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  void _requireId(Map<String, dynamic> row, String key) {
    if ((row[key]?.toString().trim() ?? '').isEmpty) {
      throw ArgumentError('فیلد $key برای همگام‌سازی الزامی است.');
    }
  }
}
