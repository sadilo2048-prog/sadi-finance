/// Experimental first-stage classifier for Iranian bank SMS messages.
///
/// This module is intentionally isolated from the production parser and ledger.
/// It only decides whether a message looks like a completed transaction; it
/// never creates or imports a financial record.
enum BankSmsMessageCategory {
  completedTransaction,
  otp,
  promotional,
  failedTransaction,
  pendingTransaction,
  informational,
  unknown,
}

enum BankSmsSenderTrust { verified, unverified, missing }

class BankSmsClassification {
  const BankSmsClassification({
    required this.category,
    required this.senderTrust,
    required this.confidence,
    required this.reasonCode,
    required this.reason,
  });

  final BankSmsMessageCategory category;
  final BankSmsSenderTrust senderTrust;

  /// Confidence in the message category, not in the bank/account identity.
  final double confidence;
  final String reasonCode;
  final String reason;

  bool get isTransactionCandidate =>
      category == BankSmsMessageCategory.completedTransaction;

  /// Deliberately false: final import must also pass bank, account, amount,
  /// balance, duplicate and ledger validation in the existing pipeline.
  bool get canAutoImport => false;
}

class BankSmsIntelligence {
  BankSmsIntelligence._();

  static String normalize(String value) {
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var result = value;
    for (var i = 0; i < 10; i++) {
      result = result.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
    }
    return result
        .replaceAll('ك', 'ک')
        .replaceAll(RegExp(r'[يى]'), 'ی')
        .replaceAll(RegExp(r'[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '')
        .replaceAll('\u00a0', ' ')
        .replaceAll('\u200c', ' ')
        .toLowerCase()
        .trim();
  }

  static String normalizeSender(String value) => normalize(value)
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06ff]'), '');

  static final RegExp _amountPattern = RegExp(
    r'(?:[0-9]{1,3}(?:[,٬،][0-9]{3})+|[0-9]{3,})(?![0-9])',
  );

  static final List<RegExp> _otpPatterns = <RegExp>[
    RegExp(r'رمز\s*(?:پویا|یکبار\s*مصرف|یک\s*بار\s*مصرف|ورود|تایید|تأیید)'),
    RegExp(r'کد\s*(?:تایید|تأیید|فعال\s*سازی|ورود)'),
    RegExp(r'\botp\b|one[\s-]*time[\s-]*password|verification\s+code',
        caseSensitive: false),
  ];

  static final List<RegExp> _promotionPatterns = <RegExp>[
    RegExp(r'قرعه\s*کشی|برنده\s*شدید|جایزه|تخفیف|طرح\s*ویژه|هدیه\s*ویژه'),
    RegExp(r'اعتبار\s*هدیه|دعوت\s*از\s*دوستان|کد\s*معرفی'),
    RegExp(r'\b(?:discount|cashback offer|special offer|winner|prize)\b',
        caseSensitive: false),
  ];

  static final List<RegExp> _failedPatterns = <RegExp>[
    RegExp(r'تراکنش.{0,80}(?:ناموفق|موفق\s*نبود|انجام\s*نشد)'),
    RegExp(r'(?:عملیات|پرداخت|انتقال).{0,20}(?:ناموفق|لغو\s*شد|انجام\s*نشد)'),
    RegExp(r'موجودی\s*کافی\s*نیست|عدم\s*انجام\s*تراکنش'),
    RegExp(r'\b(?:failed|declined|unsuccessful)\b', caseSensitive: false),
  ];

  static final List<RegExp> _pendingPatterns = <RegExp>[
    RegExp(r'در\s*انتظار\s*(?:تایید|تأیید|انجام)|در\s*حال\s*(?:پردازش|بررسی)'),
    RegExp(r'تراکنش\s*(?:در\s*انتظار|در\s*حال\s*انجام)|ثبت\s*اولیه'),
    RegExp(r'\b(?:pending|processing|scheduled)\b', caseSensitive: false),
  ];

  static final List<RegExp> _informationalPatterns = <RegExp>[
    RegExp(r'صورت\s*حساب|گردش\s*حساب|گزارش\s*موجودی'),
    RegExp(r'ورود\s*به\s*(?:سامانه|حساب)|تغییر\s*رمز|فعال\s*سازی\s*خدمات'),
    RegExp(r'اطلاع\s*رسانی|به\s*روز\s*رسانی\s*اطلاعات'),
    RegExp(r'\b(?:statement|login alert|profile updated)\b',
        caseSensitive: false),
  ];

  static final List<RegExp> _transactionPatterns = <RegExp>[
    RegExp(r'برداشت|واریز|خرید|کارت\s*به\s*کارت|انتقال\s*وجه'),
    RegExp(r'حواله|پرداخت|دریافت\s*وجه|تراکنش\s*(?:موفق|انجام\s*شد)'),
    RegExp(r'\b(?:debited|credited|withdrawn|deposited|transferred|paid)\b',
        caseSensitive: false),
  ];

  static bool _matches(List<RegExp> patterns, String text) =>
      patterns.any((pattern) => pattern.hasMatch(text));

  /// A number elsewhere in the SMS (especially the balance) is not enough.
  /// Require a plausible amount after a transaction signal and stop scanning
  /// when a balance label is reached.
  static bool _hasTransactionAmount(String text) {
    final signals = RegExp(
      r'برداشت|واریز|خرید|کارت\\s*به\\s*کارت|انتقال\\s*وجه|حواله|پرداخت|دریافت\\s*وجه|\\b(?:debited|credited|withdrawn|deposited|transferred|paid)\\b',
      caseSensitive: false,
    );
    final amount = RegExp(
      r'(?:مبلغ\\s*[:：]?\\s*)?[-+]?\\s*(?:[0-9]{1,3}(?:[,٬،][0-9]{3})+|[0-9]{4,})(?![0-9])\\s*(?:ریال|تومان)?',
    );
    for (final signal in signals.allMatches(text)) {
      final end = (signal.end + 160).clamp(0, text.length);
      var segment = text.substring(signal.end, end);
      final balance = RegExp(r'مانده|موجودی').firstMatch(segment);
      if (balance != null) segment = segment.substring(0, balance.start);
      final candidate = amount.firstMatch(segment);
      if (candidate == null) continue;
      final token = candidate.group(0) ?? '';
      final hasCurrency = RegExp(r'ریال|تومان').hasMatch(token);
      final hasGrouping = RegExp(r'[,٬،]').hasMatch(token);
      final hasAmountLabel = RegExp(r'مبلغ').hasMatch(token);
      if (hasCurrency || hasGrouping || hasAmountLabel) return true;
    }
    return false;
  }

  static BankSmsClassification classify({
    required String body,
    String? senderId,
    Set<String> verifiedSenderIds = const <String>{},
  }) {
    final text = normalize(body);
    final sender = normalizeSender(senderId ?? '');
    final verified = sender.isNotEmpty &&
        verifiedSenderIds.map(normalizeSender).contains(sender);
    final trust = sender.isEmpty
        ? BankSmsSenderTrust.missing
        : verified
            ? BankSmsSenderTrust.verified
            : BankSmsSenderTrust.unverified;

    BankSmsClassification result(
      BankSmsMessageCategory category,
      double confidence,
      String code,
      String reason,
    ) =>
        BankSmsClassification(
          category: category,
          senderTrust: trust,
          confidence: confidence,
          reasonCode: code,
          reason: reason,
        );

    if (text.isEmpty) {
      return result(BankSmsMessageCategory.unknown, 1, 'empty_message',
          'متن پیامک خالی است.');
    }
    if (text.length > 5000) {
      return result(BankSmsMessageCategory.unknown, 1, 'message_too_long',
          'طول پیامک از حد مجاز بیشتر است.');
    }

    // Exclusion categories take precedence over generic transaction words.
    if (_matches(_otpPatterns, text)) {
      return result(BankSmsMessageCategory.otp, 0.99, 'otp',
          'پیام حاوی رمز یا کد تأیید است.');
    }
    if (_matches(_promotionPatterns, text)) {
      return result(BankSmsMessageCategory.promotional, 0.98, 'promotion',
          'پیام تبلیغاتی یا پیشنهاد تشویقی است.');
    }
    if (_matches(_failedPatterns, text)) {
      return result(BankSmsMessageCategory.failedTransaction, 0.98,
          'failed_transaction', 'تراکنش ناموفق یا لغوشده است.');
    }
    if (_matches(_pendingPatterns, text)) {
      return result(BankSmsMessageCategory.pendingTransaction, 0.97,
          'pending_transaction', 'تراکنش هنوز نهایی نشده است.');
    }
    if (_matches(_informationalPatterns, text) &&
        !_matches(_transactionPatterns, text)) {
      return result(BankSmsMessageCategory.informational, 0.95,
          'informational', 'پیام اطلاع‌رسانی است، نه تراکنش.');
    }

    if (_matches(_transactionPatterns, text)) {
      if (!_hasTransactionAmount(text)) {
        return result(BankSmsMessageCategory.unknown, 0.75,
            'transaction_without_amount',
            'نشانه تراکنش وجود دارد اما مبلغ قابل تشخیص نیست.');
      }
      return result(BankSmsMessageCategory.completedTransaction, 0.90,
          'completed_transaction',
          'نشانه تراکنش و مبلغ در پیام وجود دارد؛ بررسی حساب همچنان لازم است.');
    }

    return result(BankSmsMessageCategory.unknown, 0.55, 'no_transaction_signal',
        'نشانه کافی برای تشخیص تراکنش پیدا نشد.');
  }
}
