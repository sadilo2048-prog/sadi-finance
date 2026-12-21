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

    test('parses Eghtesad Novin dashed account and Rial-suffixed amount', () {
      final result = BankSmsParser.parse(
        senderId: BankSmsParser.eghtesadNovinSender,
        body: '''
برداشت: 314-206-7091854-6
-5,270,000ريال
مانده: 1,234,567,890ريال
05/08/10 10:04
''',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک اقتصاد نوین');
      expect(result.transaction!.accountNumber, '314-206-7091854-6');
      expect(result.transaction!.amount, 5270000);
      expect(result.transaction!.isCredit, isFalse);
      expect(result.transaction!.balance, 1234567890);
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

    test('parses Bank Melli Pol transfer with a five-digit account and plus sign', () {
      final result = BankSmsParser.parse(
        senderId: '700717',
        body: 'بانك ملي ايران\nحواله پل:500,000+\nحساب:27006\nمانده:1,000,040\n0930-19:13',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک ملی ایران');
      expect(result.transaction!.accountNumber, '27006');
      expect(result.transaction!.amount, 500000);
      expect(result.transaction!.isCredit, isTrue);
      expect(result.transaction!.balance, 1000040);
    });

    test('normalizes Arabic letters in Bank Sarmayeh SMS', () {
      final result = BankSmsParser.parse(
        body: 'بانك سرمايه\nانتقال وجه آني\nبرداشت از:2304-713-2606796-1\nمبلغ:500,000\nتاريخ:1405/9/30\nزمان:19:24:20\nمانده:99,400,500',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک سرمایه');
      expect(result.transaction!.accountNumber, '2304-713-2606796-1');
      expect(result.transaction!.amount, 500000);
      expect(result.transaction!.isCredit, isFalse);
      expect(result.transaction!.balance, 99400500);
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

    test('does not treat Eghtesad Novin payment-service name as transaction direction', () {
      final result = BankSmsParser.parse(
        senderId: BankSmsParser.eghtesadNovinSender,
        body: 'پرداخت نوین\n-1,000,000\nمانده: 30,909,488',
      );

      expect(result.requiresReview, isFalse);
      expect(result.transaction!.bank, 'بانک اقتصاد نوین');
      expect(result.transaction!.amount, 1000000);
      expect(result.transaction!.isCredit, isFalse);
      expect(result.transaction!.balance, 30909488);
    });
  });
}
