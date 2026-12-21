import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import 'bank_sms_reconciliation.dart';

class BankSmsLedgerResult {
  const BankSmsLedgerResult(this.imported, this.reason);
  final bool imported;
  final String? reason;
}

/// Imports transactions with a full account number, or an explicit local
/// account selection when the SMS omits that number. Card suffixes are never keys.
class BankSmsLedger {
  static const _accountsKey = 'sf_bank_accounts_v1';
  static const _transactionsKey = 'sf_bank_transactions_v1';
  static const _balanceObservationsKey = 'sf_bank_balance_observations_v1';

  /// Returns the locally stored bank balance observations, ordered by receipt time.
  /// Each observation is tied to one account and one SMS ID.
  static Future<List<Map<String, dynamic>>> balanceObservations() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(prefs.getString(_balanceObservationsKey) ?? '[]') as List;
      final values = raw
          .map((value) => Map<String, dynamic>.from(value as Map))
          .toList();
      values.sort((a, b) =>
          ((a['observedAt'] as num?)?.toInt() ?? 0)
              .compareTo((b['observedAt'] as num?)?.toInt() ?? 0));
      return values;
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  /// Computes local balance-reconciliation diagnostics from the separate
  /// bank observations and transaction ledger. No records are auto-corrected.
  static Future<List<BankSmsReconciliationResult>>
      reconciliationResults() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final transactions = (jsonDecode(
        prefs.getString(_transactionsKey) ?? '[]',
      ) as List)
          .map((value) => Map<String, dynamic>.from(value as Map))
          .toList();
      return BankSmsReconciliation.compare(
        observations: await balanceObservations(),
        transactions: transactions,
      );
    } catch (_) {
      return <BankSmsReconciliationResult>[];
    }
  }

  static Future<bool> _recordBalanceObservation({
    required SharedPreferences prefs,
    required String accountId,
    required String smsId,
    required int balance,
    required int observedAt,
  }) async {
    try {
      final values = (jsonDecode(
        prefs.getString(_balanceObservationsKey) ?? '[]',
      ) as List)
          .map((value) => Map<String, dynamic>.from(value as Map))
          .toList();
      if (values.any((value) => value['smsId']?.toString() == smsId)) {
        return true;
      }
      values.add(<String, dynamic>{
        'accountId': accountId,
        'smsId': smsId,
        'balance': balance,
        'observedAt': observedAt,
      });
      values.sort((a, b) =>
          ((a['observedAt'] as num?)?.toInt() ?? 0)
              .compareTo((b['observedAt'] as num?)?.toInt() ?? 0));
      // Keep a bounded local history; this is diagnostic evidence, not a ledger.
      if (values.length > 5000) {
        values.removeRange(0, values.length - 5000);
      }
      await prefs.setString(_balanceObservationsKey, jsonEncode(values));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Returns every bank already associated with each normalized full account
  /// number. Multiple banks for one number are intentionally preserved so the
  /// parser can route the message to manual review instead of guessing.
  static Future<Map<String, List<String>>> accountBankIndex() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(prefs.getString(_accountsKey) ?? '[]') as List;
      final index = <String, Set<String>>{};
      for (final value in raw) {
        final account = Map<String, dynamic>.from(value as Map);
        final number = _digits((account['accountNumber'] ?? '').toString())
            .replaceAll(RegExp(r'[^0-9]'), '');
        final bank = (account['bank'] ?? '').toString().trim();
        if (number.isEmpty || bank.isEmpty) continue;
        index.putIfAbsent(number, () => <String>{}).add(bank);
      }
      return index.map((key, value) => MapEntry(key, value.toList()..sort()));
    } catch (_) {
      return <String, List<String>>{};
    }
  }

  static String _digits(String value) {
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var result = value;
    for (var i = 0; i < 10; i++) {
      result = result.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
    }
    return result;
  }

  static Future<BankSmsLedgerResult> importMessage({
    required String smsId,
    required String bank,
    required int amount,
    required bool credit,
    required int? balance,
    required String? accountNumber,
    required String? cardLast4,
    required String? section,
    required int receivedAt,
    String? manualAccountId,
  }) async {
    final accountNo = _digits(accountNumber ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (balance == null) {
      return const BankSmsLedgerResult(false, 'مانده پس از تراکنش در پیامک موجود نیست؛ برای جلوگیری از موجودی اشتباه، بررسی دستی لازم است.');
    }

    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> accounts;
    List<Map<String, dynamic>> transactions;
    try {
      accounts = (jsonDecode(prefs.getString(_accountsKey) ?? '[]') as List)
          .map((e) => Map<String, dynamic>.from(e as Map)).toList();
      transactions = (jsonDecode(prefs.getString(_transactionsKey) ?? '[]') as List)
          .map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return const BankSmsLedgerResult(false, 'ساختار دفتر حساب قابل خواندن نیست؛ هیچ تغییری اعمال نشد.');
    }

    Map<String, dynamic>? manuallySelectedAccount;
    if (accountNo.length < 5) {
      if (manualAccountId == null || manualAccountId.trim().isEmpty) {
        return const BankSmsLedgerResult(false, 'شماره کامل حساب در پیامک وجود ندارد؛ برای ثبت، حساب مقصد را دستی انتخاب کن.');
      }
      final selected = accounts.where((a) => a['id']?.toString() == manualAccountId).toList();
      if (selected.length != 1 || selected.single['bank']?.toString() != bank) {
        return const BankSmsLedgerResult(false, 'حساب انتخاب‌شده پیدا نشد یا متعلق به بانک تشخیص‌داده‌شده نیست.');
      }
      manuallySelectedAccount = selected.single;
      final suffix = (cardLast4 ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      final linkedCards = List<String>.from(manuallySelectedAccount['cards'] is List ? manuallySelectedAccount['cards'] : const <String>[]);
      if (suffix.length == 4 && linkedCards.isNotEmpty && !linkedCards.contains(suffix)) {
        return const BankSmsLedgerResult(false, 'چهار رقم کارت پیامک با کارت‌های متصل به حساب انتخاب‌شده تطبیق ندارد.');
      }
    }

    final existingTransactionIndex =
        transactions.indexWhere((e) => e['smsId']?.toString() == smsId);
    final existingTransaction = existingTransactionIndex >= 0
        ? transactions[existingTransactionIndex]
        : null;

    final matches = <Map<String, dynamic>>[];
    if (manuallySelectedAccount != null) {
      matches.add(manuallySelectedAccount);
    }
    for (final account in accounts) {
      if (manuallySelectedAccount != null) break;
      final stored = _digits((account['accountNumber'] ?? '').toString())
          .replaceAll(RegExp(r'[^0-9]'), '');
      if (account['bank'] == bank && stored == accountNo) matches.add(account);
    }
    if (matches.length > 1) {
      return const BankSmsLedgerResult(false, 'بیش از یک حساب با این شناسه پیدا شد؛ ثبت خودکار متوقف شد.');
    }

    // If a prior partial write left the transaction but lost the account record,
    // recreate the account without duplicating that transaction.
    if (existingTransaction != null && matches.length == 1) {
      await _recordBalanceObservation(
        prefs: prefs,
        accountId: matches.single['id'].toString(),
        smsId: smsId,
        balance: balance,
        observedAt: receivedAt,
      );
      return const BankSmsLedgerResult(true, 'این پیامک قبلاً ثبت شده و حساب آن موجود است.');
    }

    final accountId = matches.isNotEmpty
        ? matches.single['id'].toString()
        : (existingTransaction?['accountId']?.toString() ??
            'sms-${base64Url.encode(utf8.encode('$bank|$accountNo'))}');
    final account = matches.isNotEmpty ? matches.single : <String, dynamic>{
      'id': accountId,
      'bank': bank,
      'name': (section?.trim().isNotEmpty == true) ? section!.trim() : 'حساب بانکی',
      'mask': cardLast4 ?? '',
      'opening': 0,
      'accountNumber': accountNo,
      'cards': <String>[],
      'observedBalance': balance,
      'observedAt': receivedAt,
    };

    if (matches.isNotEmpty) {
      if (accountNo.isNotEmpty) account['accountNumber'] = accountNo;
      // SMS can be delivered or reprocessed out of order. Never replace a
      // newer observed balance with an older notification's balance.
      final previousObservedAt = (account['observedAt'] as num?)?.toInt();
      if (previousObservedAt == null || receivedAt >= previousObservedAt) {
        account['observedBalance'] = balance;
        account['observedAt'] = receivedAt;
      }
      account['cards'] = List<String>.from(account['cards'] is List ? account['cards'] : const <String>[]);
    }
    final suffix = (cardLast4 ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (suffix.length == 4) {
      final cards = List<String>.from(account['cards'] as List);
      if (!cards.contains(suffix)) cards.add(suffix);
      account['cards'] = cards;
      account['mask'] = suffix;
    }
    if (matches.isEmpty) accounts.add(account);

    if (existingTransaction == null) {
      transactions.add({
        'accountId': accountId,
        'bank': bank,
        'title': section == null || section.isEmpty ? bank : '${bank} • ${section}',
        'amount': amount,
        'credit': credit,
        'at': DateTime.fromMillisecondsSinceEpoch(receivedAt).toIso8601String(),
        'transfer': false,
        'source': 'sms',
        'smsId': smsId,
      });
    }

    final accountSaved = await prefs.setString(_accountsKey, jsonEncode(accounts));
    if (!accountSaved) {
      return const BankSmsLedgerResult(false, 'ذخیره فهرست حساب‌ها توسط حافظه گوشی تأیید نشد.');
    }
    final transactionsSaved = await prefs.setString(_transactionsKey, jsonEncode(transactions));
    if (!transactionsSaved) {
      return const BankSmsLedgerResult(false, 'حساب ذخیره شد، اما ذخیره تراکنش تأیید نشد؛ بازخوانی صندوق را برای تکمیل ثبت اجرا کن.');
    }
    final observationSaved = await _recordBalanceObservation(
      prefs: prefs,
      accountId: accountId,
      smsId: smsId,
      balance: balance,
      observedAt: receivedAt,
    );
    if (!observationSaved) {
      return const BankSmsLedgerResult(
        true,
        'تراکنش ثبت شد، اما سابقه مشاهده مانده ذخیره نشد؛ ثبت تراکنش حفظ شده است.',
      );
    }
    if (existingTransaction != null) {
      return const BankSmsLedgerResult(true, 'حساب جاافتاده از روی پیامک قبلی بازسازی شد؛ تراکنش تکراری ساخته نشد.');
    }
    return BankSmsLedgerResult(true, matches.isEmpty ? 'حساب جدید با شماره حساب یکتا ساخته و تراکنش ثبت شد.' : 'تراکنش به حساب موجود متصل شد.');
  }
}
