import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/bank_sms_intelligence.dart';

void main() {
  group('BankSmsIntelligence (experimental)', () {
    test('recognizes a completed Tejarat credit SMS with Persian digits', () {
      final result = BankSmsIntelligence.classify(
        senderId: 'TejaratBank',
        verifiedSenderIds: const {'TejaratBank'},
        body: 'بانک تجارت\nواریز: ۱۰٬۰۰۰ ریال\nمانده: ۷۰٬۱۰۰ ریال',
      );

      expect(result.category, BankSmsMessageCategory.completedTransaction);
      expect(result.senderTrust, BankSmsSenderTrust.verified);
      expect(result.isTransactionCandidate, isTrue);
      expect(result.canAutoImport, isFalse);
    });

    test('recognizes a completed withdrawal from an unverified sender', () {
      final result = BankSmsIntelligence.classify(
        senderId: 'unknown-900',
        body: 'برداشت 250,000 ریال از حساب شما. مانده: 500,000 ریال',
      );

      expect(result.category, BankSmsMessageCategory.completedTransaction);
      expect(result.senderTrust, BankSmsSenderTrust.unverified);
    });

    test('does not treat an OTP containing digits as a transaction', () {
      final result = BankSmsIntelligence.classify(
        senderId: 'BANK',
        body: 'رمز پویا: 482913 برای خرید اینترنتی',
      );

      expect(result.category, BankSmsMessageCategory.otp);
      expect(result.reasonCode, 'otp');
    });

    test('promotion takes precedence over transaction words', () {
      final result = BankSmsIntelligence.classify(
        body: 'با خرید از ما جایزه بگیرید؛ تخفیف ویژه و اعتبار هدیه',
      );

      expect(result.category, BankSmsMessageCategory.promotional);
    });

    test('rejects a failed transaction even when it contains amount', () {
      final result = BankSmsIntelligence.classify(
        body: 'تراکنش برداشت 250,000 ریال ناموفق بود',
      );

      expect(result.category, BankSmsMessageCategory.failedTransaction);
    });

    test('does not classify a pending transaction as completed', () {
      final result = BankSmsIntelligence.classify(
        body: 'انتقال وجه 500,000 ریال در انتظار تایید است',
      );

      expect(result.category, BankSmsMessageCategory.pendingTransaction);
    });

    test('classifies a statement-only message as informational', () {
      final result = BankSmsIntelligence.classify(
        body: 'صورت حساب ماهانه شما آماده است. مانده: 500,000 ریال',
      );

      expect(result.category, BankSmsMessageCategory.informational);
    });

    test('does not mistake balance-only number for transaction amount', () {
      final result = BankSmsIntelligence.classify(
        body: 'برداشت از حساب شما انجام شد\nمانده: 500,000 ریال',
      );

      expect(result.category, BankSmsMessageCategory.unknown);
      expect(result.reasonCode, 'transaction_without_amount');
    });

    test('does not mistake account number plus balance for transaction amount', () {
      final result = BankSmsIntelligence.classify(
        body: 'برداشت از حساب 123456789 انجام شد\\nمانده: 500,000 ریال',
      );

      expect(result.category, BankSmsMessageCategory.unknown);
      expect(result.reasonCode, 'transaction_without_amount');
    });

    test('recognizes transaction amount before a separate balance field', () {
      final result = BankSmsIntelligence.classify(
        body: 'برداشت پول\n5,000,000 ریال از حساب شما\nموجودی: 26,469,580 ریال',
      );

      expect(result.category, BankSmsMessageCategory.completedTransaction);
    });

    test('does not promote transaction words without a numeric amount', () {
      final result = BankSmsIntelligence.classify(
        body: 'برداشت از حساب شما انجام شد',
      );

      expect(result.category, BankSmsMessageCategory.unknown);
      expect(result.reasonCode, 'transaction_without_amount');
    });

    test('normalizes Persian and Arabic digits in sender IDs', () {
      expect(
        BankSmsIntelligence.normalizeSender('۹۰۰۰۴۸۰۰'),
        BankSmsIntelligence.normalizeSender('90004800'),
      );
      final result = BankSmsIntelligence.classify(
        senderId: '۹۰۰۰۴۸۰۰',
        verifiedSenderIds: const {'90004800'},
        body: 'واریز ۱۰۰۰۰ ریال',
      );
      expect(result.senderTrust, BankSmsSenderTrust.verified);
    });

    test('keeps missing sender identity separate from message category', () {
      final result = BankSmsIntelligence.classify(
        body: 'واریز 10,000 ریال',
      );
      expect(result.category, BankSmsMessageCategory.completedTransaction);
      expect(result.senderTrust, BankSmsSenderTrust.missing);
    });

    test('rejects empty and oversized messages safely', () {
      expect(
        BankSmsIntelligence.classify(body: '').reasonCode,
        'empty_message',
      );
      expect(
        BankSmsIntelligence.classify(body: 'x' * 5001).reasonCode,
        'message_too_long',
      );
    });
  });
}
