/// Central, conservative identity data for supported bank SMS senders.
///
/// Only sender IDs confirmed from observed project messages belong in
/// [senderIds]. Unknown numeric sender IDs must remain unclassified.
class BankSmsIdentityProfile {
  const BankSmsIdentityProfile({
    required this.bankName,
    this.senderIds = const <String>[],
    this.senderAliases = const <String>[],
    this.bodyMarkers = const <String>[],
  });

  final String bankName;
  final List<String> senderIds;
  final List<String> senderAliases;
  final List<String> bodyMarkers;
}

class BankSmsIdentityRepository {
  BankSmsIdentityRepository._();

  static const profiles = <BankSmsIdentityProfile>[
    BankSmsIdentityProfile(
      bankName: 'پتروکارت',
      senderIds: <String>['98300073058'],
      bodyMarkers: <String>['شرکت عملیات غیر صنعتی'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک اقتصاد نوین',
      senderIds: <String>['90004800'],
      bodyMarkers: <String>['پرداخت نوین'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک ملت',
      senderAliases: <String>['Mellat', 'Bank mellat'],
      bodyMarkers: <String>['بانک ملت'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک تجارت',
      bodyMarkers: <String>['بانک تجارت'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک ملی ایران',
      senderIds: <String>['700717'],
      bodyMarkers: <String>['بانک ملی ایران', 'بانک ملی'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک صادرات ایران',
      senderAliases: <String>['BankSaderat'],
      bodyMarkers: <String>['بانک صادرات ایران', 'بانک صادرات'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک سپه',
      senderAliases: <String>['SEPAH BANK'],
      bodyMarkers: <String>['بانک سپه'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک رفاه کارگران',
      bodyMarkers: <String>['بانک رفاه کارگران', 'بانک رفاه'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک کشاورزی',
      bodyMarkers: <String>['بانک کشاورزی'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک مسکن',
      bodyMarkers: <String>['بانک مسکن'],
    ),
    BankSmsIdentityProfile(
      bankName: 'پست بانک ایران',
      bodyMarkers: <String>['پست بانک ایران', 'پست بانک'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک توسعه تعاون',
      bodyMarkers: <String>['بانک توسعه تعاون'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک صنعت و معدن',
      bodyMarkers: <String>['بانک صنعت و معدن'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک توسعه صادرات ایران',
      bodyMarkers: <String>['بانک توسعه صادرات ایران', 'بانک توسعه صادرات'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک پارسیان',
      bodyMarkers: <String>['بانک پارسیان'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک پاسارگاد',
      bodyMarkers: <String>['بانک پاسارگاد'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک سامان',
      senderIds: <String>['09999987641'],
      senderAliases: <String>['بلو'],
      bodyMarkers: <String>['بانک سامان'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک سرمایه',
      senderIds: <String>['7007058'],
      bodyMarkers: <String>['بانک سرمایه'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک شهر',
      bodyMarkers: <String>['بانک شهر'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک دی',
      bodyMarkers: <String>['بانک دی'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک گردشگری',
      bodyMarkers: <String>['بانک گردشگری'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک کارآفرین',
      bodyMarkers: <String>['بانک کارآفرین'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک سینا',
      bodyMarkers: <String>['بانک سینا'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک ایران زمین',
      bodyMarkers: <String>['بانک ایران زمین'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک خاورمیانه',
      bodyMarkers: <String>['بانک خاورمیانه'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک قرض‌الحسنه مهر ایران',
      senderAliases: <String>['B.QMEHRIRAN'],
      bodyMarkers: <String>['بانک قرض‌الحسنه مهر ایران', 'بانک مهر ایران'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک قرض‌الحسنه رسالت',
      bodyMarkers: <String>['بانک قرض‌الحسنه رسالت', 'بانک رسالت'],
    ),
    BankSmsIdentityProfile(
      bankName: 'مؤسسه اعتباری ملل',
      bodyMarkers: <String>['مؤسسه اعتباری ملل', 'بانک ملل'],
    ),
  ];

  static String _normalizeDigits(String value) {
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var result = value;
    for (var i = 0; i < 10; i++) {
      result = result.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
    }
    return result;
  }

  static String normalizeSender(String value) => _normalizeDigits(value)
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');

  static String normalizeAccountNumber(String value) =>
      _normalizeDigits(value).replaceAll(RegExp(r'[^0-9]'), '');

  /// Identity priority: a previously confirmed full account number first,
  /// then a user-confirmed sender, then the conservative built-in evidence.
  static BankSmsIdentityProfile? resolve({
    required String body,
    String? senderId,
    String? accountBank,
    String? learnedSenderBank,
  }) {
    final accountName = (accountBank ?? '').trim();
    if (accountName.isNotEmpty) {
      for (final profile in profiles) {
        if (profile.bankName == accountName) return profile;
      }
      // Account mappings are user-confirmed identities and may name a custom bank.
      return BankSmsIdentityProfile(bankName: accountName);
    }

    final learnedName = (learnedSenderBank ?? '').trim();
    if (learnedName.isNotEmpty) {
      for (final profile in profiles) {
        if (profile.bankName == learnedName) return profile;
      }
      // A user may register a bank that is not part of the built-in catalog.
      // Generic transaction parsing can still use this confirmed bank identity.
      return BankSmsIdentityProfile(bankName: learnedName);
    }

    final sender = normalizeSender(senderId ?? '');
    if (sender.isNotEmpty) {
      final senderMatches = profiles.where((profile) =>
          profile.senderIds.any((id) => normalizeSender(id) == sender) ||
          profile.senderAliases.any((alias) => normalizeSender(alias) == sender));
      if (senderMatches.length == 1) return senderMatches.single;
      if (senderMatches.length > 1) return null;
    }

    final bodyMatches = profiles
        .where((profile) => profile.bodyMarkers.any(body.contains))
        .toList();
    return bodyMatches.length == 1 ? bodyMatches.single : null;
  }
}
