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

  test('manual account selection updates an existing account for SMS without account number', () async {
    SharedPreferences.setMockInitialValues({
      'sf_bank_accounts_v1': jsonEncode([
        {
          'id': 'saman-account-1',
          'bank': 'بانک سامان',
          'name': 'حساب اصلی',
          'mask': '8961',
          'opening': 1000000,
          'accountNumber': '1234567890',
          'cards': ['8961'],
        }
      ]),
      'sf_bank_transactions_v1': '[]',
    });

    final result = await BankSmsLedger.importMessage(
      smsId: 'sms-without-account-number',
      bank: 'بانک سامان',
      amount: 750000,
      credit: false,
      balance: 25719580,
      accountNumber: null,
      cardLast4: null,
      section: null,
      receivedAt: 1797850000000,
      manualAccountId: 'saman-account-1',
    );

    expect(result.imported, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final accounts = jsonDecode(prefs.getString('sf_bank_accounts_v1')!) as List;
    final transactions = jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;
    expect(accounts, hasLength(1));
    expect(accounts.single['accountNumber'], '1234567890');
    expect(accounts.single['observedBalance'], 25719580);
    expect(transactions, hasLength(1));
    expect(transactions.single['accountId'], 'saman-account-1');
  });

  test('manual account selection cannot cross bank identities', () async {
    SharedPreferences.setMockInitialValues({
      'sf_bank_accounts_v1': jsonEncode([
        {
          'id': 'saman-account-1',
          'bank': 'بانک سامان',
          'name': 'حساب اصلی',
          'opening': 0,
          'accountNumber': '1234567890',
          'cards': [],
        }
      ]),
      'sf_bank_transactions_v1': '[]',
    });

    final result = await BankSmsLedger.importMessage(
      smsId: 'sms-wrong-bank',
      bank: 'بانک ملت',
      amount: 1000,
      credit: true,
      balance: 2000,
      accountNumber: null,
      cardLast4: null,
      section: null,
      receivedAt: 1797850000000,
      manualAccountId: 'saman-account-1',
    );

    expect(result.imported, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(jsonDecode(prefs.getString('sf_bank_transactions_v1')!), isEmpty);
  });

  test('manual account selection rejects a conflicting linked card suffix', () async {
    SharedPreferences.setMockInitialValues({
      'sf_bank_accounts_v1': jsonEncode([
        {
          'id': 'saman-account-1',
          'bank': 'بانک سامان',
          'name': 'حساب اصلی',
          'opening': 0,
          'accountNumber': '1234567890',
          'cards': ['8961'],
        }
      ]),
      'sf_bank_transactions_v1': '[]',
    });

    final result = await BankSmsLedger.importMessage(
      smsId: 'sms-wrong-card',
      bank: 'بانک سامان',
      amount: 1000,
      credit: true,
      balance: 2000,
      accountNumber: null,
      cardLast4: '0000',
      section: null,
      receivedAt: 1797850000000,
      manualAccountId: 'saman-account-1',
    );

    expect(result.imported, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(jsonDecode(prefs.getString('sf_bank_transactions_v1')!), isEmpty);

  });

  test('older SMS cannot overwrite a newer observed account balance', () async {
    await BankSmsLedger.importMessage(
      smsId: 'sms-newer',
      bank: 'بانک تجارت',
      amount: 10000,
      credit: true,
      balance: 200000,
      accountNumber: '0160125479336',
      cardLast4: null,
      section: null,
      receivedAt: 1796000000000,
    );

    final older = await BankSmsLedger.importMessage(
      smsId: 'sms-older',
      bank: 'بانک تجارت',
      amount: 5000,
      credit: false,
      balance: 150000,
      accountNumber: '0160125479336',
      cardLast4: null,
      section: null,
      receivedAt: 1795000000000,
    );

    expect(older.imported, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final accounts = jsonDecode(prefs.getString('sf_bank_accounts_v1')!) as List;
    final transactions = jsonDecode(prefs.getString('sf_bank_transactions_v1')!) as List;
    expect(accounts, hasLength(1));
    expect(accounts.single['observedBalance'], 200000);
    expect(accounts.single['observedAt'], 1796000000000);
    expect(transactions, hasLength(2));
  });
  test('stores separate bank balance observations and does not duplicate them', () async {
    final first = await importTejarat(
      smsId: 'sms-observation-1',
      accountNumber: '0160125479336',
    );
    final duplicate = await importTejarat(
      smsId: 'sms-observation-1',
      accountNumber: '0160125479336',
    );

    expect(first.imported, isTrue);
    expect(duplicate.imported, isTrue);
    final observations = await BankSmsLedger.balanceObservations();
    expect(observations, hasLength(1));
    expect(observations.single['smsId'], 'sms-observation-1');
    expect(observations.single['balance'], 70100);
    expect(observations.single['accountId'], isNotEmpty);
  });

  test('exposes reconciliation results from the stored bank observations', () async {
    final first = await BankSmsLedger.importMessage(
      smsId: 'sms-reconcile-1',
      bank: 'بانک تجارت',
      amount: 10000,
      credit: true,
      balance: 110000,
      accountNumber: '0160125479336',
      cardLast4: null,
      section: null,
      receivedAt: 1000000,
    );
    final second = await BankSmsLedger.importMessage(
      smsId: 'sms-reconcile-2',
      bank: 'بانک تجارت',
      amount: 5000,
      credit: false,
      balance: 105000,
      accountNumber: '0160125479336',
      cardLast4: null,
      section: null,
      receivedAt: 2000000,
    );

    expect(first.imported, isTrue);
    expect(second.imported, isTrue);
    final results = await BankSmsLedger.reconciliationResults();
    expect(results, hasLength(1));
    expect(results.single.unexplainedDifference, 0);
    expect(results.single.isReconciled, isTrue);
  });

}
