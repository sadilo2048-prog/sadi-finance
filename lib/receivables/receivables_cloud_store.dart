import 'package:supabase_flutter/supabase_flutter.dart';

/// Cloud-only gateway for the independent debt/receivable ledger.
///
/// This gateway deliberately uses its own tables and does not read or write
/// finance_items or payment_history. Local persistence and conflict resolution
/// remain the responsibility of the debt/receivable repository.
class ReceivablesCloudStore {
  ReceivablesCloudStore(this._client);

  final SupabaseClient _client;

  String get _userId {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('برای همگام‌سازی طلب‌ها ابتدا وارد حساب شوید.');
    }
    return user.id;
  }

  /// Uploads parent receivable rows. Each row must include a stable client_id.
  /// Rows are always scoped to the currently authenticated user.
  Future<void> uploadReceivables(
    List<Map<String, dynamic>> receivables,
  ) async {
    if (receivables.isEmpty) return;
    final userId = _userId;
    final rows = receivables.map((source) {
      final row = Map<String, dynamic>.from(source);
      final clientId = row['client_id']?.toString().trim() ?? '';
      if (clientId.isEmpty) {
        throw ArgumentError('هر طلب باید شناسه پایدار client_id داشته باشد.');
      }
      row['user_id'] = userId;
      return row;
    }).toList(growable: false);

    for (var start = 0; start < rows.length; start += 100) {
      final end = (start + 100 < rows.length) ? start + 100 : rows.length;
      await _client
          .from('debt_receivables')
          .upsert(rows.sublist(start, end), onConflict: 'user_id,client_id');
    }
  }

  /// Uploads transaction history after its parent receivables exist remotely.
  Future<void> uploadTransactions(
    List<Map<String, dynamic>> transactions,
  ) async {
    if (transactions.isEmpty) return;
    final userId = _userId;
    final rows = transactions.map((source) {
      final row = Map<String, dynamic>.from(source);
      final clientId = row['client_id']?.toString().trim() ?? '';
      final parentId = row['receivable_client_id']?.toString().trim() ?? '';
      if (clientId.isEmpty || parentId.isEmpty) {
        throw ArgumentError(
          'هر تراکنش طلب باید شناسه پایدار خودش و شناسه پرونده طلب را داشته باشد.',
        );
      }
      row['user_id'] = userId;
      return row;
    }).toList(growable: false);

    for (var start = 0; start < rows.length; start += 100) {
      final end = (start + 100 < rows.length) ? start + 100 : rows.length;
      await _client
          .from('debt_receivable_transactions')
          .upsert(rows.sublist(start, end), onConflict: 'user_id,client_id');
    }
  }

  Future<List<Map<String, dynamic>>> downloadReceivables() async {
    final rows = await _client
        .from('debt_receivables')
        .select()
        .eq('user_id', _userId)
        .order('updated_at');
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> downloadTransactions() async {
    final rows = await _client
        .from('debt_receivable_transactions')
        .select()
        .eq('user_id', _userId)
        .order('updated_at');
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }
}
