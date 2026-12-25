import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bank_sms_identity_repository.dart';
import 'bank_sms_ledger.dart';
import 'bank_sms_parser.dart';

/// Imports SMS messages captured by the Android receiver without using the cloud.
/// The native queue is acknowledged only after the local inbox has been persisted.
class BankSmsAutoProcessor {
  static const MethodChannel _channel =
      MethodChannel('com.sadi.finance/bank_sms');
  static const String _inboxKey = 'sf_bank_sms_inbox_v1';
  static const String _accountIdentityKey = 'sf_bank_sms_account_banks_v1';
  static const String _senderIdentityKey = 'sf_bank_sms_sender_banks_v1';

  static bool _processing = false;

  static Map<String, String> _readStringMap(String? raw) {
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw) as Map;
      return <String, String>{
        for (final entry in decoded.entries)
          entry.key.toString(): entry.value.toString(),
      };
    } catch (_) {
      return <String, String>{};
    }
  }

  static Future<BankSmsParseResult> _parse(
    SharedPreferences prefs,
    Map<String, dynamic> item,
  ) async {
    final accountBanks = await BankSmsLedger.accountBankIndex();
    final savedAccounts = _readStringMap(
      prefs.getString(_accountIdentityKey),
    );
    for (final entry in savedAccounts.entries) {
      final number =
          BankSmsIdentityRepository.normalizeAccountNumber(entry.key);
      final bank = entry.value.trim();
      if (number.isNotEmpty && bank.isNotEmpty) {
        accountBanks[number] = <String>[bank];
      }
    }

    final learnedSenders = <String, String>{};
    for (final entry
        in _readStringMap(prefs.getString(_senderIdentityKey)).entries) {
      learnedSenders[
        BankSmsIdentityRepository.normalizeSender(entry.key)
      ] = entry.value;
    }

    final cardAccounts = await BankSmsLedger.accountCardIndex();

    return BankSmsParser.parse(
      senderId: (item['sender'] ?? '').toString(),
      body: (item['body'] ?? '').toString(),
      knownAccountBanks: accountBanks,
      learnedSenderBanks: learnedSenders,
      knownCardAccounts: cardAccounts,
      bankOverride: (item['manualBank'] ?? '').toString().trim().isEmpty
          ? null
          : item['manualBank'].toString(),
    );
  }

  static Future<int> processPendingMessages() async {
    if (_processing) return 0;
    _processing = true;
    try {
      final permission =
          await _channel.invokeMethod<bool>('hasSmsPermission') ?? false;
      if (!permission) return 0;

      final payload =
          await _channel.invokeMethod<String>('peekPendingMessages');
      if (payload == null || payload.isEmpty) return 0;
      final decoded = jsonDecode(payload);
      if (decoded is! List || decoded.isEmpty) return 0;

      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      List<Map<String, dynamic>> inbox;
      try {
        inbox = (jsonDecode(prefs.getString(_inboxKey) ?? '[]') as List)
            .map((value) => Map<String, dynamic>.from(value as Map))
            .toList();
      } catch (_) {
        // Never overwrite an unreadable inbox: leave the native queue intact.
        return 0;
      }

      final knownIds = inbox.map((item) => item['id']?.toString() ?? '').toSet();
      final acknowledgedIds = <String>[];

      for (final value in decoded) {
        if (value is! Map) continue;
        final item = Map<String, dynamic>.from(value);
        final id = (item['id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        if (knownIds.contains(id)) {
          acknowledgedIds.add(id);
          continue;
        }

        final sender = (item['sender'] ?? '').toString();
        final body = (item['body'] ?? '').toString();
        final receivedAt = (item['receivedAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        var imported = false;
        var review = true;
        var ledgerStatus = 'not_attempted';
        String? reason;
        String? ledgerReason;
        ParsedBankSms? transaction;

        try {
          final parsed = await _parse(
            prefs,
            <String, dynamic>{'sender': sender, 'body': body},
          );
          transaction = parsed.transaction;
          reason = parsed.reason;
          if (transaction != null) {
            ledgerStatus = 'pending';
            try {
              final result = await BankSmsLedger.importMessage(
                smsId: id,
                bank: transaction.bank,
                amount: transaction.amount,
                credit: transaction.isCredit,
                balance: transaction.balance,
                accountNumber: transaction.accountNumber,
                cardLast4: transaction.cardLast4,
                section: transaction.section,
                receivedAt: receivedAt,
              );
              imported = result.imported;
              review = !result.imported;
              ledgerStatus = result.imported ? 'saved' : 'blocked';
              ledgerReason = result.reason;
              reason = result.reason;
            } catch (error) {
              ledgerStatus = 'error';
              reason =
                  'خطای داخلی ذخیره‌سازی (${error.runtimeType})؛ برای تلاش دوباره بازخوانی را بزنید.';
              ledgerReason = reason;
            }
          }
        } catch (error) {
          ledgerStatus = 'error';
          reason =
              'خطای پردازش (${error.runtimeType})؛ پیامک برای بررسی در صندوق نگهداری شد.';
          ledgerReason = reason;
        }

        inbox.insert(0, <String, dynamic>{
          'id': id,
          'sender': sender,
          'body': body,
          'receivedAt': receivedAt,
          'review': review,
          'imported': imported,
          'reason': reason,
          'parseStatus': transaction == null ? 'review' : 'parsed',
          'ledgerStatus': ledgerStatus,
          'ledgerReason': ledgerReason,
          if (transaction != null) 'bank': transaction.bank,
          if (transaction != null) 'amount': transaction.amount,
          if (transaction != null) 'credit': transaction.isCredit,
          if (transaction != null) 'balance': transaction.balance,
          if (transaction != null) 'accountNumber': transaction.accountNumber,
          if (transaction != null) 'cardLast4': transaction.cardLast4,
          if (transaction != null) 'section': transaction.section,
        });
        knownIds.add(id);
        acknowledgedIds.add(id);
      }

      if (acknowledgedIds.isEmpty) return 0;
      final saved = await prefs.setString(_inboxKey, jsonEncode(inbox));
      if (!saved) return 0;

      // Acknowledge only IDs already persisted in the local Flutter inbox.
      await _channel.invokeMethod<bool>(
        'ackPendingMessages',
        <String, dynamic>{'ids': acknowledgedIds},
      );
      return acknowledgedIds.length;
    } catch (_) {
      // Keep the native queue intact; a later resume or retry can safely re-run it.
      return 0;
    } finally {
      _processing = false;
    }
  }
}
