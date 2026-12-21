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

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    acknowledged = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'hasSmsPermission':
          return true;
        case 'peekPendingMessages':
          return jsonEncode(<Map<String, Object>>[
            <String, Object>{
              'id': pendingId,
              'sender': 'unknown-sender',
              'body': 'متن پیامک آزمایشی برای بررسی دستی',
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
}
