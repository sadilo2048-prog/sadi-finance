import 'package:supabase_flutter/supabase_flutter.dart';
import '../finance_sync_classification.dart';

/// Mirrors only debt/receivable data into the independent ledger tables.
/// Installments and the legacy finance tables are intentionally out of scope.
class DebtLedgerSyncAdapter {
  DebtLedgerSyncAdapter(this.client);

  final SupabaseClient client;

  Future<DebtLedgerSyncResult> sync({
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> history,
    required Set<String> deletedItemIds,
    Set<String> archivedCaseIds = const <String>{},
    Set<String> restoredCaseIds = const <String>{},
    Set<String> deletedCaseIds = const <String>{},
  }) async {
    final user = client.auth.currentUser;
    if (user == null) {
      throw StateError('برای همگام‌سازی دفتر بدهی و طلب ابتدا وارد حساب شوید.');
    }
    // Read remote case tombstones first; a stale device must never resurrect
    // a case that another device has already closed and hidden.
    final initialRemoteCases = await client.from('debt_cases')
      .select('client_id,deleted_at')
      .eq('user_id', user.id);
    for (final raw in initialRemoteCases as List) {
      final row = Map<String, dynamic>.from(raw as Map);
      if (row['deleted_at'] != null) {
        deletedCaseIds.add(row['client_id'].toString());
      }
    }
    // The legacy finance_items table does not carry direction. Restore the
    // receivable marker from the independent ledger before uploading stale
    // rows from another device, so a credit can never be reclassified as debt.
    final initialRemoteEntries = await client.from('debt_case_entries')
      .select('client_id,direction,deleted_at')
      .eq('user_id', user.id);
    final remoteEntryById = <String, Map<String, dynamic>>{
      for (final raw in initialRemoteEntries)
        Map<String, dynamic>.from(raw as Map)['client_id'].toString():
          Map<String, dynamic>.from(raw as Map),
    };
    for (final item in items) {
      // A legacy installment must never be reclassified by a debt-ledger row.
      if (item['type'] == 'قسط') continue;
      final remote = remoteEntryById[item['id']?.toString() ?? ''];
      if (remote == null || remote['deleted_at'] != null) continue;
      if (remote['direction'] == 'receivable') {
        item['type'] = 'طلب';
        item['direction'] = 'receivable';
        item['kind'] = 'طلب';
      } else if (item['type'] == 'طلب') {
        item['type'] = 'بدهی';
        item['direction'] = 'payable';
        item.remove('kind');
      }
    }
    final deletedDebtEntryIds = debtLedgerDeletedEntryIds(
      deletedItemIds,
      remoteEntryById.keys,
    );
    final debtItems = items.where((item) =>
      isDebtLedgerItemType(item['type']) &&
      !deletedDebtEntryIds.contains(item['id']?.toString() ?? '')
    ).toList(growable: false);

    final groups = <String, List<Map<String, dynamic>>>{};
    for (final item in debtItems) {
      final caseId = (item['caseId'] ?? item['id']).toString();
      if (caseId.isEmpty) continue;
      groups.putIfAbsent(caseId, () => <Map<String, dynamic>>[]).add(item);
    }

    final cases = <Map<String, dynamic>>[];
    final entries = <Map<String, dynamic>>[];
    final transactions = <Map<String, dynamic>>[];
    final now = DateTime.now().toUtc().toIso8601String();

    for (final group in groups.entries) {
      final caseId = group.key;
      final rows = group.value;
      final first = rows.first;
      final isSettled = rows.every((item) =>
        ((item['paid'] as num?)?.round() ?? 0) >=
        ((item['amount'] as num?)?.round() ?? 0)
      );
      final title = (first['caseTitle'] ?? first['bankTitle'] ?? first['title'] ?? 'پرونده').toString();
      cases.add({
        'client_id': caseId,
        'party_client_id': caseId,
        'party_name': title,
        'status': deletedCaseIds.contains(caseId) || restoredCaseIds.contains(caseId)
          ? 'active'
          : (archivedCaseIds.contains(caseId) || isSettled ? 'archived' : 'active'),
        'archived_at': archivedCaseIds.contains(caseId) || (isSettled && !restoredCaseIds.contains(caseId)) ? now : null,
        'deleted_at': deletedCaseIds.contains(caseId) ? now : null,
        'updated_at': now,
      });

      for (final item in rows) {
        final itemId = item['id'].toString();
        final amount = (item['amount'] as num).round();
        final paid = ((item['paid'] as num?)?.round() ?? 0).clamp(0, amount);
        entries.add({
          'client_id': itemId,
          'case_client_id': caseId,
          'direction': (item['direction'] == 'receivable' || item['kind'] == 'طلب') ? 'receivable' : 'payable',
          'title': (item['title'] ?? title).toString(),
          'amount': amount,
          'settled_amount': paid,
          'updated_at': now,
        });

        final isReceivable = item['direction'] == 'receivable' ||
            item['kind'] == 'طلب' || item['type'] == 'طلب';
        for (final payment in history.where((entry) =>
          entry['id']?.toString() == itemId &&
          ((entry['amount'] as num?)?.round() ?? 0) > 0
        )) {
          final paymentAmount = (payment['amount'] as num).round();
          final existingEvent = (payment['event_type'] ?? '').toString();
          final existingCloudId = (payment['cloud_id'] ?? '').toString();
          if (isReceivable) {
            payment['direction'] = 'receivable';
            payment['event_type'] = existingEvent.isNotEmpty
                ? existingEvent
                : (existingCloudId.endsWith('_created') ||
                    payment['title'].toString().contains('ثبت طلب ناشی از مازاد پرداخت')
                    ? 'receivableCreated'
                    : 'collection');
          } else {
            payment['direction'] = 'payable';
            payment['event_type'] = existingEvent.isNotEmpty ? existingEvent : 'payment';
          }
          final parsed = DateTime.parse(payment['date'].toString());
          final utc = parsed.toUtc();
          final stableId = (payment['cloud_id'] ??
            '${itemId}_${utc.toIso8601String()}_${paymentAmount}').toString();
          transactions.add({
            'client_id': stableId,
            'case_client_id': caseId,
            'entry_client_id': itemId,
            'transaction_type': payment['event_type'] == 'receivableCreated'
              ? 'receivable_created'
              : (payment['event_type'] == 'debtCreated'
                  ? 'debt_created'
                  : (payment['event_type'] == 'reversal'
                      ? 'reversal'
                      : (payment['event_type'] == 'overpayment'
                          ? 'overpayment'
                          : (isReceivable ? 'collection' : 'payment')))),
            'amount': paymentAmount,
            'occurred_at': utc.toIso8601String(),
            'occurred_timezone': parsed.isUtc ? 'UTC' : DateTime.now().timeZoneName,
            'occurred_offset_minutes': parsed.timeZoneOffset.inMinutes,
            'note': _transactionNote(payment),
          });
          final reversedAt = payment['reversed_at'];
          if (reversedAt != null) {
            final reversalTime = DateTime.parse(reversedAt.toString());
            transactions.add({
              'client_id': '${stableId}_reversal',
              'case_client_id': caseId,
              'entry_client_id': itemId,
              'transaction_type': 'reversal',
              'amount': paymentAmount,
              'occurred_at': reversalTime.toUtc().toIso8601String(),
              'occurred_timezone': reversalTime.isUtc ? 'UTC' : DateTime.now().timeZoneName,
              'occurred_offset_minutes': reversalTime.timeZoneOffset.inMinutes,
              'note': 'برگشت پرداخت',
              'reverses_transaction_client_id': stableId,
            });
          }
        }
      }
    }

    for (final row in cases) { row['user_id'] = user.id; }
    for (final row in entries) { row['user_id'] = user.id; }
    for (final row in transactions) { row['user_id'] = user.id; }
    await _upsert('debt_cases', cases);
    await _upsert('debt_case_entries', entries);
    await _insertImmutableTransactions(transactions);

    // Propagate item-level tombstones into the independent ledger without
    // physically deleting any financial history.
    if (deletedDebtEntryIds.isNotEmpty) {
      await client.from('debt_case_entries').update({'deleted_at': now})
        .eq('user_id', user.id).inFilter('client_id', deletedDebtEntryIds.toList());
    }
    if (deletedCaseIds.isNotEmpty) {
      await client.from('debt_case_entries').update({'deleted_at': now})
        .eq('user_id', user.id).inFilter('case_client_id', deletedCaseIds.toList());
    }

    // Read-after-write verification: a successful upload is not reported until
    // all three independent datasets can be read back for this account.
    final remoteCases = await client.from('debt_cases')
      .select('client_id,status,deleted_at')
      .eq('user_id', user.id);
    final remoteEntries = await client.from('debt_case_entries')
      .select('client_id,case_client_id,deleted_at')
      .eq('user_id', user.id);
    final remoteTransactions = await client.from('debt_case_transactions')
      .select('client_id,case_client_id')
      .eq('user_id', user.id);

    return DebtLedgerSyncResult(
      uploadedCases: cases.length,
      uploadedEntries: entries.length,
      uploadedTransactions: transactions.length,
      downloadedCases: (remoteCases as List).length,
      downloadedEntries: (remoteEntries as List).length,
      downloadedTransactions: (remoteTransactions as List).length,
      remoteCaseStates: (remoteCases as List).map((row) => Map<String, dynamic>.from(row as Map)).toList(),
    );
  }

  Future<void> _upsert(String table, List<Map<String, dynamic>> rows) async {
    for (var start = 0; start < rows.length; start += 100) {
      final end = (start + 100 < rows.length) ? start + 100 : rows.length;
      await client.from(table).upsert(
        rows.sublist(start, end),
        onConflict: 'user_id,client_id',
      );
    }
  }


  /// Carries the parent/child relationship in the existing note column,
  /// so this remains compatible with the already-deployed debt ledger schema.
  /// The tokens are stable client IDs and are intentionally not user-facing copy.
  String _transactionNote(Map<String, dynamic> payment) {
    final parts = <String>[(payment['title'] ?? '').toString()];
    final createdEntry = payment['created_entry_id']?.toString();
    final sourceTransaction = payment['source_transaction_id']?.toString();
    if (createdEntry != null && createdEntry.isNotEmpty) {
      parts.add('⟦sadi_child_entry:$createdEntry⟧');
    }
    if (sourceTransaction != null && sourceTransaction.isNotEmpty) {
      parts.add('⟦sadi_source_transaction:$sourceTransaction⟧');
    }
    return parts.join(' ');
  }

  Future<void> _insertImmutableTransactions(
    List<Map<String, dynamic>> rows,
  ) async {
    for (var start = 0; start < rows.length; start += 100) {
      final end = (start + 100 < rows.length) ? start + 100 : rows.length;
      await client.from('debt_case_transactions').upsert(
        rows.sublist(start, end),
        onConflict: 'user_id,client_id',
        ignoreDuplicates: true,
      );
    }
  }
}

class DebtLedgerSyncResult {
  const DebtLedgerSyncResult({
    required this.uploadedCases,
    required this.uploadedEntries,
    required this.uploadedTransactions,
    required this.downloadedCases,
    required this.downloadedEntries,
    required this.downloadedTransactions,
    required this.remoteCaseStates,
  });

  final int uploadedCases;
  final int uploadedEntries;
  final int uploadedTransactions;
  final int downloadedCases;
  final int downloadedEntries;
  final int downloadedTransactions;
  final List<Map<String, dynamic>> remoteCaseStates;
}
