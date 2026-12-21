/// A bank-reported balance observed in an SMS. This is evidence from the bank,
/// kept separately from the transaction ledger.
class BankSmsBalanceObservation {
  const BankSmsBalanceObservation({
    required this.accountId,
    required this.smsId,
    required this.balance,
    required this.observedAt,
  });

  final String accountId;
  final String smsId;
  final int balance;
  final int observedAt;

  factory BankSmsBalanceObservation.fromMap(Map<String, dynamic> value) {
    return BankSmsBalanceObservation(
      accountId: value['accountId']?.toString() ?? '',
      smsId: value['smsId']?.toString() ?? '',
      balance: (value['balance'] as num?)?.toInt() ?? 0,
      observedAt: (value['observedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class BankSmsReconciliationResult {
  const BankSmsReconciliationResult({
    required this.accountId,
    required this.fromAt,
    required this.toAt,
    required this.previousBalance,
    required this.currentBalance,
    required this.recordedTransactionChange,
    required this.observedBalanceChange,
  });

  final String accountId;
  final int fromAt;
  final int toAt;
  final int previousBalance;
  final int currentBalance;
  final int recordedTransactionChange;
  final int observedBalanceChange;

  /// Non-zero means the bank balance movement is not fully explained by
  /// transactions currently recorded for this account. Never auto-adjust.
  int get unexplainedDifference =>
      observedBalanceChange - recordedTransactionChange;

  bool get isReconciled => unexplainedDifference == 0;
}

class BankSmsReconciliation {
  BankSmsReconciliation._();

  /// Compares consecutive bank balance observations with the signed movement
  /// of locally recorded SMS transactions in the same receipt-time interval.
  /// This is diagnostic only: it does not create, edit, or delete transactions.
  static List<BankSmsReconciliationResult> compare({
    required Iterable<Map<String, dynamic>> observations,
    required Iterable<Map<String, dynamic>> transactions,
  }) {
    final grouped = <String, List<BankSmsBalanceObservation>>{};
    for (final value in observations.map(BankSmsBalanceObservation.fromMap)) {
      if (value.accountId.isEmpty || value.smsId.isEmpty) continue;
      grouped.putIfAbsent(value.accountId, () => <BankSmsBalanceObservation>[])
          .add(value);
    }

    final results = <BankSmsReconciliationResult>[];
    for (final entry in grouped.entries) {
      final snapshots = entry.value
        ..sort((a, b) => a.observedAt.compareTo(b.observedAt));
      for (var index = 1; index < snapshots.length; index++) {
        final previous = snapshots[index - 1];
        final current = snapshots[index];
        if (current.observedAt <= previous.observedAt) continue;

        var transactionChange = 0;
        for (final transaction in transactions) {
          if (transaction['accountId']?.toString() != current.accountId) {
            continue;
          }
          if (transaction['source']?.toString() != 'sms') continue;
          final at = DateTime.tryParse(transaction['at']?.toString() ?? '');
          if (at == null) continue;
          final timestamp = at.millisecondsSinceEpoch;
          if (timestamp <= previous.observedAt ||
              timestamp > current.observedAt) {
            continue;
          }
          final amount = (transaction['amount'] as num?)?.toInt() ?? 0;
          transactionChange +=
              transaction['credit'] == true ? amount : -amount;
        }

        results.add(BankSmsReconciliationResult(
          accountId: current.accountId,
          fromAt: previous.observedAt,
          toAt: current.observedAt,
          previousBalance: previous.balance,
          currentBalance: current.balance,
          recordedTransactionChange: transactionChange,
          observedBalanceChange: current.balance - previous.balance,
        ));
      }
    }
    return results;
  }
}
