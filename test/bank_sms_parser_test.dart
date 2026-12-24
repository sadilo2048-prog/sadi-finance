import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/bank_sms_parser.dart';

void main() {
  group('BankSmsParser', () {
    test('parses Eghtesad Novin amount without confusing it with masked card digits', () {
      final result = BankSmsParser.parse(
        senderId: BankSmsParser.eghtesadNovinSender,
        body: '''
برداشت
پرداخت نوین
627412-**-8961
-1,270,000
05/09/29 10:26:18
مانده: 51,909,488
''',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک اقتصاد نوین');
      expect(result.transaction!.amount, 1270000);
      expect(result.transaction!.isCredit, isFalse);
      expect(result.transaction!.balance, 51909488);
      expect(result.transaction!.cardLast4, '8961');
    });

    test('resolves a masked card to one explicitly linked full account', () {
      final result = BankSmsParser.parse(
        senderId: BankSmsParser.eghtesadNovinSender,
        body: 'برداشت\nپرداخت نوین\n627412-**-8961\n-6,800,000\n05/10/03 21:57:57\nمانده: 22,609,488',
        knownCardAccounts: const <String, List<String>>{
          'بانک اقتصاد نوین|8961': <String>['123456789012'],
        },
      );
      expect(result.requiresReview, isFalse);
      expect(result.transaction!.accountNumber, '123456789012');
      expect(result.transaction!.cardLast4, '8961');
      expect(result.transaction!.amount, 6800000);
      expect(result.transaction!.isCredit, isFalse);
      expect(result.transaction!.balance, 22609488);
    });

    test('identifies an unknown sender bank from one uniquely linked card', () {
      final result = BankSmsParser.parse(
        senderId: 'unlisted-sender',
        body: '''
برداشت
627412-**-8961
-6,800,000
مانده: 22,609,488
''',
        knownCardAccounts: const <String, List<String>>{
          'بانک اقتصاد نوین|8961': <String>['123456789012'],
        },
      );
      expect(result.requiresReview, isFalse, reason: result.reason ?? 'parser returned no transaction without a reason');
      expect(result.transaction!.bank, 'بانک اقتصاد نوین');
      expect(result.transaction!.accountNumber, '123456789012');
    });

    test('does not infer bank when the same card suffix is linked across banks', () {
      final result = BankSmsParser.parse(
        senderId: 'unlisted-sender',
        body: '''
برداشت
627412-**-8961
-6,800,000
مانده: 22,609,488
''',
        knownCardAccounts: const <String, List<String>>{
          'بانک اقتصاد نوین|8961': <String>['123456789012'],
          'بانک ملت|8961': <String>['987654321098'],
        },
      );
      expect(result.requiresReview, isTrue);
    });

    test('keeps masked-card match in review when suffix belongs to two accounts', () {
      final result = BankSmsParser.parse(
        senderId: BankSmsParser.eghtesadNovinSender,
        body: 'برداشت\nپرداخت نوین\n627412-**-8961\n-6,800,000\nمانده: 22,609,488',
        knownCardAccounts: const <String, List<String>>{
          'بانک اقتصاد نوین|8961': <String>['123456789012', '987654321098'],
        },
      );
      expect(result.requiresReview, isTrue);
      expect(result.reason, contains('بیش از یک حساب'));
    });

    test('keeps Petro Card sections as separate identities', () {
      final restaurant = BankSmsParser.parse(
        senderId: BankSmsParser.petroCardSender,
        body: 'شرکت عملیات غیر صنعتی برداشت 13,500,000 ریال از بخش رستوران حساب شما برداشت شد. موجودی: 247,969,946 ریال 19:24 1405/09/27',
      );
      final culture = BankSmsParser.parse(
        senderId: BankSmsParser.petroCardSender,
        body: 'شرکت عملیات غیر صنعتی برداشت 21,000,000 ریال از بخش فرهنگی_ورزشی حساب شما برداشت شد. موجودی: 287,837,901 ریال 21:01 1405/09/29',
      );

      expect(restaurant.transaction!.section, 'رستوران');
      expect(restaurant.transaction!.amount, 13500000);
      expect(culture.transaction!.section, 'فرهنگی ورزشی');
      expect(culture.transaction!.amount, 21000000);
      expect(restaurant.transaction!.section,
          isNot(culture.transaction!.section));
    });

    test('parses Tejarat amount and balance', () {
      final result = BankSmsParser.parse(
        body: '*بانک تجارت* حساب: 012345678901 برداشت: 118,500,000 ریال از طريق: شعبه کدشعبه: 6012 مانده: 60,100 ریال 1405/09/03 08:43',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک تجارت');
      expect(result.transaction!.accountNumber, '012345678901');
      expect(result.transaction!.amount, 118500000);
      expect(result.transaction!.balance, 60100);
      expect(result.transaction!.isCredit, isFalse);
    });

    test('parses the exact Tejarat credit SMS with a full 13-digit account', () {
      final result = BankSmsParser.parse(
        body: '''
*بانک تجارت*
حساب: 0160125479336
واریز: 10,000 ریال
از طريق: شتاب
مانده: 70,100 ریال
1405/09/30
03:28
''',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک تجارت');
      expect(result.transaction!.accountNumber, '0160125479336');
      expect(result.transaction!.amount, 10000);
      expect(result.transaction!.isCredit, isTrue);
      expect(result.transaction!.balance, 70100);
    });

    test('parses Tejarat SMS with Persian digits and embedded bidi controls', () {
      final result = BankSmsParser.parse(
        body: '\u200f*بانک تجارت*\nحساب: \u200e۰۱۶۰۱۲۵۴۷۹۳۳۶\nواریز: \u200f۱۰٬۰۰۰ ریال\nمانده: \u200e۷۰٬۱۰۰ ریال',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.accountNumber, '0160125479336');
      expect(result.transaction!.amount, 10000);
      expect(result.transaction!.isCredit, isTrue);
      expect(result.transaction!.balance, 70100);
    });

    test('extracts account numbers containing spaces or hyphens', () {
      final result = BankSmsParser.parse(
        body: '''
*بانک تجارت*
شماره حساب: 0160-1254-79336
برداشت: 118,500 ریال
مانده: 60,100 ریال
''',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.accountNumber, '0160-1254-79336');
      expect(result.transaction!.amount, 118500);
      expect(result.transaction!.balance, 60100);
    });

    test('classifies PetroCard sports section without the cultural prefix', () {
      final result = BankSmsParser.parse(
        senderId: BankSmsParser.petroCardSender,
        body: 'شرکت عملیات غیر صنعتی برداشت 21,000,000 ریال از بخش ورزشی حساب شما برداشت شد. موجودی: 287,837,901 ریال',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.section, 'فرهنگی ورزشی');
      expect(result.transaction!.amount, 21000000);
    });

    test('resolves numeric Bloo sender and Bank Melli sender', () {
      final bloo = BankSmsParser.parse(
        senderId: '09999987641',
        body: 'برداشت پول 5,000,000 ریال از حساب شما پرید. موجودی: 26,469,580 ریال',
      );
      final melli = BankSmsParser.parse(
        senderId: '700717',
        body: 'برداشت 250,000 ریال از حساب شما. مانده: 500,000 ریال',
      );

      expect(bloo.requiresReview, isFalse);
      expect(bloo.transaction!.bank, 'بانک سامان');
      expect(melli.requiresReview, isFalse);
      expect(melli.transaction!.bank, 'بانک ملی ایران');
    });

    test('parses a user-defined bank selected during manual review', () {
      final result = BankSmsParser.parse(
        senderId: 'custom_sender',
        body: 'برداشت 250,000 ریال مانده: 500,000 ریال',
        bankOverride: 'بانک آزمایشی',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک آزمایشی');
      expect(result.transaction!.amount, 250000);
    });

    test('parses Bloo Saman withdrawal amount and balance', () {
      final result = BankSmsParser.parse(
        senderId: 'بلو',
        body: '''
برداشت پول
سیدصادق عزیز، 5,000,000ریال از حساب شما پرید.
موجودی: 26,469,580 ریال
۱۱:۳۵
۱۴۰۵.۰۹.۳۰
''',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک سامان');
      expect(result.transaction!.amount, 5000000);
      expect(result.transaction!.isCredit, isFalse);
      expect(result.transaction!.balance, 26469580);
      expect(result.transaction!.accountNumber, isNull);
      expect(result.transaction!.timestampText, contains('1405.09.30'));
    });

    test('identifies Mellat from its Latin sender ID when SMS body omits bank name', () {
      final result = BankSmsParser.parse(
        senderId: 'Mellat',
        body: 'حساب 123456789 برداشت2,000,000 مانده3,437,869 05/09/28-00:00',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک ملت');
      expect(result.transaction!.accountNumber, '123456789');
      expect(result.transaction!.amount, 2000000);
      expect(result.transaction!.balance, 3437869);
      expect(result.transaction!.isCredit, isFalse);
    });

    test('known full account number takes priority over a conflicting sender', () {
      final result = BankSmsParser.parse(
        senderId: '90004800',
        body: 'حساب: 2906013783 واریز: 500000 ریال مانده: 5427169 ریال 05/09/30-08:40',
        knownAccountBanks: const <String, List<String>>{
          '2906013783': <String>['بانک ملت'],
        },
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک ملت');
      expect(result.transaction!.accountNumber, '2906013783');
      expect(result.transaction!.amount, 500000);
      expect(result.transaction!.isCredit, isTrue);
      expect(result.transaction!.balance, 5427169);
    });

    test('confirmed numeric sender outranks a conflicting body marker', () {
      final result = BankSmsParser.parse(
        senderId: '90004800',
        body: 'بانک ملت\nحساب: 2906013783\nواریز\n-500,000\nمانده: 5,427,169',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک اقتصاد نوین');
    });

    test('learned sender mapping is used when account is not known', () {
      final result = BankSmsParser.parse(
        senderId: '987654321',
        body: 'حساب: 2906013783 برداشت: 700700 ریال مانده: 127203 ریال',
        learnedSenderBanks: const <String, String>{
          '987654321': 'بانک ملت',
        },
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک ملت');
    });

    test('conflicting account mappings are sent to manual review', () {
      final result = BankSmsParser.parse(
        senderId: '90004800',
        body: 'حساب: 2906013783 واریز: 500000 ریال مانده: 5427169 ریال',
        knownAccountBanks: const <String, List<String>>{
          '2906013783': <String>['بانک ملت', 'بانک تجارت'],
        },
      );

      expect(result.requiresReview, isTrue);
      expect(result.reason, contains('تعارض'));
    });

    test('explicit user bank choice resolves an account conflict', () {
      final result = BankSmsParser.parse(
        senderId: '90004800',
        body: 'حساب: 2906013783 واریز: 500000 ریال مانده: 5427169 ریال',
        knownAccountBanks: const <String, List<String>>{
          '2906013783': <String>['بانک ملت', 'بانک تجارت'],
        },
        bankOverride: 'بانک ملت',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک ملت');
    });

    test('routes unknown or incomplete messages to manual review', () {
      final unknown = BankSmsParser.parse(
        senderId: '00000',
        body: 'برداشت 250000',
      );
      final mellatWithoutVerifiedSender = BankSmsParser.parse(
        body: 'حساب 123456789 برداشت2,000,000 مانده3,437,869 05/09/28-00:00',
      );
      final incompletePetro = BankSmsParser.parse(
        senderId: BankSmsParser.petroCardSender,
        body: 'شرکت عملیات غیر صنعتی برداشت 100000 ریال',
      );

      expect(unknown.requiresReview, isTrue);
      expect(mellatWithoutVerifiedSender.requiresReview, isTrue);
      expect(incompletePetro.requiresReview, isTrue);
    });

    test('normalizes Persian digits and deduplication fingerprint', () {
      final result = BankSmsParser.parse(
        senderId: BankSmsParser.petroCardSender,
        body: 'برداشت ۱۳۵۰۰۰۰۰ ریال از بخش رستوران',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.amount, 13500000);
      expect(
        BankSmsParser.fingerprint('x', 'برداشت ۱۳۵۰۰۰۰۰'),
        BankSmsParser.fingerprint('x', 'برداشت 13500000'),
      );
    });

    test('uses trailing minus and plus signs in saved Melli fixtures', () {
      final debit = BankSmsParser.parse(
        senderId: '700717',
        body: '''
بانك ملي ايران
قسط:22,000,000-
حساب:27006
مانده:500,000
1002-22:18
''',
      );
      final credit = BankSmsParser.parse(
        senderId: '700717',
        body: '''
بانك ملي ايران
حواله پل:22,000,000+
حساب:27006
مانده:22,500,000
1002-22:17
''',
      );

      expect(debit.transaction?.bank, 'بانک ملی ایران');
      expect(debit.transaction?.amount, 22000000);
      expect(debit.transaction?.isCredit, isFalse);
      expect(debit.transaction?.balance, 500000);
      expect(credit.transaction?.amount, 22000000);
      expect(credit.transaction?.isCredit, isTrue);
    });

    test('normalizes Arabic bank spelling and Melli transfer suffix signs', () {
      final result = BankSmsParser.parse(
        body: '''
بانك ملي ايران
انتقالي:23,000,000+
حساب:27006
مانده:23,500,000
0718-11:35
''',
      );

      expect(result.transaction?.bank, 'بانک ملی ایران');
      expect(result.transaction?.amount, 23000000);
      expect(result.transaction?.isCredit, isTrue);
      expect(result.transaction?.balance, 23500000);
    });

    test('parses Mehr Iran standalone signed amount without importing OTP', () {
      final statement = BankSmsParser.parse(
        senderId: 'B.QMEHRIRAN',
        body: '''
بانک قرض‌الحسنه مهر ایران
حساب: [شماره حساب ماسک شد؛ پایان 3001]
5,511,000-
1405/10/02-21:59
مانده:804,820
''',
      );
      final otp = BankSmsParser.parse(
        senderId: 'B.QMEHRIRAN',
        body: '''
انتقال به 610433*7777
مبلغ: 5,500,000 ریال
رمز: [حذف شد]
اعتبار: 22:01:06
''',
      );

      expect(statement.transaction?.bank, 'بانک قرض‌الحسنه مهر ایران');
      expect(statement.transaction?.amount, 5511000);
      expect(statement.transaction?.isCredit, isFalse);
      expect(statement.transaction?.balance, 804820);
      expect(otp.requiresReview, isTrue);
    });

    test('parses Sarmayeh labelled withdrawal amount without assuming currency', () {
      final result = BankSmsParser.parse(
        senderId: '7007058',
        body: '''
*بانک سرمایه*
انتقال وجه آنی
برداشت از: [شماره حساب ماسک شد؛ پایان 6796-1]
مبلغ: 500,000
تاریخ: 1405/09/30
زمان: 19:24:20
مانده: 99,400,500
''',
      );

      expect(result.transaction?.bank, 'بانک سرمایه');
      expect(result.transaction?.amount, 500000);
      expect(result.transaction?.isCredit, isFalse);
      expect(result.transaction?.balance, 99400500);
    });

    test('parses Saderat debit statement but reviews unsigned transfer', () {
      final debit = BankSmsParser.parse(
        senderId: 'BankSaderat',
        body: '''
قبض: 894,000-
حساب: 20009
مانده: 3,139,537
0925 - 11:19
''',
      );
      final ambiguous = BankSmsParser.parse(
        senderId: 'BankSaderat',
        body: '''
انتقال: 90,000,000
کارت: ****2370
مانده: 90,226,733
1405/04/04-12:20
''',
      );

      expect(debit.transaction?.bank, 'بانک صادرات ایران');
      expect(debit.transaction?.amount, 894000);
      expect(debit.transaction?.isCredit, isFalse);
      expect(ambiguous.requiresReview, isTrue);
    });

    test('parses Sepah grouped debit and keeps sender identity separate', () {
      final result = BankSmsParser.parse(
        senderId: 'SEPAH BANK',
        body: '''
*بانک سپه*
عملیات متمرکز گروهی
برداشت از: [شماره حساب ماسک شد؛ پایان 9765]
مبلغ: 200,000 ریال
03/11/13_10:57
موجودی: 695,127 ریال
''',
      );

      expect(result.transaction?.bank, 'بانک سپه');
      expect(result.transaction?.amount, 200000);
      expect(result.transaction?.isCredit, isFalse);
      expect(result.transaction?.balance, 695127);
    });

    test('parses the confirmed Bloo balance-increase wording as credit', () {
      final result = BankSmsParser.parse(
        senderId: '0999 998 7641',
        body: '''
بلو
دریافت پل
سیدصادق عزیز، 500,000 ریال به حساب شما نشست.
موجودی: 22,108,580 ریال
00:52
1405.10.04
''',
      );

      expect(result.requiresReview, isFalse, reason: result.reason ?? 'Bloo credit was not parsed');
      expect(result.transaction!.bank, 'بانک سامان');
      expect(result.transaction!.amount, 500000);
      expect(result.transaction!.isCredit, isTrue);
      expect(result.transaction!.balance, 22108580);
      expect(result.transaction!.accountNumber, isNull);
    });

    test('parses the confirmed Bloo balance-decrease wording as debit', () {
      final result = BankSmsParser.parse(
        senderId: '09999987641',
        body: '''
بلو
برداشت
سیدصادق عزیز، 125,000 ریال از حساب شما پرید.
موجودی: 21,983,580 ریال
00:53
1405.10.04
''',
      );

      expect(result.requiresReview, isFalse, reason: result.reason ?? 'Bloo debit was not parsed');
      expect(result.transaction!.bank, 'بانک سامان');
      expect(result.transaction!.amount, 125000);
      expect(result.transaction!.isCredit, isFalse);
      expect(result.transaction!.balance, 21983580);
      expect(result.transaction!.accountNumber, isNull);
    });

    test('parses Bloo referral reward as credit and blocks OTP as ledger entry', () {
      final reward = BankSmsParser.parse(
        senderId: '0999 998 7641',
        body: '''
بلو
مبلغ 300,000 ریال بابت معرفی بلو در حساب نشست.
موجودی: 2,367,910 ریال
08:17
1403/10/05
''',
      );
      final otp = BankSmsParser.parse(
        senderId: '0999 998 7641',
        body: '''
خرید
رمز پویا: [حذف شد]
مبلغ: 940,000 ریال
مایکت
''',
      );

      expect(reward.transaction?.bank, 'بانک سامان');
      expect(reward.transaction?.amount, 300000);
      expect(reward.transaction?.isCredit, isTrue);
      expect(otp.requiresReview, isTrue);
    });

    test('parses masked Tejarat account SMS but does not invent account identity', () {
      final result = BankSmsParser.parse(
        body: '''
بانک تجارت
حساب: •••••••••9336
برداشت: 8,959,100 ریال
از طریق: شعبه
کدشعبه: 6012
مانده: 100,000 ریال
1405/10/03
14:58
''',
      );

      expect(result.transaction?.bank, 'بانک تجارت');
      expect(result.transaction?.amount, 8959100);
      expect(result.transaction?.isCredit, isFalse);
      expect(result.transaction?.balance, 100000);
      expect(result.transaction?.accountNumber, isNull);
    });

    test('parses Eghtesad Novin signed credit fixture', () {
      final result = BankSmsParser.parse(
        senderId: '90004800',
        body: '''
پرداخت نوین
627412-**-8961
+80,000,000
05/09/30 13:01:33
مانده: 131,909,488
''',
      );

      expect(result.transaction?.bank, 'بانک اقتصاد نوین');
      expect(result.transaction?.amount, 80000000);
      expect(result.transaction?.isCredit, isTrue);
      expect(result.transaction?.cardLast4, '8961');
    });
  });
}
