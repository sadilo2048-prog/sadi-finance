import 'dart:convert';

import 'bank_sms_identity_repository.dart';

/// Normalized result from a supported bank SMS. All monetary values are Rials.
class ParsedBankSms {
  const ParsedBankSms({
    required this.bank,
    required this.amount,
    required this.isCredit,
    required this.balance,
    required this.description,
    required this.sourceText,
    this.accountNumber,
    this.cardLast4,
    this.section,
    this.senderId,
    this.timestampText,
  });

  final String bank;
  final int amount;
  final bool isCredit;
  final int? balance;
  final String description;
  final String sourceText;
  final String? accountNumber;
  final String? cardLast4;
  final String? section;
  final String? senderId;
  final String? timestampText;
}

class BankSmsParseResult {
  const BankSmsParseResult._(this.transaction, this.reason);

  const BankSmsParseResult.parsed(ParsedBankSms value)
      : this._(value, null);

  const BankSmsParseResult.review(String reason)
      : this._(null, reason);

  final ParsedBankSms? transaction;
  final String? reason;

  bool get requiresReview => transaction == null;
}

class BankSmsParser {
  static const petroCardSender = '98300073058';
  static const eghtesadNovinSender = '90004800';

  static String _digits(String value) {
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var result = value;
    for (var i = 0; i < 10; i++) {
      result = result.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
    }
    return result;
  }

  static String _clean(String value) => _digits(value)
      .replaceAll('\u00a0', ' ')
      .replaceAll('\u202f', ' ')
      .replaceAll('\u066c', ',')
      // Remove Unicode bidi controls that can be embedded around mixed Persian/Latin runs.
      .replaceAll(RegExp(r'[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '')
      .replaceAll('\u200c', ' ')
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک')
      .trim();

  static int? _firstInt(Iterable<RegExpMatch> matches, String text) {
    for (final match in matches) {
      final raw = (match.group(1) ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      final value = int.tryParse(raw);
      if (value != null && value > 0) return value;
    }
    return null;
  }

  static String? _capture(String text, String pattern, {int group = 1}) {
    final match = RegExp(pattern, caseSensitive: false).firstMatch(text);
    final value = match?.group(group)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  static BankSmsParseResult parse({
    required String body,
    String? senderId,
    Map<String, List<String>> knownAccountBanks = const <String, List<String>>{},
    Map<String, String> learnedSenderBanks = const <String, String>{},
    String? bankOverride,
  }) {
    final text = _clean(body);
    final sender = _digits(senderId ?? '').replaceAll(RegExp(r'\s+'), '');
    final accountNumber = _capture(
      text,
      r'(?:شماره\s*حساب|حساب(?:\s*(?:بانکی|شماره))?)\s*[:：]?\s*([0-9][0-9\s-]{6,}[0-9])',
    );
    final normalizedAccount = BankSmsIdentityRepository.normalizeAccountNumber(
      accountNumber ?? '',
    );
    final accountBanks = (knownAccountBanks[normalizedAccount] ?? const <String>[])
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet();
    if (accountBanks.length > 1 && bankOverride == null) {
      return const BankSmsParseResult.review(
        'تعارض شناسایی: شماره حساب قبلاً به بیش از یک بانک نسبت داده شده است؛ انتخاب دستی لازم است.',
      );
    }
    final learnedSender = learnedSenderBanks[
      BankSmsIdentityRepository.normalizeSender(sender)
    ];
    final identity = bankOverride != null
        ? BankSmsIdentityRepository.resolve(
            body: text,
            senderId: sender,
            accountBank: bankOverride,
          )
        : BankSmsIdentityRepository.resolve(
            body: text,
            senderId: sender,
            accountBank: accountBanks.isEmpty ? null : accountBanks.single,
            learnedSenderBank: learnedSender,
          );
    final bank = identity?.bankName;
    String? section;

    if (bank == 'پتروکارت') {
      if (text.contains('رستوران')) {
        section = 'رستوران';
      } else if (text.contains('ورزشی')) {
        section = 'فرهنگی ورزشی';
      } else {
        return const BankSmsParseResult.review(
            'بخش پتروکارت در پیامک مشخص نیست.');
      }
    }

    if (bank == null) {
      return const BankSmsParseResult.review(
          'بانک پیامک با اطمینان قابل تشخیص نیست یا شواهد شناسایی با هم تعارض دارند.');
    }

    // OTP/authorization notices and loan-payment confirmations are not
    // completed account-ledger transactions.
    if (RegExp(r'رمز\s*(?:پویا|یکبارمصرف)|رمز خرید|کد تایید|کد تأیید|با موفقیت انجام شد.*تسهیلات')
        .hasMatch(text)) {
      return const BankSmsParseResult.review(
          'پیامک رمز/تأیید یا گزارش پرداخت تسهیلات است، نه گردش قطعی حساب.');
    }

    final creditWords = RegExp(r'واریز|افزایش موجودی|دریافت|در حساب نشست');
    final debitWords = RegExp(r'برداشت|خرید|پرداخت|قسط|اقساط|قبض|کسر گردید');
    final saysCredit = creditWords.hasMatch(text);
    final saysDebit = debitWords.hasMatch(text);

    RegExpMatch? signedMatch;
    // Labelled formats: Melli, Saderat, Sarmayeh and account statements.
    signedMatch = RegExp(
      r'(?:قسط|اقساط|حواله\s*پل|انتقال(?:ی|ي)?|انتقالي|قبض(?:\s*برق)?|برداشت|واریز|مبلغ)\s*[:：]?\s*([+-]?\s*[\d,]+)\s*([+-]?)',
      caseSensitive: false,
    ).firstMatch(text);

    // Mehr Iran and some statement formats put a signed amount on its own line.
    signedMatch ??= RegExp(
      r'(?:^|\n)\s*([+-]\s*[\d,]+|[\d,]+\s*[+-])\s*(?=\n|$)',
      multiLine: true,
    ).firstMatch(text);

    int? amount;
    bool? signedCredit;
    if (signedMatch != null) {
      final raw = signedMatch.group(1) ?? '';
      final matchedText = signedMatch.group(0) ?? '';
      final suffix = RegExp(r'[+-]\s*$').firstMatch(matchedText)?.group(0) ?? '';
      amount = int.tryParse(raw.replaceAll(RegExp(r'[^0-9]'), ''));
      final sign = raw.contains('+') || suffix.contains('+')
          ? '+'
          : raw.contains('-') || suffix.contains('-')
              ? '-'
              : '';
      if (sign.isNotEmpty) signedCredit = sign == '+';
    }

    // Descriptive notices such as Bloo referral rewards.
    if (amount == null && bank == 'بانک سامان') {
      final reward = RegExp(
        r'(?:مبلغ|شارژ[^\n]*?مبلغ)\s*[:：]?\s*([\d,]+)\s*ریال',
      ).firstMatch(text);
      if (reward != null) {
        amount = int.tryParse((reward.group(1) ?? '').replaceAll(',', ''));
      }
      amount ??= _firstInt(
        RegExp(r'([\d,]+)\s*ریال\s*از\s*حساب').allMatches(text),
        text,
      );
    }

    // PetroCard's amount is tied to its wallet section.
    if (amount == null && bank == 'پتروکارت') {
      amount = _firstInt(
        RegExp(r'([\d,]+)\s*ریال\s*از\s*بخش').allMatches(text),
        text,
      );
    }

    if (amount == null || amount <= 0) {
      return const BankSmsParseResult.review(
          'مبلغ تراکنش از پیامک استخراج نشد.');
    }

    final isCredit = signedCredit ?? saysCredit;
    final isDebit = signedCredit == null ? saysDebit : !signedCredit;
    if (isCredit == isDebit) {
      return const BankSmsParseResult.review(
          'نوع تراکنش از متن یا علامت مبلغ با اطمینان مشخص نیست.');
    }

    final balanceText = _capture(
      text,
      r'(?:مانده|موجودی)\s*:?\s*([\d,]+)',
    );
    final balance = balanceText == null
        ? null
        : int.tryParse(balanceText.replaceAll(RegExp(r'[^0-9]'), ''));

    final maskedCard = _capture(
      text,
      r'([0-9]{6}\s*[-–]\s*\*{2}\s*[-–]\s*[0-9]{4})',
    );
    final cardLast4 = maskedCard == null
        ? _capture(text, r'(?:کارت|شماره کارت)\s*:?\s*[0-9* -]*([0-9]{4})')
        : maskedCard.replaceAll(RegExp(r'[^0-9]'), '').substring(6);

    // Accept the slash, dot, and dash date separators used by bank notifications.
    final timestamp = _capture(
      text,
      r'((?:13|14)?[0-9]{2}[./-][0-9]{1,2}[./-][0-9]{1,2}(?:\s+|[-–])?[0-9]{0,2}:?[0-9]{0,2}(?::[0-9]{2})?)',
    );

    return BankSmsParseResult.parsed(
      ParsedBankSms(
        bank: bank,
        amount: amount,
        isCredit: isCredit,
        balance: balance,
        description: bank == 'پتروکارت' ? section! : bank,
        sourceText: body,
        accountNumber: accountNumber,
        cardLast4: cardLast4,
        section: section,
        senderId: sender.isEmpty ? null : sender,
        timestampText: timestamp,
      ),
    );
  }

  /// A stable, non-cryptographic key for local duplicate suppression.
  /// The app must not upload or log the original SMS body.
  static String fingerprint(String senderId, String body) {
    final normalized = _clean(body).replaceAll(RegExp(r'\s+'), ' ');
    final bytes = utf8.encode('$senderId|$normalized');
    var first = 0x811c9dc5;
    var second = 0x9e3779b9;
    for (final byte in bytes) {
      first = ((first ^ byte) * 0x01000193) & 0xffffffff;
      second = ((second ^ byte) * 0x85ebca6b) & 0xffffffff;
    }
    return '${bytes.length}-${first.toRadixString(16).padLeft(8, '0')}-${second.toRadixString(16).padLeft(8, '0')}';
  }
}
).firstMatch(matchedText)?.group(0) ?? '';
      amount = int.tryParse(raw.replaceAll(RegExp(r'[^0-9]'), ''));
      final sign = raw.contains('+') || suffix.contains('+')
          ? '+'
          : raw.contains('-') || suffix.contains('-')
              ? '-'
              : '';
      if (sign.isNotEmpty) signedCredit = sign == '+';
    }

    // Descriptive notices such as Bloo referral rewards.
    if (amount == null && bank == 'بانک سامان') {
      final reward = RegExp(
        r'(?:مبلغ|شارژ[^\n]*?مبلغ)\s*[:：]?\s*([\d,]+)\s*ریال',
      ).firstMatch(text);
      if (reward != null) {
        amount = int.tryParse((reward.group(1) ?? '').replaceAll(',', ''));
      }
      amount ??= _firstInt(
        RegExp(r'([\d,]+)\s*ریال\s*از\s*حساب').allMatches(text),
        text,
      );
    }

    // PetroCard's amount is tied to its wallet section.
    if (amount == null && bank == 'پتروکارت') {
      amount = _firstInt(
        RegExp(r'([\d,]+)\s*ریال\s*از\s*بخش').allMatches(text),
        text,
      );
    }

    if (amount == null || amount <= 0) {
      return const BankSmsParseResult.review(
          'مبلغ تراکنش از پیامک استخراج نشد.');
    }

    final isCredit = signedCredit ?? saysCredit;
    final isDebit = signedCredit == null ? saysDebit : !signedCredit;
    if (isCredit == isDebit) {
      return const BankSmsParseResult.review(
          'نوع تراکنش از متن یا علامت مبلغ با اطمینان مشخص نیست.');
    }

    final balanceText = _capture(
      text,
      r'(?:مانده|موجودی)\s*:?\s*([\d,]+)',
    );
    final balance = balanceText == null
        ? null
        : int.tryParse(balanceText.replaceAll(RegExp(r'[^0-9]'), ''));

    final maskedCard = _capture(
      text,
      r'([0-9]{6}\s*[-–]\s*\*{2}\s*[-–]\s*[0-9]{4})',
    );
    final cardLast4 = maskedCard == null
        ? _capture(text, r'(?:کارت|شماره کارت)\s*:?\s*[0-9* -]*([0-9]{4})')
        : maskedCard.replaceAll(RegExp(r'[^0-9]'), '').substring(6);

    // Accept the slash, dot, and dash date separators used by bank notifications.
    final timestamp = _capture(
      text,
      r'((?:13|14)?[0-9]{2}[./-][0-9]{1,2}[./-][0-9]{1,2}(?:\s+|[-–])?[0-9]{0,2}:?[0-9]{0,2}(?::[0-9]{2})?)',
    );

    return BankSmsParseResult.parsed(
      ParsedBankSms(
        bank: bank,
        amount: amount,
        isCredit: isCredit,
        balance: balance,
        description: bank == 'پتروکارت' ? section! : bank,
        sourceText: body,
        accountNumber: accountNumber,
        cardLast4: cardLast4,
        section: section,
        senderId: sender.isEmpty ? null : sender,
        timestampText: timestamp,
      ),
    );
  }

  /// A stable, non-cryptographic key for local duplicate suppression.
  /// The app must not upload or log the original SMS body.
  static String fingerprint(String senderId, String body) {
    final normalized = _clean(body).replaceAll(RegExp(r'\s+'), ' ');
    final bytes = utf8.encode('$senderId|$normalized');
    var first = 0x811c9dc5;
    var second = 0x9e3779b9;
    for (final byte in bytes) {
      first = ((first ^ byte) * 0x01000193) & 0xffffffff;
      second = ((second ^ byte) * 0x85ebca6b) & 0xffffffff;
    }
    return '${bytes.length}-${first.toRadixString(16).padLeft(8, '0')}-${second.toRadixString(16).padLeft(8, '0')}';
  }
}
