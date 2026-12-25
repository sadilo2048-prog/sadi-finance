import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sadi_finance/bank_sms_auto_processor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.sadi.finance/bank_sms');
  const pendingId = 'pending-bank-sms-1';
  var acknowledged = <String>[];
  var pendingSender = 'unknown-sender';
  var pendingBody = 'متن پیامک آزمایشی برای بررسی دستی';

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    acknowledged = <String>[];
    pendingSender = 'unknown-sender';
    pendingBody = 'متن پیامک آزمایشی برای بررسی دستی';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'hasSmsPermission':
          return true;
        case 'peekPendingMessages':
          return jsonEncode(<Map<String, Object>>[
            <String, Object>{
              'id': pendingId,
              'sender': pendingSender,
              'body': pendingBody,
              'receivedAt': 1797850000000,
            },
          ]);
        case 'ackPendingMessages':
          final prefs = await SharedPreferences.getInstance();
          final saved = jsonDecode(
            prefs.getString('sf_bank_sms_inbox_v1') ?? '[]',
          ) as List;
          expect(saved, hasLength(1));
          acknowledged = List<String>.from(
            (call.arguments as Map)['ids'] as List,
          );
          return true;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('persists a captured SMS locally before acknowledging its native queue item',
      () async {
    final processed =
        await BankSmsAutoProcessor.processPendingMessages();

    expect(processed, 1);
    expect(acknowledged, <String>[pendingId]);

    final prefs = await SharedPreferences.getInstance();
    final inbox = jsonDecode(
      prefs.getString('sf_bank_sms_inbox_v1') ?? '[]',
    ) as List;
    expect(inbox, hasLength(1));
    expect(inbox.single['id'], pendingId);
    expect(inbox.single['review'], isTrue);
    expect(inbox.single['body'], 'متن پیامک آزمایشی برای بررسی دستی');
  });
  test('automatic parser resolves a uniquely linked masked card to its account', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sf_bank_accounts_v1', jsonEncode([
      {
        'id': 'account-1',
        'bank': 'بانک اقتصاد نوین',
        'name': 'حساب بانکی',
        'accountNumber': '123456789012',
        'cards': ['8961'],
        'mask': '8961',
        'opening': 0,
        'observedBalance': 29409488,
        'observedAt': 1,
      }
    ]));
    await prefs.setString('sf_bank_transactions_v1', '[]');
    pendingSender = 'unlisted-sender';
    pendingBody = 'برداشت\\n627412-**-8961\\n-6,800,000\\nمانده: 22,609,488';

    final processed = await BankSmsAutoProcessor.processPendingMessages();
    final inbox = jsonDecode(
      prefs.getString('sf_bank_sms_inbox_v1') ?? '[]',
    ) as List;
    final transactions = jsonDecode(
      prefs.getString('sf_bank_transactions_v1') ?? '[]',
    ) as List;

    expect(processed, 1);
    expect(inbox, hasLength(1));
    expect(inbox.single['imported'], isTrue);
    expect(inbox.single['bank'], 'بانک اقتصاد نوین');
    expect(inbox.single['accountNumber'], '123456789012');
    expect(transactions, hasLength(1));
    expect(transactions.single['smsId'], pendingId);
    expect(transactions.single['accountId'], 'account-1');
  });

}
