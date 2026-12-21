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
      senderAliases: <String>['Mellat'],
      bodyMarkers: <String>['بانک ملت'],
    ),
    BankSmsIdentityProfile(
      bankName: 'بانک تجارت',
      bodyMarkers: <String>['بانک تجارت'],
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
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Returns a profile only when all matching evidence points to one bank.
  /// Conflicting sender/body evidence and unknown IDs deliberately return null.
  static BankSmsIdentityProfile? resolve({
    required String body,
    String? senderId,
  }) {
    final sender = normalizeSender(senderId ?? '');
    final matches = <BankSmsIdentityProfile>{};

    for (final profile in profiles) {
      final senderIdMatch = profile.senderIds.any(
        (id) => normalizeSender(id) == sender,
      );
      final senderAliasMatch = profile.senderAliases.any(
        (alias) => normalizeSender(alias) == sender,
      );
      final bodyMatch = profile.bodyMarkers.any(body.contains);

      if (senderIdMatch || senderAliasMatch || bodyMatch) {
        matches.add(profile);
      }
    }

    return matches.length == 1 ? matches.single : null;
  }
}
