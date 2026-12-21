import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'bank_sms_identity_repository.dart';

class BankSmsSenderRuleSyncResult {
  const BankSmsSenderRuleSyncResult({
    required this.uploaded,
    required this.downloaded,
    required this.conflicts,
  });

  final int uploaded;
  final int downloaded;
  final List<Map<String, String>> conflicts;
}

/// Syncs sender-to-bank rules only. SMS bodies, account numbers, cards,
/// balances and transactions are never read or uploaded by this class.
class BankSmsSenderRuleSync {
  static const senderMapKey = 'sf_bank_sms_sender_banks_v1';
  static const versionMapKey = 'sf_bank_sms_sender_rule_versions_v1';
  static const conflictKey = 'sf_bank_sms_sender_rule_conflicts_v1';

  static Map<String, String> _readMap(String? raw) {
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw) as Map;
      return <String, String>{
        for (final entry in decoded.entries)
          BankSmsIdentityRepository.normalizeSender(entry.key.toString()):
              entry.value.toString().trim(),
      }..removeWhere((key, value) => key.isEmpty || value.isEmpty);
    } catch (_) {
      return <String, String>{};
    }
  }

  static Future<void> saveLocalRule({
    required String sender,
    required String bankName,
  }) async {
    final key = BankSmsIdentityRepository.normalizeSender(sender);
    final bank = bankName.trim();
    if (key.isEmpty || bank.isEmpty) {
      throw ArgumentError('شناسه فرستنده و نام بانک الزامی است.');
    }
    final prefs = await SharedPreferences.getInstance();
    final rules = _readMap(prefs.getString(senderMapKey));
    final versions = _readMap(prefs.getString(versionMapKey));
    rules[key] = bank;
    versions[key] = DateTime.now().toUtc().toIso8601String();
    await prefs.setString(senderMapKey, jsonEncode(rules));
    await prefs.setString(versionMapKey, jsonEncode(versions));

    final conflicts = _readConflicts(prefs.getString(conflictKey))
      ..removeWhere((item) => item['sender_key'] == key);
    await prefs.setString(conflictKey, jsonEncode(conflicts));
  }

  static List<Map<String, String>> _readConflicts(String? raw) {
    if (raw == null || raw.isEmpty) return <Map<String, String>>[];
    try {
      return (jsonDecode(raw) as List)
          .map((item) => Map<String, String>.from(item as Map))
          .toList();
    } catch (_) {
      return <Map<String, String>>[];
    }
  }

  static Future<BankSmsSenderRuleSyncResult> sync({
    required SupabaseClient client,
    required String userId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final localRules = _readMap(prefs.getString(senderMapKey));
    final localVersions = _readMap(prefs.getString(versionMapKey));
    final remoteRows = await client
        .from('bank_sms_sender_rules')
        .select('sender_key,bank_name,revision,updated_at')
        .eq('user_id', userId) as List;

    final remoteByKey = <String, Map<String, dynamic>>{};
    for (final raw in remoteRows) {
      final row = Map<String, dynamic>.from(raw as Map);
      final key = BankSmsIdentityRepository.normalizeSender(
        (row['sender_key'] ?? '').toString(),
      );
      if (key.isNotEmpty) remoteByKey[key] = row;
    }

    final conflicts = <Map<String, String>>[];
    final uploads = <Map<String, dynamic>>[];
    var downloaded = 0;

    for (final entry in remoteByKey.entries) {
      final key = entry.key;
      final remote = entry.value;
      final remoteBank = (remote['bank_name'] ?? '').toString().trim();
      final localBank = localRules[key];
      final remoteUpdatedAt = DateTime.tryParse(
        (remote['updated_at'] ?? '').toString(),
      );
      final localUpdatedAt = DateTime.tryParse(localVersions[key] ?? '');

      if (remoteBank.isEmpty) continue;
      if (localBank == null) {
        localRules[key] = remoteBank;
        if (remoteUpdatedAt != null) {
          localVersions[key] = remoteUpdatedAt.toUtc().toIso8601String();
        }
        downloaded++;
        continue;
      }
      if (localBank == remoteBank) {
        if (remoteUpdatedAt != null &&
            (localUpdatedAt == null || remoteUpdatedAt.isAfter(localUpdatedAt))) {
          localVersions[key] = remoteUpdatedAt.toUtc().toIso8601String();
        }
        continue;
      }

      if (localUpdatedAt != null &&
          remoteUpdatedAt != null &&
          localUpdatedAt.isAfter(remoteUpdatedAt)) {
        uploads.add(_row(userId, key, localBank, localUpdatedAt,
            ((remote['revision'] as num?)?.toInt() ?? 0) + 1));
      } else if (localUpdatedAt == null ||
          (remoteUpdatedAt != null && remoteUpdatedAt.isAfter(localUpdatedAt))) {
        localRules[key] = remoteBank;
        if (remoteUpdatedAt != null) {
          localVersions[key] = remoteUpdatedAt.toUtc().toIso8601String();
        }
        downloaded++;
      } else {
        conflicts.add({
          'sender_key': key,
          'local_bank': localBank,
          'remote_bank': remoteBank,
        });
      }
    }

    for (final entry in localRules.entries) {
      if (remoteByKey.containsKey(entry.key)) continue;
      final updatedAt = DateTime.tryParse(localVersions[entry.key] ?? '') ??
          DateTime.now().toUtc();
      uploads.add(_row(userId, entry.key, entry.value, updatedAt, 1));
    }

    if (uploads.isNotEmpty) {
      await client.from('bank_sms_sender_rules').upsert(
            uploads,
            onConflict: 'user_id,sender_key',
          );
    }

    await prefs.setString(senderMapKey, jsonEncode(localRules));
    await prefs.setString(versionMapKey, jsonEncode(localVersions));
    await prefs.setString(conflictKey, jsonEncode(conflicts));

    return BankSmsSenderRuleSyncResult(
      uploaded: uploads.length,
      downloaded: downloaded,
      conflicts: conflicts,
    );
  }

  static Map<String, dynamic> _row(
    String userId,
    String key,
    String bank,
    DateTime updatedAt,
    int revision,
  ) {
    final numeric = RegExp(r'^\d+$').hasMatch(key);
    return <String, dynamic>{
      'user_id': userId,
      'sender_key': key,
      'sender_type': numeric ? 'numeric' : 'named',
      'bank_name': bank,
      'revision': revision,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}
).hasMatch(key);
    return <String, dynamic>{
      'user_id': userId,
      'sender_key': key,
      'sender_type': numeric ? 'numeric' : 'named',
      'bank_name': bank,
      'revision': revision,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}
).hasMatch(key);
    return <String, dynamic>{
      'user_id': userId,
      'sender_key': key,
      'sender_type': numeric ? 'numeric' : 'named',
      'bank_name': bank,
      'revision': revision,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}
).hasMatch(key);
    return <String, dynamic>{
      'user_id': userId,
      'sender_key': key,
      'sender_type': numeric ? 'numeric' : 'named',
      'bank_name': bank,
      'revision': revision,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}
