import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class BankSmsLedgerResult {
  const BankSmsLedgerResult(this.imported, this.reason);
  final bool imported;
  final String? reason;
}

/// Imports only transactions whose full bank-account number and post-transaction
/// balance are present. Display names and card suffixes are never account keys.
class BankSmsLedger {
  static const _accountsKey = 'sf_bank_accounts_v1';
  static const _transactionsKey = 'sf_bank_transactions_v1';

  /// Maps a confirmed bank/card suffix to the full account number(s) already
  /// linked to that card in Banks & Cards. Card suffixes are lookup hints only;
  /// callers may use a match only when exactly one full account is returned.
  static Future<Map<String, List<String>>> accountCardIndex() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(prefs.getString(_accountsKey) ?? '[]') as List;
      final index = <String, Set<String>>{};
      for (final value in raw) {
        final account = Map<String, dynamic>.from(value as Map);
        final number = _digits((account['accountNumber'] ?? '').toString())
            .replaceAll(RegExp(r'[^0-9]'), '');
        final bank = (account['bank'] ?? '').toString().trim();
        if (number.length < 8 || bank.isEmpty) continue;
        final suffixes = <String>{};
        final cards = account['cards'];
        if (cards is List) {
          for (final card in cards) {
            final digits = _digits(card.toString()).replaceAll(RegExp(r'[^0-9]'), '');
            if (digits.length >= 4) suffixes.add(digits.substring(digits.length - 4));
          }
        }
        final mask = _digits((account['mask'] ?? '').toString())
            .replaceAll(RegExp(r'[^0-9]'), '');
        if (mask.length >= 4) suffixes.add(mask.substring(mask.length - 4));
        for (final suffix in suffixes) {
          index.putIfAbsent('$bank|$suffix', () => <String>{}).add(number);
        }
      }
      return index.map((key, value) => MapEntry(key, value.toList()..sort()));
    } catch (_) {
      return <String, List<String>>{};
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
  }) async {
    final accountNo = _digits(accountNumber ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (accountNo.length < 8) {
      return const BankSmsLedgerResult(false, 'شماره کامل حساب در پیامک وجود ندارد؛ تطبیق خودکار امن نیست.');
    }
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

    final existingTransactionIndex =
        transactions.indexWhere((e) => e['smsId']?.toString() == smsId);
    final existingTransaction = existingTransactionIndex >= 0
        ? transactions[existingTransactionIndex]
        : null;

    final matches = <Map<String, dynamic>>[];
    for (final account in accounts) {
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
      account['accountNumber'] = accountNo;
      // An older stored SMS may be imported after a newer one. Keep the newest
      // observed balance as the baseline so historical reprocessing cannot roll
      // the account balance backwards.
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
    if (existingTransaction != null) {
      return const BankSmsLedgerResult(true, 'حساب جاافتاده از روی پیامک قبلی بازسازی شد؛ تراکنش تکراری ساخته نشد.');
    }
    return BankSmsLedgerResult(true, matches.isEmpty ? 'حساب جدید با شماره حساب یکتا ساخته و تراکنش ثبت شد.' : 'تراکنش به حساب موجود متصل شد.');
  }
}
