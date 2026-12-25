import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sadi_finance/bank_sms_ledger.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<BankSmsLedgerResult> importTejarat({
    required String smsId,
    required String accountNumber,
  }) {
    return BankSmsLedger.importMessage(
      smsId: smsId,
      bank: 'بانک تجارت',
      amount: 10000,
      credit: true,
      balance: 70100,
      accountNumber: accountNumber,
      cardLast4: null,
      section: null,
      receivedAt: 1796000000000,
    );
  }

  test('creates an independent account and transaction from a valid SMS', () async {
    final result = await importTejarat(
      smsId: 'sms-1',
      accountNumber: '0160125479336',
    );

    expect(result.imported, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final accounts = jsonDecode(prefs.getString('sf_bank_accounts_v1')!) as List;
    final transactions =
        jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;

    expect(accounts, hasLength(1));
    expect(accounts.single['bank'], 'بانک تجارت');
    expect(accounts.single['accountNumber'], '0160125479336');
    expect(accounts.single['observedBalance'], 70100);
    expect(transactions, hasLength(1));
    expect(transactions.single['smsId'], 'sms-1');
    expect(transactions.single['accountId'], accounts.single['id']);
  });

  test('does not merge same-bank accounts with different full account numbers', () async {
    await importTejarat(smsId: 'sms-1', accountNumber: '0160125479336');
    await importTejarat(smsId: 'sms-2', accountNumber: '0160125479444');

    final prefs = await SharedPreferences.getInstance();
    final accounts = jsonDecode(prefs.getString('sf_bank_accounts_v1')!) as List;
    final transactions =
        jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;

    expect(accounts, hasLength(2));
    expect(transactions, hasLength(2));
    expect(
      (accounts.map((e) => e['accountNumber']).toSet()),
      {'0160125479336', '0160125479444'},
    );
  });

  test('repairs a missing account when a prior partial write left its SMS transaction', () async {
    SharedPreferences.setMockInitialValues({
      'sf_bank_accounts_v1': '[]',
      'sf_bank_transactions_v1': jsonEncode([
        {
          'accountId': 'sms-legacy-account-id',
          'bank': 'بانک تجارت',
          'title': 'بانک تجارت',
          'amount': 10000,
          'credit': true,
          'at': DateTime.fromMillisecondsSinceEpoch(1796000000000).toIso8601String(),
          'transfer': false,
          'source': 'sms',
          'smsId': 'sms-repair',
        }
      ]),
    });

    final result = await importTejarat(
      smsId: 'sms-repair',
      accountNumber: '0160125479336',
    );

    expect(result.imported, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final accounts = jsonDecode(prefs.getString('sf_bank_accounts_v1')!) as List;
    final transactions =
        jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;

    expect(accounts, hasLength(1));
    expect(accounts.single['id'], 'sms-legacy-account-id');
    expect(accounts.single['accountNumber'], '0160125479336');
    expect(transactions, hasLength(1));
  });

  test('indexes only explicit bank-card links to full account numbers', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'sf_bank_accounts_v1': jsonEncode(<Map<String, Object>>[
        <String, Object>{
          'id': 'a1',
          'bank': 'بانک اقتصاد نوین',
          'accountNumber': '123456789012',
          'cards': <String>['8961'],
          'mask': '8961',
        },
        <String, Object>{
          'id': 'a2',
          'bank': 'بانک اقتصاد نوین',
          'accountNumber': '987654321098',
          'cards': <String>['1111'],
          'mask': '1111',
        },
      ]),
    });
    final index = await BankSmsLedger.accountCardIndex();
    expect(index['بانک اقتصاد نوین|8961'], <String>['123456789012']);
    expect(index.containsKey('بانک اقتصاد نوین|1111'), isTrue);
    expect(index.containsKey('بانک ملت|8961'), isFalse);
  });

  test('historical SMS does not roll back a newer observed account balance', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'sf_bank_accounts_v1': jsonEncode(<Map<String, Object>>[
        <String, Object>{
          'id': 'a1',
          'bank': 'بانک اقتصاد نوین',
          'accountNumber': '123456789012',
          'cards': <String>['8961'],
          'mask': '8961',
          'opening': 0,
          'observedBalance': 30000000,
          'observedAt': 2000,
        },
      ]),
      'sf_bank_transactions_v1': jsonEncode(<Object>[]),
    });
    final result = await BankSmsLedger.importMessage(
      smsId: 'old-sms-1',
      bank: 'بانک اقتصاد نوین',
      amount: 6800000,
      credit: false,
      balance: 22609488,
      accountNumber: '123456789012',
      cardLast4: '8961',
      section: null,
      receivedAt: 1000,
    );
    expect(result.imported, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final accounts = jsonDecode(prefs.getString('sf_bank_accounts_v1')!) as List;
    expect(accounts.single['observedBalance'], 30000000);
    expect(accounts.single['observedAt'], 2000);
    final transactions = jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;
    expect(transactions, hasLength(1));

    final duplicate = await BankSmsLedger.importMessage(
      smsId: 'old-sms-1',
      bank: 'بانک اقتصاد نوین',
      amount: 6800000,
      credit: false,
      balance: 22609488,
      accountNumber: '123456789012',
      cardLast4: '8961',
      section: null,
      receivedAt: 1000,
    );
    expect(duplicate.imported, isTrue);
    final afterDuplicate = jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;
    expect(afterDuplicate, hasLength(1));
  });


  test('retry completes a transaction when only its account was persisted', () async {
    SharedPreferences.setMockInitialValues({
      'sf_bank_accounts_v1': jsonEncode([
        {
          'id': 'account-1',
          'bank': 'بانک تجارت',
          'name': 'حساب بانکی',
          'accountNumber': '0160125479336',
          'cards': <String>[],
          'mask': '',
          'opening': 0,
          'observedBalance': 70100,
          'observedAt': 1796000000000,
        }
      ]),
      'sf_bank_transactions_v1': '[]',
    });

    final result = await importTejarat(
      smsId: 'sms-retry-after-account-save',
      accountNumber: '0160125479336',
    );

    final prefs = await SharedPreferences.getInstance();
    final accounts = jsonDecode(prefs.getString('sf_bank_accounts_v1')!) as List;
    final transactions =
        jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;

    expect(result.imported, isTrue);
    expect(accounts, hasLength(1));
    expect(transactions, hasLength(1));
    expect(transactions.single['smsId'], 'sms-retry-after-account-save');
    expect(transactions.single['accountId'], 'account-1');
  });

  test('missing full account number never creates an account or transaction', () async {
    final prefs = await SharedPreferences.getInstance();
    final result = await BankSmsLedger.importMessage(
      smsId: 'sms-with-card-only',
      bank: 'بانک تجارت',
      amount: 10000,
      credit: true,
      balance: 70100,
      accountNumber: null,
      cardLast4: '8961',
      section: null,
      receivedAt: 1796000000000,
    );

    expect(result.imported, isFalse);
    expect(jsonDecode(prefs.getString('sf_bank_accounts_v1') ?? '[]'), isEmpty);
    expect(jsonDecode(prefs.getString('sf_bank_transactions_v1') ?? '[]'), isEmpty);
  });

}
