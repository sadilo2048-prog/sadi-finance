import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:workmanager/workmanager.dart';
import 'package:cross_file/cross_file.dart';
import 'package:payv/payv.dart' as payv;
import 'package:share_plus/share_plus.dart';
import 'sadi_admin_editor.dart';
import 'sadi_ai.dart';
import 'finance_dashboard_metrics.dart';
import 'finance_ledger.dart';
import 'finance_section.dart';
import 'music_control_position.dart';
import 'finance_case_risk.dart';
import 'due_urgency_color.dart';
import 'financial_calendar.dart';
import 'notification_center.dart';
import 'diagnostics.dart';
import 'payment_allocation.dart';
import 'receivables/debt_ledger_sync_adapter.dart';
import 'receivables/debt_net_position.dart';
import 'debt_transaction_actions.dart';
import 'banks_cards_page.dart';
import 'bank_sms_sender_rule_sync.dart';
import 'bank_sms_auto_processor.dart';


const _sadiAdminQueueKey = 'sf_contextual_admin_feedback_v1';
final GlobalKey<NavigatorState> _sadiFinanceNavigatorKey = GlobalKey<NavigatorState>();
final ValueNotifier<String> _sadiFinanceEnvironment = ValueNotifier<String>('خانه');
final ValueNotifier<String> _sadiFinanceTabLabel = ValueNotifier<String>('خانه');
final ValueNotifier<bool> _sadiAdminButtonVisible = ValueNotifier<bool>(true);
final ValueNotifier<bool> _sadiAdminOnLeft = ValueNotifier<bool>(false);
const List<Color> _sadiAdminColors = <Color>[gold, Color(0xFF64B5F6), Color(0xFF4DB6AC), Color(0xFFBA68C8)];
final ValueNotifier<int> _sadiAdminColorIndex = ValueNotifier<int>(0);

Future<void> _loadSadiAdminPreferences() async {
  final prefs = await SharedPreferences.getInstance();
  _sadiAdminOnLeft.value = prefs.getBool('sf_admin_button_left') ?? false;
  _sadiAdminColorIndex.value = (prefs.getInt('sf_admin_button_color') ?? 0).clamp(0, _sadiAdminColors.length - 1).toInt();
}

class _SadiFinanceRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> _pageStack = <Route<dynamic>>[];

  void _update(Route<dynamic>? route, {required bool isRoot}) {
    final name = route?.settings.name;
    if (name != null && name.trim().isNotEmpty && name != '/') {
      _sadiFinanceEnvironment.value = name;
    } else {
      _sadiFinanceEnvironment.value = isRoot
          ? _sadiFinanceTabLabel.value
          : 'صفحه داخلی • ${_sadiFinanceTabLabel.value}';
    }
    _sadiAdminButtonVisible.value = true;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      _sadiAdminButtonVisible.value = false;
      return;
    }
    _pageStack.add(route);
    _update(route, isRoot: _pageStack.length == 1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      _sadiAdminButtonVisible.value = true;
      return;
    }
    _pageStack.remove(route);
    final current = _pageStack.isNotEmpty ? _pageStack.last : previousRoute;
    _update(current, isRoot: _pageStack.length <= 1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) return;
    _pageStack.remove(route);
    final current = _pageStack.isNotEmpty ? _pageStack.last : previousRoute;
    _update(current, isRoot: _pageStack.length <= 1);
  }
}
final _sadiFinanceRouteObserver = _SadiFinanceRouteObserver();

Future<void> _openSadiContextAdmin() async {
  final context = _sadiFinanceNavigatorKey.currentContext;
  if (context == null) return;
  final environment = _sadiFinanceEnvironment.value;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(9)))),
          const SizedBox(height: 14),
          Row(children: [const Icon(Icons.tune_rounded, color: gold), const SizedBox(width: 9), Expanded(child: Text('مدیریت هوشمند • $environment', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))), IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close))]),
          const SizedBox(height: 6),
          Text('محیط فعلی به‌صورت خودکار تشخیص داده شده است. ابزارهای این منو فقط روی تنظیمات و گزارش‌ها اثر می‌گذارند؛ داده‌های مالی بدون تأیید تغییر نمی‌کنند.', style: const TextStyle(color: muted, fontSize: 11, height: 1.7)),
          const SizedBox(height: 14),
          _sadiAdminTile(Icons.bug_report_outlined, 'ثبت بازخورد برای همین محیط', 'ثبت ایراد یا پیشنهاد همراه نام محیط فعلی', () { Navigator.pop(sheetContext); _showSadiContextFeedback(environment); }),
          _sadiAdminTile(Icons.info_outline, 'اطلاعات محیط فعلی', environment, () { Navigator.pop(sheetContext); _showSadiEnvironmentInfo(environment); }),
          ValueListenableBuilder<bool>(valueListenable: _sadiAdminOnLeft, builder: (context, onLeft, _) => SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, value: onLeft, activeColor: gold, title: const Text('موقعیت دکمه شناور'), subtitle: Text(onLeft ? 'پایین صفحه، سمت چپ' : 'پایین صفحه، سمت راست'), onChanged: (value) async { _sadiAdminOnLeft.value = value; final prefs = await SharedPreferences.getInstance(); await prefs.setBool('sf_admin_button_left', value); })),
          ValueListenableBuilder<int>(valueListenable: _sadiAdminColorIndex, builder: (context, colorIndex, _) => _sadiAdminTile(Icons.palette_outlined, 'تغییر رنگ دکمه', const ['طلایی', 'آبی', 'فیروزه‌ای', 'بنفش'][colorIndex], () async { final next = (colorIndex + 1) % _sadiAdminColors.length; _sadiAdminColorIndex.value = next; final prefs = await SharedPreferences.getInstance(); await prefs.setInt('sf_admin_button_color', next); })),
          _sadiAdminTile(Icons.palette_outlined, 'ویرایش گسترده ظاهر و چیدمان', 'رنگ تأکیدی، اندازه نوشته‌ها، تراکم و بازنشانی تنظیمات ظاهری', () { final rootContext = _sadiFinanceNavigatorKey.currentContext; Navigator.pop(sheetContext); if (rootContext != null) SadiAdminEditor.show(rootContext); }),
          const SizedBox(height: 8),
          _sadiAdminTile(Icons.build_circle_outlined, 'مرکز ابزارهای Sadi Finance Tools', 'گزارش‌ها پس از اتصال به ابزارها به GitHub منتقل می‌شوند.', () { Navigator.pop(sheetContext); _showSadiToolsHandoffInfo(environment); }),
        ]),
      ),
    ),
  );
}

Widget _sadiAdminTile(IconData icon, String title, String subtitle, VoidCallback onTap) => ListTile(
  contentPadding: EdgeInsets.zero, leading: Icon(icon, color: gold), title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
  subtitle: Text(subtitle, style: const TextStyle(color: muted, fontSize: 10)), trailing: const Icon(Icons.chevron_left, color: gold), onTap: onTap,
);

Future<void> _showSadiContextFeedback(String environment) async {
  final context = _sadiFinanceNavigatorKey.currentContext;
  if (context == null) return;
  final title = TextEditingController();
  final details = TextEditingController();
  final save = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
    title: Text('گزارش • $environment'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان کوتاه')),
      const SizedBox(height: 10),
      TextField(controller: details, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'شرح ایراد یا تغییر دلخواه')),
      const SizedBox(height: 8),
      const Text('فقط متن و نام محیط ثبت می‌شود؛ پیامک‌ها، مبالغ، شماره حساب و تصاویر جمع‌آوری نمی‌شوند.', style: TextStyle(color: muted, fontSize: 10, height: 1.6)),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ارسال به Tools'))],
  ));
  if (save == true && title.text.trim().isNotEmpty && details.text.trim().isNotEmpty) {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sadiAdminQueueKey);
    final queue = raw == null ? <dynamic>[] : (jsonDecode(raw) as List).toList();
    final item = <String, dynamic>{
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'title': title.text.trim(),
      'description': details.text.trim(),
      'screen': environment,
      'category': 'بازخورد محیطی',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'appVersion': appReleaseVersion,
      'status': 'local',
    };
    queue.insert(0, item);
    await prefs.setString(_sadiAdminQueueKey, jsonEncode(queue.take(100).toList()));
    final handoff = Uri(
      scheme: 'sadifinancetools',
      host: 'feedback',
      queryParameters: <String, String>{
        'payload': base64Url.encode(utf8.encode(jsonEncode(item))),
      },
    );
    var openedTools = false;
    try { openedTools = await launchUrl(handoff, mode: LaunchMode.externalApplication); } catch (_) { openedTools = false; }
    final messengerContext = _sadiFinanceNavigatorKey.currentContext;
    if (messengerContext != null) {
      ScaffoldMessenger.of(messengerContext).showSnackBar(SnackBar(
        content: Text(openedTools
          ? 'گزارش ذخیره و به Sadi Finance Tools تحویل شد.'
          : 'گزارش در صف محلی ماند؛ Sadi Finance Tools نصب یا قابل‌دسترسی نیست.'),
        duration: const Duration(seconds: 5),
      ));
    }
  }
  title.dispose(); details.dispose();
}

void _showSadiEnvironmentInfo(String environment) {
  final context = _sadiFinanceNavigatorKey.currentContext;
  if (context == null) return;
  showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(title: const Text('محیط شناسایی‌شده'), content: Text('بخش فعلی: $environment\\n\\nنسخه برنامه: $appReleaseVersion'), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('بستن'))]));
}

void _showSadiToolsHandoffInfo(String environment) {
  final context = _sadiFinanceNavigatorKey.currentContext;
  if (context == null) return;
  showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(title: const Text('Sadi Finance Tools'), content: Text('با ثبت بازخورد، Sadi Finance Tools با یک پیوند امن باز می‌شود و متن گزارش را دریافت می‌کند. اگر توکن GitHub در Tools ذخیره شده باشد، فایل گزارش به feedback/inbox/ در شاخه finance-tools ارسال می‌شود؛ در غیر این صورت در صف محلی Tools باقی می‌ماند.'), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('متوجه شدم'))]));
}

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
bool get supabaseConfigured => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

const sadiFinanceSyncTask = 'sadiFinanceCloudSync';
const sadiFinanceSyncUniqueName = 'sadi-finance-cloud-sync';

void _ensureParentCaseIds(List<Map<String, dynamic>> sourceItems) {
  final installmentGroups = <String, List<Map<String, dynamic>>>{};
  for (var position = 0; position < sourceItems.length; position++) {
    final item = sourceItems[position];
    final currentId = (item['caseId'] ?? '').toString();
    if (currentId.isNotEmpty && !currentId.startsWith('legacy_')) continue;
    final type = (item['type'] ?? 'بدهی').toString();
    final bank = (item['bank'] ?? 'بدون بانک').toString();
    final savedTitle = (item['bankTitle'] ?? item['caseTitle'] ?? '').toString().trim();
    final originalTitle = (item['title'] ?? 'پرونده').toString().trim();
    final suffix = RegExp(r'\s*-\s*قسط\s+(\d+)\s+از\s+(\d+)\s*$');
    final match = suffix.firstMatch(originalTitle);
    final title = savedTitle.isNotEmpty ? savedTitle : originalTitle.replaceFirst(suffix, '').trim();
    if (type != 'قسط' || match == null) {
      final itemId = (item['id'] ?? 'row_$position').toString();
      item['caseId'] = 'recovered_case_' + Uri.encodeComponent(itemId);
      item['caseTitle'] = title;
      item['bankTitle'] = title;
      continue;
    }
    final installmentNumber = int.tryParse(match.group(1) ?? '') ?? 0;
    final installmentCount = int.tryParse(match.group(2) ?? '') ?? 0;
    if (installmentNumber < 1 || installmentCount < installmentNumber) {
      final itemId = (item['id'] ?? 'row_$position').toString();
      item['caseId'] = 'recovered_case_' + Uri.encodeComponent(itemId);
      item['caseTitle'] = title;
      item['bankTitle'] = title;
      continue;
    }
    final groupKey = jsonEncode([type, bank, title, installmentCount]);
    final id = (item['id'] ?? '').toString();
    final idMatch = RegExp(r'^(\d+)_\d+$').firstMatch(id);
    final createdAt = idMatch == null ? null : int.tryParse(idMatch.group(1) ?? '');
    installmentGroups.putIfAbsent(groupKey, () => []).add({'item': item, 'position': position, 'number': installmentNumber, 'createdAt': createdAt, 'itemId': id.isEmpty ? 'row_$position' : id, 'title': title});
  }
  for (final rows in installmentGroups.values) {
    final allHaveCreationTime = rows.every((row) => row['createdAt'] != null);
    rows.sort((a, b) {
      if (allHaveCreationTime) {
        final compare = (a['createdAt'] as int).compareTo(b['createdAt'] as int);
        if (compare != 0) return compare;
      }
      return (a['position'] as int).compareTo(b['position'] as int);
    });
    var previousInstallment = 0;
    String? firstItemId;
    for (final row in rows) {
      final installmentNumber = row['number'] as int;
      final startsNewCase = firstItemId == null || installmentNumber <= previousInstallment;
      if (startsNewCase) { firstItemId = row['itemId'] as String; previousInstallment = 0; }
      final item = row['item'] as Map<String, dynamic>;
      item['caseId'] = 'recovered_case_' + Uri.encodeComponent(firstItemId);
      item['caseTitle'] = row['title'];
      item['bankTitle'] = row['title'];
      previousInstallment = installmentNumber;
    }
  }
}

@pragma('vm:entry-point')
void sadiFinanceBackgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    if (task != sadiFinanceSyncTask) return true;
    try {
      return await _runBackgroundCloudSync();
    } catch (_) {
      // Returning false asks Android WorkManager to retry with backoff.
      return false;
    }
  });
}

Future<bool> _runBackgroundCloudSync() async {
  if (!supabaseConfigured) return false;
  await Supabase.initialize(url: supabaseUrl, anonKey: supabasePublishableKey);
  final client = Supabase.instance.client;
  final user = client.auth.currentUser;
  if (user == null) return true;

  final prefs = await SharedPreferences.getInstance();
  if (!(prefs.getBool('sf_cloud_changes_pending') ?? false)) return true;
  final revisionAtStart = prefs.getInt('sf_local_change_revision') ?? 0;
  final rawItems = prefs.getString('sf_items');
  final rawHistory = prefs.getString('sf_history');
  var items = rawItems == null
      ? <Map<String, dynamic>>[]
      : List<Map<String, dynamic>>.from(
          (jsonDecode(rawItems) as List).map((e) => Map<String, dynamic>.from(e)));
  var history = rawHistory == null
      ? <Map<String, dynamic>>[]
      : List<Map<String, dynamic>>.from(
          (jsonDecode(rawHistory) as List).map((e) => Map<String, dynamic>.from(e)));
  String paymentCloudId(Map<String, dynamic> payment) {
    final existing = (payment['cloud_id'] ?? '').toString();
    if (existing.isNotEmpty) return existing;
    final itemId = payment['id'].toString();
    final date = DateTime.parse(payment['date'].toString()).toUtc().toIso8601String();
    final amount = (payment['amount'] as num).round();
    return '${itemId}_${date}_${amount}';
  }
  final legacyReversals = history.where((entry) =>
    (entry['cloud_id'] ?? '').toString().startsWith('reversal_') ||
    entry['reversal_of'] != null ||
    ((entry['amount'] as num?)?.round() ?? 0) < 0
  ).toList();
  for (final reversal in legacyReversals) {
    final reversalId = (reversal['reversal_of'] ??
      ((reversal['cloud_id'] ?? '').toString().startsWith('reversal_')
        ? (reversal['cloud_id'] as String).substring('reversal_'.length) : '')).toString();
    Map<String, dynamic>? original;
    for (final entry in history) {
      if (entry != reversal && paymentCloudId(entry) == reversalId &&
        ((entry['amount'] as num?)?.round() ?? 0) > 0) { original = entry; break; }
    }
    if (original != null) {
      original['cloud_id'] = reversalId;
      original['reversed_at'] ??= reversal['date']?.toString() ?? DateTime.now().toIso8601String();
      history.remove(reversal);
    }
  }
  final deletedIds = (prefs.getStringList('sf_deleted_item_ids') ?? <String>[]).toSet();
  final userId = user.id;

  final initialRemote = await client
      .from('finance_items')
      .select('client_id,deleted_at')
      .eq('user_id', userId) as List;
  for (final raw in initialRemote) {
    final row = Map<String, dynamic>.from(raw as Map);
    if (row['deleted_at'] != null) deletedIds.add(row['client_id'].toString());
  }
  items.removeWhere((x) => deletedIds.contains(x['id'].toString()));

  _ensureParentCaseIds(items);
  final activeItems = items
      .where((x) => !deletedIds.contains(x['id'].toString()))
      .toList();
  final deletedAt = DateTime.now().toUtc().toIso8601String();
  final deletedIdsToSync = List<String>.of(deletedIds);
  if (deletedIdsToSync.isNotEmpty) {
    await client.from('finance_items').update({'deleted_at': deletedAt})
        .eq('user_id', userId).inFilter('client_id', deletedIdsToSync);
  }

  final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
  final remotePaymentsBeforeUpload = await client.from('payment_history')
      .select('client_id,item_client_id,title,amount,paid_at,reversed_at,current_applied_amount,allocation_details,unallocated_amount')
      .eq('user_id', userId);
  final remotePaymentList = remotePaymentsBeforeUpload as List;
  for (final raw in remotePaymentList) {
    final remote = Map<String, dynamic>.from(raw as Map);
    if (remote['reversed_at'] == null) continue;
    final remoteId = remote['client_id'].toString();
    for (final local in history) {
      if (paymentCloudId(local) != remoteId || local['reversed_at'] != null) continue;
      local['cloud_id'] = remoteId;
      local['reversed_at'] = remote['reversed_at'].toString();
      final currentApplied = (remote['current_applied_amount'] as num?)?.round() ?? (local['current_applied_amount'] as num?)?.round() ?? (local['amount'] as num).round();
      for (final localItem in activeItems) {
        if (localItem['id'].toString() == local['id'].toString()) {
          final currentPaid = (localItem['paid'] as num).round();
          localItem['paid'] = (currentPaid - currentApplied).clamp(0, 1 << 60);
          break;
        }
      }
      final remoteAllocations = (remote['allocation_details'] as List?) ?? (local['allocations'] as List?) ?? const [];
      for (final rawAllocation in remoteAllocations) {
        if (rawAllocation is! Map) continue;
        final allocation = Map<String, dynamic>.from(rawAllocation);
        for (final localItem in activeItems) {
          if (localItem['id'].toString() == allocation['item_id']?.toString()) {
            final currentPaid = (localItem['paid'] as num).round();
            final allocated = (allocation['amount'] as num?)?.round() ?? 0;
            localItem['paid'] = (currentPaid - allocated).clamp(0, 1 << 60);
            break;
          }
        }
      }
      break;
    }
  }
  if (activeItems.isNotEmpty) {
    final rows = activeItems.map((x) => <String, dynamic>{
      'user_id': userId,
      'client_id': x['id'].toString(),
      'title': x['title'].toString(),
      'item_type': x['type'] == 'قسط' ? 'قسط' : 'بدهی',
      'amount': (x['amount'] as num).round(),
      'paid': (x['paid'] as num).round(),
      'due_at': DateTime.parse(x['due'].toString()).toUtc().toIso8601String(),
      'category': (x['category'] ?? 'شخصی').toString(),
      'bank': (x['bank'] ?? 'بدون بانک').toString(),
      'case_id': (x['caseId'] ?? '').toString(),
      'case_title': (x['caseTitle'] ?? x['bankTitle'] ?? '').toString(),
    }).toList();
    await client.from('finance_items').upsert(rows, onConflict: 'user_id,client_id');
  }
  final paymentRows = history.where((h) =>
    itemIds.contains(h['id']?.toString()) &&
    ((h['amount'] as num?)?.round() ?? 0) > 0
  ).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    final row = <String, dynamic>{
      'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
      'title': h['title'].toString(), 'amount': amount, 'paid_at': date,
      'current_applied_amount': (h['current_applied_amount'] as num?)?.round() ?? amount,
      'allocation_details': h['allocations'] ?? <dynamic>[],
      'unallocated_amount': (h['unallocated_amount'] as num?)?.round() ?? 0,
    };
    if (h['reversed_at'] != null) row['reversed_at'] = h['reversed_at'].toString();
    return row;
  }).toList();
  if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
  }

  final remoteItems = await client.from('finance_items')
      .select('client_id,deleted_at,title,item_type,amount,paid,due_at,category,bank,case_id,case_title')
      .eq('user_id', userId);
  final mergedItems = <String, Map<String, dynamic>>{
    for (final x in activeItems) x['id'].toString(): Map<String, dynamic>.from(x),
  };
  for (final raw in remoteItems as List) {
    final r = Map<String, dynamic>.from(raw as Map);
    final id = r['client_id'].toString();
    if (r['deleted_at'] != null) {
      deletedIds.add(id);
      mergedItems.remove(id);
      continue;
    }
    if (!deletedIds.contains(id)) {
      mergedItems.putIfAbsent(id, () => {
        'id': id, 'title': r['title'], 'type': r['item_type'],
        'amount': r['amount'], 'paid': r['paid'],
        'due': DateTime.parse(r['due_at'].toString()).toLocal().toIso8601String(),
        'category': r['category'] ?? 'شخصی', 'bank': r['bank'] ?? 'بدون بانک', 'caseId': (r['case_id'] ?? '').toString(), 'caseTitle': (r['case_title'] ?? '').toString(),
      });
    }
  }

  final mergedPayments = <String, Map<String, dynamic>>{};
  for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
  }
  for (final raw in remotePaymentList) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    final existing = mergedPayments[key];
    if (existing == null) {
      mergedPayments[key] = {
        'cloud_id': key, 'id': r['item_client_id'].toString(),
        'title': r['title'], 'amount': r['amount'],
        'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String(),
        'current_applied_amount': r['current_applied_amount'] ?? r['amount'],
        'allocations': r['allocation_details'] ?? <dynamic>[],
        'unallocated_amount': r['unallocated_amount'] ?? 0,
        if (r['reversed_at'] != null) 'reversed_at': r['reversed_at'].toString(),
      };
    } else {
      existing.putIfAbsent('current_applied_amount', () => r['current_applied_amount'] ?? r['amount']);
      existing.putIfAbsent('allocations', () => r['allocation_details'] ?? <dynamic>[]);
      existing.putIfAbsent('unallocated_amount', () => r['unallocated_amount'] ?? 0);
      if (r['reversed_at'] != null) existing['reversed_at'] = r['reversed_at'].toString();
    }
  }

  items = mergedItems.values.toList();
  _ensureParentCaseIds(items);
  history = mergedPayments.values.toList()
    ..sort((a, b) => DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));

  // Never overwrite newer local edits made while this background worker was online.
  await prefs.reload();
  final currentRevision = prefs.getInt('sf_local_change_revision') ?? 0;
  if (currentRevision != revisionAtStart) {
    await prefs.setBool('sf_cloud_changes_pending', true);
    return false;
  }

  await prefs.setString('sf_items', jsonEncode(items));
  await prefs.setString('sf_history', jsonEncode(history));
  await prefs.setStringList('sf_deleted_item_ids', deletedIds.toList());
  await prefs.setInt('sf_last_background_sync_ms', DateTime.now().millisecondsSinceEpoch);
  await prefs.setBool('sf_cloud_changes_pending', false);
  return true;
}

Future<void> scheduleSadiFinanceBackgroundSync({Duration delay = Duration.zero}) async {
  await Workmanager().registerOneOffTask(
    sadiFinanceSyncUniqueName,
    sadiFinanceSyncTask,
    initialDelay: delay,
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingWorkPolicy.replace,
    backoffPolicy: BackoffPolicy.exponential,
    backoffPolicyDelay: const Duration(seconds: 30),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SadiAdminEditor.load();
  await _loadSadiAdminPreferences();
  await SadiDiagnostics.initialize();
  if (supabaseConfigured) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabasePublishableKey);
  }
  if (googleWebClientId.isNotEmpty) {
    await GoogleSignIn.instance.initialize(serverClientId: googleWebClientId);
  }
  await NotificationService.initialize();
  await Workmanager().initialize(sadiFinanceBackgroundDispatcher);
  runApp(const SadiApp());
}
const gold=Color(0xFFD6AD55), bg=Color(0xFF101010), panel=Color(0xFF1B1B1B), muted=Color(0xFF9B9B9B);
const appReleaseVersion = '0.5.3+48';
const banks=['بدون بانک','بانک ملی','بانک ملت','بانک تجارت','بانک سپه','بانک صادرات','بانک رفاه','بانک مسکن','بانک کشاورزی','بانک پاسارگاد','بانک پارسیان','بانک سامان','بانک اقتصاد نوین','بانک شهر','بانک دی','بانک آینده','بانک گردشگری','بانک سینا','بانک سرمایه','بانک کارآفرین','بانک خاورمیانه','بانک قرض‌الحسنه مهر ایران','بانک قرض‌الحسنه رسالت','پست بانک ایران','بانک توسعه تعاون','بانک صنعت و معدن','بانک توسعه صادرات'];
const bankColors=[Color(0xFF4FC3F7),Color(0xFFFFB74D),Color(0xFF81C784),Color(0xFFE57373),Color(0xFFBA68C8),Color(0xFFFFD54F),Color(0xFF4DB6AC),Color(0xFF7986CB),Color(0xFFA1887F),Color(0xFFF06292),Color(0xFF90A4AE),Color(0xFFDCE775)];
Color bankColor(String b){final i=banks.indexOf(b);return bankColors[(i<0?0:i)%bankColors.length];}
String? bankLogoName(String bank) {
 const logos={
  'بانک ملی':'melli','بانک ملی ایران':'melli','بانک ملت':'mellat','بانک تجارت':'tejarat','بانک سپه':'sepah',
  'بانک صادرات':'saderat','بانک رفاه':'refah','بانک مسکن':'maskan','بانک کشاورزی':'keshavarzi',
  'بانک پاسارگاد':'pasargad','بانک پارسیان':'parsian','بانک سامان':'saman',
  'بانک اقتصاد نوین':'eghtesad-novin','بانک شهر':'shahr','بانک دی':'dey',
  'بانک آینده':'ayandeh','بانک گردشگری':'gardeshgari','بانک سینا':'sina',
  'بانک سرمایه':'sarmayeh','بانک کارآفرین':'karafarin','بانک خاورمیانه':'khavarmianeh',
  'بانک قرض‌الحسنه مهر ایران':'mehr-iran','بانک قرض‌الحسنه رسالت':'resalat',
  'پست بانک ایران':'post','بانک توسعه تعاون':'tosee-taavon',
  'بانک صنعت و معدن':'sanat-madan','بانک توسعه صادرات':'tosee-saderat',
 };
 return logos[bank];
}
Widget bankLogo(String bank,{double size=42}) {
 final asset=bankLogoName(bank);
 return SizedBox(width:size,height:size,child:asset==null
  ? Icon(Icons.account_balance,color:bankColor(bank),size:size*.66)
  : SvgPicture.asset('assets/banks/$asset.svg',fit:BoxFit.contain,
      placeholderBuilder:(_)=>Icon(Icons.account_balance,color:bankColor(bank),size:size*.66)));
}
Widget caseBankLogo(String bank,String title,{double size=42}) {
 if(bank!='بدون بانک') return bankLogo(bank,size:size);
 return Container(width:size,height:size,padding:const EdgeInsets.all(3),alignment:Alignment.center,
  decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF5A4724),Color(0xFF211B11)]),borderRadius:BorderRadius.circular(size*.28),border:Border.all(color:gold.withOpacity(.65))),
  child:Text(title.isEmpty?'بدون بانک':title,textAlign:TextAlign.center,maxLines:3,overflow:TextOverflow.ellipsis,
   style:TextStyle(color:gold,fontSize:(size*.17).clamp(7.0,10.0).toDouble(),fontWeight:FontWeight.bold,height:1.05)));
}
class CometGlowScope extends InheritedWidget {
 const CometGlowScope({super.key,required this.animation,required super.child});
 final Animation<double> animation;
 static Animation<double>? maybeOf(BuildContext context)=>context.dependOnInheritedWidgetOfExactType<CometGlowScope>()?.animation;
 @override bool updateShouldNotify(CometGlowScope oldWidget)=>animation!=oldWidget.animation;
}
class CometGlowFrame extends StatelessWidget {
 const CometGlowFrame({super.key,required this.child,this.animation,this.color=gold,this.radius=18,this.strokeWidth=2.2});
 final Widget child;
 final Animation<double>? animation;
 final Color color;
 final double radius,strokeWidth;
 @override Widget build(BuildContext context){
  final driver=animation??CometGlowScope.maybeOf(context);
  if(driver==null)return child;
  return AnimatedBuilder(animation:driver,builder:(context,_)=>CustomPaint(
   foregroundPainter:_CometGlowPainter(progress:driver.value,color:color,radius:radius,strokeWidth:strokeWidth),
   child:child,
  ));
 }
}
class _CometGlowPainter extends CustomPainter {
 const _CometGlowPainter({required this.progress,required this.color,required this.radius,required this.strokeWidth});
 final double progress,radius,strokeWidth;
 final Color color;
 @override void paint(Canvas canvas,Size size){
  if(size.width<=strokeWidth*2||size.height<=strokeWidth*2)return;
  final inset=strokeWidth/2;
  final rect=Rect.fromLTWH(inset,inset,size.width-2*inset,size.height-2*inset);
  final rr=RRect.fromRectAndRadius(rect,Radius.circular(math.max(0.0,radius-inset)));
  final path=Path()..addRRect(rr);
  final shader=SweepGradient(
   transform:GradientRotation(progress*math.pi*2),
   colors:[color.withOpacity(.08),color.withOpacity(.20),color.withOpacity(.52),color.withOpacity(.88),Colors.white,color.withOpacity(.90),color.withOpacity(.24),color.withOpacity(.08)],
   stops:const [0,.62,.75,.785,.80,.815,.88,1],
  ).createShader(rect);
  canvas.drawRRect(rr,Paint()..style=PaintingStyle.stroke..strokeWidth=strokeWidth+2..shader=shader..maskFilter=const MaskFilter.blur(BlurStyle.normal,3.2));
  canvas.drawRRect(rr,Paint()..style=PaintingStyle.stroke..strokeWidth=strokeWidth..shader=shader);
  final metric=path.computeMetrics().first;
  final point=metric.getTangentForOffset(metric.length*progress)?.position ?? Offset.zero;
  canvas.drawCircle(point,5.2,Paint()..color=color.withOpacity(.78)..maskFilter=const MaskFilter.blur(BlurStyle.normal,7));
 }
 @override bool shouldRepaint(covariant _CometGlowPainter old)=>old.progress!=progress||old.color!=color||old.radius!=radius||old.strokeWidth!=strokeWidth;
}
Widget sadiGlassPanel(Widget child,{EdgeInsets padding=const EdgeInsets.all(15),double radius=20,Color accent=gold}) {
 return Builder(builder:(context)=>CometGlowFrame(color:accent,radius:radius,child:ClipRRect(
  borderRadius:BorderRadius.circular(radius),
  child:BackdropFilter(
   filter:ImageFilter.blur(sigmaX:16,sigmaY:16),
   child:Container(
    padding:padding,
    decoration:BoxDecoration(
     gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[accent.withOpacity(.13),const Color(0xE51D2026),const Color(0xD9101216)]),
     borderRadius:BorderRadius.circular(radius),
     border:Border.all(color:accent.withOpacity(.24),width:1),
     boxShadow:[BoxShadow(color:Colors.black.withOpacity(.28),blurRadius:20,offset:const Offset(0,8)),BoxShadow(color:accent.withOpacity(.055),blurRadius:16)],
    ),
    child:Stack(children:[
     Positioned(top:0,left:10,right:10,child:Container(height:1,color:Colors.white.withOpacity(.09))),
     child,
    ]),
   ),
  ),
 )));
}
Widget sadiPageHeader(String title,String subtitle,{Widget? trailing}) => Padding(
 padding:const EdgeInsets.fromLTRB(2,5,2,14),
 child:Row(children:[
  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   Text(title,style:const TextStyle(fontSize:20,fontWeight:FontWeight.w900,color:Colors.white)),
   const SizedBox(height:4),
   Text(subtitle,style:const TextStyle(color:muted,fontSize:10,height:1.5)),
  ])),
  if(trailing!=null) trailing,
 ]),
);
String fa(String s){const a='0123456789',b='۰۱۲۳۴۵۶۷۸۹';for(var i=0;i<10;i++){s=s.replaceAll(a[i],b[i]);}return s;}
String cash(num n){final s=n.round().toString();final b=StringBuffer();for(var i=0;i<s.length;i++){b.write(s[i]);final x=s.length-i-1;if(x>0&&x%3==0)b.write('.');}return '${fa(b.toString())} تومان';}
int? parseFaInt(String raw) {
  var s = raw.trim();
  const digits = ['۰','۱','۲','۳','۴','۵','۶','۷','۸','۹'];
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(digits[i], i.toString());
    s = s.replaceAll(String.fromCharCode(0x0660 + i), i.toString());
  }
  s = s.replaceAll(RegExp(r'[.,٬،\s\u00A0\u202F]'), '');
  return int.tryParse(s);
}

class ThousandsSeparatorInputFormatter extends TextInputFormatter {
 @override
 TextEditingValue formatEditUpdate(TextEditingValue oldValue,TextEditingValue newValue){
  final raw=newValue.text;
  final digits=raw.replaceAll(RegExp(r'[^0-9۰-۹٠-٩]'),'');
  if(digits.isEmpty)return const TextEditingValue(text:'');
  final out=StringBuffer();
  for(var i=0;i<digits.length;i++){out.write(digits[i]);final remaining=digits.length-i-1;if(remaining>0&&remaining%3==0)out.write('.');}
  final cursor=newValue.selection.baseOffset.clamp(0,raw.length);
  final digitCount=raw.substring(0,cursor).replaceAll(RegExp(r'[^0-9۰-۹٠-٩]'),'').length;
  final formatted=out.toString();
  var offset=0,seen=0;
  while(offset<formatted.length&&seen<digitCount){if(RegExp(r'[0-9۰-۹٠-٩]').hasMatch(formatted[offset]))seen++;offset++;}
  return TextEditingValue(text:formatted,selection:TextSelection.collapsed(offset:offset),composing:TextRange.empty);
 }
}

String jdate(DateTime d){final j=Jalali.fromDateTime(d);return fa('${j.year}/${j.month.toString().padLeft(2,'0')}/${j.day.toString().padLeft(2,'0')}');}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static Future<void> initialize() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) { tz.setLocalLocation(tz.getLocation('UTC')); }
    await _plugin.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    _ready = true;
  }
  static Future<bool> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    return await android.requestNotificationsPermission() ?? true;
  }
  static int _stableId(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) { hash ^= unit; hash = (hash * 0x01000193) & 0x7fffffff; }
    return hash;
  }
  static Future<void> scheduleAll(List<Map<String, dynamic>> items, {int hour = 9, int minute = 0, bool enabled = true}) async {
    if (!_ready) await initialize();
    await _plugin.cancelAll();
    if (!enabled) return;
    final now = DateTime.now();
    final scheduled = <({int id, DateTime at, String title, String body, String payload})>[];
    for (final item in items) {
      final total = (item['amount'] as num?)?.round() ?? 0;
      final paid = (item['paid'] as num?)?.round() ?? 0;
      if (total <= paid || item['due'] == null) continue;
      final due = DateTime.tryParse(item['due'].toString());
      if (due == null) continue;
      final day = DateTime(due.year, due.month, due.day).subtract(const Duration(days: 1));
      final at = DateTime(day.year, day.month, day.day, hour, minute);
      if (!at.isAfter(now)) continue;
      final type = item['type'] == 'قسط' ? 'قسط' : 'بدهی';
      scheduled.add((id: _stableId(item['id']?.toString() ?? '${item['title']}_${item['due']}'), at: at, title: 'یادآوری سررسید $type', body: '${item['title']} فردا سررسید دارد. مانده: ${cash(total - paid)}', payload: item['id']?.toString() ?? ''));
    }
    scheduled.sort((a, b) => a.at.compareTo(b.at));
    for (final r in scheduled.take(450)) {
      await _plugin.zonedSchedule(r.id, r.title, r.body, tz.TZDateTime.from(r.at, tz.local),
        const NotificationDetails(android: AndroidNotificationDetails('sadi_due_reminders', 'یادآوری سررسیدها', channelDescription: 'یادآوری یک روز قبل از سررسید بدهی‌ها و اقساط', importance: Importance.high, priority: Priority.high)),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, payload: r.payload);
    }
  }
}
class SadiApp extends StatefulWidget {
 const SadiApp({super.key});
 @override State<SadiApp> createState()=>_SadiAppState();
}
class _SadiAppState extends State<SadiApp> with SingleTickerProviderStateMixin {
 late final AnimationController _cometController;
 @override void initState(){super.initState();_cometController=AnimationController(vsync:this,duration:const Duration(seconds:12))..repeat();}
 @override void dispose(){_cometController.dispose();super.dispose();}
 @override
 Widget build(BuildContext context) => AnimatedBuilder(
  animation: Listenable.merge([SadiAdminEditor.themePreset, SadiAdminEditor.textScale, SadiAdminEditor.compactDensity]),
  builder: (context, _) => MaterialApp(
  navigatorKey: _sadiFinanceNavigatorKey,
  navigatorObservers: <NavigatorObserver>[_sadiFinanceRouteObserver],
  builder:(context,child)=>CometGlowScope(animation:_cometController,child:Stack(fit:StackFit.expand,children:[
   child??const SizedBox.shrink(),
   ValueListenableBuilder<bool>(valueListenable:_sadiAdminButtonVisible,builder:(context,visible,_)=>visible?ValueListenableBuilder<bool>(valueListenable:_sadiAdminOnLeft,builder:(context,onLeft,__)=>ValueListenableBuilder<int>(valueListenable:_sadiAdminColorIndex,builder:(context,colorIndex,___)=>Positioned(left:onLeft?14:null,right:onLeft?null:14,bottom:18,child:SafeArea(child:FloatingActionButton.small(heroTag:'sadi-context-admin',backgroundColor:_sadiAdminColors[colorIndex],foregroundColor:bg,tooltip:'مدیریت هوشمند این محیط',onPressed:_openSadiContextAdmin,child:const Icon(Icons.tune_rounded)))))):const SizedBox.shrink()),
  ])),
  title: 'Sadi Finance',
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
   brightness: Brightness.dark,
   scaffoldBackgroundColor: bg,
   colorScheme: ColorScheme.dark(primary: SadiAdminEditor.accent, secondary: SadiAdminEditor.accent, surface: panel),
   visualDensity: SadiAdminEditor.compactDensity.value ? VisualDensity.compact : VisualDensity.standard,
   textTheme: ThemeData.dark().textTheme.apply(fontSizeFactor: SadiAdminEditor.textScale.value),
   useMaterial3: true,
   inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: panel,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
   ),
   // Shared visual language for every in-app message and confirmation.
   snackBarTheme: SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: const Color(0xF21B1B1B),
    contentTextStyle: const TextStyle(color: Colors.white, fontSize: 12, height: 1.5),
    shape: RoundedRectangleBorder(
     borderRadius: BorderRadius.circular(17),
     side: BorderSide(color: gold.withOpacity(.34), width: 1),
    ),
    elevation: 12,
    insetPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
   ),
   dialogTheme: DialogThemeData(
    backgroundColor: panel,
    surfaceTintColor: Colors.transparent,
    elevation: 18,
    shape: RoundedRectangleBorder(
     borderRadius: BorderRadius.circular(22),
     side: BorderSide(color: gold.withOpacity(.28), width: 1),
    ),
    titleTextStyle: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
    contentTextStyle: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.8),
    actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
   ),
  ),
  home: Directionality(
   textDirection: TextDirection.rtl,
   child: _AndroidBackExitGuard(child: FinanceHome(cometAnimation:_cometController)),
  ),
 );
  ),
}

class _SadiGlassMessage extends StatelessWidget {
 const _SadiGlassMessage({required this.icon, required this.message, required this.tone});
 final IconData icon;
 final String message;
 final Color tone;

 @override
 Widget build(BuildContext context) => ClipRRect(
  borderRadius: BorderRadius.circular(17),
  child: BackdropFilter(
   filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
   child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
    decoration: BoxDecoration(
     gradient: const LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [Color(0xE62B2924), Color(0xE6171717)],
     ),
     borderRadius: BorderRadius.circular(17),
     border: Border.all(color: tone.withOpacity(.42)),
     boxShadow: [BoxShadow(color: tone.withOpacity(.10), blurRadius: 16, offset: const Offset(0, 5))],
    ),
    child: Row(
     children: [
      Icon(icon, color: tone, size: 20),
      const SizedBox(width: 11),
      Expanded(child: Text(message, textDirection: TextDirection.rtl, style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.5, fontWeight: FontWeight.w600))),
     ],
    ),
   ),
  ),
 );
}

class _AndroidBackExitGuard extends StatefulWidget {
 const _AndroidBackExitGuard({required this.child});
 final Widget child;
 @override
 State<_AndroidBackExitGuard> createState() => _AndroidBackExitGuardState();
}

class _AndroidBackExitGuardState extends State<_AndroidBackExitGuard> {
 DateTime? _firstBackAt;
 bool _exitDialogOpen = false;

 Future<void> _handleBack() async {
  if (_exitDialogOpen) return;
  final now = DateTime.now();
  final isSecondPress = _firstBackAt != null &&
      now.difference(_firstBackAt!) <= const Duration(seconds: 2);
  if (!isSecondPress) {
   _firstBackAt = now;
   ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(
     backgroundColor: Colors.transparent,
     elevation: 0,
     content: _SadiGlassMessage(
      icon: Icons.touch_app_rounded,
      message: 'برای خروج، دوباره بازگشت را لمس کنید.',
      tone: Color(0xFFD6AD55),
     ),
     duration: Duration(seconds: 2),
    ));
   return;
  }

  _firstBackAt = null;
  _exitDialogOpen = true;
  final shouldExit = await showDialog<bool>(
   context: context,
   barrierDismissible: false,
   builder: (dialogContext) => CometGlowFrame(child:AlertDialog(
    title: const Text('خروج از برنامه'),
    content: const Text('آیا مطمئن هستید که می‌خواهید خارج شوید؟'),
    actions: [
     TextButton(
      onPressed: () => Navigator.of(dialogContext).pop(false),
      child: const Text('خیر'),
     ),
     FilledButton(
      onPressed: () => Navigator.of(dialogContext).pop(true),
      child: const Text('بله'),
     ),
    ],
   )),
  );
  _exitDialogOpen = false;
  if (!mounted) return;
  if (shouldExit == true) {
   await SystemNavigator.pop();
  }
 }

 @override
 Widget build(BuildContext context) => PopScope<void>(
  canPop: false,
  onPopInvokedWithResult: (didPop, result) {
   if (!didPop) _handleBack();
  },
  child: widget.child,
 );
}

class FinanceHome extends StatefulWidget{final Animation<double> cometAnimation;const FinanceHome({super.key,required this.cometAnimation});@override State<FinanceHome> createState()=>_FinanceHomeState();}
class _FinanceHomeState extends State<FinanceHome> with WidgetsBindingObserver{
 bool authBusy=false; bool syncBusy=false;
 Future<void>? _syncInFlight;
 bool _syncAgainRequested=false;
 bool _syncShowMessageRequested=false;
 Timer? _autoSyncTimer;
 Timer? _bankSmsPollTimer;
 bool _cloudChangesPending=false;
 int _localChangeRevision=0;
 Future<void> _notificationQueue = Future<void>.value();
 String? syncError;
 DateTime? lastSyncAt;
 int lastUploadedItems=0,lastUploadedPayments=0,lastDownloadedItems=0,lastDownloadedPayments=0;
 DebtLedgerSyncResult? lastDebtLedgerSync;
 final AudioPlayer _musicPlayer=AudioPlayer();
 bool musicEnabled=false;
 double musicVolume=0.18;
 int _musicFadeToken=0;
 final ValueNotifier<Offset?> _musicControlPosition = ValueNotifier<Offset?>(null);
 bool _riskDialogShown=false;
 User? get signedInUser => supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;

 Future<void> signInWithGoogle() async {
  if (!supabaseConfigured || googleWebClientId.isEmpty) {
   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تنظیمات ورود Google هنوز کامل نشده است.')));
   return;
  }
  if (authBusy) return;
  setState(()=>authBusy=true);
  try {
   final account=await GoogleSignIn.instance.authenticate();
   final idToken=account.authentication.idToken;
   if(idToken==null) throw const AuthException('توکن شناسایی Google دریافت نشد.');
   final authorization=await account.authorizationClient.authorizationForScopes(const ['email']);
   await Supabase.instance.client.auth.signInWithIdToken(
    provider:OAuthProvider.google,
    idToken:idToken,
    accessToken:authorization?.accessToken,
   );
   if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ورود گوگل موفق بود؛ بررسی همگام‌سازی را از دکمه ابر انجام بده.')));
   await syncCloud(showMessage:true);
  } catch(e) {
   if(mounted) {
    final message = signedInUser != null
      ? 'ورود گوگل انجام شد، اما همگام‌سازی ناموفق بود: $e'
      : 'ورود انجام نشد: $e';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message),duration:const Duration(seconds:8)));
   }
  } finally { if(mounted) setState(()=>authBusy=false); }
 }
 Future<void> signOutGoogle() async {
  if(!supabaseConfigured)return;
  await Supabase.instance.client.auth.signOut();
  await GoogleSignIn.instance.signOut();
  if(mounted)setState((){});
 }


 // Reuse an active sync future instead of failing duplicate callers.
 Future<void> syncCloud({bool showMessage=false}) {
  final running = _syncInFlight;
  if (running != null) {
   // Keep the busy state active and drain one fresh pass after the current
   // snapshot finishes. All callers await the complete drain operation.
   _syncAgainRequested = true;
   _syncShowMessageRequested = _syncShowMessageRequested || showMessage;
   return running;
  }
  _syncShowMessageRequested = showMessage;
  final operation = _drainCloudSyncRequests();
  _syncInFlight = operation;
  return operation.whenComplete(() {
   if (identical(_syncInFlight, operation)) _syncInFlight = null;
  });
 }

 Future<void> _drainCloudSyncRequests() async {
  syncBusy = true;
  syncError = null;
  if (mounted) setState(() {});
  try {
   do {
    _syncAgainRequested = false;
    await _runCloudSyncWithRetry(showMessage:_syncShowMessageRequested);
   } while (_syncAgainRequested);

   if (_syncShowMessageRequested && mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
     content:Text('همگام‌سازی موفق. ارسال: $lastUploadedItems پرونده و $lastUploadedPayments پرداخت؛ بازیابی: $lastDownloadedItems پرونده و $lastDownloadedPayments پرداخت.'),
     duration:const Duration(seconds:6)));
   }
  } finally {
   _syncShowMessageRequested = false;
   syncBusy = false;
   if (mounted) setState(() {});
  }
 }

 // Retry transient network resets. Upserts use stable user/client IDs, so replaying
 // a partially completed sync is safe and does not create duplicate finance rows.
 Future<void> _runCloudSyncWithRetry({bool showMessage=false}) async {
  const retryDelays = <int>[1, 2, 4];
  for (var attempt = 0; ; attempt++) {
   try {
    await SadiDiagnostics.record('sync.attempt', details: 'attempt=${attempt + 1}');
    await _performCloudSync(showMessage: showMessage);
    await SadiDiagnostics.record('sync.succeeded');
    return;
   } catch (error, stack) {
    final message = error.toString().toLowerCase();
    final isNetworkFailure =
      message.contains('connection reset by peer') ||
      message.contains('clientexception') ||
      message.contains('socketexception') ||
      message.contains('connection closed') ||
      message.contains('failed host lookup') ||
      message.contains('handshakeexception') ||
      message.contains('timed out') ||
      message.contains('network is unreachable');
    if (!isNetworkFailure || attempt >= retryDelays.length) {
     await SadiDiagnostics.recordError('sync.failed', error, stack);
     rethrow;
    }
    await SadiDiagnostics.record('sync.retry', details: 'attempt=${attempt + 1}');
    await Future.delayed(Duration(seconds: retryDelays[attempt]));
   }
  }
 }

 Future<void> _performCloudSync({bool showMessage=false}) async {
  final revisionAtSyncStart = _localChangeRevision;
  if (!supabaseConfigured) throw StateError('تنظیمات اتصال Supabase کامل نیست.');
  if (signedInUser == null) throw StateError('حساب Google به Supabase متصل نیست.');
  try {
   final userId = signedInUser!.id;
   final client = Supabase.instance.client;

   // Read remote deletion markers first so stale devices cannot resurrect deleted records.
   final initialRemote = await client.from('finance_items').select('client_id,deleted_at').eq('user_id', userId) as List;
   for (final raw in initialRemote) {
    final row=Map<String,dynamic>.from(raw as Map);
    if(row['deleted_at']!=null) deletedItemIds.add(row['client_id'].toString());
   }
   items.removeWhere((x)=>deletedItemIds.contains(x['id'].toString()));

   var sentItems = 0;
   var sentPayments = 0;
   _ensureCaseIds();
   final activeItems=items.where((x)=>!deletedItemIds.contains(x['id'].toString())).toList();
   if (activeItems.isNotEmpty) {
    final rows = activeItems.map((x) => <String, dynamic>{
     'user_id': userId, 'client_id': x['id'].toString(),
     'title': x['title'].toString(), 'item_type': x['type'] == 'قسط' ? 'قسط' : 'بدهی',
     'amount': (x['amount'] as num).round(), 'paid': (x['paid'] as num).round(),
     'due_at': DateTime.parse(x['due'].toString()).toUtc().toIso8601String(),
     'category': (x['category'] ?? 'شخصی').toString(), 'bank': (x['bank'] ?? 'بدون بانک').toString(),
      'case_id': (x['caseId'] ?? '').toString(),
      'case_title': (x['caseTitle'] ?? x['bankTitle'] ?? '').toString(),
    }).toList();
    await client.from('finance_items').upsert(rows, onConflict: 'user_id,client_id');
    sentItems = rows.length;
   }

   // Soft-delete on the server; never physically erase financial records here.
   final deletedAt=DateTime.now().toUtc().toIso8601String();
   // Snapshot the set before awaiting network requests. The UI can add new
   // tombstones while this loop is suspended; iterating the live Set throws
   // Concurrent modification during iteration and interrupts deletion sync.
   final deletedIdsToSync = List<String>.of(deletedItemIds);
   if (deletedIdsToSync.isNotEmpty) {
    await client.from('finance_items').update({'deleted_at':deletedAt})
     .eq('user_id',userId).inFilter('client_id',deletedIdsToSync);
   }

   final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
   final remotePaymentsBeforeUpload = await client.from('payment_history')
      .select('client_id,item_client_id,title,amount,paid_at,reversed_at,current_applied_amount,allocation_details,unallocated_amount')
      .eq('user_id', userId);
   final remotePaymentList = remotePaymentsBeforeUpload as List;
   var appliedRemoteReversal = false;
   for (final raw in remotePaymentList) {
    final remote = Map<String, dynamic>.from(raw as Map);
    final reversedAt = remote['reversed_at'];
    if (reversedAt == null) continue;
    final remoteId = remote['client_id'].toString();
    for (final local in history) {
     if (_paymentCloudId(local) != remoteId || local['reversed_at'] != null) continue;
     local['cloud_id'] = remoteId;
     local['reversed_at'] = reversedAt.toString();
     final currentApplied = (remote['current_applied_amount'] as num?)?.round() ?? (local['current_applied_amount'] as num?)?.round() ?? (local['amount'] as num).round();
     for (final candidate in activeItems) {
      if (candidate['id'].toString() == local['id'].toString()) {
       final currentPaid = (candidate['paid'] as num).round();
       candidate['paid'] = (currentPaid - currentApplied).clamp(0, 1 << 60);
       appliedRemoteReversal = true;
       break;
      }
     }
     final remoteAllocations = (remote['allocation_details'] as List?) ?? (local['allocations'] as List?) ?? const [];
     for (final rawAllocation in remoteAllocations) {
      if (rawAllocation is! Map) continue;
      final allocation = Map<String, dynamic>.from(rawAllocation);
      for (final candidate in activeItems) {
       if (candidate['id'].toString() == allocation['item_id']?.toString()) {
        final currentPaid = (candidate['paid'] as num).round();
        final allocated = (allocation['amount'] as num?)?.round() ?? 0;
        candidate['paid'] = (currentPaid - allocated).clamp(0, 1 << 60);
        appliedRemoteReversal = true;
        break;
       }
      }
     }
     break;
    }
   }
   if (appliedRemoteReversal && activeItems.isNotEmpty) {
    final reconciledRows = activeItems.map((x) => <String, dynamic>{
     'user_id': userId, 'client_id': x['id'].toString(),
     'title': x['title'].toString(), 'item_type': x['type'] == 'قسط' ? 'قسط' : 'بدهی',
     'amount': (x['amount'] as num).round(), 'paid': (x['paid'] as num).round(),
     'due_at': DateTime.parse(x['due'].toString()).toUtc().toIso8601String(),
     'category': (x['category'] ?? 'شخصی').toString(), 'bank': (x['bank'] ?? 'بدون بانک').toString(),
     'case_id': (x['caseId'] ?? '').toString(),
     'case_title': (x['caseTitle'] ?? x['bankTitle'] ?? '').toString(),
    }).toList();
    await client.from('finance_items').upsert(reconciledRows, onConflict: 'user_id,client_id');
   }
   final paymentRows = history.where((h) =>
    itemIds.contains(h['id']?.toString()) &&
    ((h['amount'] as num?)?.round() ?? 0) > 0
   ).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    final row = <String, dynamic>{'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
     'title': h['title'].toString(), 'amount': amount, 'paid_at': date,
      'current_applied_amount': (h['current_applied_amount'] as num?)?.round() ?? amount,
      'allocation_details': h['allocations'] ?? <dynamic>[],
      'unallocated_amount': (h['unallocated_amount'] as num?)?.round() ?? 0,};
    if (h['reversed_at'] != null) row['reversed_at'] = h['reversed_at'].toString();
    return row;
   }).toList();
   if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
    sentPayments = paymentRows.length;
   }

   final remoteItems = await client.from('finance_items')
      .select('client_id,deleted_at,title,item_type,amount,paid,due_at,category,bank,case_id,case_title')
      .eq('user_id', userId);
   final remoteItemList = remoteItems as List;
   final mergedItems = <String, Map<String, dynamic>>{
    for (final x in activeItems) x['id'].toString(): Map<String, dynamic>.from(x),
   };
   for (final raw in remoteItemList) {
    final r = Map<String, dynamic>.from(raw as Map);
    final id = r['client_id'].toString();
    if(r['deleted_at']!=null){deletedItemIds.add(id);mergedItems.remove(id);continue;}
    if(!deletedItemIds.contains(id)) mergedItems.putIfAbsent(id, () => {'id': id, 'title': r['title'], 'type': r['item_type'],
     'amount': r['amount'], 'paid': r['paid'], 'due': DateTime.parse(r['due_at'].toString()).toLocal().toIso8601String(),
     'category': r['category'] ?? 'شخصی', 'bank': r['bank'] ?? 'بدون بانک',
     'caseId': (r['case_id'] ?? '').toString(), 'caseTitle': (r['case_title'] ?? '').toString()});
   }
   final mergedPayments = <String, Map<String, dynamic>>{};
   for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
   }
   for (final raw in remotePaymentList) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    final existing = mergedPayments[key];
    if (existing == null) {
     mergedPayments[key] = {'cloud_id': key, 'id': r['item_client_id'].toString(),
      'title': r['title'], 'amount': r['amount'], 'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String(),
      'current_applied_amount': r['current_applied_amount'] ?? r['amount'],
      'allocations': r['allocation_details'] ?? <dynamic>[],
      'unallocated_amount': r['unallocated_amount'] ?? 0,
      if (r['reversed_at'] != null) 'reversed_at': r['reversed_at'].toString()};
    } else {
     existing.putIfAbsent('current_applied_amount', () => r['current_applied_amount'] ?? r['amount']);
     existing.putIfAbsent('allocations', () => r['allocation_details'] ?? <dynamic>[]);
     existing.putIfAbsent('unallocated_amount', () => r['unallocated_amount'] ?? 0);
     if (r['reversed_at'] != null) existing['reversed_at'] = r['reversed_at'].toString();
    }
   }
   items = mergedItems.values.toList();
  _ensureParentCaseIds(items);
   history = mergedPayments.values.toList()..sort((a,b) => DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
   // The independent ledger is synchronized only during an explicit/manual sync.
   // It receives debt records only; installment data and legacy tables are untouched.
   if(showMessage){
    lastDebtLedgerSync=await DebtLedgerSyncAdapter(client).sync(
     items:items,
     history:history,
     deletedItemIds:deletedItemIds,
     archivedCaseIds:archivedDebtCaseIds,
     restoredCaseIds:restoredDebtCaseIds,
     deletedCaseIds:deletedDebtCaseIds,
    );
    final localDebtCases={for(final item in _casesForType('بدهی')) item['caseId'].toString():item};
    for(final remoteCase in lastDebtLedgerSync!.remoteCaseStates){
     final id=(remoteCase['client_id']??'').toString();
     if(id.isEmpty)continue;
     if(remoteCase['deleted_at']!=null){
      deletedDebtCaseIds.add(id);archivedDebtCaseIds.remove(id);restoredDebtCaseIds.remove(id);
     }else if(remoteCase['status']=='archived'){
      archivedDebtCaseIds.add(id);restoredDebtCaseIds.remove(id);
     }else{
      archivedDebtCaseIds.remove(id);
      final local=localDebtCases[id];
      if(local!=null&&_isDebtCaseSettled(local))restoredDebtCaseIds.add(id);
      else restoredDebtCaseIds.remove(id);
     }
    }
   }
   if (showMessage) {
    try {
     final senderRuleSync = await BankSmsSenderRuleSync.sync(
      client: client,
      userId: userId,
     );
     await SadiDiagnostics.record(
      'bank_sms_sender_rules.sync',
      details: 'uploaded=${senderRuleSync.uploaded}; downloaded=${senderRuleSync.downloaded}; conflicts=${senderRuleSync.conflicts.length}',
     );
    } catch (error, stack) {
     // Sender-rule sync is isolated from financial records. If the optional
     // rules table is not deployed yet, finance sync must still complete.
     await SadiDiagnostics.recordError(
      'bank_sms_sender_rules.sync.failed',
      error,
      stack,
     );
    }
   }
   final prefs = await SharedPreferences.getInstance();
   if(showMessage){
    await prefs.setStringList('sf_archived_debt_case_ids',archivedDebtCaseIds.toList());
    await prefs.setStringList('sf_restored_debt_case_ids',restoredDebtCaseIds.toList());
    await prefs.setStringList('sf_deleted_debt_case_ids',deletedDebtCaseIds.toList());
   }
   await prefs.setString('sf_items', jsonEncode(items));
   await prefs.setString('sf_history', jsonEncode(history));
   await prefs.setStringList('sf_deleted_item_ids',deletedItemIds.toList());
   await NotificationService.scheduleAll(items, hour: reminderHour, minute: reminderMinute, enabled: remindersEnabled);
   lastUploadedItems = sentItems;
   lastUploadedPayments = sentPayments;
   lastDownloadedItems = items.length;
   lastDownloadedPayments = remotePaymentList.length;
   lastSyncAt = DateTime.now();
   await prefs.setInt('sf_last_background_sync_ms', lastSyncAt!.millisecondsSinceEpoch);
   if (_localChangeRevision == revisionAtSyncStart) {
    _cloudChangesPending = false;
    await prefs.setBool('sf_cloud_changes_pending', false);
   } else {
    await prefs.setBool('sf_cloud_changes_pending', true);
   }
   if (mounted) setState(() {});
  } catch (e) {
   syncError = e.toString();
   if (mounted) setState(() {});
   rethrow;
  }
 }

 int tab=0;bool loading=true;bool remindersEnabled=true;int reminderHour=9,reminderMinute=0;String? selectedInstallmentBank, selectedDebtBank; String reportPeriod='همه'; String debtParentFilter='همه';
 List<String> installmentBankOrder=[], debtBankOrder=[];
 List<Map<String,dynamic>> items=[],history=[]; Set<String> deletedItemIds={};
 Set<String> archivedDebtCaseIds={},restoredDebtCaseIds={},deletedDebtCaseIds={};
 List<FinanceSection> financeSections=FinanceSection.defaults();
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();_loadMusicSettings();_loadMusicControlPosition();unawaited(BankSmsAutoProcessor.processPendingMessages());_bankSmsPollTimer=Timer.periodic(const Duration(seconds:20),(_){if(WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed){unawaited(BankSmsAutoProcessor.processPendingMessages());}});}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(state==AppLifecycleState.paused && musicEnabled){unawaited(_musicPlayer.pause());}
  if(state==AppLifecycleState.paused && _cloudChangesPending){
   _autoSyncTimer?.cancel();
   _autoSyncTimer=null;
   unawaited(scheduleSadiFinanceBackgroundSync());
  }
  if(state==AppLifecycleState.resumed){
   if(musicEnabled)unawaited(_musicPlayer.resume());
   unawaited(_refreshBackgroundSyncState());
   unawaited(BankSmsAutoProcessor.processPendingMessages());
  }
 }
 Future<void> _refreshBackgroundSyncState() async {
  final prefs=await SharedPreferences.getInstance();
  await prefs.reload();
  final pending=prefs.getBool('sf_cloud_changes_pending')??false;
  final completedAt=prefs.getInt('sf_last_background_sync_ms');
  if(!pending){
   final a=prefs.getString('sf_items');
   final h=prefs.getString('sf_history');
   final deleted=prefs.getStringList('sf_deleted_item_ids')??<String>[];
   if(a!=null) items=List<Map<String,dynamic>>.from((jsonDecode(a) as List).map((e)=>Map<String,dynamic>.from(e)));
   if(h!=null) history=List<Map<String,dynamic>>.from((jsonDecode(h) as List).map((e)=>Map<String,dynamic>.from(e)));
   deletedItemIds=deleted.toSet();
   items.removeWhere((x)=>deletedItemIds.contains(x['id'].toString()));
  }
  if(mounted){
   setState((){
    _cloudChangesPending=pending;
    if(completedAt!=null) lastSyncAt=DateTime.fromMillisecondsSinceEpoch(completedAt);
   });
  }
 }
 @override void dispose(){
  WidgetsBinding.instance.removeObserver(this);
  _autoSyncTimer?.cancel();
  _bankSmsPollTimer?.cancel();
  unawaited(_musicPlayer.dispose());
  _musicControlPosition.dispose();
  super.dispose();
 }
 Future<void> _loadMusicSettings() async {
  final prefs=await SharedPreferences.getInstance();
  musicEnabled=prefs.getBool('sf_music_enabled')??false;
  musicVolume=(prefs.getDouble('sf_music_volume')??0.18).clamp(0.0,1.0).toDouble();
  await _musicPlayer.setReleaseMode(ReleaseMode.loop);
  await _musicPlayer.setVolume(musicVolume);
  if(musicEnabled) await _startMusic();
  if(mounted)setState((){});
 }
 Future<void> _startMusic() async {
  try {
   final data=await rootBundle.load('assets/audio/_- Instrumental 7 (320).mp3');
   final bytes=data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes);
   await _musicPlayer.setReleaseMode(ReleaseMode.loop);
   await _musicPlayer.setVolume(0);
   await _musicPlayer.play(BytesSource(bytes,mimeType:'audio/mpeg'));
   await _fadeMusic(0,musicVolume);
  } catch(error, stack) {
   unawaited(SadiDiagnostics.recordError('music.play', error, stack));
   musicEnabled=false;
   final prefs=await SharedPreferences.getInstance();
   await prefs.setBool('sf_music_enabled',false);
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('پخش موسیقی در این دستگاه ممکن نشد: $error')));
   if(mounted)setState((){});
  }
 }
 Future<void> _fadeMusic(double from,double to) async {
  final token=++_musicFadeToken;
  for(var step=1;step<=8;step++){
   if(token!=_musicFadeToken)return;
   final value=(from+(to-from)*step/8).clamp(0.0,1.0).toDouble();
   await _musicPlayer.setVolume(value);
   await Future<void>.delayed(const Duration(milliseconds:35));
  }
 }
 Future<void> _toggleMusic() async {
  final next=!musicEnabled;
  setState(()=>musicEnabled=next);
  final prefs=await SharedPreferences.getInstance();
  await prefs.setBool('sf_music_enabled',next);
  if(next){await _startMusic();}else{await _fadeMusic(musicVolume,0);await _musicPlayer.pause();await _musicPlayer.setVolume(musicVolume);}
 }
 Future<void> _showMusicVolumeControl() async {
  var value=musicVolume;
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,
   title:const Row(children:[Icon(Icons.music_note,color:gold),SizedBox(width:8),Text('تنظیم صدای موسیقی')]),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('${(value*100).round()}٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:18)),
    Slider(value:value,min:0,max:1,activeColor:gold,inactiveColor:Colors.white12,onChanged:(v){refresh(()=>value=v);musicVolume=v;unawaited(_musicPlayer.setVolume(v));}),
    const Text('برای تغییر صدا، نشان موسیقی را چند لحظه نگه دار.',style:TextStyle(color:muted,fontSize:11)),
   ]),
   actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('بستن'))],
  ))));
  musicVolume=value;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setDouble('sf_music_volume',value);
 }
 Future<void> _loadMusicControlPosition() async {
  final prefs=await SharedPreferences.getInstance();
  final x=prefs.getDouble('sf_music_control_x');
  final y=prefs.getDouble('sf_music_control_y');
  if(x!=null && y!=null && mounted){
   _musicControlPosition.value=Offset(x,y);
  }
 }
 Future<void> _saveMusicControlPosition() async {
  final position=_musicControlPosition.value;
  if(position==null)return;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setDouble('sf_music_control_x',position.dx);
  await prefs.setDouble('sf_music_control_y',position.dy);
 }
 Widget _musicFloatingControl(Size bounds){
   final defaultPosition=MusicControlPosition.initial(bounds,reserveActionButton:tab==1||tab==2);
   return ValueListenableBuilder<Offset?>(
    valueListenable:_musicControlPosition,
    builder:(context,savedPosition,child){
     final position=MusicControlPosition.snapToEdge(savedPosition??defaultPosition,bounds);
     return Positioned(left:position.dx,top:position.dy,
      child:Tooltip(message:musicEnabled?'خاموش کردن موسیقی • کشیدن روی لبه برای جابه‌جایی • نگه‌داشتن برای تنظیم صدا':'پخش موسیقی ملایم • کشیدن روی لبه برای جابه‌جایی • نگه‌داشتن برای تنظیم صدا',
       child:GestureDetector(
        onTap:_toggleMusic,
        onLongPress:_showMusicVolumeControl,
        onPanUpdate:(details){_musicControlPosition.value=MusicControlPosition.drag(position,details.delta,bounds);},
        onPanEnd:(_){
         _musicControlPosition.value=MusicControlPosition.snapToEdge(_musicControlPosition.value??position,bounds);
         unawaited(_saveMusicControlPosition());
        },
        child:Container(width:MusicControlPosition.diameter,height:MusicControlPosition.diameter,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xFF28231A),border:Border.all(color:gold.withOpacity(.8)),boxShadow:[BoxShadow(color:gold.withOpacity(.18),blurRadius:8,offset:const Offset(0,3))]),child:Icon(musicEnabled?Icons.music_note_rounded:Icons.music_off_rounded,color:gold,size:25)),
       ),
      ),
     );
    },
   );
  }
void _scheduleAutoSync(){
  _localChangeRevision++;
  _cloudChangesPending=true;
  _restartAutoSyncTimer();
 }
 // Restart the idle countdown after every touch anywhere in the app.
 void _restartAutoSyncTimer(){
  if(!_cloudChangesPending || signedInUser==null || syncBusy)return;
  _autoSyncTimer?.cancel();
  _autoSyncTimer=Timer(const Duration(minutes:2),(){unawaited(_runPendingAutoSync());});
 }
 Future<void> _runPendingAutoSync() async {
  if(!_cloudChangesPending || signedInUser==null)return;
  _autoSyncTimer?.cancel();
  _autoSyncTimer=null;
  try { await syncCloud(); }
  catch(error){
   if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content:Text('اطلاعات روی گوشی ذخیره شد؛ همگام‌سازی بعداً دوباره انجام می‌شود: $error'),
    duration:const Duration(seconds:6)));
  }
 }
 Future<void> _showWhatsNewIfNeeded() async {
  final prefs = await SharedPreferences.getInstance();
  final seenVersion = prefs.getString('sf_whats_new_seen_version');
  if (seenVersion == appReleaseVersion || !mounted) return;
  await showDialog<void>(
   context: context,
   barrierDismissible: false,
   builder: (dialogContext) => CometGlowFrame(child:AlertDialog(
    backgroundColor: panel,
    title: const Text('تغییرات نسخه جدید'),
    content: SingleChildScrollView(
     child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
       Text('نسخه ۰.۵.۳+۴۸', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• ثبت شناسه عددی و نامی فرستنده بانک توسط کاربر و همگام‌سازی قواعد تأییدشده'),
       Text('• انتقال پنجره بانک‌ها و کارت‌ها به زیر تصویر کلی وضعیت مالی در داشبورد'),
       Text('• گزارش‌گیر صندوق پیامک با کپی گزارش امن؛ نمایش علت دقیق ثبت یا عدم ثبت حساب'),
       Text('• بهبود استخراج شماره حساب با فاصله یا خط تیره و ثبت نتیجه ذخیره‌سازی در گزارش'),
       Text('• دسترسی مستقیم به بانک‌ها و کارت‌ها از پایین پنجره تغییرات نسخه'),
       SizedBox(height: 12),
       Text('نسخه ۰.۴.۱۴', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
        Text('• پرداخت اضافه با تخصیص پلکانی به اقساط ماه‌های بعد، نمایش جزئیات و لغو کامل تخصیص‌ها'),
        SizedBox(height: 8),
        Text('نسخه ۰.۴.۱۳', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• کاهش درخواست‌های شبکه در همگام‌سازی؛ حذف گروهی به‌جای درخواست جداگانه برای هر پرونده'),
       SizedBox(height: 8),
       Text('• دریافت فقط ستون‌های موردنیاز از فضای ابری برای کاهش حجم داده و زمان پاسخ'),
       SizedBox(height: 12),
       Text('نسخه ۰.۴.۱۲', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• سازگاری لغو تراکنش پرداخت با همگام‌سازی ابری؛ ثبت وضعیت لغو روی تراکنش اصلی بدون مبلغ منفی'),
       Text('• نمایش تراکنش‌های لغوشده در دفتر حسابرسی، بدون محاسبه در مجموع پرداخت‌ها'),
       SizedBox(height: 8),
       Text('نسخه ۰.۴.۱۱', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• امکان لغو یک تراکنش پرداخت مشخص با حفظ سابقه و بدون دست‌زدن به سایر پرداخت‌های قسط'),
       SizedBox(height: 12),
       Text('نسخه ۰.۴.۹', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• امکان جابه‌جایی آیکون شناور موسیقی با کشیدن انگشت و ذخیره موقعیت انتخاب‌شده'),
       SizedBox(height: 8),
       Text('• اصلاح فایل موسیقی آفلاین؛ جایگزینی فایل OGG معیوب با نسخه معتبر و بررسی خودکار ساختار صوتی'),
       SizedBox(height: 12),
       Text('نسخه ۰.۴.۴', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• بازگرداندن نمودار میله‌ای پرونده‌ها در ابتدای نمای کلی بانک‌ها؛ لمس هر میله پرونده مستقل را باز می‌کند'),
       SizedBox(height: 8),
       Text('• تکمیل شناسه پرونده‌های قدیمی پیش از محاسبه و نمایش نوار هشدار سومین قسط معوق'),
       SizedBox(height: 8),
       Text('• رفع خطای فایل موسیقی آفلاین و اصلاح Base64'),
       SizedBox(height: 12),
       Text('نسخه ۰.۴.۳', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• بازگشت نمودار میله‌ای اقساط در صفحه اقساط و زیر خلاصه پرونده انتخاب‌شده'),
       SizedBox(height: 8),
       Text('• لمس نمودارهای دایره‌ای و میله‌ای برای مشاهده صفحه تحلیل کامل و مستقل همان پرونده'),
       SizedBox(height: 8),
       Text('• ارتقای صفحه جزئیات با نمودار پیشرفت پرداخت، مقایسه مانده اقساط و شاخص‌های تحلیلی'),
       SizedBox(height: 8),
       Text('• باریک‌تر و سه‌بعدی شدن نوار هشدار سومین قسط معوق در بالای صفحات'),
       SizedBox(height: 8),
       Text('• جایگزینی موسیقی با صدای محیطی بی‌کلام و آرامِ اختصاصی؛ پخش آفلاین و کنترل صدا حفظ شده است.'),
       SizedBox(height: 12),
       Text('نسخه ۰.۴.۲', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• جداسازی مستقل هر پرونده در ستون‌ها و نمودارها؛ جلوگیری از تجمیع پرونده‌های هم‌بانک یا هم‌نام'),
       SizedBox(height: 8),
       Text('• نمایش عنوان پرونده داخل نشان پرونده‌های بدون بانک'),
       SizedBox(height: 8),
       Text('• نمایش فقط سررسیدهای بازِ سه روز آینده در صفحه اصلی، بدون موارد معوق'),
       SizedBox(height: 8),
       Text('• هشدار ویژه پیش از سومین قسط معوق، به‌صورت تمام‌صفحه و نوار متحرک در همه صفحات'),
       SizedBox(height: 12),
       Text('نسخه ۰.۴.۱', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• امکان ساخت، تغییر نام، انتخاب نماد و مرتب‌سازی بخش‌های مالی با حفظ پرونده‌های قبلی'),
       SizedBox(height: 8),
       Text('نسخه ۰.۴.۰', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• افزودن مرکز کنترل مالی با نمایش اقساط ماه جاری، نزدیک‌ترین سررسید و بزرگ‌ترین تعهد باز'),
       SizedBox(height: 8),
       Text('نسخه ۰.۳.۹', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• افزودن موسیقی پس‌زمینه ملایم و اختصاصی با امکان پخش و توقف از نشان شناور در همه بخش‌های اصلی'),
       SizedBox(height: 8),
       Text('• تنظیم میزان صدا با نگه‌داشتن نشان موسیقی؛ انتخاب روشن یا خاموش بودن موسیقی ذخیره می‌شود.'),
       SizedBox(height: 12),
       Text('نسخه ۰.۳.۸', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• جداسازی پرونده‌های مختلف یک بانک؛ هر پرونده ستون مستقل و قابل‌تکثیر دارد'),
       SizedBox(height: 8),
       Text('• ویرایش جداگانه هر قسط و ویرایش کامل پرونده مادر برای همه اقساط'),
       SizedBox(height: 8),
       Text('• افزودن، کاهش و تنظیم تعداد اقساط از ویرایش پرونده مادر با حفظ سوابق پرداخت'),
       SizedBox(height: 8),
       Text('• صفحه تمام‌صفحه جزئیات هر پرونده همراه با وضعیت پرداخت، سررسیدها و نمودار تراکنش‌ها'),
       SizedBox(height: 12),
       Text('نسخه ۰.۳.۷', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• باز شدن مستقیم تقویم شمسی هنگام انتخاب تاریخ سررسید و اولین سررسید'),
       SizedBox(height: 8),
       Text('نسخه ۰.۳.۶', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       Text('• حفظ روز سررسید بر اساس ماه‌های شمسی'),
       SizedBox(height: 8),
       Text('• نمایش عنوان پرونده قسط زیر نماد بانک، بدون تغییر لوگوی انتخاب‌شده'),
       SizedBox(height: 8),
       Text('• حفظ هویت لوگوی بانک هنگام تغییر عنوان پرونده'),
       SizedBox(height: 8),
       Text('• انتقال خودکار قسط‌های تسویه‌شده به انتهای فهرست اقساط'),
       SizedBox(height: 12),
       Text('نسخه ۰.۳.۴', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       SizedBox(height: 8),
       Text('• اجباری‌شدن انتخاب تاریخ اولین قسط هنگام ثبت اقساط و بدهی‌ها'),
       SizedBox(height: 8),
       Text('• محاسبه سررسیدهای ماهانه از تاریخ انتخاب‌شده با مدیریت صحیح روزهای پایان ماه'),
       SizedBox(height: 8),
       Text('• حذف پرداخت‌های پرونده‌های حذف‌شده از مجموع پرداخت‌شده و گزارش‌ها'),
       SizedBox(height: 12),
       Text('نسخه ۰.۳.۳', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       SizedBox(height: 8),
       Text('• افزودن دستیار مالی Sadi AI به‌صورت کاملاً رایگان و آفلاین، بدون اتصال به API پولی'),
       SizedBox(height: 8),
       Text('• تحلیل مانده بدهی‌ها و اقساط، شناسایی سررسیدهای پرخطر و اولویت‌بندی پرداخت'),
       SizedBox(height: 8),
       Text('• برآورد فشار پرداخت ۳۰ روز آینده و گزارش روند پرداخت شش‌ماهه'),
       SizedBox(height: 8),
       Text('• گفت‌وگوی فارسی با تحلیل اطلاعات ذخیره‌شده فقط روی گوشی'),
       SizedBox(height: 12),
       Text('نسخه ۰.۳.۱', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       SizedBox(height: 8),
       Text('• افزودن ستون بانک‌ها به صفحه بدهی‌ها و مدیریت تب‌ها با نگه‌داشتن انگشت'),
       SizedBox(height: 8),
       Text('• مرتب‌سازی بانک‌ها و پرونده‌ها بر اساس نزدیک‌ترین سررسید'),
       SizedBox(height: 8),
       Text('• صفحه نمای کلی بانک‌های دارای قسط با شبکه چهارستونه و نمودار سررسید'),
       SizedBox(height: 8),
       Text('• برجسته‌شدن رنگ انتخاب‌شده در نمودار دایره‌ای شیشه‌ای'),
       SizedBox(height: 12),
       Text('نسخه ۰.۲.۴', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
       SizedBox(height: 12),
       Text('• رفع خطای تغییر هم‌زمان فهرست حذف هنگام همگام‌سازی'),
        SizedBox(height: 8),
        Text('• اطمینان از ارسال همه درخواست‌های حذف به فضای ابری'),
        SizedBox(height: 8),
        Text('• جلوگیری از جا افتادن درخواست ثبت یا حذف هنگام همگام‌سازی قبلی'),
       SizedBox(height: 8),
       Text('• رفع خطای اجرای هم‌زمان همگام‌سازی ابری'),
       SizedBox(height: 8),
       Text('• بهبود همگام‌سازی و جلوگیری از اجرای تکراری عملیات'),
       SizedBox(height: 8),
       Text('• بهبود مدیریت حذف پرونده‌ها در فضای ابری'),
       SizedBox(height: 8),
       Text('• جلوگیری از شروع همگام‌سازی هم‌زمان با حذف و ثبت‌های پشت سر هم'),
       SizedBox(height: 8),
       Text('• همگام‌سازی پس از دو دقیقه بی‌کاری یا هنگام خروج از برنامه'),
       SizedBox(height: 8),
       Text('• حفظ پاسخ‌گویی برنامه هنگام ارسال تغییرات به فضای ابری'),
       SizedBox(height: 8),
       Text('• اجرای همگام‌سازی پس‌زمینه با مدیریت شبکه و تلاش مجدد خودکار'),
      ],
     ),
    ),
    actions: [
     TextButton.icon(
      onPressed: () {
       Navigator.of(dialogContext).pop();
       Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => const BanksCardsPage(),
       ));
      },
      icon: const Icon(Icons.account_balance_wallet_outlined),
      label: const Text('بانک‌ها و کارت‌ها'),
     ),
     FilledButton(
      style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: bg),
      onPressed: () => Navigator.of(dialogContext).pop(),
      child: const Text('متوجه شدم'),
     ),
    ],   )),
  );
  await prefs.setString('sf_whats_new_seen_version', appReleaseVersion);
 }
 Future<void> _showMakerHintIfNeeded() async {
  final prefs=await SharedPreferences.getInstance();
  if(prefs.getBool('sf_maker_hint_seen')??false) return;
  if(!mounted) return;
  await Future<void>.delayed(const Duration(milliseconds:450));
  if(!mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
   content:Row(children:[
    Icon(Icons.touch_app_rounded,color:gold),
    SizedBox(width:10),
    Expanded(child:Text('برای ارتباط مستقیم با سازنده، عنوان SADI FINANCE بالای صفحه را لمس کنید.')),
   ]),
   duration:Duration(seconds:6),
   behavior:SnackBarBehavior.floating,
  ));
  await prefs.setBool('sf_maker_hint_seen',true);
 }
 Future<void> load()async{
  final p=await SharedPreferences.getInstance();
  remindersEnabled=p.getBool('sf_reminders_enabled')??true;
  installmentBankOrder=p.getStringList('sf_installment_bank_order')??<String>[];
  debtBankOrder=p.getStringList('sf_debt_bank_order')??<String>[];
  reminderHour=p.getInt('sf_reminder_hour')??9;
  reminderMinute=p.getInt('sf_reminder_minute')??0;
  final storedSections=p.getString('sf_finance_sections_v1');
  if(storedSections!=null){
   try{
    final decoded=jsonDecode(storedSections) as List;
    final loaded=decoded.map((e)=>FinanceSection.fromJson(Map<String,dynamic>.from(e as Map))).toList();
    if(loaded.isNotEmpty)financeSections=loaded;
   }catch(_){financeSections=FinanceSection.defaults();}
  }
  final a=p.getString('sf_items');
  final h=p.getString('sf_history');
  if(a!=null)items=List<Map<String,dynamic>>.from((jsonDecode(a) as List).map((e)=>Map<String,dynamic>.from(e)));
  if(h!=null)history=List<Map<String,dynamic>>.from((jsonDecode(h) as List).map((e)=>Map<String,dynamic>.from(e)));
  await _normalizeLegacyPaymentReversals(p);
  _ensureCaseIds();
  final deleted=p.getStringList('sf_deleted_item_ids')??<String>[];
  deletedItemIds=deleted.toSet();
  archivedDebtCaseIds=(p.getStringList('sf_archived_debt_case_ids')??<String>[]).toSet();
  restoredDebtCaseIds=(p.getStringList('sf_restored_debt_case_ids')??<String>[]).toSet();
  deletedDebtCaseIds=(p.getStringList('sf_deleted_debt_case_ids')??<String>[]).toSet();
  _cloudChangesPending=p.getBool('sf_cloud_changes_pending')??false;
  _localChangeRevision=p.getInt('sf_local_change_revision')??0;
  final lastSyncMs=p.getInt('sf_last_background_sync_ms');
  lastSyncAt=lastSyncMs==null?null:DateTime.fromMillisecondsSinceEpoch(lastSyncMs);
  items.removeWhere((x)=>deletedItemIds.contains(x['id'].toString()));
  final knownSectionNames=financeSections.map((section)=>section.name).toSet();
  for(final item in items){
   final category=(item['category']??'شخصی').toString().trim();
   if(category.isNotEmpty && knownSectionNames.add(category)){
    financeSections.add(FinanceSection(id:'legacy_${category.codeUnits.join('_')}',name:category,iconKey:'folder'));
   }
  }
  if(mounted)setState(()=>loading=false);
  await NotificationService.scheduleAll(items,hour:reminderHour,minute:reminderMinute,enabled:remindersEnabled);
  await _showWhatsNewIfNeeded();
  await _showMakerHintIfNeeded();
  await _showThirdOverdueRiskIfNeeded();
  if(_cloudChangesPending && signedInUser!=null){
   unawaited(scheduleSadiFinanceBackgroundSync());
  }
 }
 Future<void> deleteItem(Map<String,dynamic> item) async {
  final id=item['id'].toString();
  final confirmed=await showDialog<bool>(context:context,builder:(c)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,
   title:const Text('حذف پرونده'),
   content:Text('«${item['title']}» از فهرست حذف شود؟ این حذف روی دستگاه‌های دیگر همگام می‌شود.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))],
  )));
  if(confirmed!=true)return;
  setState((){deletedItemIds.add(id);items.removeWhere((x)=>x['id'].toString()==id);});
  await save();
 }
 Future<void> save() async {
  await SadiDiagnostics.track<void>('save.local', () async {
   // Persist locally first so the form never waits for notifications or network sync.
   final p = await SharedPreferences.getInstance();
   await p.setString('sf_items', jsonEncode(items));
   await p.setString('sf_history', jsonEncode(history));
   await p.setStringList('sf_deleted_item_ids', deletedItemIds.toList());
   await p.setStringList('sf_archived_debt_case_ids',archivedDebtCaseIds.toList());
   await p.setStringList('sf_restored_debt_case_ids',restoredDebtCaseIds.toList());
   await p.setStringList('sf_deleted_debt_case_ids',deletedDebtCaseIds.toList());
   _localChangeRevision++;
   await p.setInt('sf_local_change_revision',_localChangeRevision);
   _cloudChangesPending=true;
   await p.setBool('sf_cloud_changes_pending',true);

   // Queue reminder refreshes in the background; do not block the save dialog.
   _notificationQueue = _notificationQueue
       .catchError((_) {})
       .then((_) => NotificationService.scheduleAll(
             List<Map<String, dynamic>>.from(
               items.map((item) => Map<String, dynamic>.from(item)),
             ),
             hour: reminderHour,
             minute: reminderMinute,
             enabled: remindersEnabled,
           ))
       .catchError((Object error) {
         unawaited(SadiDiagnostics.recordError(
           'notifications.refresh',
           error,
           StackTrace.current,
         ));
         if (mounted) {
           ScaffoldMessenger.of(context).showSnackBar(
             const SnackBar(content: Text('اطلاعات ذخیره شد؛ به‌روزرسانی یادآورها با خطا روبه‌رو شد.')),
           );
         }
       });

   // Keep edits local immediately; sync after an idle period or when leaving the app.
   _scheduleAutoSync();
  });
 }
 int get remaining=>items.where((x)=>!_isReceivableItem(x)).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
 // Cancelled payments remain in the audit ledger but never contribute to totals or reports.
 List<Map<String,dynamic>> get activePaymentHistory {
  final activeIds=items.map((item)=>item['id']?.toString()).whereType<String>().toSet();
  return history.where((entry){
   final id=entry['id']?.toString();
   return id!=null && activeIds.contains(id) && !deletedItemIds.contains(id) &&
    entry['reversed_at'] == null &&
    entry['direction'] != 'receivable' &&
    entry['event_type'] != 'collection' &&
    entry['event_type'] != 'receivableCreated' &&
    ((entry['amount'] as num?)?.round() ?? 0) > 0;
  }).toList();
 }
 int get paid=>activePaymentHistory.fold(0,(s,x)=>s+(x['amount'] as num).round());
 List<Map<String,dynamic>> get open=>items.where((x)=>(x['amount'] as num)>(x['paid'] as num)).toList();
 Future<DateTime?> pick(DateTime initial) async {
  const monthNames = [
    'فروردین','اردیبهشت','خرداد','تیر','مرداد','شهریور',
    'مهر','آبان','آذر','دی','بهمن','اسفند',
  ];
  final initialJalali = Jalali.fromDateTime(initial);
  var visibleMonth = Jalali(initialJalali.year, initialJalali.month, 1);
  return showDialog<DateTime>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, refreshCalendar) {
        final monthStart = Jalali(visibleMonth.year, visibleMonth.month, 1);
        final monthStartDate = monthStart.toDateTime();
        final monthLength = monthStart.addMonths(1).toDateTime()
            .difference(monthStartDate).inDays;
        final leadingEmptyDays = (monthStartDate.weekday + 1) % 7;
        final cellCount = leadingEmptyDays + monthLength;
        return Directionality(
          textDirection: TextDirection.rtl,
          child: CometGlowFrame(child:AlertDialog(
            backgroundColor: panel,
            titlePadding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
            contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            title: Row(
              children: [
                IconButton(
                  tooltip: 'ماه قبل',
                  onPressed: visibleMonth.year > 1200
                      ? () => refreshCalendar(() => visibleMonth = visibleMonth.addMonths(-1))
                      : null,
                  icon: const Icon(Icons.chevron_right, color: gold),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '${monthNames[visibleMonth.month - 1]} ${fa(visibleMonth.year.toString())}',
                      style: const TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'ماه بعد',
                  onPressed: visibleMonth.year < 1600
                      ? () => refreshCalendar(() => visibleMonth = visibleMonth.addMonths(1))
                      : null,
                  icon: const Icon(Icons.chevron_left, color: gold),
                ),
              ],
            ),
            content: SizedBox(
              width: 310,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: ['ش','ی','د','س','چ','پ','ج'].map((day) =>
                      Expanded(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(day, style: const TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                    ).toList(),
                  ),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: cellCount,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      childAspectRatio: 1.12,
                    ),
                    itemBuilder: (context, index) {
                      if (index < leadingEmptyDays) return const SizedBox.shrink();
                      final day = index - leadingEmptyDays + 1;
                      final isSelected = day == initialJalali.day &&
                          visibleMonth.year == initialJalali.year &&
                          visibleMonth.month == initialJalali.month;
                      final today = Jalali.now();
                      final isToday = day == today.day &&
                          visibleMonth.year == today.year &&
                          visibleMonth.month == today.month;
                      return Padding(
                        padding: const EdgeInsets.all(2),
                        child: Material(
                          color: isSelected ? gold : (isToday ? gold.withOpacity(.16) : Colors.transparent),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.of(dialogContext).pop(
                              Jalali(visibleMonth.year, visibleMonth.month, day).toDateTime(),
                            ),
                            child: Center(
                              child: Text(
                                fa(day.toString()),
                                style: TextStyle(
                                  color: isSelected ? Colors.black : (isToday ? gold : Colors.white),
                                  fontWeight: isSelected || isToday ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('انصراف'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(Jalali.now().toDateTime()),
                child: const Text('امروز'),
              ),
            ],
          )),
        );
      },
    ),
  );
 }

 Future<void> openFinancialCalendar() async {
  await Navigator.of(context).push<void>(MaterialPageRoute<void>(
   builder:(_)=>FinancialCalendarPage(
    items:List<Map<String,dynamic>>.from(items.map((item)=>Map<String,dynamic>.from(item))),
    history:List<Map<String,dynamic>>.from(history.map((entry)=>Map<String,dynamic>.from(entry))),
    onOpenItem:(item)=>showCaseDetails(item),
   ),
  ));
 }

 Future<void> openAppSettings() async {
  await Navigator.of(context).push<void>(MaterialPageRoute<void>(
   builder:(pageContext){
    Widget settingTile({required IconData icon,required String title,required String subtitle,VoidCallback? onTap,String? status})=>Padding(
     padding:const EdgeInsets.only(bottom:11),
     child:CometGlowFrame(animation:widget.cometAnimation,color:gold,radius:19,child:Material(
      color:Colors.transparent,
      child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(19),
       child:Container(
        padding:const EdgeInsets.symmetric(horizontal:14,vertical:15),
        decoration:BoxDecoration(
         gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[gold.withOpacity(.13),const Color(0xD91B1D22),const Color(0xC9101216)]),
         borderRadius:BorderRadius.circular(19),
         border:Border.all(color:gold.withOpacity(.22)),
        ),
        child:Row(children:[
         Container(width:42,height:42,decoration:BoxDecoration(color:gold.withOpacity(.12),borderRadius:BorderRadius.circular(13)),child:Icon(icon,color:gold,size:21)),
         const SizedBox(width:12),
         Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(title,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w900,color:Colors.white)),
          const SizedBox(height:4),
          Text(subtitle,style:const TextStyle(fontSize:9,color:muted,height:1.5)),
         ])),
         if(status!=null)Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),decoration:BoxDecoration(color:gold.withOpacity(.12),borderRadius:BorderRadius.circular(20),border:Border.all(color:gold.withOpacity(.25))),child:Text(status,style:const TextStyle(color:gold,fontSize:8,fontWeight:FontWeight.w800))),
         if(onTap!=null)const Icon(Icons.chevron_left_rounded,color:gold,size:20),
        ]),
       ),
      ),
     )),
    );
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
     backgroundColor:bg,
     appBar:AppBar(
      backgroundColor:panel,
      elevation:0,
      title:const Text('تنظیمات برنامه',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900)),
      leading:IconButton(tooltip:'بازگشت',icon:const Icon(Icons.arrow_back_rounded,color:gold),onPressed:()=>Navigator.of(pageContext).pop()),
     ),
     body:SafeArea(child:ListView(
      physics:const BouncingScrollPhysics(),
      padding:const EdgeInsets.fromLTRB(16,16,16,30),
      children:[
       sadiPageHeader('مرکز تنظیمات','تنظیمات برنامه به‌صورت مرحله‌ای در این بخش توسعه پیدا می‌کند.'),
       settingTile(icon:Icons.calendar_month_rounded,title:'تقویم مالی شمسی',subtitle:'مشاهده سررسید اقساط، بدهی‌ها و پرداخت‌ها به تفکیک روز و ماه.',onTap:()=>openFinancialCalendar()),
       settingTile(icon:Icons.palette_outlined,title:'شخصی‌سازی ظاهر و تم‌ها',subtitle:'انتخاب تم‌های جدید و تنظیم رنگ‌ها در مرحله بعدی توسعه فعال می‌شود. تم فعلی مشکی و طلایی بدون تغییر باقی می‌ماند.',status:'مرحله بعد'),
       settingTile(icon:Icons.notifications_active_outlined,title:'یادآوری سررسیدها',subtitle:'فعال‌سازی اعلان‌ها و تعیین ساعت یادآوری پرداخت‌ها.',onTap:()=>notificationSettings()),
       settingTile(icon:Icons.cloud_sync_outlined,title:'پشتیبان‌گیری و همگام‌سازی',subtitle:'دسترسی به گزینه‌های پشتیبان‌گیری و مدیریت اتصال ابری.',onTap:()=>backupRestoreMenu()),
       const SizedBox(height:8),
       Center(child:Text('SADI FINANCE  •  تنظیمات نسخه فعلی',style:TextStyle(color:muted,fontSize:9,letterSpacing:.5))),
      ],
     )),
    ));
   },
  ));
 }

 Future<void> openNotificationCenter() async {
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NotificationCenterPage(
   items: List<Map<String,dynamic>>.from(items.map((item)=>Map<String,dynamic>.from(item))),
   remindersEnabled: remindersEnabled,
   reminderHour: reminderHour,
   reminderMinute: reminderMinute,
   onSettings: notificationSettings,
   onOpenItem: (item) { Navigator.of(context).pop(); showCaseDetails(item); },
  )));
 }

 Future<void> notificationSettings() async {
  var enabled=remindersEnabled;
  var selected=TimeOfDay(hour:reminderHour,minute:reminderMinute);
  await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,title:const Text('تنظیمات یادآوری'),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('فعال‌سازی یادآوری سررسید'),subtitle:const Text('یک روز قبل از موعد پرداخت'),activeColor:gold,value:enabled,onChanged:(v)=>refresh(()=>enabled=v)),
    ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.access_time,color:gold),title:const Text('ساعت نمایش اعلان'),subtitle:Text('ساعت انتخاب‌شده: ${selected.format(c)}'),onTap:()async{final t=await showTimePicker(context:c,initialTime:selected,builder:(ctx,w)=>Theme(data:Theme.of(ctx).copyWith(colorScheme:const ColorScheme.dark(primary:gold,surface:panel)),child:CometGlowFrame(child:w!)));if(t!=null)refresh(()=>selected=t);}),
   ]),
   actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{
    final prefs=await SharedPreferences.getInstance();
    await prefs.setBool('sf_reminders_enabled',enabled);
    await prefs.setInt('sf_reminder_hour',selected.hour);
    await prefs.setInt('sf_reminder_minute',selected.minute);
    if(enabled) await NotificationService.requestPermission();
    remindersEnabled=enabled;reminderHour=selected.hour;reminderMinute=selected.minute;
    await NotificationService.scheduleAll(items,hour:reminderHour,minute:reminderMinute,enabled:remindersEnabled);
    if(mounted)setState((){});
    if(dc.mounted)Navigator.pop(dc);
   },child:const Text('ذخیره تنظیمات'))]
  ))));
 }

 Future<void> backupData() async {
  try {
   final data = <String, dynamic>{
    'app': 'sadi_finance',
    'backupVersion': 3,
    'exportedAt': DateTime.now().toIso8601String(),
    'items': items,
    'history': history,
    'sections': financeSections.map((section)=>section.toJson()).toList(),
    'deletedItemIds': deletedItemIds.toList(),
    'settings': {
     'remindersEnabled': remindersEnabled,
     'reminderHour': reminderHour,
     'reminderMinute': reminderMinute,
    },
   };
   final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
   final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
   final saved = await FilePicker.platform.saveFile(
    dialogTitle: 'ذخیره نسخه پشتیبان',
    fileName: 'sadi_finance_backup_$stamp.json',
    bytes: bytes,
   );
   if (!mounted || saved == null) return;
   ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('نسخه پشتیبان با موفقیت ذخیره شد.')),
   );
  } catch (e) {
   if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
     SnackBar(content: Text('ساخت نسخه پشتیبان ناموفق بود: $e')),
    );
   }
  }
 }

 Future<void> restoreData() async {
  try {
   final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
   if (picked == null || picked.files.isEmpty) return;
   final bytes = picked.files.single.bytes;
   if (bytes == null) throw const FormatException('خواندن فایل پشتیبان ممکن نشد.');
   if (bytes.length > 20 * 1024 * 1024) {
    throw const FormatException('حجم فایل پشتیبان بیش از حد مجاز است.');
   }
   final decoded = jsonDecode(utf8.decode(bytes));
   if (decoded is! Map<String, dynamic> ||
       decoded['app'] != 'sadi_finance' ||
       ![1, 2, 3].contains(decoded['backupVersion']) ||
       decoded['items'] is! List ||
       decoded['history'] is! List) {
    throw const FormatException('ساختار فایل پشتیبان معتبر نیست.');
   }

   final restoredItems = <Map<String, dynamic>>[];
   for (final raw in decoded['items'] as List) {
    if (raw is! Map) throw const FormatException('یکی از ثبت‌ها ساختار نامعتبر دارد.');
    final item = Map<String, dynamic>.from(raw);
    if (item['id'] is! String ||
        item['title'] is! String ||
        item['amount'] is! num ||
        item['paid'] is! num ||
        item['due'] is! String ||
        DateTime.tryParse(item['due'].toString()) == null ||
        !['قسط', 'بدهی'].contains(item['type'])) {
     throw const FormatException('اطلاعات یکی از ثبت‌ها ناقص یا نامعتبر است.');
    }
    restoredItems.add(item);
   }

   final restoredHistory = <Map<String, dynamic>>[];
   for (final raw in decoded['history'] as List) {
    if (raw is! Map) throw const FormatException('یکی از سوابق پرداخت ساختار نامعتبر دارد.');
    final entry = Map<String, dynamic>.from(raw);
    if (entry['id'] is! String ||
        entry['title'] is! String ||
        entry['amount'] is! num ||
        entry['date'] is! String ||
        DateTime.tryParse(entry['date'].toString()) == null) {
     throw const FormatException('اطلاعات یکی از سوابق پرداخت ناقص یا نامعتبر است.');
    }
    restoredHistory.add(entry);
   }

   // Version 1 backups did not contain deletion markers. Keep current markers
   // in that case so a restore cannot accidentally resurrect cloud-deleted rows.
   final restoredDeletedIds = decoded['deletedItemIds'] is List
       ? (decoded['deletedItemIds'] as List).map((e) => e.toString()).toSet()
       : Set<String>.from(deletedItemIds);
   restoredItems.removeWhere((item) => restoredDeletedIds.contains(item['id'].toString()));

   final restoredSections=<FinanceSection>[];
   if(decoded['sections'] is List){
    final sectionIds=<String>{};
    final sectionNames=<String>{};
    final rawSections=decoded['sections'] as List;
    if(rawSections.length>100)throw const FormatException('تعداد بخش‌های فایل پشتیبان بیش از حد مجاز است.');
    for(final raw in rawSections){
     if(raw is! Map)throw const FormatException('ساختار یکی از بخش‌های مالی نامعتبر است.');
     final section=FinanceSection.fromJson(Map<String,dynamic>.from(raw));
     if(!sectionIds.add(section.id) || !sectionNames.add(section.name.trim().toLowerCase())){
      throw const FormatException('بخش‌های تکراری در فایل پشتیبان وجود دارد.');
     }
     restoredSections.add(section);
    }
   }
   if(restoredSections.isEmpty)restoredSections.addAll(financeSections);
   final restoredSectionNames=restoredSections.map((section)=>section.name).toSet();
   for(final item in restoredItems){
    final category=(item['category']??'شخصی').toString().trim();
    if(category.isNotEmpty && restoredSectionNames.add(category)){
     restoredSections.add(FinanceSection(id:'legacy_${category.codeUnits.join('_')}',name:category,iconKey:'folder'));
    }
   }

   final settings = decoded['settings'] is Map
       ? Map<String, dynamic>.from(decoded['settings'] as Map)
       : <String, dynamic>{};
   final enabled = settings['remindersEnabled'] is bool
       ? settings['remindersEnabled'] as bool : remindersEnabled;
   final hour = settings['reminderHour'] is int &&
       settings['reminderHour'] >= 0 && settings['reminderHour'] <= 23
       ? settings['reminderHour'] as int : reminderHour;
   final minute = settings['reminderMinute'] is int &&
       settings['reminderMinute'] >= 0 && settings['reminderMinute'] <= 59
       ? settings['reminderMinute'] as int : reminderMinute;

   if (!mounted) return;
   final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => CometGlowFrame(child:AlertDialog(
     backgroundColor: panel,
     title: const Text('تأیید بازیابی پشتیبان'),
     content: Text(
      'اطلاعات فعلی با اطلاعات فایل جایگزین می‌شود.\n'
      'ثبت‌ها: ${fa(restoredItems.length.toString())}\n'
      'سوابق پرداخت: ${fa(restoredHistory.length.toString())}\n\n'
      'برای ادامه، جایگزینی اطلاعات را تأیید کن.',
     ),
     actions: [
      TextButton(
       onPressed: () => Navigator.pop(dialogContext, false),
       child: const Text('انصراف'),
      ),
      FilledButton(
       onPressed: () => Navigator.pop(dialogContext, true),
       child: const Text('جایگزینی و بازیابی'),
      ),
     ],
    )),
   );
   if (confirmed != true || !mounted) return;

   final originalItems=items;
   final originalHistory=history;
   final originalDeletedIds=deletedItemIds;
   final originalSections=financeSections;
   final originalRemindersEnabled=remindersEnabled;
   final originalReminderHour=reminderHour;
   final originalReminderMinute=reminderMinute;
   final prefs=await SharedPreferences.getInstance();
   final originalSectionsJson=prefs.getString('sf_finance_sections_v1');
   try{
    await prefs.setString('sf_finance_sections_v1',jsonEncode(restoredSections.map((section)=>section.toJson()).toList()));
    items = restoredItems;
    history = restoredHistory;
    deletedItemIds = restoredDeletedIds;
    financeSections = restoredSections;
    remindersEnabled = enabled;
    reminderHour = hour;
    reminderMinute = minute;
    await prefs.setBool('sf_reminders_enabled',enabled);
    await prefs.setInt('sf_reminder_hour',hour);
    await prefs.setInt('sf_reminder_minute',minute);
    await save(); // Local-first save also queues the existing cloud sync safely.
    await NotificationService.scheduleAll(items,hour:reminderHour,minute:reminderMinute,enabled:remindersEnabled);
   }catch(error){
    items=originalItems;
    history=originalHistory;
    deletedItemIds=originalDeletedIds;
    financeSections=originalSections;
    remindersEnabled=originalRemindersEnabled;
    reminderHour=originalReminderHour;
    reminderMinute=originalReminderMinute;
    try{
     await prefs.setString('sf_items',jsonEncode(originalItems));
     await prefs.setString('sf_history',jsonEncode(originalHistory));
     await prefs.setStringList('sf_deleted_item_ids',originalDeletedIds.toList());
     if(originalSectionsJson==null){await prefs.remove('sf_finance_sections_v1');}
     else{await prefs.setString('sf_finance_sections_v1',originalSectionsJson);}
     await prefs.setBool('sf_reminders_enabled',originalRemindersEnabled);
     await prefs.setInt('sf_reminder_hour',originalReminderHour);
     await prefs.setInt('sf_reminder_minute',originalReminderMinute);
    }catch(_){}
    rethrow;
   }
   if (mounted) {
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
     const SnackBar(content: Text('اطلاعات بازیابی شد و برای همگام‌سازی علامت‌گذاری شد.')),
    );
   }
  } catch (e) {
   if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
     SnackBar(content: Text('بازیابی انجام نشد؛ اطلاعات فعلی حفظ شد.\n$e')),
    );
   }
  }
 }

 Future<void> backupRestoreMenu() async {
  await showDialog<void>(
   context: context,
   builder: (dialogContext) => CometGlowFrame(child:AlertDialog(
    backgroundColor: panel,
    title: const Text('پشتیبان‌گیری و بازیابی'),
    content: const Text(
     'نسخه پشتیبان در محل انتخابی تو ذخیره می‌شود. بازیابی فقط پس از تأیید، اطلاعات فعلی را جایگزین می‌کند.',
    ),
    actions: [
     TextButton(
      onPressed: () => Navigator.pop(dialogContext),
      child: const Text('بستن'),
     ),
     OutlinedButton.icon(
      onPressed: () {
       Navigator.pop(dialogContext);
       restoreData();
      },
      icon: const Icon(Icons.restore),
      label: const Text('بازیابی از فایل'),
     ),
     FilledButton.icon(
      onPressed: () {
       Navigator.pop(dialogContext);
       backupData();
      },
      icon: const Icon(Icons.save_alt),
      label: const Text('تهیه نسخه پشتیبان'),
     ),
    ],
   )),
  );
 }

  void _ensureCaseIds() => _ensureParentCaseIds(items);

  bool _isReceivableItem(Map<String,dynamic> item) =>
   item['direction']=='receivable' || item['kind']=='طلب' || item['type']=='طلب';

  int _netDebtCaseRemaining(String caseId) => _caseItems(caseId)
   .where((item)=>!_isReceivableItem(item))
   .fold<int>(0,(sum,item){
    final amount=(item['amount'] as num?)?.round()??0;
    final paid=(item['paid'] as num?)?.round()??0;
    return sum+(amount-paid).clamp(0,1<<60).toInt();
   });

  int _netDebtCaseReceivableRemaining(String caseId) => _caseItems(caseId)
   .where(_isReceivableItem)
   .fold<int>(0,(sum,item){
    final amount=(item['amount'] as num?)?.round()??0;
    final paid=(item['paid'] as num?)?.round()??0;
    return sum+(amount-paid).clamp(0,1<<60).toInt();
   });

  int _debtCaseNetBalance(String caseId) => calculateNetDebtReceivableBalance(
   debtRemaining:_netDebtCaseRemaining(caseId),
   receivableRemaining:_netDebtCaseReceivableRemaining(caseId),
  );
  int get _totalOpenParentDebt=>allDebtParents.where((parent)=>!_isDebtCaseArchived(parent)).fold<int>(0,(sum,parent)=>sum+_netDebtCaseRemaining(parent['caseId'].toString()));
  int get _totalOpenParentReceivable=>allDebtParents.where((parent)=>!_isDebtCaseArchived(parent)).fold<int>(0,(sum,parent)=>sum+_netDebtCaseReceivableRemaining(parent['caseId'].toString()));
  int get _totalNetParentAudit=>calculateNetDebtReceivableBalance(debtRemaining:_totalOpenParentDebt,receivableRemaining:_totalOpenParentReceivable);

  String _signedNetAmount(int value)=>value>0?'+${cash(value)}':value<0?'−${cash(-value)}':cash(0);
  Color _netBalanceColor(int value)=>value>0?Colors.lightGreenAccent:value<0?Colors.redAccent:muted;
  Color _netPositionGlowColor(int value)=>value>0?Colors.lightGreenAccent:value<0?Colors.redAccent:Colors.lightBlueAccent;

  String _caseTitle(Map<String,dynamic> item) {
   final saved=item['caseTitle']?.toString().trim()??'';
   if(saved.isNotEmpty)return saved;
   final bankTitle=item['bankTitle']?.toString().trim()??'';
   if(bankTitle.isNotEmpty)return bankTitle;
   return (item['title']?.toString()??'پرونده').replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*$'),'');
  }
  List<Map<String,dynamic>> _caseItems(String caseId) {
   _ensureCaseIds();
   return items.where((x)=>x['caseId']?.toString()==caseId).toList()..sort((a,b)=>DateTime.parse(a['due'].toString()).compareTo(DateTime.parse(b['due'].toString())));
  }
  List<Map<String,dynamic>> _casesForType(String type) {
   _ensureCaseIds();final seen=<String>{},result=<Map<String,dynamic>>[];
   for(final item in items.where((x)=>x['type']==type)){final id=item['caseId']?.toString()??'';if(id.isNotEmpty&&seen.add(id))result.add(item);}
   final bankOrder=_orderedBanks(type);
   result.sort((a,b){final ai=bankOrder.indexOf(a['bank']?.toString()??'بدون بانک'),bi=bankOrder.indexOf(b['bank']?.toString()??'بدون بانک');if(ai!=bi)return ai.compareTo(bi);return _caseTitle(a).compareTo(_caseTitle(b));});
   return result;
  }
  List<Map<String,dynamic>> get installmentCases=>_casesForType('قسط');
  List<Map<String,dynamic>> get allDebtParents {
   _ensureCaseIds();
   final grouped=<String,List<Map<String,dynamic>>>{};
   for(final item in items.where((x)=>x['type']=='بدهی'||x['type']=='طلب')){
    final id=item['caseId']?.toString()??'';
    if(id.isNotEmpty&&!deletedDebtCaseIds.contains(id))grouped.putIfAbsent(id,()=>[]).add(item);
   }
   final result=grouped.values.map((group)=>group.firstWhere((x)=>x['type']=='بدهی',orElse:()=>group.first)).toList();
   final bankOrder=_orderedBanks('بدهی');
   result.sort((a,b){final ai=bankOrder.indexOf(a['bank']?.toString()??'بدون بانک'),bi=bankOrder.indexOf(b['bank']?.toString()??'بدون بانک');if(ai!=bi)return ai.compareTo(bi);return _caseTitle(a).compareTo(_caseTitle(b));});
   return result;
  }
  List<Map<String,dynamic>> get debtCases=>allDebtParents;
 Future<void> add(String type) async {
  final name = TextEditingController();
  final amount = TextEditingController();
  final reason = TextEditingController();
  final count = TextEditingController(text: '12');
  String category = financeSections.isNotEmpty ? financeSections.first.name : 'شخصی', bank = 'بدون بانک';
  String selectedType = type;
  DateTime? due;
  var submitting = false;

  await showDialog(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (c, refresh) => CometGlowFrame(child:AlertDialog(
        backgroundColor: panel,
        title: const Text('ثبت پرونده مادر جدید'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selectedType,
                decoration: const InputDecoration(labelText: 'نوع ثبت'),
                items: const [
                  DropdownMenuItem(value: 'قسط', child: Text('قسط')),
                  DropdownMenuItem(value: 'بدهی', child: Text('بدهی')),
                  DropdownMenuItem(value: 'طلب', child: Text('طلب')),
                ],
                onChanged: submitting ? null : (value) => refresh(() => selectedType = value ?? selectedType),
              ),
              const SizedBox(height: 10),
              TextField(controller: name, decoration: InputDecoration(labelText: selectedType == 'قسط' ? 'عنوان / نام طلبکار' : selectedType == 'طلب' ? 'عنوان / نام بدهکار' : 'عنوان / نام طلبکار')),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: InputDecoration(labelText: selectedType == 'قسط' ? 'مبلغ هر قسط (تومان)' : selectedType == 'طلب' ? 'مبلغ طلب (تومان)' : 'مبلغ بدهی (تومان)'),
              ),
              if (selectedType != 'قسط') ...[
                const SizedBox(height: 10),
                TextField(controller: reason, maxLines: 2, decoration: const InputDecoration(labelText: 'بابت (اختیاری)', hintText: 'شرح دلیل ایجاد این بدهی یا طلب')),
              ],
              if (selectedType == 'قسط') ...[
                const SizedBox(height: 10),
                TextField(controller: count, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'تعداد اقساط')),
              ],
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: bank,
                decoration: const InputDecoration(labelText: 'بانک'),
                isExpanded: true,
                items: banks.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                onChanged: submitting ? null : (v) => refresh(() => bank = v ?? 'بدون بانک'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: category,
                decoration: const InputDecoration(labelText: 'نوع حساب'),
                isExpanded: true,
                items: _sectionDropdownItems(),
                onChanged: submitting ? null : (v) => refresh(() => category = v ?? category),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(selectedType == 'قسط' ? 'تاریخ شروع اولین قسط *' : selectedType == 'طلب' ? 'تاریخ ثبت / سررسید دریافت *' : 'تاریخ ثبت / سررسید بدهی *'),
                subtitle: Text(due == null ? 'برای ثبت، انتخاب تاریخ الزامی است' : jdate(due!)),
                leading: const Icon(Icons.calendar_month, color: gold),
                onTap: submitting ? null : () async {
                  final d = await pick(due ?? DateTime.now().add(const Duration(days: 7)));
                  if (d != null && !submitting) refresh(() => due = d);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: submitting ? null : () => Navigator.pop(dc),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: submitting ? null : () async {
              if (submitting) return;
              final a = parseFaInt(amount.text);
              final n = selectedType == 'قسط' ? (parseFaInt(count.text) ?? 0) : 1;
              if (due == null) {
                ScaffoldMessenger.of(c).showSnackBar(
                  const SnackBar(content: Text('لطفاً تاریخ شروع اولین قسط یا سررسید را انتخاب کنید.')),
                );
                return;
              }
              if (name.text.trim().isEmpty || a == null || a <= 0 || n < 1 || n > 600) {
                ScaffoldMessenger.of(c).showSnackBar(
                  const SnackBar(content: Text('عنوان، مبلغ و تعداد اقساط را بررسی کنید.')),
                );
                return;
              }

              // Lock immediately on the first tap to prevent duplicate records.
              refresh(() => submitting = true);
              try {
                final firstDue = due!;
                final caseId = 'case_' + DateTime.now().microsecondsSinceEpoch.toString();
                final caseTitle = name.text.trim();
                final firstJalali = Jalali.fromDateTime(firstDue);
                for (var i = 0; i < n; i++) {
                  // Advance by Jalali calendar months, preserving the original day when possible.
                  final monthStart = Jalali(firstJalali.year, firstJalali.month, 1).addMonths(i);
                  final nextMonthStart = monthStart.addMonths(1).toDateTime();
                  final monthStartDate = monthStart.toDateTime();
                  final monthLength = nextMonthStart.difference(monthStartDate).inDays;
                  final day = math.min(firstJalali.day, monthLength);
                  final installmentDue = Jalali(monthStart.year, monthStart.month, day).toDateTime();
                  items.add({
                    'id': '${DateTime.now().microsecondsSinceEpoch}_$i',
                    'title': selectedType == 'قسط' ? '${name.text.trim()} - قسط ${i + 1} از $n' : name.text.trim(),
                    'type': selectedType,
                    if (selectedType == 'طلب') 'direction': 'receivable',
                    if (selectedType != 'قسط' && reason.text.trim().isNotEmpty) 'reason': reason.text.trim(),
                    'amount': a,
                    'paid': 0,
                    'due': installmentDue.toIso8601String(),
                    'category': category,
                    'bank': bank,
                    'bankTitle': caseTitle,
                    'caseTitle': caseTitle,
                    'caseId': caseId,
                  });
                }
                await save();
                if (mounted) setState(() {});
                if (dc.mounted) Navigator.pop(dc);
              } catch (error) {
                if (dc.mounted) refresh(() => submitting = false);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('ذخیره اطلاعات انجام نشد: $error')),
                  );
                }
              }
            },
            child: submitting
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('ثبت'),
          ),
        ],
      )),
    ),
  );
  name.dispose();
  amount.dispose();
  count.dispose();
  reason.dispose();
 }
 Future<void> editItem(Map<String,dynamic> x) async {
  final name=TextEditingController(text:x['title']?.toString()??'');
  final amount=TextEditingController(text:(x['amount'] as num).round().toString());
  var bank=x['bank']?.toString()??'بدون بانک',category=x['category']?.toString()??'شخصی';
  var due=DateTime.parse(x['due'].toString());
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,title:const Text('ویرایش فقط همین قسط / بدهی'),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:name,decoration:const InputDecoration(labelText:'عنوان همین مورد')),
    const SizedBox(height:10),
    TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ همین مورد (تومان)')),
    const SizedBox(height:10),
    DropdownButtonFormField<String>(value:bank,decoration:const InputDecoration(labelText:'بانک'),isExpanded:true,items:banks.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>refresh(()=>bank=v??bank)),
    const SizedBox(height:10),
    DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'نوع حساب'),isExpanded:true,items:_sectionDropdownItems(),onChanged:(v)=>refresh(()=>category=v??category)),
    ListTile(title:const Text('سررسید همین قسط'),subtitle:Text(jdate(due)),onTap:()async{final d=await pick(due);if(d!=null)refresh(()=>due=d);})
   ])),
   actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{
    final a=parseFaInt(amount.text),paid=(x['paid'] as num).round();
    if(name.text.trim().isEmpty||a==null||a<paid||a<=0){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('مبلغ باید معتبر و حداقل برابر پرداخت‌های همین مورد باشد.')));return;}
    x['title']=name.text.trim();x['amount']=a;x['bank']=bank;x['category']=category;x['due']=due.toIso8601String();
    await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
   },child:const Text('ذخیره فقط همین مورد'))]
  ))));
  name.dispose();amount.dispose();
 }
 Future<void> editCase(Map<String,dynamic> source) async {
  _ensureCaseIds();
  final caseId=source['caseId'].toString(),group=_caseItems(source['caseId'].toString());
  if(group.isEmpty)return;
  final payableGroup=group.where((item)=>!_isReceivableItem(item)).toList();
  final ordered=payableGroup.isNotEmpty?payableGroup:group;
  final first=ordered.first;
  final isInstallment=first['type']=='قسط';
  final title=TextEditingController(text:_caseTitle(first));
  final amount=TextEditingController(text:(first['amount'] as num).round().toString());
  final count=TextEditingController(text:(isInstallment?ordered.length:1).toString());
  var bank=first['bank']?.toString()??'بدون بانک',category=first['category']?.toString()??'شخصی';
  var due=DateTime.parse(first['due'].toString()),busy=false;
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,title:Text('ویرایش کامل پرونده '+_caseTitle(first)),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:title,decoration:const InputDecoration(labelText:'عنوان اصلی پرونده')),
    const SizedBox(height:10),
    TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:InputDecoration(labelText:isInstallment?'مبلغ هر قسط (تومان)':_isReceivableItem(first)?'مبلغ طلب (تومان)':'مبلغ بدهی (تومان)')),
    if(first['type']=='قسط')...[
     const SizedBox(height:10),
     TextField(controller:count,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'تعداد کل اقساط')),
    ],
    const SizedBox(height:10),
    DropdownButtonFormField<String>(value:bank,decoration:const InputDecoration(labelText:'بانک'),isExpanded:true,items:banks.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:busy?null:(v)=>refresh(()=>bank=v??bank)),
    const SizedBox(height:10),
    DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'نوع حساب'),isExpanded:true,items:_sectionDropdownItems(),onChanged:busy?null:(v)=>refresh(()=>category=v??category)),
    ListTile(title:const Text('تاریخ اولین سررسید'),subtitle:Text(jdate(due)),onTap:busy?null:()async{final d=await pick(due);if(d!=null)refresh(()=>due=d);}),
    const SizedBox(height:6),
    Text(isInstallment?'این تغییرات روی تمام اقساط همین پرونده اعمال می‌شود. برای تغییر مستقل، گزینه ویرایش همان قسط را انتخاب کن.':'ویرایش پرونده بدهی و طلب؛ سوابق پرداخت و دریافت حفظ می‌شوند.',style:const TextStyle(color:muted,fontSize:11,height:1.6))
   ])),
   actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(dc),child:const Text('انصراف')),
    if(!isInstallment)TextButton.icon(onPressed:busy?null:()async{
     final confirmed=await showDialog<bool>(context:c,builder:(confirmContext)=>CometGlowFrame(child:AlertDialog(
      backgroundColor:panel,
      title:const Text('ارسال مجدد به آرشیو'),
      content:const Text('پرونده از فهرست فعال خارج و در آرشیو قرار می‌گیرد. سوابق مالی حفظ می‌شود. ادامه می‌دهید؟'),
      actions:[TextButton(onPressed:()=>Navigator.pop(confirmContext,false),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(confirmContext,true),child:const Text('ارسال به آرشیو'))],
     )));
     if(confirmed==true){
      final editedAmount=parseFaInt(amount.text);
      final caseItems=_caseItems(caseId);
      final debtRows=caseItems.where((item)=>!_isReceivableItem(item)).toList();
      final rowsToEdit=debtRows.isNotEmpty?debtRows:caseItems;
      if(title.text.trim().isEmpty||editedAmount==null||editedAmount<=0||rowsToEdit.any((item)=>(item['paid'] as num).round()>editedAmount)){
       ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('عنوان و مبلغ را بررسی کنید؛ مبلغ نباید از پرداخت‌های ثبت‌شده کمتر باشد.')));
       return;
      }
      for(final row in rowsToEdit){
       row['caseTitle']=title.text.trim();row['bankTitle']=title.text.trim();
       row['title']=title.text.trim();row['amount']=editedAmount;
       row['bank']=bank;row['category']=category;row['due']=due.toIso8601String();
      }
      for(final credit in caseItems.where(_isReceivableItem).where((row)=>!rowsToEdit.contains(row))){
       credit['caseTitle']=title.text.trim();credit['bankTitle']=title.text.trim();
       credit['bank']=bank;credit['category']=category;
      }
      setState((){archivedDebtCaseIds.add(caseId);restoredDebtCaseIds.remove(caseId);deletedDebtCaseIds.remove(caseId);});
      await save();
      if(dc.mounted)Navigator.pop(dc);
     }
    },icon:const Icon(Icons.archive_rounded),label:const Text('ارسال مجدد به آرشیو')),
    FilledButton(onPressed:busy?null:()async{
    final a=parseFaInt(amount.text),n=isInstallment?(parseFaInt(count.text)??0):ordered.length;
    if(title.text.trim().isEmpty||a==null||a<=0||n<1||(isInstallment&&n>600)){ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text(isInstallment?'عنوان، مبلغ و تعداد اقساط را بررسی کنید.':'عنوان و مبلغ را بررسی کنید.')));return;}
    final currentOrdered=isInstallment?_caseItems(caseId):_caseItems(caseId).where((item)=>!_isReceivableItem(item)).toList();
    if(currentOrdered.any((item)=>(item['paid'] as num).round()>a)){ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text(isInstallment?'مبلغ هر قسط نمی‌تواند کمتر از پرداخت‌های ثبت‌شده همان قسط باشد.':'مبلغ جدید نمی‌تواند کمتر از مبلغ پرداخت‌شده بدهی باشد.')));return;}
    if(isInstallment&&n<currentOrdered.length&&currentOrdered.skip(n).any((item)=>(item['paid'] as num).round()>0)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تعداد را نمی‌توان کمتر از اقساط انتهایی دارای پرداخت کرد.')));return;}
    refresh(()=>busy=true);
    try{
     final ordered=currentOrdered;
     final j=Jalali.fromDateTime(due),keep=math.min(n,ordered.length);
     for(var i=0;i<keep;i++){
      final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
      final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
      final item=ordered[i];
      item['caseTitle']=title.text.trim();item['bankTitle']=title.text.trim();
      item['title']=isInstallment?title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString():title.text.trim();
      item['amount']=a;item['bank']=bank;item['category']=category;item['due']=isInstallment?nextDue.toIso8601String():due.toIso8601String();
     }
     for(final credit in group.where(_isReceivableItem)){
      credit['caseTitle']=title.text.trim();credit['bankTitle']=title.text.trim();
      credit['bank']=bank;credit['category']=category;
     }
     if(isInstallment&&n>ordered.length){
      for(var i=ordered.length;i<n;i++){
       final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
       final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
       items.add({'id':DateTime.now().microsecondsSinceEpoch.toString()+'_'+i.toString(),'caseId':caseId,'caseTitle':title.text.trim(),'bankTitle':title.text.trim(),'title':title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString(),'type':'قسط','amount':a,'paid':0,'due':nextDue.toIso8601String(),'category':category,'bank':bank});
      }
     }else if(isInstallment&&n<ordered.length){
      final removed=ordered.skip(n).map((item)=>item['id'].toString()).toSet();
      deletedItemIds.addAll(removed);items.removeWhere((item)=>removed.contains(item['id'].toString()));
     }
     await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
    }catch(error){if(dc.mounted)refresh(()=>busy=false);if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('ویرایش پرونده انجام نشد: '+error.toString())));}
   },child:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('اعمال تغییرات روی پرونده'))]
  ))));
  title.dispose();amount.dispose();count.dispose();
 }
 String _paymentCloudId(Map<String,dynamic> payment) {
  final existing=(payment['cloud_id']??'').toString();
  if(existing.isNotEmpty)return existing;
  final itemId=payment['id'].toString();
  final date=DateTime.parse(payment['date'].toString()).toUtc().toIso8601String();
  final amount=(payment['amount'] as num).round();
  return '${itemId}_${date}_${amount}';
 }
 Future<void> _normalizeLegacyPaymentReversals(SharedPreferences prefs) async {
  var changed = false;
  final legacyReversals = history.where((entry) =>
   (entry['cloud_id'] ?? '').toString().startsWith('reversal_') ||
   entry['reversal_of'] != null ||
   ((entry['amount'] as num?)?.round() ?? 0) < 0
  ).toList();
  for (final reversal in legacyReversals) {
   final reversalId = (reversal['reversal_of'] ??
    ((reversal['cloud_id'] ?? '').toString().startsWith('reversal_')
      ? (reversal['cloud_id'] as String).substring('reversal_'.length)
      : '')).toString();
   Map<String, dynamic>? original;
   for (final entry in history) {
    if (entry != reversal && _paymentCloudId(entry) == reversalId &&
      ((entry['amount'] as num?)?.round() ?? 0) > 0) { original = entry; break; }
   }
   if (original != null) {
    original['cloud_id'] = reversalId;
    original['reversed_at'] ??= reversal['date']?.toString() ?? DateTime.now().toIso8601String();
    changed = true;
    history.remove(reversal);
   }
  }
  if (changed) {
   await prefs.setString('sf_history', jsonEncode(history));
   _cloudChangesPending = true;
   _localChangeRevision++;
   await prefs.setInt('sf_local_change_revision', _localChangeRevision);
   await prefs.setBool('sf_cloud_changes_pending', true);
  }
 }
 Future<void> _reversePaymentForItem(Map<String,dynamic> item) async {
  final itemId=item['id'].toString();
  final eligible=history.where((entry)=>
   entry['id']?.toString()==itemId &&
   (entry['amount'] as num).round()>0 &&
   entry['reversed_at']==null
  ).toList()..sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  if(eligible.isEmpty){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تراکنش پرداختِ قابل لغو برای این قسط پیدا نشد.')));
   return;
  }
  final selected=await showModalBottomSheet<Map<String,dynamic>>(
   context:context,
   backgroundColor:panel,
   isScrollControlled:true,
   builder:(sheetContext)=>CometGlowFrame(child:SafeArea(child:Padding(
    padding:const EdgeInsets.fromLTRB(12,12,12,18),
    child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
     const Text('انتخاب تراکنش برای لغو',style:TextStyle(color:gold,fontSize:16,fontWeight:FontWeight.bold)),
     const SizedBox(height:6),
     Text(item['title'].toString(),style:const TextStyle(color:muted,fontSize:11)),
     const SizedBox(height:8),
     Flexible(child:ListView.separated(
      shrinkWrap:true,
      itemCount:eligible.length,
      separatorBuilder:(_,__)=>const Divider(height:1,color:Colors.white12),
      itemBuilder:(context,index){
       final payment=eligible[index];
       final amount=(payment['amount'] as num).round();
       final date=DateTime.parse(payment['date'].toString());
       return ListTile(
        leading:const Icon(Icons.receipt_long,color:gold),
        title:Text(cash(amount),style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
        subtitle:Text(jdate(date)+' • '+(payment['title']??'پرداخت').toString(),style:const TextStyle(color:muted,fontSize:11)),
        trailing:const Icon(Icons.chevron_left,color:muted),
        onTap:()=>Navigator.pop(sheetContext,Map<String,dynamic>.from(payment)),
       );
      },
     )),
     TextButton(onPressed:()=>Navigator.pop(sheetContext),child:const Text('انصراف')),
    ]),
   ))),
  );
  if(selected==null||!mounted)return;
  final amount=(selected['amount'] as num).round();
  final originalId=_paymentCloudId(selected);
  final alreadyReversed=history.any((entry)=>_paymentCloudId(entry)==originalId && entry['reversed_at']!=null);
  if(alreadyReversed)return;
  final confirmed=await showDialog<bool>(
   context:context,
   builder:(dialogContext)=>CometGlowFrame(child:AlertDialog(
    backgroundColor:panel,
    title:const Text('تأیید لغو تراکنش'),
    content:Text('فقط پرداخت ${cash(amount)} در تاریخ ${jdate(DateTime.parse(selected['date'].toString()))} لغو شود؟\nسایر پرداخت‌های این قسط تغییر نمی‌کنند.'),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('بازگشت')),
     FilledButton(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg),onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('لغو همین تراکنش')),
    ],
   )),
  );
  if(confirmed!=true||!mounted)return;
  Map<String,dynamic>? current;
  for(final entry in items){
   if(entry['id'].toString()==itemId){current=entry;break;}
  }
  if(current==null)return;
  Map<String,dynamic>? originalPayment;
  for(final entry in history){
   if(_paymentCloudId(entry)==originalId && entry['reversed_at']==null){originalPayment=entry;break;}
  }
  if(originalPayment==null)return;
  final currentApplied=(originalPayment['current_applied_amount'] as num?)?.round() ?? amount;
  final currentPaid=(current['paid'] as num).round();
  if(currentPaid<currentApplied){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('مانده قسط جاری با این تراکنش هم‌خوانی ندارد؛ لغو انجام نشد.')));return;}
  final allocationRows=(originalPayment['allocations'] as List?)?.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList() ?? <Map<String,dynamic>>[];
  for(final allocation in allocationRows){Map<String,dynamic>? target;for(final entry in items){if(entry['id'].toString()==allocation['item_id']?.toString()){target=entry;break;}}final allocated=(allocation['amount'] as num?)?.round()??0;if(target==null||(target['paid'] as num).round()<allocated){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('یکی از اقساط مقصد تغییر کرده است؛ لغو برای جلوگیری از محاسبه اشتباه انجام نشد.')));return;}}
  current['paid']=currentPaid-currentApplied;
  for(final allocation in allocationRows){for(final target in items){if(target['id'].toString()==allocation['item_id'].toString()){target['paid']=(target['paid'] as num).round()-(allocation['amount'] as num).round();break;}}}
  originalPayment['cloud_id']=originalId;
  originalPayment['reversed_at']=DateTime.now().toIso8601String();
  await save();
  if(mounted){
   setState((){});
   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('فقط همان تراکنش لغو شد و سابقه آن حفظ شد.')));
  }
 }
   String _paymentHistoryDescription(Map<String,dynamic> payment) {
   final date=DateTime.parse(payment['date'].toString());
   final current=(payment['current_applied_amount'] as num?)?.round() ?? (payment['amount'] as num).round();
   final allocations=(payment['allocations'] as List?)?.whereType<Map>().toList() ?? const [];
   final allocated=allocations.fold<int>(0,(sum,row)=>sum+((row['amount'] as num?)?.round()??0));
   final unallocated=(payment['unallocated_amount'] as num?)?.round()??0;
   final time=' ${fa(date.hour.toString().padLeft(2,'0'))}:${fa(date.minute.toString().padLeft(2,'0'))}:${fa(date.second.toString().padLeft(2,'0'))}';
   final labels=<String>['${jdate(date)} • ساعت$time'];
   if(payment['reversed_at']!=null)labels.add('لغوشده');
   if(allocations.isNotEmpty){
    labels.add('سهم قسط جاری: ${cash(current)} • کسر از اقساط بعدی: ${cash(allocated)}');
    for(final row in allocations){final title=(row['title']??'قسط بعدی').toString();final amount=(row['amount'] as num?)?.round()??0;final before=(row['remaining_before'] as num?)?.round();final total=(row['installment_amount'] as num?)?.round();final paidAfter=(row['paid_after'] as num?)?.round();final after=total==null||paidAfter==null?null:(total-paidAfter).clamp(0,1<<60).toInt();labels.add('$title: ${cash(amount)} کسر شد؛ مانده قبل: ${before==null?'—':cash(before)}؛ مانده بعد: ${after==null?'—':cash(after)}');}
   }
   if(unallocated>0)labels.add('اعتبار تخصیص‌نیافته: ${cash(unallocated)}');
   final reason=(payment['reason']?.toString()??'').trim();
   if(reason.isNotEmpty)labels.add('بابت: $reason');
   return labels.join(' | ');
  }
  Future<void> payFor(Map<String,dynamic> x) async {
   final ctrl=TextEditingController();
   final currentLeft=((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt();
   final isInstallment=x['type']=='قسط';
   await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(
    backgroundColor:panel,title:const Text('ثبت پرداخت'),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
     Text(x['title'] as String),
     Text('مانده قسط جاری: ${cash(currentLeft)}',style:const TextStyle(color:gold)),
     TextField(controller:ctrl,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:InputDecoration(labelText:'مبلغ پرداختی',helperText:isInstallment?'مبلغ اضافه به‌ترتیب سررسید از اقساط بعدی کسر می‌شود.':'مبلغ پرداخت نباید از مانده بیشتر باشد.'),onChanged:(_)=>refresh((){})),
     TextButton(onPressed:(){ctrl.text=currentLeft.toString();refresh((){});},child:const Text('پرداخت کامل')),
     if(isInstallment&&(parseFaInt(ctrl.text)??0)>currentLeft)
      Builder(builder:(context){
       final extra=(parseFaInt(ctrl.text)??0)-currentLeft;
       final future=_caseItems((x['caseId']??'').toString()).where((item)=>item['id'].toString()!=x['id'].toString()&&item['type']=='قسط'&&DateTime.parse(item['due'].toString()).isAfter(DateTime.parse(x['due'].toString()))).toList();
       var remaining=extra;final previews=<String>[];
       for(final item in future){final due=((item['amount'] as num).round()-(item['paid'] as num).round()).clamp(0,1<<60).toInt();if(due<=0)continue;final take=remaining<due?remaining:due;if(take>0){previews.add('${item['title']}: ${cash(take)}');remaining-=take;}if(remaining<=0)break;}
       return Container(width:double.infinity,padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:gold.withOpacity(.08),borderRadius:BorderRadius.circular(12),border:Border.all(color:gold.withOpacity(.25))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('پیش‌نمایش تخصیص مبلغ اضافه: ${cash(extra)}',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:11)),
        ...previews.map((v)=>Padding(padding:const EdgeInsets.only(top:4),child:Text('• $v',style:const TextStyle(fontSize:10)))),
        if(remaining>0)Text('اعتبار تخصیص‌نیافته: ${cash(remaining)}',style:const TextStyle(color:Colors.orangeAccent,fontSize:10)),
       ]));
      }),
    ]),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),
     FilledButton(onPressed:()async{
      final amount=parseFaInt(ctrl.text);
      if(amount==null||amount<=0||(!isInstallment&&amount>currentLeft))return;
      final now=DateTime.now();
      final currentApplied=amount<currentLeft?amount:currentLeft;
      final extra=amount-currentApplied;
      final futureItems=isInstallment?_caseItems((x['caseId']??'').toString()).where((item)=>item['id'].toString()!=x['id'].toString()&&item['type']=='قسط'&&DateTime.parse(item['due'].toString()).isAfter(DateTime.parse(x['due'].toString()))).toList():<Map<String,dynamic>>[];
      final targets=futureItems.map((item)=>PaymentAllocationTarget(id:item['id'].toString(),title:item['title'].toString(),due:DateTime.parse(item['due'].toString()),amount:(item['amount'] as num).round(),paid:(item['paid'] as num).round())).toList();
      final result=allocateExcessPayment(extra,targets);
      final allocations=<Map<String,dynamic>>[];
      for(final allocation in result.allocations){final target=items.firstWhere((item)=>item['id'].toString()==allocation.itemId);target['paid']=allocation.paidAfter;allocations.add(allocation.toJson());}
      x['paid']=(x['paid'] as num).round()+currentApplied;
      history.insert(0,{'title':x['title'],'amount':amount,'current_applied_amount':currentApplied,'allocations':allocations,'unallocated_amount':result.unallocatedAmount,'date':now.toIso8601String(),'id':x['id']});
      await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
      if(mounted&&extra>0){final allocated=extra-result.unallocatedAmount;ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('پرداخت ثبت شد؛ ${cash(currentApplied)} برای قسط جاری و ${cash(allocated)} برای اقساط بعدی تخصیص یافت.${result.unallocatedAmount>0?' اعتبار باقی‌مانده: ${cash(result.unallocatedAmount)}':''}')));}
     },child:const Text('ثبت پرداخت')),
    ],
   ))));
   ctrl.dispose();
  }

 DateTime _debtWindowActivity(Map<String,dynamic> item) {
   final id=item['id']?.toString()??'';
   DateTime? latest;
   for(final event in history.where((entry)=>entry['id']?.toString()==id)){
    final date=DateTime.tryParse(event['date']?.toString()??'');
    if(date!=null&&(latest==null||date.isAfter(latest)))latest=date;
   }
   return latest??DateTime.tryParse((item['createdAt']??item['due']??'').toString())??DateTime.fromMillisecondsSinceEpoch(0);
  }

  List<Map<String,dynamic>> _debtWindowTransactions(Map<String,dynamic> item) {
   final id=item['id']?.toString()??'';
   final rows=history.where((event){
    final type=event['event_type']?.toString()??'';
    return event['id']?.toString()==id&&((event['amount'] as num?)?.round()??0)>0&&
     (type.isEmpty||type=='payment'||type=='collection'||type=='overpayment'||type=='reversal'||type=='adjustment');
   }).toList();
   rows.sort((a,b)=>(DateTime.tryParse(b['date']?.toString()??'')??DateTime(0)).compareTo(DateTime.tryParse(a['date']?.toString()??'')??DateTime(0)));
   return rows;
  }

  Future<void> _addDebtWindow(Map<String,dynamic> parent,{required bool receivable}) async {
   final title=TextEditingController(text:receivable?'طلب جدید':'بدهی جدید');
   final amount=TextEditingController();
   var submitting=false;
   await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(
    backgroundColor:panel,
    title:Text(receivable?'ثبت پنجره طلب جدید':'ثبت پنجره بدهی جدید'),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
     Text('پرونده مادر: ${_caseTitle(parent)}',style:const TextStyle(color:muted,fontSize:11)),
     const SizedBox(height:12),
     TextField(controller:title,decoration:InputDecoration(labelText:receivable?'عنوان طلب':'عنوان بدهی')),
     const SizedBox(height:10),
     TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ (تومان)')),
    ]),
    actions:[
     TextButton(onPressed:submitting?null:()=>Navigator.pop(dc),child:const Text('انصراف')),
     FilledButton(onPressed:submitting?null:()async{
      final value=parseFaInt(amount.text);
      if(title.text.trim().isEmpty||value==null||value<=0){
       ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('عنوان و مبلغ معتبر وارد کنید.')));
       return;
      }
      refresh(()=>submitting=true);
      try{
       final now=DateTime.now();
       final caseId=parent['caseId']?.toString()??'';
       if(caseId.isEmpty)throw StateError('شناسه پرونده مادر موجود نیست.');
       final id='${receivable?'receivable':'payable'}_${now.microsecondsSinceEpoch}';
       items.add({
        'id':id,'caseId':caseId,'caseTitle':_caseTitle(parent),'bankTitle':_caseTitle(parent),
        'title':title.text.trim(),'type':receivable?'طلب':'بدهی','kind':receivable?'طلب':'بدهی',
        'direction':receivable?'receivable':'payable','amount':value,'paid':0,
        'due':now.toIso8601String(),'createdAt':now.toIso8601String(),'updatedAt':now.toIso8601String(),
        'bank':parent['bank']??'بدون بانک','category':parent['category']??'شخصی',
       });
       await save();
       if(mounted)setState(()=>selectedDebtBank=caseId);
       if(dc.mounted)Navigator.pop(dc);
       if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('پنجره ${receivable?'طلب':'بدهی'} جدید به پرونده اضافه شد.')));
      }catch(error){
       if(dc.mounted)refresh(()=>submitting=false);
       if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('ثبت پنجره انجام نشد: $error')));
      }
     },child:submitting?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('ثبت پنجره')),
    ],
   ))));
   title.dispose();amount.dispose();
  }

    Future<void> _showNewDebtWindowMenu(Map<String,dynamic> parent) async {
   final choice=await showModalBottomSheet<bool>(context:context,backgroundColor:panel,builder:(c)=>CometGlowFrame(child:SafeArea(child:Wrap(children:[
    ListTile(leading:const Icon(Icons.north_east,color:Colors.redAccent),title:const Text('ثبت بدهی جدید'),onTap:()=>Navigator.pop(c,false)),
    ListTile(leading:const Icon(Icons.south_west,color:Colors.lightGreenAccent),title:const Text('ثبت طلب جدید'),onTap:()=>Navigator.pop(c,true)),
   ]))));
   if(choice!=null)await _addDebtWindow(parent,receivable:choice);
  }
  Future<void> _payDebtFromParent(Map<String,dynamic> parent,{required bool receivable}) async {
   final caseId=parent['caseId']?.toString()??'';
   final candidates=_caseItems(caseId).where((item)=>_isReceivableItem(item)==receivable&&(item['amount'] as num)>(item['paid'] as num)).toList();
   if(candidates.isEmpty){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(receivable?'طلب بازی برای دریافت وجود ندارد.':'بدهی بازی برای پرداخت وجود ندارد.')));return;}
   Map<String,dynamic>? target=candidates.first;
   if(candidates.length>1){
    target=await showModalBottomSheet<Map<String,dynamic>>(context:context,backgroundColor:panel,isScrollControlled:true,builder:(c)=>CometGlowFrame(child:SafeArea(child:ListView(padding:const EdgeInsets.all(14),shrinkWrap:true,children:[
     Text(receivable?'انتخاب طلب برای دریافت':'انتخاب بدهی برای پرداخت',style:const TextStyle(color:gold,fontWeight:FontWeight.w900,fontSize:15)),
     const SizedBox(height:8),
     ...candidates.map((item){final left=((item['amount'] as num)-(item['paid'] as num)).round();return ListTile(leading:Icon(receivable?Icons.south_west:Icons.north_east,color:receivable?Colors.lightGreenAccent:Colors.redAccent),title:Text(item['title'].toString()),subtitle:Text('مانده: ${cash(left)}'),onTap:()=>Navigator.pop(c,Map<String,dynamic>.from(item)));}),
    ]))));
   }
   if(target!=null&&mounted)await payForDebt(target);
  }

Future<void> payForDebt(Map<String,dynamic> x) async {
  final isReceivable=_isReceivableItem(x);
  final ctrl=TextEditingController();
  final reasonCtrl=TextEditingController();
  final currentLeft=((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt();
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,
   title:Text(isReceivable?'ثبت دریافت طلب':'ثبت پرداخت بدهی'),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text(x['title'] as String),
    Text((isReceivable?'مانده طلب: ':'مانده بدهی: ')+cash(currentLeft),style:const TextStyle(color:gold)),
    TextField(
     controller:ctrl,
     keyboardType:TextInputType.number,
     inputFormatters:[ThousandsSeparatorInputFormatter()],
     decoration:InputDecoration(
      labelText:isReceivable?'مبلغ دریافتی':'مبلغ پرداختی',
      helperText:isReceivable?'دریافت بدون سقف است؛ ابتدا طلب را تسویه می‌کند و مازاد به بدهی تبدیل می‌شود.':'پرداخت بدون سقف است؛ ابتدا بدهی را تسویه می‌کند و مازاد به طلب تبدیل می‌شود.',
     ),
     onChanged:(_)=>refresh((){}),
    ),
    const SizedBox(height:8),
    TextField(controller:reasonCtrl,maxLines:2,decoration:const InputDecoration(labelText:'بابت (اختیاری)',hintText:'شرح دلیل پرداخت یا دریافت')),
    TextButton(onPressed:(){ctrl.text=currentLeft.toString();refresh((){});},child:Text(isReceivable?'دریافت کامل طلب':'پرداخت کامل بدهی')),
    if((parseFaInt(ctrl.text)??0)>currentLeft)
     Container(
      width:double.infinity,
      padding:const EdgeInsets.all(10),
      decoration:BoxDecoration(color:(isReceivable?Colors.redAccent:Colors.lightGreenAccent).withOpacity(.08),borderRadius:BorderRadius.circular(12),border:Border.all(color:(isReceivable?Colors.redAccent:Colors.lightGreenAccent).withOpacity(.25))),
      child:Text(isReceivable
       ?'مازاد دریافت: ${cash((parseFaInt(ctrl.text)??0)-currentLeft)}؛ این مبلغ به‌صورت بدهی جدید ثبت می‌شود.'
       :'مازاد پرداخت: ${cash((parseFaInt(ctrl.text)??0)-currentLeft)}؛ این مبلغ به‌صورت طلب مستقل ثبت می‌شود و به اقساط منتقل نخواهد شد.',
       style:TextStyle(color:isReceivable?Colors.redAccent:Colors.lightGreenAccent,fontSize:11,height:1.6)),
     ),
   ]),
   actions:[
    TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),
    FilledButton(onPressed:()async{
     final amount=parseFaInt(ctrl.text);
     if(amount==null||amount<=0)return;
     final now=DateTime.now();
     late final int settledAmount;
     late final int excessAmount;
     if(isReceivable){
      final allocation=allocateReceivableCollection(remainingReceivable:currentLeft,receivedAmount:amount);
      settledAmount=allocation.receivableSettledAmount;
      excessAmount=allocation.payableAmount;
     }else{
      final allocation=allocateDebtPayment(remainingDebt:currentLeft,paymentAmount:amount);
      settledAmount=allocation.debtSettledAmount;
      excessAmount=allocation.receivableAmount;
     }
     x['paid']=(x['paid'] as num).round()+settledAmount;
     final paymentCloudId='${x['id']}_${now.toUtc().toIso8601String()}_${amount}';
     final extraIsReceivable=!isReceivable;
     final extraId=excessAmount>0
      ?'${extraIsReceivable?'receivable':'payable'}_${x['id']}_${now.microsecondsSinceEpoch}'
      :null;
     final recordedTime='${fa(now.hour.toString().padLeft(2,'0'))}:${fa(now.minute.toString().padLeft(2,'0'))}:${fa(now.second.toString().padLeft(2,'0'))}';
     history.insert(0,{
      'title':isReceivable?'دریافت طلب':'پرداخت بدهی',
      'reason':reasonCtrl.text.trim(),
      'amount':amount,
      'current_applied_amount':settledAmount,
      'date':now.toIso8601String(),
      'time':recordedTime,
      'time_zone':now.timeZoneName,
      'utc_offset_minutes':now.timeZoneOffset.inMinutes,
      'recorded_at_utc':now.toUtc().toIso8601String(),
      'id':x['id'],
      'direction':isReceivable?'receivable':'payable',
      'event_type':isReceivable?'collection':excessAmount>0?'overpayment':'payment',
      'cloud_id':paymentCloudId,
      if(extraId!=null)'created_entry_id':extraId,
     });
     if(excessAmount>0&&extraId!=null){
            items.add({
       'id':extraId,
       'createdFromTransactionId':paymentCloudId,
       'createdFromEntryId':x['id'],
       'caseId':x['caseId']??x['id'],
       'caseTitle':_caseTitle(x),
       'bankTitle':_caseTitle(x),
       'title':extraIsReceivable?'طلب ناشی از مازاد پرداخت':'بدهی ناشی از مازاد دریافت طلب',
       'type':extraIsReceivable?'طلب':'بدهی',
       'kind':extraIsReceivable?'طلب':'بدهی',
       'direction':extraIsReceivable?'receivable':'payable',
       'amount':excessAmount,
       'paid':0,
       'due':now.toIso8601String(),
       'createdAt':now.toIso8601String(),
       'category':x['category']??'شخصی',
       'bank':x['bank']??'بدون بانک',
      });
      history.insert(0,{
       'id':extraId,
       'source_transaction_id':paymentCloudId,
       'source_entry_id':x['id'],
       'title':'ثبت ${extraIsReceivable?'طلب':'بدهی'} ناشی از مازاد ${extraIsReceivable?'پرداخت':'دریافت طلب'}',
       'amount':excessAmount,
       'date':now.toIso8601String(),
       'time':recordedTime,
       'time_zone':now.timeZoneName,
       'utc_offset_minutes':now.timeZoneOffset.inMinutes,
       'recorded_at_utc':now.toUtc().toIso8601String(),
       'direction':extraIsReceivable?'receivable':'payable',
       'event_type':extraIsReceivable?'receivableCreated':'debtCreated',
       'cloud_id':'${extraId}_created',
      });
     }
     await save();
     if(mounted)setState((){});
     if(dc.mounted)Navigator.pop(dc);
     if(mounted){
      final message=isReceivable
       ?(excessAmount>0?'طلب تسویه شد؛ ${cash(excessAmount)} به‌عنوان بدهی جدید ثبت شد.':'دریافت طلب ثبت شد.')
       :(excessAmount>0?'بدهی تسویه شد؛ ${cash(excessAmount)} به‌عنوان طلب مستقل ثبت شد.':'پرداخت بدهی ثبت شد.');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
     }
    },child:Text(isReceivable?'ثبت دریافت':'ثبت پرداخت')),
   ],
  ))));
  ctrl.dispose();
  reasonCtrl.dispose();
 }

Future<void> pay()async{final installmentOpen=open.where((item)=>item['type']=='قسط').toList();if(installmentOpen.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ابتدا یک قسط باز ثبت کنید.')));return;}String id=installmentOpen.first['id'] as String;await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>CometGlowFrame(child:AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت قسط'),content:DropdownButtonFormField<String>(isExpanded:true,value:id,items:installmentOpen.map((x)=>DropdownMenuItem(value:x['id'] as String,child:Text(x['title'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>refresh(()=>id=v??id)),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:(){final x=items.firstWhere((e)=>e['id']==id);Navigator.pop(dc);payFor(x);},child:const Text('ادامه'))]))));}
 Future<void> _openMakerWhatsApp() async {
  final uri=Uri.https('wa.me','/989398050961',{'text':'سلام، درباره برنامه Sadi Finance پیام می‌دهم.'});
  final opened=await launchUrl(uri,mode:LaunchMode.externalApplication);
  if(!opened&&mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('باز کردن واتساپ ممکن نشد.')));
 }
 Future<void> _openMakerEitaa() async {
  final uri=Uri.https('eitaa.com','/Sadi0631');
  final opened=await launchUrl(uri,mode:LaunchMode.externalApplication);
  if(!opened&&mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('باز کردن ایتا ممکن نشد.')));
 }
 Future<void> showAboutMaker() async {
  await showModalBottomSheet<void>(
   context:context,backgroundColor:Colors.transparent,isScrollControlled:true,
   builder:(sheetContext)=>CometGlowFrame(child:SafeArea(child:Container(
    padding:const EdgeInsets.fromLTRB(22,12,22,26),
    decoration:BoxDecoration(color:panel,borderRadius:const BorderRadius.vertical(top:Radius.circular(28)),border:Border.all(color:gold.withOpacity(.28)),
     boxShadow:[BoxShadow(color:Colors.black.withOpacity(.35),blurRadius:28,offset:const Offset(0,-8))]),
    child:Column(mainAxisSize:MainAxisSize.min,children:[
     Container(width:42,height:4,decoration:BoxDecoration(color:Colors.white24,borderRadius:BorderRadius.circular(8))),
     const SizedBox(height:22),
     Container(width:78,height:78,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(colors:[Color(0xFF66502A),Color(0xFF211B11)]),border:Border.all(color:gold,width:1.4),boxShadow:[BoxShadow(color:gold.withOpacity(.18),blurRadius:20)]),
      child:const Center(child:Icon(Icons.account_balance_wallet_rounded,color:gold,size:38))),
     const SizedBox(height:14),
     const Text('SADI FINANCE',style:TextStyle(color:gold,fontSize:19,fontWeight:FontWeight.w900,letterSpacing:2)),
     const SizedBox(height:8),
     const Text('درباره سازنده',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
     const SizedBox(height:9),
     const Text('طراحی و توسعه اختصاصی برنامه مدیریت مالی Sadi Finance',textAlign:TextAlign.center,style:TextStyle(color:muted,fontSize:12,height:1.8)),
     const SizedBox(height:22),
     Row(children:[
      Expanded(child:FilledButton.icon(
       style:FilledButton.styleFrom(backgroundColor:const Color(0xFF1F9D61),foregroundColor:Colors.white,padding:const EdgeInsets.symmetric(vertical:13)),
       onPressed:()=>_openMakerWhatsApp(),icon:const Icon(Icons.chat_bubble_outline),label:const Text('واتساپ'))),
      const SizedBox(width:10),
      Expanded(child:OutlinedButton.icon(
       style:OutlinedButton.styleFrom(foregroundColor:gold,side:BorderSide(color:gold.withOpacity(.55)),padding:const EdgeInsets.symmetric(vertical:13)),
       onPressed:()=>_openMakerEitaa(),icon:const Icon(Icons.send_rounded),label:const Text('ایتا'))),
     ]),
     const SizedBox(height:14),
     Text('نسخه ${fa(appReleaseVersion)}',style:const TextStyle(color:muted,fontSize:10)),
    ]),
   ))),
  );
 }
  List<ThirdOverdueRisk> get thirdOverdueRisks { _ensureCaseIds(); return calculateThirdOverdueRisks(items:items,today:DateTime.now()); }
 Future<void> _showThirdOverdueRiskIfNeeded() async {
  if(_riskDialogShown||!mounted)return;
  final risks=thirdOverdueRisks;
  if(risks.isEmpty)return;
  _riskDialogShown=true;
  await _showThirdOverdueRiskDialog(risks);
 }
 Future<void> _showThirdOverdueRiskDialog([List<ThirdOverdueRisk>? supplied]) async {
  final risks=supplied??thirdOverdueRisks;
  if(risks.isEmpty||!mounted)return;
  await showDialog<void>(context:context,barrierDismissible:false,builder:(dialogContext)=>CometGlowFrame(color:Colors.redAccent,radius:0,child:Dialog.fullscreen(child:Scaffold(backgroundColor:bg,
   appBar:AppBar(automaticallyImplyLeading:false,backgroundColor:panel,title:const Text('هشدار مهم بانکی',style:TextStyle(color:Colors.redAccent,fontWeight:FontWeight.bold)),actions:[IconButton(onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close))]),
   body:ListView(padding:const EdgeInsets.all(18),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Colors.redAccent.withOpacity(.10),borderRadius:BorderRadius.circular(16),border:Border.all(color:Colors.redAccent.withOpacity(.55))),child:const Text('بانک ممکن است با رسیدن تعداد اقساط معوق هر پرونده به سه مورد، حساب را مسدود کند. برای جلوگیری از رسیدن به این وضعیت، پرونده‌های زیر را بررسی کن.',style:TextStyle(height:1.8,fontWeight:FontWeight.w600))),
    const SizedBox(height:16),
    ...risks.map((risk)=>CometGlowFrame(child:Card(color:panel,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15),side:BorderSide(color:Colors.redAccent.withOpacity(.55))),child:ListTile(contentPadding:const EdgeInsets.all(12),leading:const Icon(Icons.warning_amber_rounded,color:Colors.redAccent,size:32),title:Text(risk.caseTitle,style:const TextStyle(fontWeight:FontWeight.bold)),
     subtitle:Text(risk.alreadyAtThreshold?'${risk.bank} • ${fa(risk.overdueCount.toString())} قسط معوق؛ حد خطر رد شده است':'${risk.bank} • دو قسط معوق؛ سررسید سوم ${risk.daysUntilThirdDue==0?'امروز':'تا '+fa(risk.daysUntilThirdDue.toString())+' روز دیگر'}'),
     trailing:const Icon(Icons.chevron_left,color:gold),onTap:(){Navigator.pop(dialogContext);WidgetsBinding.instance.addPostFrameCallback((_){final found=items.where((item)=>item['caseId']?.toString()==risk.caseId);if(mounted&&found.isNotEmpty)showCaseDetails(found.first);});})))),
   ]),
   bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg,padding:const EdgeInsets.symmetric(vertical:15)),onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.check_circle_outline),label:const Text('متوجه شدم؛ بررسی می‌کنم')))),
  ))));
 }
 Widget _thirdOverdueRiskBanner(){
  final risks=thirdOverdueRisks;
  if(risks.isEmpty)return const SizedBox.shrink();
  final first=risks.first;
  final message=first.alreadyAtThreshold?'هشدار فوری: ${first.caseTitle} • ${first.bank} • سه قسط یا بیشتر معوق':'هشدار بانکی: ${first.caseTitle} • ${first.bank} • سررسید سوم تا ${fa(first.daysUntilThirdDue.toString())} روز دیگر';
  return Positioned(top:3,left:8,right:8,height:34,child:Container(decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF7B3030),Color(0xFF351313),Color(0xFF1E0B0B)]),borderRadius:BorderRadius.circular(10),border:Border.all(color:Colors.redAccent.withOpacity(.65),width:1),boxShadow:[BoxShadow(color:Colors.redAccent.withOpacity(.20),blurRadius:9,offset:const Offset(0,3)),const BoxShadow(color:Colors.black54,blurRadius:3,offset:Offset(0,2))]),child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(10),child:InkWell(borderRadius:BorderRadius.circular(10),onTap:()=>_showThirdOverdueRiskDialog(risks),
   child:Row(children:[const Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Icon(Icons.warning_amber_rounded,color:Colors.orangeAccent,size:18)),
    Expanded(child:ClipRect(child:SlideTransition(position:Tween<Offset>(begin:const Offset(1,0),end:const Offset(-1,0)).animate(CurvedAnimation(parent:widget.cometAnimation,curve:Curves.linear)),child:Text(message,maxLines:1,softWrap:false,overflow:TextOverflow.visible,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12))))),
    const Padding(padding:EdgeInsets.symmetric(horizontal:7),child:Icon(Icons.touch_app_rounded,color:Colors.white70,size:16))])))));
 }
@override Widget build(BuildContext c){if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator(color:gold)));final pages=[dashboard(),listing('قسط'),listing('بدهی'),report(),SadiAiScreen(items:items,history:activePaymentHistory)];_sadiFinanceTabLabel.value=['خانه','اقساط','بدهی‌ها','گزارش','Sadi AI'][tab];if(_sadiFinanceEnvironment.value.startsWith('صفحه داخلی')||_sadiFinanceEnvironment.value=='خانه')_sadiFinanceEnvironment.value=_sadiFinanceTabLabel.value;final hasRisk=thirdOverdueRisks.isNotEmpty;return Listener(onPointerDown:(_)=>_restartAutoSyncTimer(),child:Scaffold(body:SafeArea(child:LayoutBuilder(builder:(context,constraints)=>Stack(fit:StackFit.expand,clipBehavior:Clip.none,children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?42:0),child:pages[tab])),_musicFloatingControl(constraints.biggest),_thirdOverdueRiskBanner()]))),floatingActionButton:tab==1||tab==2?FloatingActionButton(backgroundColor:gold,foregroundColor:bg,onPressed:()=>add(tab==1?'قسط':'بدهی'),child:const Icon(Icons.add)):null,bottomNavigationBar:NavigationBar(backgroundColor:panel,indicatorColor:gold.withOpacity(.16),selectedIndex:tab,onDestinationSelected:(v){setState((){tab=v;_sadiFinanceTabLabel.value=['خانه','اقساط','بدهی‌ها','گزارش','Sadi AI'][v];if(_sadiFinanceEnvironment.value.startsWith('صفحه داخلی'))_sadiFinanceEnvironment.value=_sadiFinanceTabLabel.value;});},destinations:const [NavigationDestination(icon:Icon(Icons.grid_view),label:'خانه'),NavigationDestination(icon:Icon(Icons.event_note),label:'اقساط'),NavigationDestination(icon:Icon(Icons.wallet),label:'بدهی‌ها'),NavigationDestination(icon:Icon(Icons.bar_chart),label:'گزارش'),NavigationDestination(icon:Icon(Icons.auto_awesome),label:'Sadi AI')])));}

 Widget dashboard(){
 final now=DateTime.now();
 final upcomingDue=FinanceDashboardMetrics.upcomingOpenItems(items:items,today:now,days:3);
 final jm=Jalali.fromDateTime(now),monthStart=Jalali(jm.year,jm.month,1).toDateTime(),nextMonthStart=Jalali(jm.year,jm.month,1).addMonths(1).toDateTime();
 final metrics=FinanceDashboardMetrics.calculate(items:items,paymentHistory:activePaymentHistory,monthStart:monthStart,nextMonthStart:nextMonthStart,today:now);
 final openInstallments=items.where((x)=>x['type']=='قسط'&&(x['amount'] as num)>(x['paid'] as num)).length;
 final openDebts=items.where((x)=>x['type']=='بدهی'&&(x['amount'] as num)>(x['paid'] as num)).length;
 final today=DateTime(now.year,now.month,now.day);
 final overdue=items.where((x){if((x['amount'] as num)<=(x['paid'] as num))return false;final d=DateTime.tryParse(x['due']?.toString()??'');return d!=null&&DateTime(d.year,d.month,d.day).isBefore(today);}).toList()..sort((a,b)=>DateTime.parse(a['due'].toString()).compareTo(DateTime.parse(b['due'].toString())));
 final total=metrics.remainingBalance+metrics.paidTotal,ratio=total<=0?0.0:(metrics.paidTotal/total).clamp(0.0,1.0);
 final monthly=List<int>.generate(6,(i){final m=DateTime(now.year,now.month-(5-i),1),n=DateTime(m.year,m.month+1,1);return activePaymentHistory.where((e){final d=DateTime.tryParse(e['date']?.toString()??'');return d!=null&&!d.isBefore(m)&&d.isBefore(n);}).fold<int>(0,(s,e)=>s+((e['amount'] as num?)?.round()??0));});
 final maxMonthly=monthly.fold<int>(1,(a,b)=>a>b?a:b),greeting=now.hour<11?'صبح بخیر':now.hour<17?'روز بخیر':'عصر بخیر';
 final chartPalette=<Color>[const Color(0xFF29C7AC),const Color(0xFF4F8CFF),const Color(0xFFFF6B6B),const Color(0xFFB36BFF),const Color(0xFFFFB84D),const Color(0xFF4DD0E1),const Color(0xFFF06292),const Color(0xFF9CCC65),const Color(0xFF7E8CE0),const Color(0xFFFF8A65),const Color(0xFF26A69A),const Color(0xFFD4E157),const Color(0xFFBA68C8),const Color(0xFF42A5F5),const Color(0xFFFFCA28),const Color(0xFFEC407A),const Color(0xFF66BB6A),const Color(0xFFAB47BC),const Color(0xFF26C6DA),const Color(0xFFFF7043)];
 final installmentChartValues=<String,int>{},installmentChartLabels=<String,String>{},installmentChartColors=<String,Color>{};
 final chartCases=installmentCases;
 for(var i=0;i<chartCases.length;i++){
  final item=chartCases[i],id=item['caseId'].toString();
  final remaining=_caseItems(id).fold<int>(0,(sum,x)=>sum+(((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt()));
  if(remaining<=0)continue;
  installmentChartValues[id]=remaining;
  installmentChartLabels[id]='${_caseTitle(item)} • ${item['bank']??'بدون بانک'}';
  installmentChartColors[id]=chartPalette[i%chartPalette.length];
 }
 Widget glass(Widget child,{EdgeInsets padding=const EdgeInsets.all(15),double radius=22,Color? tint,VoidCallback? onTap}) {
  final card=ClipRRect(borderRadius:BorderRadius.circular(radius),child:BackdropFilter(filter:ImageFilter.blur(sigmaX:18,sigmaY:18),child:Container(padding:padding,decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[(tint??const Color(0xFF292B31)).withOpacity(.78),const Color(0xD91B1D22),const Color(0xC9101216)]),borderRadius:BorderRadius.circular(radius),border:Border.all(color:Colors.white.withOpacity(.12),width:1),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.36),blurRadius:26,offset:const Offset(0,11)),BoxShadow(color:gold.withOpacity(.085),blurRadius:20,spreadRadius:1)]),child:Stack(children:[Positioned(top:0,left:12,right:12,child:Container(height:1,color:Colors.white.withOpacity(.10))),child]))));
  final framed=CometGlowFrame(animation:widget.cometAnimation,color:tint??gold,radius:radius,child:card);
  if(onTap==null)return framed;
  return Material(color:Colors.transparent,borderRadius:BorderRadius.circular(radius),child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(radius),child:framed));
 }
 Widget heading(String title,String sub,{VoidCallback? onTap})=>Padding(padding:const EdgeInsets.fromLTRB(2,2,2,10),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w900,color:Colors.white)),const SizedBox(height:3),Text(sub,style:const TextStyle(fontSize:9,color:muted))])),if(onTap!=null)TextButton(onPressed:onTap,style:TextButton.styleFrom(foregroundColor:gold),child:const Text('مشاهده همه',style:TextStyle(fontSize:9,fontWeight:FontWeight.w800)))]));
 Widget stat(IconData icon,String label,String value,Color accent,VoidCallback onTap)=>Expanded(
  child:CometGlowFrame(animation:widget.cometAnimation,color:accent,radius:19,child:Material(
   color:Colors.transparent,borderRadius:BorderRadius.circular(19),
   child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(19),
    child:ClipRRect(borderRadius:BorderRadius.circular(19),child:BackdropFilter(
     filter:ImageFilter.blur(sigmaX:13,sigmaY:13),
     child:Container(padding:const EdgeInsets.all(11),decoration:BoxDecoration(
      gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[accent.withOpacity(.17),const Color(0xD91D2026),const Color(0xC9101216)]),
      borderRadius:BorderRadius.circular(19),border:Border.all(color:accent.withOpacity(.32)),
      boxShadow:[BoxShadow(color:accent.withOpacity(.075),blurRadius:17,offset:const Offset(0,7)),BoxShadow(color:Colors.black.withOpacity(.24),blurRadius:15,offset:const Offset(0,7))],
     ),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(width:33,height:33,decoration:BoxDecoration(gradient:LinearGradient(colors:[accent.withOpacity(.25),accent.withOpacity(.07)]),borderRadius:BorderRadius.circular(11),border:Border.all(color:accent.withOpacity(.25))),child:Icon(icon,color:accent,size:18)),
      const SizedBox(height:9),Text(label,style:const TextStyle(color:muted,fontSize:9)),const SizedBox(height:4),
      FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,child:Text(value,style:TextStyle(color:accent,fontSize:13,fontWeight:FontWeight.w900))),
     ])),
    )),
   ),
  )),
 );
 Widget action(IconData icon,String title,String sub,VoidCallback tap)=>Expanded(
  child:CometGlowFrame(animation:widget.cometAnimation,color:gold,radius:19,child:Material(
   color:Colors.transparent,
   child:InkWell(onTap:tap,borderRadius:BorderRadius.circular(19),
    child:ClipRRect(borderRadius:BorderRadius.circular(19),child:BackdropFilter(
     filter:ImageFilter.blur(sigmaX:12,sigmaY:12),
     child:Container(padding:const EdgeInsets.symmetric(vertical:13,horizontal:3),decoration:BoxDecoration(
      gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[gold.withOpacity(.22),const Color(0xD91E2026),const Color(0xC9111317)]),
      borderRadius:BorderRadius.circular(19),border:Border.all(color:gold.withOpacity(.30)),
      boxShadow:[BoxShadow(color:gold.withOpacity(.07),blurRadius:16,offset:const Offset(0,7)),BoxShadow(color:Colors.black.withOpacity(.25),blurRadius:14,offset:const Offset(0,7))],
     ),child:Column(children:[
      Container(width:40,height:40,decoration:BoxDecoration(gradient:LinearGradient(colors:[gold.withOpacity(.28),gold.withOpacity(.07)]),borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withOpacity(.25)),boxShadow:[BoxShadow(color:gold.withOpacity(.08),blurRadius:10)]),child:Icon(icon,color:gold,size:21)),
      const SizedBox(height:8),Text(title,style:const TextStyle(fontSize:10,fontWeight:FontWeight.w900)),const SizedBox(height:3),Text(sub,style:const TextStyle(fontSize:8,color:muted)),
     ])),
    )),
   ),
  )),
 );
 return Directionality(textDirection:TextDirection.rtl,child:ListView(physics:const BouncingScrollPhysics(parent:AlwaysScrollableScrollPhysics()),padding:const EdgeInsets.fromLTRB(16,13,16,34),children:[
 Row(children:[Container(width:46,height:46,decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFE7C77F),Color(0xFF71501F),Color(0xFF282016)]),borderRadius:BorderRadius.circular(16),border:Border.all(color:gold.withOpacity(.7)),boxShadow:[BoxShadow(color:gold.withOpacity(.18),blurRadius:16)]),child:const Icon(Icons.account_balance_wallet_rounded,color:Color(0xFF17130B),size:24)),const SizedBox(width:11),Expanded(child:InkWell(onTap:showAboutMaker,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('SADI FINANCE',style:TextStyle(color:Color(0xFFF0D49A),fontSize:11,fontWeight:FontWeight.w900,letterSpacing:2)),Text(greeting+'، خوش آمدی',style:const TextStyle(fontSize:15,fontWeight:FontWeight.w800))]))),IconButton(onPressed:authBusy?null:()=>signedInUser==null?signInWithGoogle():signOutGoogle(),icon:authBusy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2,color:gold)):Icon(signedInUser==null?Icons.account_circle_outlined:Icons.verified_user_rounded,color:gold)),IconButton(onPressed:backupRestoreMenu,icon:const Icon(Icons.cloud_upload_outlined,color:gold)),IconButton(tooltip:'مرکز اعلان‌ها',onPressed:openNotificationCenter,icon:const Icon(Icons.notifications_none_rounded,color:gold)),IconButton(tooltip:'تنظیمات برنامه',onPressed:openAppSettings,icon:const Icon(Icons.settings_rounded,color:gold)),if(SadiDiagnostics.enabled)IconButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const DiagnosticsPage())),icon:const Icon(Icons.bug_report_outlined,color:gold))]),
 Padding(padding:const EdgeInsets.fromLTRB(2,5,2,14),child:Row(children:[const Icon(Icons.calendar_today_rounded,color:muted,size:12),const SizedBox(width:7),Text(jdate(now),style:const TextStyle(color:muted,fontSize:10)),const Spacer(),InkWell(onTap:openFinancialCalendar,borderRadius:BorderRadius.circular(30),child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:gold.withOpacity(.09),borderRadius:BorderRadius.circular(30),border:Border.all(color:gold.withOpacity(.2))),child:const Row(children:[Icon(Icons.calendar_month_rounded,color:gold,size:12),SizedBox(width:5),Text('تقویم مالی',style:TextStyle(color:gold,fontSize:9,fontWeight:FontWeight.w800))])))])),
 glass(Stack(children:[Positioned(left:-35,top:-55,child:Container(width:175,height:175,decoration:BoxDecoration(shape:BoxShape.circle,gradient:RadialGradient(colors:[gold.withOpacity(.18),gold.withOpacity(0)])))),Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Container(width:8,height:8,decoration:const BoxDecoration(color:Color(0xFF8FD4A6),shape:BoxShape.circle)),const SizedBox(width:7),const Text('تصویر کلی وضعیت مالی',style:TextStyle(color:Colors.white70,fontSize:11,fontWeight:FontWeight.w700)),const Spacer(),const Icon(Icons.insights_rounded,color:gold,size:19)]),const SizedBox(height:15),const Text('مانده کل تعهدات',style:TextStyle(color:Colors.white60,fontSize:11)),const SizedBox(height:5),FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,child:Text(cash(metrics.remainingBalance),style:const TextStyle(color:Color(0xFFF3D99F),fontSize:31,fontWeight:FontWeight.w900))),const SizedBox(height:5),const Text('مبلغی که هنوز باید پرداخت شود',style:TextStyle(color:Colors.white54,fontSize:9)),const SizedBox(height:17),ClipRRect(borderRadius:BorderRadius.circular(20),child:Stack(children:[Container(height:9,color:Colors.white.withOpacity(.1)),FractionallySizedBox(widthFactor:ratio,child:Container(height:9,decoration:const BoxDecoration(gradient:LinearGradient(colors:[Color(0xFFFFE6A8),gold,Color(0xFF8B642D)]))))])),const SizedBox(height:8),Row(children:[Text('تسویه‌شده '+fa((ratio*100).round().toString())+'٪',style:const TextStyle(color:Color(0xFF9ED7B0),fontSize:10,fontWeight:FontWeight.w800)),const Spacer(),Text('از '+cash(total),style:const TextStyle(color:Colors.white54,fontSize:9))]),const SizedBox(height:16),Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('پرداخت‌شده',style:TextStyle(color:Colors.white54,fontSize:9)),const SizedBox(height:4),Text(cash(metrics.paidTotal),style:const TextStyle(color:Color(0xFF9ED7B0),fontSize:13,fontWeight:FontWeight.w900))])),Container(width:1,height:30,color:Colors.white12),const SizedBox(width:13),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('اقساط باز',style:TextStyle(color:Colors.white54,fontSize:9)),const SizedBox(height:4),Text(fa(openInstallments.toString()),style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w900))])),Container(width:1,height:30,color:Colors.white12),const SizedBox(width:13),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('بدهی باز',style:TextStyle(color:Colors.white54,fontSize:9)),const SizedBox(height:4),Text(fa(openDebts.toString()),style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w900))]))])])]),padding:const EdgeInsets.fromLTRB(18,18,18,17),radius:26,tint:const Color(0xFF29251D),onTap:()=>setState(()=>tab=3)),
 const SizedBox(height:12),
  glass(Row(children:[bankLogo('بانک ملت',size:40),const SizedBox(width:11),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('بانک‌ها و کارت‌ها',style:TextStyle(fontSize:12,fontWeight:FontWeight.w900)),SizedBox(height:4),Text('مدیریت حساب‌ها، دارایی و گردش بانکی',style:TextStyle(color:muted,fontSize:9))])),const Icon(Icons.chevron_left_rounded,color:gold)]),onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>const BanksCardsPage())),padding:const EdgeInsets.all(13),radius:18,tint:const Color(0xFF203027)),
 const SizedBox(height:12),
 glass(InkWell(onTap:syncBusy?null:()async{try{await syncCloud(showMessage:true);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('همگام‌سازی ناموفق: '+e.toString()),duration:const Duration(seconds:8)));}},borderRadius:BorderRadius.circular(14),child:Row(children:[Container(width:39,height:39,decoration:BoxDecoration(color:(syncError!=null?Colors.redAccent:gold).withOpacity(.13),borderRadius:BorderRadius.circular(13)),child:Icon(syncBusy?Icons.sync_rounded:syncError!=null?Icons.cloud_off_rounded:Icons.cloud_done_rounded,color:syncError!=null?Colors.redAccent:gold,size:20)),const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(syncBusy?'در حال همگام‌سازی':syncError!=null?'همگام‌سازی نیاز به بررسی دارد':lastSyncAt!=null?'اطلاعات به‌روز است':'همگام‌سازی انجام نشده',style:const TextStyle(fontSize:11,fontWeight:FontWeight.w900)),const SizedBox(height:3),Text(syncError??(lastSyncAt!=null?'آخرین بروزرسانی: '+jdate(lastSyncAt!)+' • '+fa(lastSyncAt!.hour.toString().padLeft(2,'0'))+':'+fa(lastSyncAt!.minute.toString().padLeft(2,'0')):'برای بروزرسانی لمس کن'),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:9))])),if(syncBusy)const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2,color:gold))else const Icon(Icons.chevron_left_rounded,color:gold)])),padding:const EdgeInsets.symmetric(horizontal:13,vertical:12),radius:18),
 const SizedBox(height:19),heading('خلاصه عملکرد','سه شاخص مهم برای تصمیم‌گیری سریع'),
 Row(children:[stat(Icons.calendar_month_rounded,'اقساط این ماه',cash(metrics.currentMonthInstallmentRemaining),gold,()=>setState(()=>tab=1)),const SizedBox(width:9),stat(Icons.warning_amber_rounded,'عقب‌افتاده',fa(overdue.length.toString()),overdue.isEmpty?const Color(0xFF9ED7B0):const Color(0xFFFF8585),()=>overdue.isNotEmpty?showCaseDetails(overdue.first):setState(()=>tab=1)),const SizedBox(width:9),stat(Icons.event_available_rounded,'سه روز آینده',fa(upcomingDue.length.toString()),const Color(0xFF8EC7E8),()=>upcomingDue.isNotEmpty?showCaseDetails(upcomingDue.first):setState(()=>tab=1))]),
 const SizedBox(height:20),heading('ترکیب اقساط فعال','هر رنگ یک پرونده مستقل؛ لمس هر بخش برای جزئیات'),
 glass(DonutBreakdown(values:installmentChartValues,labels:installmentChartLabels,colors:installmentChartColors,onSelect:(caseId)=>_openCaseFromChart(caseId,'قسط')),onTap:()=>setState(()=>tab=1)),
 const SizedBox(height:20),heading('روند پرداخت‌ها','مقایسه پرداخت‌های شش ماه اخیر'),
 glass(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[const Icon(Icons.show_chart_rounded,color:gold,size:19),const SizedBox(width:7),const Text('پرداخت ماهانه',style:TextStyle(fontSize:11,fontWeight:FontWeight.w900)),const Spacer(),Text(cash(monthly.fold<int>(0,(a,b)=>a+b)),style:const TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.w900))]),const SizedBox(height:17),SizedBox(height:108,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:List.generate(6,(i){final value=monthly[i],h=value==0?4.0:(74.0*value/maxMonthly).clamp(5.0,74.0);final m=DateTime(now.year,now.month-(5-i),1),label=fa(Jalali.fromDateTime(m).month.toString()),current=i==5;return Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:5),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[Text(value==0?'—':(value/maxMonthly*100).round().toString()+'٪',style:TextStyle(color:current?gold:muted,fontSize:8)),const SizedBox(height:5),Container(height:h,decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:current?[const Color(0xFFFFE6A8),gold,const Color(0xFF8B642D)]:[const Color(0xFFB99A60),const Color(0xFF51432B)]),borderRadius:const BorderRadius.vertical(top:Radius.circular(8)),boxShadow:value>0?[BoxShadow(color:gold.withOpacity(current ? .18 : .06),blurRadius:current?10:4)]:null)),const SizedBox(height:7),Text(label,style:TextStyle(color:current?gold:muted,fontSize:9,fontWeight:current?FontWeight.w900:FontWeight.w500))])));}))),const SizedBox(height:6),const Text('ستون روشن‌تر نشان‌دهنده ماه جاری است.',style:TextStyle(color:Colors.white38,fontSize:8))]),onTap:()=>setState(()=>tab=3)),
 const SizedBox(height:20),heading('دسترسی سریع','عملیات اصلی همیشه در دسترس'),

  const SizedBox(height:10),
 Row(children:[action(Icons.add_card_rounded,'ثبت قسط','تعهد جدید',()=>add('قسط')),const SizedBox(width:9),action(Icons.add_circle_outline_rounded,'ثبت بدهی','تعهد جدید',()=>add('بدهی')),const SizedBox(width:9),action(Icons.payments_rounded,'ثبت پرداخت','تسویه',pay)]),
 const SizedBox(height:20),heading('اولویت امروز',overdue.isEmpty&&upcomingDue.isEmpty?'فعلاً مورد فوری برای پیگیری نداری':'مواردی که بهتر است زودتر بررسی شوند',onTap:()=>setState(()=>tab=1)),
 if(overdue.isNotEmpty)glass(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[const Icon(Icons.priority_high_rounded,color:Color(0xFFFF8585),size:19),const SizedBox(width:7),Text(fa(overdue.length.toString())+' سررسید گذشته',style:const TextStyle(color:Color(0xFFFF9999),fontSize:11,fontWeight:FontWeight.w900)),const Spacer(),const Text('اولویت بالا',style:TextStyle(color:Color(0xFFFF9999),fontSize:9,fontWeight:FontWeight.w800))]),const SizedBox(height:9),...overdue.take(3).map(tile)]),tint:const Color(0xFF281A1B),onTap:()=>showCaseDetails(overdue.first)),
 if(overdue.isNotEmpty&&metrics.nearestDueItem!=null)const SizedBox(height:9),
 if(metrics.nearestDueItem!=null)glass(InkWell(onTap:()=>showCaseDetails(metrics.nearestDueItem!),borderRadius:BorderRadius.circular(14),child:Row(children:[Container(width:40,height:40,decoration:BoxDecoration(color:gold.withOpacity(.13),borderRadius:BorderRadius.circular(13)),child:const Icon(Icons.event_note_rounded,color:gold)),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('نزدیک‌ترین سررسید باز',style:TextStyle(color:muted,fontSize:9)),const SizedBox(height:4),Text(metrics.nearestDueItem!['title']?.toString()??'پرونده مالی',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,fontWeight:FontWeight.w900)),Text(metrics.nearestDueDate==null?'تاریخ ثبت نشده':jdate(metrics.nearestDueDate!),style:const TextStyle(color:muted,fontSize:9))])),Text(cash(metrics.nearestDueItem!['amount'] is num?((metrics.nearestDueItem!['amount'] as num)-(metrics.nearestDueItem!['paid'] as num)):0),style:const TextStyle(color:gold,fontSize:10,fontWeight:FontWeight.w900)),const Icon(Icons.chevron_left,color:muted)])),padding:const EdgeInsets.all(13),radius:19),
 if(metrics.nearestDueItem==null&&overdue.isEmpty)glass(const Row(children:[Icon(Icons.verified_rounded,color:Color(0xFF9ED7B0),size:22),SizedBox(width:10),Expanded(child:Text('فعلاً مورد فوری برای پیگیری وجود ندارد. وضعیت مالی‌ات مرتب است.',style:TextStyle(color:Colors.white70,fontSize:10,height:1.6)))]),radius:18,onTap:()=>setState(()=>tab=3)),
 const SizedBox(height:20),heading('سررسیدهای سه روز آینده','برای اینکه هیچ پرداختی از قلم نیفتد',onTap:()=>setState(()=>tab=1)),
 if(upcomingDue.isEmpty)glass(const Row(children:[Icon(Icons.event_available_rounded,color:Color(0xFF9ED7B0),size:21),SizedBox(width:9),Expanded(child:Text('در سه روز آینده سررسید بازی وجود ندارد.',style:TextStyle(color:muted,fontSize:10)))]),radius:18,onTap:()=>setState(()=>tab=1))else ...upcomingDue.map(tile),
 const SizedBox(height:17),glass(Row(children:[const Icon(Icons.auto_awesome,color:gold,size:17),const SizedBox(width:8),const Expanded(child:Text('Sadi Finance؛ تصمیم‌های مالی، روشن و در یک نگاه.',style:TextStyle(color:muted,fontSize:9))),Text('نسخه '+fa(appReleaseVersion),style:const TextStyle(color:gold,fontSize:9,fontWeight:FontWeight.w800))]),padding:const EdgeInsets.symmetric(horizontal:13,vertical:12),radius:16,onTap:()=>setState(()=>tab=3)),
 ]));
}
Widget quick(IconData i,String t,VoidCallback f)=>Expanded(child:CometGlowFrame(animation:widget.cometAnimation,color:gold,radius:14,child:InkWell(onTap:f,borderRadius:BorderRadius.circular(14),child:Container(padding:const EdgeInsets.symmetric(vertical:17,horizontal:3),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Column(children:[Icon(i,color:gold),const SizedBox(height:8),Text(t,style:const TextStyle(fontSize:11))])))));
Widget listing(String type){
  if(type=='قسط') return bankInstallmentListing();
  return bankDebtListing();
 }
 List<String> _orderedBanks(String type){
  final used=items.where((x)=>x['type']==type).map((x)=>x['bank']?.toString()??'بدون بانک').toSet();
  final saved=type=='قسط'?installmentBankOrder:debtBankOrder;
  return [...saved.where(used.contains),...banks.where((b)=>used.contains(b)&&!saved.contains(b)),...used.where((b)=>!banks.contains(b)&&!saved.contains(b))];
 }
 List<String> get installmentBanks=>_orderedBanks('قسط');
 List<String> get debtBanks=>_orderedBanks('بدهی');
 List<DropdownMenuItem<String>> _sectionDropdownItems()=>financeSections.map((section)=>DropdownMenuItem<String>(value:section.name,child:Row(children:[Icon(financeSectionIcon(section.iconKey),color:gold,size:17),const SizedBox(width:8),Text(section.name)]))).toList();
 Future<void> _saveBankOrder(String type,List<String> order) async {
  final prefs=await SharedPreferences.getInstance();
  if(type=='قسط'){installmentBankOrder=List<String>.of(order);await prefs.setStringList('sf_installment_bank_order',installmentBankOrder);}
  else{debtBankOrder=List<String>.of(order);await prefs.setStringList('sf_debt_bank_order',debtBankOrder);}
  if(mounted)setState((){});
 }
 Future<void> _editBankOrder(String type) async {
  final order = List<String>.of(_orderedBanks(type));
  if (order.isEmpty) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, refresh) => CometGlowFrame(child:AlertDialog(
        backgroundColor: panel,
        title: Text('ترتیب بانک‌های ${type == 'قسط' ? 'اقساط' : 'بدهی‌ها'}'),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: Column(
            children: [
              Expanded(
                child: ReorderableListView.builder(
                  itemCount: order.length,
                  onReorder: (oldIndex, newIndex) {
                    refresh(() {
                      if (newIndex > oldIndex) newIndex--;
                      final value = order.removeAt(oldIndex);
                      order.insert(newIndex, value);
                    });
                  },
                  itemBuilder: (context, index) => ListTile(
                    key: ValueKey(order[index]),
                    leading: const Icon(Icons.drag_handle, color: gold),
                    title: Text(order[index]),
                    subtitle: Text('جایگاه ${fa((index + 1).toString())}'),
                  ),
                ),
              ),
              const Text(
                'با کشیدن هر بانک، جایگاه آن را تغییر بده.',
                style: TextStyle(color: muted, fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () async {
              await _saveBankOrder(type, order);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('ذخیره ترتیب'),
          ),
        ],
      )),
    ),
  );
 }

 String _caseShareText(Map<String,dynamic> source) {
  final group=_caseItems(source['caseId'].toString());
  final ids=group.map((item)=>item['id'].toString()).toSet();
  final payments=history.where((entry)=>ids.contains(entry['id']?.toString())).toList()
   ..sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  final isInstallment=source['type']=='قسط';
  final payableGroup=isInstallment?group:group.where((item)=>!_isReceivableItem(item)).toList();
  final receivableGroup=isInstallment?<Map<String,dynamic>>[]:group.where(_isReceivableItem).toList();
  final total=payableGroup.fold<int>(0,(sum,item)=>sum+(item['amount'] as num).round());
  final paid=payableGroup.fold<int>(0,(sum,item)=>sum+(item['paid'] as num).round());
  final remaining=(total-paid).clamp(0,1<<60);
  final receivableTotal=receivableGroup.fold<int>(0,(sum,item)=>sum+(item['amount'] as num).round());
  final receivablePaid=receivableGroup.fold<int>(0,(sum,item)=>sum+(item['paid'] as num).round());
  final receivableRemaining=(receivableTotal-receivablePaid).clamp(0,1<<60);
  final lines=<String>[
   'گزارش پرونده مالی — SADI FINANCE',
   'عنوان پرونده: ${_caseTitle(source)}',
   'نوع پرونده: ${isInstallment?'اقساط':receivableGroup.isNotEmpty?'بدهی و طلب':'بدهی'}',
   'بانک: ${source['bank']??'بدون بانک'}',
   'تعداد موارد: ${fa(group.length.toString())}',
   'مجموع بدهی: ${cash(total)}',
   'پرداخت‌شده بدهی: ${cash(paid)}',
   'مانده بدهی: ${cash(remaining)}',
   if(receivableGroup.isNotEmpty)'مجموع طلب: ${cash(receivableTotal)}',
   if(receivableGroup.isNotEmpty)'دریافت‌شده از طلب: ${cash(receivablePaid)}',
   if(receivableGroup.isNotEmpty)'مانده طلب: ${cash(receivableRemaining)}',
   '',
   'ریز موارد پرونده:',
   ...group.map((item){
    final due=DateTime.parse(item['due'].toString());
    final itemTotal=(item['amount'] as num).round();
    final itemPaid=(item['paid'] as num).round();
    final receivable=_isReceivableItem(item);
    return '${receivable?'طلب':'بدهی'} • ${item['title']} | سررسید: ${jdate(due)} | مبلغ: ${cash(itemTotal)} | پرداخت/دریافت: ${cash(itemPaid)} | مانده: ${cash((itemTotal-itemPaid).clamp(0,1<<60))}${(item['reason']?.toString().trim().isNotEmpty??false)?' | بابت: ${item['reason']}':''}';
   }),
   '',
   'تاریخچه تراکنش‌ها:',
   if(payments.isEmpty)'تراکنشی ثبت نشده است.',
   ...payments.map((entry)=>'${entry['title']??'تراکنش'} | ${_paymentHistoryDescription(entry)} | مبلغ: ${cash((entry['amount'] as num).round())}'),
   '',
   'تهیه‌شده با Sadi Finance',
  ];
  return lines.join('\n');
 }

 Future<Uint8List> _loadArabicPdfFont() async {
  const candidates=[
   '/system/fonts/NotoNaskhArabic-Regular.ttf',
   '/system/fonts/NotoNaskhArabicUI-Regular.ttf',
   '/system/fonts/NotoSansArabic-Regular.ttf',
   '/system/fonts/NotoSansArabicUI-Regular.ttf',
  ];
  for(final path in candidates){
   try{
    final file=File(path);
    if(await file.exists()){
     final bytes=await file.readAsBytes();
     if(bytes.isNotEmpty)return bytes;
    }
   }catch(_){}
  }
  throw StateError('فونت فارسی مناسب برای ساخت PDF در این دستگاه پیدا نشد.');
 }

 Future<void> _shareCase(Map<String,dynamic> source) async {
  final choice=await showModalBottomSheet<String>(
   context:context,
   backgroundColor:panel,
   builder:(sheet)=>CometGlowFrame(child:SafeArea(child:Wrap(children:[
    const Padding(padding:EdgeInsets.fromLTRB(18,16,18,8),child:Text('اشتراک‌گذاری پرونده',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),
    ListTile(leading:const Icon(Icons.text_snippet_outlined,color:gold),title:const Text('ارسال به‌صورت متن'),subtitle:const Text('ارسال از طریق برنامه‌های سازگار گوشی'),onTap:()=>Navigator.pop(sheet,'text')),
    ListTile(leading:const Icon(Icons.picture_as_pdf_outlined,color:gold),title:const Text('ارسال به‌صورت PDF'),subtitle:const Text('گزارش فارسی و راست‌چین پرونده و سوابق'),onTap:()=>Navigator.pop(sheet,'pdf')),
   ]))),
  );
  if(choice==null)return;
  try{
   if(choice=='text'){
    await SharePlus.instance.share(ShareParams(
     title:'گزارش پرونده ${_caseTitle(source)}',
     text:_caseShareText(source),
    ));
    return;
   }
   final font=payv.PayvFont.load(await _loadArabicPdfFont());
   final document=payv.PayvDocument(title:'Sadi Finance - ${_caseTitle(source)}',language:'fa');
   final lines=_caseShareText(source).split('\n');
   const linesPerPage=28;
   for(var start=0;start<lines.length;start+=linesPerPage){
    final page=document.addPage(format:payv.PageFormat.a4);
    final end=(start+linesPerPage<lines.length)?start+linesPerPage:lines.length;
    page.textBox(
     lines.sublist(start,end).join('\n'),
     rect:payv.PdfRect(40,40,page.width-80,page.height-80),
     style:payv.TextStyle(font:font,size:10,lineHeight:17),
     align:payv.PayvTextAlign.start,
    );
   }
   final bytes=document.save();
   await SharePlus.instance.share(ShareParams(
    title:'گزارش پرونده ${_caseTitle(source)}',
    text:'گزارش پرونده ${_caseTitle(source)}',
    files:[XFile.fromData(bytes,mimeType:'application/pdf')],
    fileNameOverrides:['Sadi-Finance-Case.pdf'],
   ));
  }catch(error){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('اشتراک‌گذاری انجام نشد: $error')));
  }
 }

 Future<void> _editDebtTransaction(
  Map<String,dynamic> item,
  Map<String,dynamic> payment, {
  bool fromCaseDetails = true,
 }
 ) async {
  if(!isSimpleDebtTransaction(payment))return;
  final controller=TextEditingController(text:(payment['amount'] as num).round().toString());
  final nextAmount=await showDialog<int>(
   context:context,
   builder:(dialogContext)=>CometGlowFrame(child:AlertDialog(
    backgroundColor:panel,
    title:const Text('ویرایش پرداخت / دریافت'),
    content:TextField(
     controller:controller,
     keyboardType:TextInputType.number,
     inputFormatters:[ThousandsSeparatorInputFormatter()],
     decoration:const InputDecoration(labelText:'مبلغ تراکنش (تومان)'),
    ),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('انصراف')),
     FilledButton(onPressed:()=>Navigator.pop(dialogContext,parseFaInt(controller.text)),child:const Text('ذخیره تغییرات')),
    ],
   )),
  );
  controller.dispose();
  if(nextAmount==null||!mounted)return;
  payment['cloud_id']??=_paymentCloudId(payment);
  final changed=editSimpleDebtTransaction(
   item:item,
   payment:payment,
   newAmount:nextAmount,
   newDate:DateTime.parse(payment['date'].toString()),
  );
  if(!changed){
   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('مبلغ جدید از مانده قابل ثبت بیشتر است یا این تراکنش قابل ویرایش نیست.')));
   return;
  }
  await save();
  if(!mounted)return;
  setState((){});
  if(fromCaseDetails){
   Navigator.of(context).pop();
   await showCaseDetails(item);
  }
 }

 Future<void> _reverseDebtTransaction(
  Map<String,dynamic> item,
  Map<String,dynamic> payment, {
  bool fromCaseDetails = true,
 }
 ) async {
  if(!isSimpleDebtTransaction(payment))return;
  final amount=(payment['amount'] as num).round();
  final isReceivable=_isReceivableItem(item);
  final confirmed=await showDialog<bool>(
   context:context,
   builder:(dialogContext)=>CometGlowFrame(child:AlertDialog(
    backgroundColor:panel,
    title:const Text('بازگشت تراکنش'),
    content:Text('تراکنش ${isReceivable?'دریافت':'پرداخت'} ${cash(amount)} به حالت برگشت ثبت شود؟ مبلغ به مانده ${isReceivable?'طلب':'بدهی'} برمی‌گردد و سابقه تراکنش حذف نمی‌شود.'),
    actions:[
     TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('انصراف')),
     FilledButton(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg),onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('تأیید بازگشت')),
    ],
   )),
  );
  if(confirmed!=true||!mounted)return;
  payment['cloud_id']??=_paymentCloudId(payment);
  final changed=reverseSimpleDebtTransaction(
   item:item,
   payment:payment,
   reversedAt:DateTime.now(),
  );
  if(!changed){
   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('مانده پرونده با این تراکنش هم‌خوانی ندارد؛ بازگشت انجام نشد.')));
   return;
  }
  await save();
  if(!mounted)return;
  setState((){});
  if(fromCaseDetails){
   Navigator.of(context).pop();
   await showCaseDetails(item);
  }
 }

 Future<void> showCaseDetails(Map<String,dynamic> source) async {
  final group=_caseItems(source['caseId'].toString());if(group.isEmpty)return;
  final ids=group.map((x)=>x['id'].toString()).toSet();
  final payments=history.where((h)=>ids.contains(h['id']?.toString())).toList()..sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  final isInstallment=source['type']=='قسط';
  final payableGroup=isInstallment?group:group.where((item)=>!_isReceivableItem(item)).toList();
  final receivableGroup=isInstallment?<Map<String,dynamic>>[]:group.where(_isReceivableItem).toList();
  final total=payableGroup.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paid=payableGroup.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
  final left=(total-paid).clamp(0,1<<60);
  final receivableTotal=receivableGroup.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round());
  final receivablePaid=receivableGroup.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
  final receivableLeft=(receivableTotal-receivablePaid).clamp(0,1<<60);
  final bank=source['bank']?.toString()??'بدون بانک';
  final caseReason=group.map((item)=>(item['reason']?.toString()??'').trim()).firstWhere((value)=>value.isNotEmpty,orElse:()=> '');
  await Navigator.push(context,MaterialPageRoute(builder:(routeContext)=>Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:Text(_caseTitle(source),maxLines:1,overflow:TextOverflow.ellipsis),actions:[IconButton(tooltip:'اشتراک‌گذاری پرونده',onPressed:()=>_shareCase(source),icon:const Icon(Icons.share_rounded,color:gold)),IconButton(tooltip:'ویرایش کامل پرونده',onPressed:(){Navigator.pop(routeContext);editCase(source);},icon:const Icon(Icons.edit_note,color:gold))]),
   body:Stack(fit:StackFit.expand,children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:thirdOverdueRisks.isEmpty?0:39),child:ListView(padding:const EdgeInsets.all(16),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Row(children:[caseBankLogo(bank,_caseTitle(source),size:52),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(bank,style:const TextStyle(color:muted,fontSize:12)),Text(_caseTitle(source),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18)),if(caseReason.isNotEmpty)Text('بابت: '+caseReason,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:10,height:1.5))]))])),
    const SizedBox(height:12),
    if(isInstallment)Row(children:[bankMetric('مجموع',total),const SizedBox(width:8),bankMetric('پرداخت‌شده',paid),const SizedBox(width:8),bankMetric('مانده',left)])
    else Row(children:[bankMetric('مانده بدهی',left),const SizedBox(width:8),bankMetric('مانده طلب',receivableLeft)]),
    if(isInstallment||payableGroup.isNotEmpty)...[
     const SizedBox(height:16),Text('پیشرفت پرداخت پرونده • '+(total==0?'۰':fa((paid*100/total).round().toString()))+'٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
     const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:paid/total,minHeight:12,color:gold,backgroundColor:Colors.white12)),
     const SizedBox(height:18),CaseAnalyticsPanel(items:payableGroup,total:total,paid:paid,remaining:left),
    ],
    const SizedBox(height:20),Text(isInstallment?'برنامه اقساط و سررسیدها':'ریز بدهی‌ها و طلب‌ها',style:const TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    ...group.asMap().entries.map((entry){final i=entry.key,x=entry.value;final due=DateTime.parse(x['due'].toString()),a=(x['amount'] as num).round(),p=(x['paid'] as num).round(),receivable=_isReceivableItem(x);return CometGlowFrame(child:Card(color:panel,child:ListTile(onTap:(){Navigator.pop(routeContext);editItem(x);},leading:CircleAvatar(backgroundColor:gold.withOpacity(.14),child:Text(fa((i+1).toString()),style:const TextStyle(color:gold))),title:Text(x['title'].toString()),subtitle:Text((receivable?'طلب':'بدهی')+' • سررسید: '+jdate(due)+' • پرداخت/دریافت: '+cash(p)),trailing:Text((receivable?'مانده طلب: ':'مانده: ')+cash(a-p),style:const TextStyle(color:gold,fontSize:11)))));}),
    const SizedBox(height:18),const Text('نمودار پرداخت‌ها و سوابق تراکنش',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
    ...payments.map((h){final a=(h['amount'] as num).round(),reversed=h['reversed_at']!=null,ratio=total==0||reversed?0.0:(a/total).clamp(0.0,1.0);final transactionItem=group.firstWhere((item)=>item['id']?.toString()==h['id']?.toString(),orElse:()=>source);final canManage=!isInstallment&&isSimpleDebtTransaction(h);return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:Text(h['title']?.toString()??'پرداخت',style:const TextStyle(fontSize:12))),Text(reversed?'لغوشده':cash(a),style:TextStyle(color:reversed?muted:gold,fontSize:11)),if(canManage)PopupMenuButton<String>(tooltip:'مدیریت تراکنش',onSelected:(action){if(action=='edit')_editDebtTransaction(transactionItem,h);if(action=='reverse')_reverseDebtTransaction(transactionItem,h);},itemBuilder:(menuContext)=>const [PopupMenuItem(value:'edit',child:Text('ویرایش تراکنش')),PopupMenuItem(value:'reverse',child:Text('بازگشت تراکنش'))],icon:const Icon(Icons.more_vert,color:muted,size:18))]),const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(value:ratio,minHeight:7,color:reversed?muted:gold,backgroundColor:Colors.white10)),Text(_paymentHistoryDescription(h),style:const TextStyle(color:muted,fontSize:10))]));})
   ]))),_thirdOverdueRiskBanner()])
  )));
 }
 Future<void> _openCaseFromChart(String caseId,String type) async {
  _ensureCaseIds();
  final candidates=type=='قسط'?installmentCases:debtCases;
  final matches=candidates.where((item)=>item['caseId']?.toString()==caseId).toList();
  if(matches.isEmpty){
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('پرونده مربوط به این نمودار پیدا نشد.')));
   return;
  }
  await showCaseDetails(matches.first);
 }
 Future<void> _showBankTabMenu(String caseId,String type) async {
  final group=_caseItems(caseId);if(group.isEmpty)return;final first=group.first;
  final action=await showModalBottomSheet<String>(context:context,backgroundColor:panel,builder:(c)=>CometGlowFrame(child:SafeArea(child:Wrap(children:[
   ListTile(leading:const Icon(Icons.edit,color:gold),title:const Text('ویرایش کامل پرونده مادر'),onTap:()=>Navigator.pop(c,'edit')),
   ListTile(leading:const Icon(Icons.drive_file_rename_outline,color:gold),title:const Text('تغییر عنوان پرونده'),onTap:()=>Navigator.pop(c,'rename')),
   ListTile(leading:const Icon(Icons.analytics_outlined,color:gold),title:const Text('مشاهده جزئیات و نمودارها'),onTap:()=>Navigator.pop(c,'details')),
   ListTile(leading:const Icon(Icons.swap_vert,color:gold),title:const Text('تغییر ترتیب بانک‌ها'),onTap:()=>Navigator.pop(c,'reorder')),
   ListTile(leading:const Icon(Icons.delete_forever,color:Colors.redAccent),title:const Text('حذف کامل این پرونده'),onTap:()=>Navigator.pop(c,'delete'))
  ]))));
  if(action=='edit'){await editCase(first);return;}if(action=='details'){await showCaseDetails(first);return;}if(action=='reorder'){await _editBankOrder(type);return;}
  if(action=='rename'){
   final ctrl=TextEditingController(text:_caseTitle(first));
   final nextName=await showDialog<String>(context:context,builder:(c)=>CometGlowFrame(child:AlertDialog(backgroundColor:panel,title:const Text('تغییر عنوان پرونده'),content:TextField(controller:ctrl,decoration:const InputDecoration(labelText:'عنوان نمایشی جدید')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,ctrl.text.trim()),child:const Text('ذخیره'))])));
   if(nextName!=null&&nextName.isNotEmpty){for(final item in group){item['caseTitle']=nextName;item['bankTitle']=nextName;if(item['type']=='قسط'){final match=RegExp(r'قسط (\d+) از (\d+)').firstMatch(item['title'].toString());final suffix=match==null?'':' - قسط '+match.group(1)!+' از '+match.group(2)!;item['title']=nextName+suffix;}else{item['title']=nextName;}}await save();if(mounted)setState((){});}ctrl.dispose();return;
  }
  if(action=='delete'){
   final confirmed=await showDialog<bool>(context:context,builder:(c)=>CometGlowFrame(child:AlertDialog(backgroundColor:panel,title:const Text('حذف کامل پرونده'),content:Text('تمام اقساط یا بدهی‌های «'+_caseTitle(first)+'» حذف شوند؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف کامل'))])));
   if(confirmed==true){final ids=group.map((x)=>x['id'].toString()).toSet();deletedItemIds.addAll(ids);items.removeWhere((x)=>ids.contains(x['id'].toString()));await save();if(mounted)setState((){});}
  }
 }
 Future<void> _openInstallmentBanksOverview() async {
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>BankInstallmentsOverview(cases:installmentCases,debtCases:debtCases,items:items,bankColor:bankColor,hasRisk:thirdOverdueRisks.isNotEmpty,riskBannerBuilder:_thirdOverdueRiskBanner,onSelected:(caseId,type){Navigator.pop(context);WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_openCaseFromChart(caseId,type);});})));
 }
 bool _isDebtCaseSettled(Map<String,dynamic> debtCase) {
  final group=_caseItems(debtCase['caseId'].toString());
  return group.isNotEmpty && group.every((item)=>
   (item['paid'] as num).round()>=(item['amount'] as num).round());
 }
 bool _isDebtCaseArchived(Map<String,dynamic> debtCase) {
  final id=debtCase['caseId'].toString();
  if(deletedDebtCaseIds.contains(id)||restoredDebtCaseIds.contains(id))return false;
  return archivedDebtCaseIds.contains(id)||_isDebtCaseSettled(debtCase);
 }
 
 Future<void> _restoreArchivedDebtCase(Map<String,dynamic> item) async {
  final id=item['caseId'].toString();
  final confirmed=await showDialog<bool>(context:context,builder:(c)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,
   title:const Text('بازگردانی پرونده'),
   content:Text('پرونده «${_caseTitle(item)}» با همان شناسه و تاریخچه به فهرست فعال بدهی‌ها بازگردد؟'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('بازگردانی'))],
  )));
  if(confirmed!=true)return;
  setState((){archivedDebtCaseIds.remove(id);restoredDebtCaseIds.add(id);deletedDebtCaseIds.remove(id);});
  await save();
 }

 List<Map<String,dynamic>> _deletedDebtCases(){
  final seen=<String>{};
  return items.where((item)=>item['type']=='بدهی'||item['type']=='طلب')
   .where((item)=>deletedDebtCaseIds.contains(item['caseId']?.toString()??''))
   .where((item)=>seen.add(item['caseId']?.toString()??''))
   .toList();
 }

 Future<void> _showDebtHistoricalReport(Map<String,dynamic> item) async {
  final id=item['caseId'].toString();
  final group=items.where((x)=>x['caseId']?.toString()==id).toList();
  final ids=group.map((x)=>x['id']?.toString()??'').toSet();
  final events=history.where((h)=>ids.contains(h['id']?.toString())).toList()
   ..sort((a,b)=>(DateTime.tryParse(a['date']?.toString()??'')??DateTime(1970))
    .compareTo(DateTime.tryParse(b['date']?.toString()??'')??DateTime(1970)));
  final payable=group.where((x)=>!_isReceivableItem(x)).toList();
  final receivable=group.where(_isReceivableItem).toList();
  int totalOf(List<Map<String,dynamic>> rows)=>rows.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round());
  int paidOf(List<Map<String,dynamic>> rows)=>rows.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
  await Navigator.push<void>(context,MaterialPageRoute(builder:(reportContext)=>Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:const Text('گزارش تاریخی پرونده'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(reportContext))),
   body:ListView(padding:const EdgeInsets.all(16),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.3))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Row(children:[const Icon(Icons.description_outlined,color:gold,size:28),const SizedBox(width:10),Expanded(child:Text(_caseTitle(item),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)))]),
     const SizedBox(height:8),Text('بانک: ${item['bank']??'بدون بانک'} • فقط‌خواندنی',style:const TextStyle(color:muted,fontSize:11)),
     const SizedBox(height:12),Row(children:[Expanded(child:Text('مانده بدهی: ${cash((totalOf(payable)-paidOf(payable)).clamp(0,1<<60))}',style:const TextStyle(color:gold,fontWeight:FontWeight.bold))),Expanded(child:Text('مانده طلب: ${cash((totalOf(receivable)-paidOf(receivable)).clamp(0,1<<60))}',style:const TextStyle(color:Colors.lightGreenAccent,fontWeight:FontWeight.bold)))]),
     const SizedBox(height:8),Text('مجموع پرداخت بدهی: ${cash(paidOf(payable))} • مجموع دریافت طلب: ${cash(paidOf(receivable))}',style:const TextStyle(color:muted,fontSize:11)),
    ])),
    const SizedBox(height:18),const Text('اقلام پرونده',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
    ...group.map((x){final credit=_isReceivableItem(x),amount=(x['amount'] as num).round(),paid=(x['paid'] as num).round(),due=DateTime.tryParse(x['due']?.toString()??'');return CometGlowFrame(child:Card(color:panel,child:ListTile(leading:Icon(credit?Icons.call_received_rounded:Icons.payments_outlined,color:credit?Colors.lightGreenAccent:gold),title:Text(x['title']?.toString()??''),subtitle:Text('${credit?'طلب':'بدهی'} • سررسید: ${due==null?'—':jdate(due)}'),trailing:Text('${cash(amount)}\nمانده: ${cash((amount-paid).clamp(0,1<<60))}',textAlign:TextAlign.end,style:const TextStyle(color:gold,fontSize:10)))));}),
    const SizedBox(height:18),const Text('تاریخچه کامل تراکنش‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
    if(events.isEmpty)empty('برای این پرونده رویداد ثبت‌شده‌ای وجود ندارد.'),
    ...events.map((h){final date=DateTime.tryParse(h['date']?.toString()??'');return ListTile(dense:true,leading:const Icon(Icons.history,color:muted),title:Text(h['title']?.toString()??'رویداد مالی'),subtitle:Text(date==null?'':jdate(date)+' • '+date.toLocal().toString().substring(11,16)),trailing:Text(cash((h['amount'] as num?)?.round()??0),style:const TextStyle(color:gold,fontSize:11)));}),
    const SizedBox(height:12),const Text('این گزارش فقط برای مطالعه است؛ هیچ پرداخت، ویرایش یا حذف سوابق از این صفحه انجام نمی‌شود.',style:TextStyle(color:muted,fontSize:11,height:1.6)),
   ]),
  )));
 }

 Future<void> _deleteArchivedDebtCase(Map<String,dynamic> item) async {
  final id=item['caseId'].toString();
  final first=await showDialog<bool>(context:context,builder:(c)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,title:const Text('خروج پرونده از آرشیو'),
   content:Text('پرونده «${_caseTitle(item)}» از آرشیو خارج شود؟ گزارش تاریخی و سوابق مالی باقی می‌مانند.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('ادامه'))],
  )));
  if(first!=true)return;
  final second=await showDialog<bool>(context:context,builder:(c)=>CometGlowFrame(child:AlertDialog(
   backgroundColor:panel,title:const Text('تأیید نهایی و غیرقابل‌بازگشت'),
   content:const Text('پس از تأیید، پرونده از آرشیو و فهرست‌های عملیاتی پنهان می‌شود و فقط گزارش تاریخیِ فقط‌خواندنی باقی می‌ماند. ادامه می‌دهید؟'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('بازگشت')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('تأیید نهایی'))],
  )));
  if(second!=true)return;
  setState((){deletedDebtCaseIds.add(id);archivedDebtCaseIds.remove(id);restoredDebtCaseIds.remove(id);});
  await save();
 }

 Future<void> _openDebtArchive() async {
  final searchController=TextEditingController();
  var filter='archived',sort='date';
  try{
   await Navigator.push<void>(context,MaterialPageRoute(builder:(archiveContext)=>StatefulBuilder(builder:(archiveContext,setArchiveState){
    final allById=<String,Map<String,dynamic>>{};
    for(final item in items.where((x)=>x['type']=='بدهی'||x['type']=='طلب')){
     final id=item['caseId']?.toString()??'';
     if(id.isNotEmpty)allById.putIfAbsent(id,()=>item);
    }
    final archived=allById.values.where(_isDebtCaseArchived).toList();
    final deleted=_deletedDebtCases();
    final visible=filter=='archived'?archived:filter=='deleted'?deleted:<Map<String,dynamic>>[...archived,...deleted];
    final query=searchController.text.trim().toLowerCase();
    final filtered=visible.where((item){
     final id=item['caseId'].toString(),group=_caseItems(id);
     final searchText=[_caseTitle(item),item['bank']?.toString()??'',item['partyName']?.toString()??'',...group.map((x)=>x['title']?.toString()??'')].join(' ').toLowerCase();
     return query.isEmpty||searchText.contains(query);
    }).toList();
    int totalPaid(Map<String,dynamic> item)=>_caseItems(item['caseId'].toString()).fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
    int totalAmount(Map<String,dynamic> item)=>_caseItems(item['caseId'].toString()).fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round());
    DateTime caseDate(Map<String,dynamic> item){
     final dates=_caseItems(item['caseId'].toString()).map((x)=>DateTime.tryParse(x['createdAt']?.toString()??x['due']?.toString()??'')).whereType<DateTime>().toList();
     if(dates.isEmpty)return DateTime(1970);
     return dates.reduce((a,b)=>a.isAfter(b)?a:b);
    }
    if(sort=='title')filtered.sort((a,b)=>_caseTitle(a).compareTo(_caseTitle(b)));
    else if(sort=='amount')filtered.sort((a,b)=>totalAmount(b).compareTo(totalAmount(a)));
    else filtered.sort((a,b)=>caseDate(b).compareTo(caseDate(a)));
    final paidSum=filtered.fold<int>(0,(sum,item)=>sum+totalPaid(item));
    final deletedMode=filter=='deleted';
    return Scaffold(
     backgroundColor:bg,
     appBar:AppBar(backgroundColor:panel,title:const Text('آرشیو پرونده‌های بدهی'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(archiveContext))),
     body:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(14,14,14,8),child:Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Row(children:[
       Container(width:54,height:54,decoration:BoxDecoration(color:gold.withOpacity(.14),borderRadius:BorderRadius.circular(15)),child:const Icon(Icons.archive_rounded,color:gold,size:34)),
       const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('مدیریت آرشیو و گزارش‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
        Text('${fa(archived.length.toString())} پرونده آرشیوشده • ${fa(deleted.length.toString())} گزارش تاریخی',style:const TextStyle(color:muted,fontSize:10)),
       ])),
      ]))),
      Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:5),child:TextField(controller:searchController,onChanged:(_)=>setArchiveState((){}),decoration:InputDecoration(prefixIcon:const Icon(Icons.search,color:gold),hintText:'جست‌وجو: نام شخص، عنوان پرونده یا بانک',suffixIcon:searchController.text.isEmpty?null:IconButton(onPressed:(){searchController.clear();setArchiveState((){});},icon:const Icon(Icons.close)),filled:true,fillColor:panel,border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none)))),
      Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:5),child:Row(children:[
       Expanded(child:Wrap(spacing:6,children:[
        ChoiceChip(label:const Text('آرشیو'),selected:filter=='archived',onSelected:(_)=>setArchiveState(()=>filter='archived')),
        ChoiceChip(label:const Text('گزارش‌های بسته‌شده'),selected:filter=='deleted',onSelected:(_)=>setArchiveState(()=>filter='deleted')),
        ChoiceChip(label:const Text('همه'),selected:filter=='all',onSelected:(_)=>setArchiveState(()=>filter='all')),
       ])),
       DropdownButton<String>(value:sort,underline:const SizedBox.shrink(),items:const [
        DropdownMenuItem(value:'date',child:Text('تاریخ')),
        DropdownMenuItem(value:'title',child:Text('عنوان')),
        DropdownMenuItem(value:'amount',child:Text('مبلغ')),
       ],onChanged:(v)=>setArchiveState(()=>sort=v??sort)),
      ])),
      Padding(padding:const EdgeInsets.fromLTRB(14,4,14,8),child:Row(children:[
       Expanded(child:Text('${fa(filtered.length.toString())} پرونده',style:const TextStyle(color:muted,fontSize:11))),
       Text('مجموع پرداخت/تسویه: ${cash(paidSum)}',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:11)),
      ])),
      Expanded(child:filtered.isEmpty?empty(deletedMode?'گزارش تاریخی‌ای پیدا نشد.':'پرونده‌ای با این جست‌وجو در آرشیو پیدا نشد.'):ListView.builder(padding:const EdgeInsets.fromLTRB(14,2,14,18),itemCount:filtered.length,itemBuilder:(context,index){
       final item=filtered[index],id=item['caseId'].toString(),group=_caseItems(id),isDeleted=deletedDebtCaseIds.contains(id);
       final paid=totalPaid(item),total=totalAmount(item),title=_caseTitle(item),bank=item['bank']?.toString()??'بدون بانک';
       return Container(margin:const EdgeInsets.only(bottom:9),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:isDeleted?muted.withOpacity(.3):gold.withOpacity(.22))),child:ListTile(
        leading:Container(width:48,height:48,decoration:BoxDecoration(color:gold.withOpacity(.12),borderRadius:BorderRadius.circular(13)),child:Icon(isDeleted?Icons.description_outlined:Icons.inventory_2_outlined,color:isDeleted?muted:gold,size:28)),
        title:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:12)),
        subtitle:Text('$bank • ${fa(group.length.toString())} مورد • ${isDeleted?'گزارش تاریخی فقط‌خواندنی':'پرونده آرشیوشده'}',style:const TextStyle(color:muted,fontSize:10)),
        trailing:isDeleted?const Icon(Icons.visibility_outlined,color:muted):Row(mainAxisSize:MainAxisSize.min,children:[
         Text(cash(paid==total?total:paid),style:const TextStyle(color:gold,fontSize:10,fontWeight:FontWeight.bold)),
         PopupMenuButton<String>(icon:const Icon(Icons.more_vert,color:gold,size:22),onSelected:(action)async{
          if(action=='edit'){
           Navigator.pop(archiveContext);
           WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)editCase(item);});
          }else if(action=='restore'){
           await _restoreArchivedDebtCase(item);
           setArchiveState((){});
          }else if(action=='delete'){
           await _deleteArchivedDebtCase(item);
           setArchiveState((){});
          }
         },itemBuilder:(_)=>const [
          PopupMenuItem(value:'edit',child:Text('ویرایش پرونده')),
          PopupMenuItem(value:'restore',child:Text('بازگشت به فهرست بدهی‌ها')),
          PopupMenuItem(value:'delete',child:Text('حذف از آرشیو و نگهداری گزارش')),
         ]),
        ]),
        onTap:(){
         Navigator.pop(archiveContext);
         WidgetsBinding.instance.addPostFrameCallback((_){if(mounted){if(isDeleted){_showDebtHistoricalReport(item);}else{showCaseDetails(item);}}});
        },
       ));
      })),
     ]),
    );
   })));
  }finally{searchController.dispose();}
 }

Widget _personCaseHeaderCard(Map<String,dynamic> parent,String bank,int net,Color glowColor){
 final balanceColor=_netBalanceColor(net);
 return SizedBox(height:72,width:double.infinity,child:CometGlowFrame(animation:widget.cometAnimation,color:glowColor,radius:16,child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(16),child:InkWell(onTap:()=>showCaseDetails(parent),borderRadius:BorderRadius.circular(16),child:Container(width:double.infinity,height:72,padding:const EdgeInsets.symmetric(horizontal:10),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF17130D),Color(0xFF111111)]),borderRadius:BorderRadius.circular(16),border:Border.all(color:gold.withOpacity(.65))),child:Row(children:[
  Container(width:38,height:38,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(colors:[Color(0xFF6D552A),Color(0xFF211B11)]),border:Border.all(color:gold,width:1.2)),child:const Icon(Icons.person_rounded,color:gold,size:23)),
  const SizedBox(width:8),
  Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
   Text(_caseTitle(parent),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w900,color:Colors.white)),
   const SizedBox(height:3),
   Text('مشخصات شخص • ${parent['category']?.toString()??'شخصی'} • $bank',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:8)),
  ])),
  const SizedBox(width:5),
  Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
   const Text('مانده خالص',style:TextStyle(color:muted,fontSize:8)),
   Text(_signedNetAmount(net),maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:balanceColor,fontSize:12,fontWeight:FontWeight.w900)),
  ]),
  const SizedBox(width:2),
  IconButton(tooltip:'اشتراک‌گذاری پرونده',visualDensity:VisualDensity.compact,padding:EdgeInsets.zero,constraints:const BoxConstraints.tightFor(width:29,height:30),onPressed:()=>_shareCase(parent),icon:const Icon(Icons.share_rounded,color:gold,size:17)),
  IconButton(tooltip:'ویرایش پرونده شخص',visualDensity:VisualDensity.compact,padding:EdgeInsets.zero,constraints:const BoxConstraints.tightFor(width:29,height:30),onPressed:()=>editCase(parent),icon:const Icon(Icons.edit_rounded,color:gold,size:17)),
  PopupMenuButton<String>(padding:EdgeInsets.zero,iconSize:18,onSelected:(v){if(v=='details')showCaseDetails(parent);},itemBuilder:(_)=>const [PopupMenuItem(value:'details',child:Text('گزارش کامل پرونده'))]),
 ]))))));
}
Widget bankDebtListing(){
 final archived=allDebtParents.where(_isDebtCaseArchived).length;
 final available=allDebtParents.where((x)=>!_isDebtCaseArchived(x)).toList();
 final archive=TextButton.icon(onPressed:_openDebtArchive,icon:const Icon(Icons.archive_rounded,color:gold,size:22),label:Text('آرشیو ${fa(archived.toString())}',style:const TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.w800)));
 if(available.isEmpty)return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(14,12,14,10),child:sadiPageHeader('پرونده اشخاص','مدیریت حساب‌های دوطرفه',trailing:archive)),Padding(padding:const EdgeInsets.fromLTRB(14,0,14,10),child:_globalDebtAuditCard()),Expanded(child:ListView(padding:const EdgeInsets.all(18),children:[empty('پرونده فعالی وجود ندارد.')]))]);
 final parent=available.firstWhere((x)=>x['caseId'].toString()==selectedDebtBank,orElse:()=>available.first);
 final id=parent['caseId'].toString(),bank=parent['bank']?.toString()??'بدون بانک',group=_caseItems(id);
 final open=group.where((x)=>(x['amount'] as num)>(x['paid'] as num)).toList()..sort((x,y)=>_debtWindowActivity(y).compareTo(_debtWindowActivity(x)));
 final closed=group.where((x)=>(x['amount'] as num)<=(x['paid'] as num)).toList()..sort((x,y)=>_debtWindowActivity(y).compareTo(_debtWindowActivity(x)));
 final shown=debtParentFilter=='باز'?open:debtParentFilter=='تسویه‌شده'?closed:[...open,...closed];
 final ids=group.map((x)=>x['id'].toString()).toSet();
 final activity=history.where((x)=>ids.contains(x['id']?.toString())||ids.contains(x['source_entry_id']?.toString())).toList()..sort((x,y)=>DateTime.parse(y['date'].toString()).compareTo(DateTime.parse(x['date'].toString())));
 final net=_debtCaseNetBalance(id),color=_netBalanceColor(net),glowColor=_netPositionGlowColor(net);
 return Column(children:[
  Padding(padding:const EdgeInsets.fromLTRB(14,12,14,8),child:sadiPageHeader('پرونده اشخاص','مدیریت حساب‌های دوطرفه',trailing:archive)),
  Padding(padding:const EdgeInsets.fromLTRB(14,0,14,7),child:_globalDebtAuditCard()),
  Padding(padding:const EdgeInsets.fromLTRB(14,0,14,7),child:_personCaseHeaderCard(parent,bank,net,glowColor)),
  Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankDebtRailTab(item,item['caseId'].toString()==id)).toList())),
   Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
  const SizedBox(height:3),
  CometGlowFrame(animation:widget.cometAnimation,color:glowColor,radius:22,child:  Container(padding:const EdgeInsets.fromLTRB(15,16,15,14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF17130D),Color(0xFF111111)]),borderRadius:BorderRadius.circular(22),border:Border.all(color:gold.withOpacity(.75),width:1.2),boxShadow:[BoxShadow(color:gold.withOpacity(.17),blurRadius:19)]),child:Column(children:[const Text('مجموع حسابرسی',style:TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.w800)),const SizedBox(height:8),Text(_signedNetAmount(net)+' تومان',style:TextStyle(color:color,fontSize:30,fontWeight:FontWeight.w900)),const SizedBox(height:4),Text(net>0?'طلب خالص شما از این شخص':net<0?'بدهی خالص شما به این شخص':'حساب دوطرفه تسویه است',style:TextStyle(color:net==0?muted:color,fontSize:11)),const SizedBox(height:12),Container(height:1,color:gold.withOpacity(.2)),const SizedBox(height:10),Row(children:[Expanded(child:_parentBalanceMini('مجموع طلب باز',_netDebtCaseReceivableRemaining(id),Colors.lightGreenAccent)),Container(width:1,height:34,color:Colors.white12),Expanded(child:_parentBalanceMini('مجموع بدهی باز',_netDebtCaseRemaining(id),Colors.redAccent))])]))),
  const SizedBox(height:13),
  Row(children:[Expanded(child:_parentActionButton(icon:Icons.arrow_downward_rounded,label:'ثبت دریافت طلب',hint:'دریافت وجه از شخص',color:Colors.lightGreenAccent,onTap:()=>_payDebtFromParent(parent,receivable:true))),const SizedBox(width:10),Expanded(child:_parentActionButton(icon:Icons.arrow_upward_rounded,label:'ثبت پرداخت بدهی',hint:'پرداخت وجه به شخص',color:Colors.redAccent,onTap:()=>_payDebtFromParent(parent,receivable:false)))]),
  const SizedBox(height:18),
  Row(children:[const Icon(Icons.folder_copy_rounded,color:gold,size:21),const SizedBox(width:8),const Expanded(child:Text('پرونده‌های مالی',style:TextStyle(color:gold,fontSize:16,fontWeight:FontWeight.w900))),TextButton.icon(onPressed:()=>_showNewDebtWindowMenu(parent),icon:const Icon(Icons.add_circle_outline,size:17),label:const Text('پرونده جدید',style:TextStyle(fontSize:10)))]),
  Wrap(spacing:7,children:[_parentFilterChip('همه',debtParentFilter=='همه',()=>setState(()=>debtParentFilter='همه')),_parentFilterChip('باز',debtParentFilter=='باز',()=>setState(()=>debtParentFilter='باز')),_parentFilterChip('تسویه‌شده',debtParentFilter=='تسویه‌شده',()=>setState(()=>debtParentFilter='تسویه‌شده'))]),
  const SizedBox(height:9),if(shown.isEmpty)empty('موردی برای نمایش وجود ندارد.'),...shown.map(_parentDebtWindowCard),
  const SizedBox(height:16),Row(children:[const Icon(Icons.history_rounded,color:gold,size:20),const SizedBox(width:7),const Expanded(child:Text('آخرین فعالیت‌ها',style:TextStyle(color:gold,fontSize:15,fontWeight:FontWeight.w900))),Text('${fa(activity.length.toString())} رویداد',style:const TextStyle(color:muted,fontSize:10))]),
  const SizedBox(height:8),if(activity.isEmpty)empty('هنوز فعالیت مالی ثبت نشده است.'),...activity.take(8).map(_parentActivityTile),const SizedBox(height:12),archive,
 ]))]))]);
}
Widget _parentInfoRow(IconData icon,String label,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[Icon(icon,color:muted,size:16),const SizedBox(width:8),Text(label,style:const TextStyle(color:muted,fontSize:10)),const Spacer(),Flexible(child:Text(value,textAlign:TextAlign.end,style:const TextStyle(fontSize:11,fontWeight:FontWeight.w600)))]));
Future<void> _showDebtAuditReport({Map<String,dynamic>? parent}) async {
 final global=parent==null;
 final parents=global?allDebtParents.where((x)=>!_isDebtCaseArchived(x)).toList():<Map<String,dynamic>>[parent];
 final debt=parents.fold<int>(0,(v,x)=>v+_netDebtCaseRemaining(x['caseId'].toString()));
 final credit=parents.fold<int>(0,(v,x)=>v+_netDebtCaseReceivableRemaining(x['caseId'].toString()));
 final net=calculateNetDebtReceivableBalance(debtRemaining:debt,receivableRemaining:credit);
 final entries=parents.expand((x)=>_caseItems(x['caseId'].toString())).toList();
 final open=entries.where((x)=>(x['amount'] as num)>(x['paid'] as num)).toList();
 final debts=open.where((x)=>!_isReceivableItem(x)).toList(),credits=open.where(_isReceivableItem).toList();
 int total(List<Map<String,dynamic>> rows,String key)=>rows.fold<int>(0,(v,x)=>v+(x[key] as num).round());
 final amount=total(entries,'amount'),paid=total(entries,'paid');
 final ids=entries.map((x)=>x['id']?.toString()??'').toSet();
 final events=history.where((h)=>ids.contains(h['id']?.toString())||ids.contains(h['source_entry_id']?.toString())).toList()..sort((a,b)=>(DateTime.tryParse(b['date']?.toString()??'')??DateTime(1970)).compareTo(DateTime.tryParse(a['date']?.toString()??'')??DateTime(1970)));
 final mix=<String,int>{'debt':debt,'receivable':credit};
 final labels=<String,String>{'debt':'مجموع بدهی باز','receivable':'مجموع طلب باز'};
 final colors=<String,Color>{'debt':Colors.redAccent,'receivable':Colors.lightGreenAccent};
 final values=<String,int>{},names=<String,String>{},chartColors=<String,Color>{};
 final refs=<String,Map<String,dynamic>>{};
 if(global){for(var i=0;i<parents.length;i++){final p=parents[i],id=p['caseId'].toString(),v=_debtCaseNetBalance(id).abs();if(v>0){values[id]=v;names[id]=_caseTitle(p);chartColors[id]=bankColors[i%bankColors.length];refs[id]=p;}}}
 else{for(final x in open){final id=x['id']?.toString()??'',v=((x['amount'] as num)-(x['paid'] as num)).round().clamp(0,1<<60).toInt();if(id.isNotEmpty&&v>0){final c=_isReceivableItem(x);values[id]=v;names[id]=(c?'طلب • ':'بدهی • ')+(x['title']?.toString()??'');chartColors[id]=c?Colors.lightGreenAccent:Colors.redAccent;}}}
 await Navigator.push<void>(context,MaterialPageRoute(builder:(rc)=>Scaffold(backgroundColor:bg,
 appBar:AppBar(backgroundColor:panel,title:Text(global?'گزارش کامل حسابرسی کل':'گزارش کامل '+_caseTitle(parent),maxLines:1,overflow:TextOverflow.ellipsis),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(rc))),
 body:ListView(padding:const EdgeInsets.all(14),children:[
 Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF302719),Color(0xFF17130D)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.5))),child:Column(children:[
 Text(global?'حسابرسی کل':'حسابرسی '+_caseTitle(parent),style:const TextStyle(fontSize:14,fontWeight:FontWeight.w900)),
 const SizedBox(height:8),Text(_signedNetAmount(net)+' تومان',style:TextStyle(color:_netBalanceColor(net),fontSize:26,fontWeight:FontWeight.w900)),
 Text(net>0?'طلب خالص':net<0?'بدهی خالص':'تسویه متقابل',style:TextStyle(color:_netBalanceColor(net),fontSize:11)),
 const SizedBox(height:10),Row(children:[Expanded(child:_parentBalanceMini('مجموع بدهی باز',debt,Colors.redAccent)),Container(width:1,height:35,color:Colors.white24),Expanded(child:_parentBalanceMini('مجموع طلب باز',credit,Colors.lightGreenAccent))])
 ])),
 if(parent!=null) ...[
  const SizedBox(height:12),
  Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF17130D)]),borderRadius:BorderRadius.circular(16),border:Border.all(color:gold.withOpacity(.4))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   const Text('مشخصات شخص',style:TextStyle(color:gold,fontSize:13,fontWeight:FontWeight.w900)),
   const SizedBox(height:8),
   _parentInfoRow(Icons.person_outline,'نام پرونده',_caseTitle(parent)),
   _parentInfoRow(Icons.account_balance_outlined,'بانک / محل ثبت',parent['bank']?.toString()??'بدون بانک'),
   _parentInfoRow(Icons.category_outlined,'دسته‌بندی',parent['category']?.toString()??'شخصی'),
   if((parent['reason']?.toString()??'').trim().isNotEmpty) _parentInfoRow(Icons.notes_rounded,'بابت',parent['reason'].toString()),
  ])),
 ],
 const SizedBox(height:15),Text(global?'تحلیل کل اشخاص':'تحلیل مالی '+_caseTitle(parent),style:const TextStyle(color:gold,fontSize:15,fontWeight:FontWeight.w900)),
 const SizedBox(height:8),GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,childAspectRatio:2.2,crossAxisSpacing:8,mainAxisSpacing:8,children:[
 _auditMetricTile('پرونده‌های مادر',parents.length,Icons.people_alt_outlined,gold),
 _auditMetricTile('پنجره‌های باز',open.length,Icons.folder_open,Colors.orangeAccent),
 _auditMetricTile('مجموع مبالغ ثبت‌شده',amount,Icons.account_balance_wallet_outlined,gold,money:true),
 _auditMetricTile('پرداخت / دریافت',paid,Icons.swap_horiz_rounded,Colors.lightBlueAccent,money:true),
 _auditMetricTile('موارد بدهی باز',debts.length,Icons.north_east,Colors.redAccent),
 _auditMetricTile('موارد طلب باز',credits.length,Icons.south_west,Colors.lightGreenAccent)
 ]),
 const SizedBox(height:16),const Text('نمودار ترکیب بدهی و طلب',style:TextStyle(fontSize:14,fontWeight:FontWeight.w900)),
 DonutBreakdown(values:mix,labels:labels,colors:colors,onSelect:(k){ScaffoldMessenger.of(rc).showSnackBar(SnackBar(content:Text((k=='debt'?'بدهی باز: ':'طلب باز: ')+cash(k=='debt'?debt:credit)+' تومان')));}),
 const SizedBox(height:15),Text(global?'نمودار خالص حسابرسی اشخاص':'نمودار مانده پنجره‌های مالی',style:const TextStyle(fontSize:14,fontWeight:FontWeight.w900)),
 if(values.isEmpty)empty('مانده بازی برای نمودار وجود ندارد.') else DonutBreakdown(values:values,labels:names,colors:chartColors,onSelect:(k){if(refs[k]!=null)_showDebtAuditReport(parent:refs[k]);else if(parents.isNotEmpty)showCaseDetails(parents.first);}),
 const SizedBox(height:16),Text(global?'فهرست اشخاص':'جزئیات پنجره‌های مالی',style:const TextStyle(fontSize:14,fontWeight:FontWeight.w900)),
 if(global)...parents.map((p){final id=p['caseId'].toString(),n=_debtCaseNetBalance(id);return CometGlowFrame(child:Card(color:panel,child:ListTile(leading:caseBankLogo(p['bank']?.toString()??'بدون بانک',_caseTitle(p),size:36),title:Text(_caseTitle(p)),subtitle:Text('بدهی: '+cash(_netDebtCaseRemaining(id))+' • طلب: '+cash(_netDebtCaseReceivableRemaining(id)),style:const TextStyle(color:muted,fontSize:10)),trailing:Text(_signedNetAmount(n),style:TextStyle(color:_netBalanceColor(n),fontWeight:FontWeight.bold,fontSize:11)),onTap:()=>_showDebtAuditReport(parent:p))));})
 else...open.map((x){final c=_isReceivableItem(x),a=(x['amount'] as num).round(),p=(x['paid'] as num).round(),due=DateTime.tryParse(x['due']?.toString()??'');return CometGlowFrame(child:Card(color:panel,child:ListTile(leading:Icon(c?Icons.call_received_rounded:Icons.payments_outlined,color:c?Colors.lightGreenAccent:Colors.redAccent),title:Text(x['title']?.toString()??''),subtitle:Text((c?'طلب':'بدهی')+' • '+(due==null?'—':jdate(due))+((x['reason']?.toString().trim().isNotEmpty??false)?' • بابت: '+x['reason'].toString():''),style:const TextStyle(color:muted,fontSize:10)),trailing:Text('مانده: '+cash(a-p),style:TextStyle(color:c?Colors.lightGreenAccent:Colors.redAccent,fontSize:10)),onTap:()=>showCaseDetails(parent))));}),
 const SizedBox(height:16),const Text('تاریخچه کامل تراکنش‌ها',style:TextStyle(fontSize:14,fontWeight:FontWeight.w900)),
 if(events.isEmpty)empty('تراکنشی ثبت نشده است.'),
 ...events.map((h){final d=DateTime.tryParse(h['date']?.toString()??'');return ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:const Icon(Icons.history,color:gold),title:Text(h['title']?.toString()??'رویداد مالی',style:const TextStyle(fontSize:11)),subtitle:Text(d==null?'':jdate(d)+' • '+d.toLocal().toString().substring(11,19),style:const TextStyle(color:muted,fontSize:10)),trailing:Text(cash((h['amount'] as num?)?.round()??0),style:const TextStyle(color:gold,fontSize:11)));}),
 const SizedBox(height:10),const Text('این گزارش تحلیلی و فقط‌خواندنی است.',style:TextStyle(color:muted,fontSize:10))
 ]))));
}
Widget _auditMetricTile(String label,int value,IconData icon,Color color,{bool money=false}) {
 return CometGlowFrame(
  color:color,
  radius:14,
  child:Container(
   padding:const EdgeInsets.all(10),
   decoration:BoxDecoration(
    color:panel,
    borderRadius:BorderRadius.circular(14),
    border:Border.all(color:color.withOpacity(.25)),
   ),
   child:Row(children:[
    Icon(icon,color:color,size:20),
    const SizedBox(width:8),
    Expanded(child:Column(
     mainAxisAlignment:MainAxisAlignment.center,
     crossAxisAlignment:CrossAxisAlignment.start,
     children:[
      Text(label,style:const TextStyle(color:muted,fontSize:9),maxLines:1,overflow:TextOverflow.ellipsis),
      const SizedBox(height:4),
      Text(money?cash(value):fa(value.toString()),style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w900),maxLines:1,overflow:TextOverflow.ellipsis),
     ],
    )),
   ]),
  ),
 );
}
Widget _globalDebtAuditCard(){
 final debt=_totalOpenParentDebt,receivable=_totalOpenParentReceivable,net=_totalNetParentAudit,color=_netBalanceColor(net);
 return SizedBox(height:92,width:double.infinity,child:CometGlowFrame(animation:widget.cometAnimation,color:_netPositionGlowColor(net),radius:16,child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(16),child:InkWell(onTap:()=>_showDebtAuditReport(),borderRadius:BorderRadius.circular(16),child:Container(width:double.infinity,height:92,padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF17130D),Color(0xFF111111)]),borderRadius:BorderRadius.circular(16),border:Border.all(color:gold.withOpacity(.65))),child:Column(mainAxisAlignment:MainAxisAlignment.center,mainAxisSize:MainAxisSize.min,children:[
 Row(children:[const Expanded(child:Text('حسابرسی کل',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w900))),Flexible(fit:FlexFit.loose,child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerRight,child:Text(_signedNetAmount(net)+' تومان',maxLines:1,softWrap:false,style:TextStyle(color:color,fontSize:18,fontWeight:FontWeight.w900)))),const SizedBox(width:4),const Icon(Icons.analytics_outlined,color:gold,size:17)]),
 const SizedBox(height:7),Row(crossAxisAlignment:CrossAxisAlignment.center,children:[Expanded(child:_parentBalanceMini('مجموع طلب باز',receivable,Colors.lightGreenAccent)),Container(width:1,height:34,color:Colors.white24),Expanded(child:_parentBalanceMini('مجموع بدهی باز',debt,Colors.redAccent))])
 ]))))));
}
Widget _parentBalanceMini(String label,int value,Color color)=>Padding(padding:const EdgeInsets.symmetric(horizontal:5),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[SizedBox(width:double.infinity,child:FittedBox(fit:BoxFit.scaleDown,child:Text(label,maxLines:1,softWrap:false,style:const TextStyle(color:muted,fontSize:9)))),const SizedBox(height:4),SizedBox(width:double.infinity,child:FittedBox(fit:BoxFit.scaleDown,child:Text(cash(value),maxLines:1,softWrap:false,style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w900))))]));
Widget _parentActionButton({required IconData icon,required String label,required String hint,required Color color,required VoidCallback onTap})=>CometGlowFrame(animation:widget.cometAnimation,color:color,radius:17,child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(17),child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(17),child:Container(padding:const EdgeInsets.symmetric(horizontal:8,vertical:13),decoration:BoxDecoration(gradient:LinearGradient(colors:[color.withOpacity(.23),const Color(0xFF151515)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:color.withOpacity(.85),width:1.2),boxShadow:[BoxShadow(color:color.withOpacity(.13),blurRadius:13)]),child:Row(children:[Container(width:42,height:42,decoration:BoxDecoration(color:color.withOpacity(.18),shape:BoxShape.circle,border:Border.all(color:color.withOpacity(.65))),child:Icon(icon,color:color,size:25)),const SizedBox(width:8),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:color,fontSize:11,fontWeight:FontWeight.w900)),const SizedBox(height:3),Text(hint,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:8))]))])))));
Widget _parentFilterChip(String label,bool selected,VoidCallback onTap)=>ChoiceChip(label:Text(label,style:TextStyle(fontSize:10,color:selected?bg:Colors.white70,fontWeight:FontWeight.w700)),selected:selected,onSelected:(_)=>onTap(),selectedColor:gold,backgroundColor:panel,side:BorderSide(color:selected?gold:Colors.white24),visualDensity:VisualDensity.compact);
Widget _parentDebtWindowCard(Map<String,dynamic> item) {
 final total=(item['amount'] as num).round();
 final paid=(item['paid'] as num).round();
 final left=(total-paid).clamp(0,1<<60).toInt();
 final receivable=_isReceivableItem(item);
 final done=left==0;
 final color=done?const Color(0xFF66B5FF):receivable?Colors.lightGreenAccent:Colors.redAccent;
 final events=_debtWindowTransactions(item);
 final created=DateTime.tryParse(item['createdAt']?.toString()??item['due']?.toString()??'')??DateTime.now();
 return CometGlowFrame(
  animation:widget.cometAnimation,color:color,radius:17,
  child:Container(
   margin:const EdgeInsets.only(bottom:9),
   decoration:BoxDecoration(
    color:const Color(0xFF1B1B1B),
    borderRadius:BorderRadius.circular(17),
    border:Border.all(color:color.withOpacity(.35)),
    boxShadow:[BoxShadow(color:Colors.black.withOpacity(.24),blurRadius:9,offset:const Offset(0,3))],
   ),
   child:Material(
    color:Colors.transparent,
    borderRadius:BorderRadius.circular(17),
    child:InkWell(
     onTap:()=>showCaseDetails(item),
     borderRadius:BorderRadius.circular(17),
     child:Padding(
      padding:const EdgeInsets.all(13),
      child:Column(children:[
       Row(children:[
        Container(width:38,height:38,decoration:BoxDecoration(color:color.withOpacity(.12),borderRadius:BorderRadius.circular(12)),child:Icon(receivable?Icons.south_west_rounded:Icons.north_east_rounded,color:color,size:21)),
        const SizedBox(width:9),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
         Text(item['title']?.toString()??'پرونده مالی',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w800)),
         Text('${receivable?'طلب':'بدهی'} • ${jdate(created)}',style:const TextStyle(color:muted,fontSize:9)),
         if((item['reason']?.toString()??'').trim().isNotEmpty)Text('بابت: ${item['reason']}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:9)),
        ])),
        Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),decoration:BoxDecoration(color:color.withOpacity(.12),borderRadius:BorderRadius.circular(20),border:Border.all(color:color.withOpacity(.35))),child:Text(done?'تسویه‌شده':paid>0?'پرداخت جزئی':'باز',style:TextStyle(color:color,fontSize:9,fontWeight:FontWeight.w800))),
       ]),
       const SizedBox(height:10),
       Row(children:[
        Expanded(child:Text('مانده ${receivable?'طلب':'بدهی'}',style:const TextStyle(color:muted,fontSize:10))),
        Text(cash(left),style:TextStyle(color:color,fontSize:14,fontWeight:FontWeight.w900)),
       ]),
       const SizedBox(height:7),
       ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total<=0?0:(paid/total).clamp(0.0,1.0),minHeight:6,color:color,backgroundColor:Colors.white10)),
       const SizedBox(height:7),
       Row(children:[
        Text('مبلغ اولیه: ${cash(total)}',style:const TextStyle(color:muted,fontSize:9)),
        const Spacer(),
        Text('${fa(events.length.toString())} تراکنش',style:const TextStyle(color:muted,fontSize:9)),
        const Icon(Icons.chevron_left,color:muted,size:17),
       ]),
      ]),
     ),
    ),
   ),
  ),
 );
}
Widget _parentActivityTile(Map<String,dynamic> event) {
 final transactionItem=items.firstWhere((item)=>item['id']?.toString()==event['id']?.toString(),orElse:()=> <String,dynamic>{});
 final canManage=transactionItem.isNotEmpty&&isSimpleDebtTransaction(event);
 final date=DateTime.tryParse(event['date']?.toString()??'')??DateTime.now();
 final reversed=event['reversed_at']!=null;
 final title=event['title']?.toString()??'فعالیت مالی';
 final isCollection=event['direction']=='receivable'||title.contains('دریافت');
 final color=reversed?muted:isCollection?Colors.lightGreenAccent:Colors.redAccent;
 final amount=(event['amount'] as num?)?.round()??0;
 final time=event['time']?.toString()??'${fa(date.hour.toString().padLeft(2,'0'))}:${fa(date.minute.toString().padLeft(2,'0'))}:${fa(date.second.toString().padLeft(2,'0'))}';
 return CometGlowFrame(
  animation:widget.cometAnimation,color:color,radius:13,
  child:Container(
   margin:const EdgeInsets.only(bottom:7),
   padding:const EdgeInsets.symmetric(horizontal:11,vertical:10),
   decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(13),border:Border.all(color:color.withOpacity(.18))),
   child:Row(children:[
    Icon(reversed?Icons.history_rounded:isCollection?Icons.south_west_rounded:Icons.north_east_rounded,color:color,size:20),
    const SizedBox(width:9),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(title,style:const TextStyle(fontSize:10,fontWeight:FontWeight.w700)),
     Text('${jdate(date)} • ${time}',style:const TextStyle(color:muted,fontSize:9)),
     if((event['reason']?.toString()??'').trim().isNotEmpty) Text('بابت: ${event['reason']}',style:const TextStyle(color:muted,fontSize:9)),
    ])),
    if(canManage)PopupMenuButton<String>(tooltip:'مدیریت تراکنش',onSelected:(action){if(action=='edit')_editDebtTransaction(transactionItem,event,fromCaseDetails:false);if(action=='reverse')_reverseDebtTransaction(transactionItem,event,fromCaseDetails:false);},itemBuilder:(menuContext)=>const [PopupMenuItem(value:'edit',child:Text('ویرایش تراکنش')),PopupMenuItem(value:'reverse',child:Text('بازگشت تراکنش'))],icon:const Icon(Icons.more_vert,color:gold,size:19)),
    Text(reversed?'لغو':cash(amount),style:TextStyle(color:color,fontSize:11,fontWeight:FontWeight.w900)),
   ]),
  ),
 );
}
Widget bankDebtRailTab(Map<String,dynamic> item,bool selected){
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank),glowColor=_netPositionGlowColor(_debtCaseNetBalance(caseId));
  final card=Container(padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(color:selected?glowColor.withOpacity(.12):panel,borderRadius:BorderRadius.circular(14)),child:Column(mainAxisSize:MainAxisSize.min,children:[
   Container(width:43,height:43,decoration:BoxDecoration(color:color.withOpacity(.2),borderRadius:BorderRadius.circular(13),border:Border.all(color:color.withOpacity(.55))),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),
   const SizedBox(height:6),Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,color:selected?glowColor:Colors.white70))),
   const SizedBox(height:5),Text(fa(count.toString()),style:const TextStyle(color:gold,fontSize:10)),
   IconButton(tooltip:'اشتراک‌گذاری پرونده',visualDensity:VisualDensity.compact,padding:EdgeInsets.zero,constraints:const BoxConstraints.tightFor(width:24,height:24),onPressed:()=>_shareCase(item),icon:const Icon(Icons.share_rounded,color:gold,size:15)),
  ]));
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedDebtBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'بدهی'),child:CometGlowFrame(animation:widget.cometAnimation,color:glowColor,radius:16,strokeWidth:selected?2.4:1.7,child:Container(padding:EdgeInsets.all(selected?2:1),decoration:BoxDecoration(borderRadius:BorderRadius.circular(16),border:selected?null:Border.all(color:color.withOpacity(.3))),child:Container(decoration:BoxDecoration(color:selected?const Color(0xFF211B10):panel,borderRadius:BorderRadius.circular(14)),child:card)))));
}
 String bankMark(String bank) {
  const marks={'بدون بانک':'—','بانک ملی':'مل','بانک ملت':'مت','بانک تجارت':'تج','بانک سپه':'سپ','بانک صادرات':'صا','بانک رفاه':'رف','بانک مسکن':'مس','بانک کشاورزی':'کش','بانک پاسارگاد':'پا','بانک پارسیان':'پر','بانک سامان':'سا','بانک اقتصاد نوین':'ان','بانک شهر':'شه','بانک دی':'دی','بانک آینده':'آی','بانک گردشگری':'گر','بانک سینا':'سی','بانک سرمایه':'سر','بانک کارآفرین':'کا','بانک خاورمیانه':'خم','بانک قرض‌الحسنه مهر ایران':'مه','بانک قرض‌الحسنه رسالت':'رس','پست بانک ایران':'پب','بانک توسعه تعاون':'تت','بانک صنعت و معدن':'صم','بانک توسعه صادرات':'تص'};
  return marks[bank]??(bank.length>2?bank.substring(0,2):bank);
 }
 Widget bankRailTab(Map<String,dynamic> item,bool selected) {
  final bank=item['bank']?.toString()??'بدون بانک';
  final caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
  final color=bankColor(bank);
  return Padding(
   padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),
   child:InkWell(
    borderRadius:BorderRadius.circular(17),
    onTap:()=>setState(()=>selectedInstallmentBank=caseId),
    onLongPress:()=>_showBankTabMenu(caseId,'قسط'),
    child:CometGlowFrame(
     animation:widget.cometAnimation,color:selected?gold:color,radius:17,
     child:AnimatedContainer(
      duration:const Duration(milliseconds:190),
      curve:Curves.easeOutCubic,
      padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),
      decoration:BoxDecoration(
       gradient:LinearGradient(
        begin:Alignment.topLeft,end:Alignment.bottomRight,
        colors:selected?[const Color(0xFF5A4724),const Color(0xFF292116)]:[const Color(0xFF292929),const Color(0xFF171717)],
       ),
       borderRadius:BorderRadius.circular(17),
       border:Border.all(color:selected?gold.withOpacity(.95):color.withOpacity(.28),width:selected?1.5:1),
       boxShadow:[BoxShadow(color:selected?gold.withOpacity(.22):Colors.black.withOpacity(.45),blurRadius:selected?13:7,offset:Offset(0,selected?4:3))],
      ),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
       Container(
        width:43,height:43,
        decoration:BoxDecoration(
         gradient:LinearGradient(colors:[color.withOpacity(.85),color.withOpacity(.28)]),
         borderRadius:BorderRadius.circular(14),
         border:Border.all(color:Colors.white.withOpacity(.18)),
         boxShadow:[BoxShadow(color:color.withOpacity(.20),blurRadius:8,offset:const Offset(0,3))],
        ),
        child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43)),
       ),
       const SizedBox(height:7),
       Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,fontWeight:selected?FontWeight.bold:FontWeight.w500,color:selected?gold:Colors.white70,height:1.2)),
       const SizedBox(height:6),
       Container(
        padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),
        decoration:BoxDecoration(color:count>0?gold.withOpacity(.16):Colors.white10,borderRadius:BorderRadius.circular(20)),
        child:Text(fa(count.toString()),style:TextStyle(fontSize:10,color:count>0?gold:muted,fontWeight:FontWeight.bold)),
       ),
       IconButton(tooltip:'اشتراک‌گذاری پرونده',visualDensity:VisualDensity.compact,padding:EdgeInsets.zero,constraints:const BoxConstraints.tightFor(width:24,height:24),onPressed:()=>_shareCase(item),icon:const Icon(Icons.share_rounded,color:gold,size:15)),
      ]),
     ),
    ),
   ),
  );
 }
 Widget bankMetric(String label,int value) => Expanded(child:CometGlowFrame(animation:widget.cometAnimation,color:gold,radius:12,child:Container(padding:const EdgeInsets.symmetric(horizontal:5,vertical:10),decoration:BoxDecoration(color:Colors.black.withOpacity(.20),borderRadius:BorderRadius.circular(12)),child:Column(children:[Text(label,style:const TextStyle(color:Colors.white60,fontSize:10),textAlign:TextAlign.center),const SizedBox(height:5),Text(cash(value),style:const TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis)]))));
 Widget bankInstallmentListing(){
  final available=installmentCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[sadiPageHeader('پرونده اقساط','مدیریت هوشمند پرونده‌ها و پرداخت‌ها',trailing:const Icon(Icons.event_note_rounded,color:gold,size:25)),empty('هنوز قسطی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedInstallmentBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId)..sort((a,b){final ad=(a['paid'] as num)>=(a['amount'] as num),bd=(b['paid'] as num)>=(b['amount'] as num);if(ad!=bd)return ad?1:-1;return DateTime.parse(a['due']).compareTo(DateTime.parse(b['due']));});
  final ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  final total=bankItems.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paidAmount=bankItems.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round()),left=bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt()),openCount=bankItems.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
  return Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(14,12,14,10),child:sadiPageHeader('پرونده اقساط','مدیریت هوشمند پرونده‌ها و پرداخت‌ها',trailing:IconButton(tooltip:'نمای کلی بانک‌ها',onPressed:_openInstallmentBanksOverview,icon:const Icon(Icons.account_balance_rounded,color:gold,size:25)))),
   Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankRailTab(item,item['caseId'].toString()==caseId)).toList())),
    Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
     CometGlowFrame(animation:widget.cometAnimation,color:gold,radius:19,child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(19),border:Border.all(color:gold.withOpacity(.38)),boxShadow:[BoxShadow(color:gold.withOpacity(.08),blurRadius:15,offset:const Offset(0,5))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[caseBankLogo(bank,_caseTitle(selected),size:42),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),Text(bank,style:const TextStyle(color:muted,fontSize:10))])),Text(fa(bankItems.length.toString())+' قسط',style:const TextStyle(color:gold,fontSize:11)),IconButton(tooltip:'اشتراک‌گذاری پرونده',onPressed:()=>_shareCase(selected),icon:const Icon(Icons.share_rounded,color:gold))]),
      const SizedBox(height:14),Row(children:[bankMetric('مجموع اقساط',total),const SizedBox(width:6),bankMetric('پرداخت‌شده',paidAmount),const SizedBox(width:6),bankMetric('مانده',left)]),
      const SizedBox(height:12),Row(children:[const Icon(Icons.bar_chart_rounded,color:gold,size:17),const SizedBox(width:6),const Text('نمودار میله‌ای اقساط این پرونده',style:TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold))]),const SizedBox(height:6),MiniInstallmentBars(items:bankItems,onTap:()=>_openCaseFromChart(caseId,'قسط')),
      const SizedBox(height:9),Row(children:[const Icon(Icons.pending_actions,color:gold,size:15),const SizedBox(width:5),Text(fa(openCount.toString())+' قسط باز',style:const TextStyle(color:Colors.white70,fontSize:11)),const Spacer(),Text(fa(payments.length.toString())+' تراکنش',style:const TextStyle(color:muted,fontSize:10))]),
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده')))
     ]))),
     const SizedBox(height:16),Row(children:[const Expanded(child:Text('اقساط این پرونده',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text(fa(bankItems.length.toString())+' مورد',style:const TextStyle(color:muted,fontSize:11))]),
     const SizedBox(height:8),...bankItems.map(tile),
     const SizedBox(height:13),const Text('دفتر حسابرسی پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:14)),
     if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
     ...payments.map((h)=>ListTile(dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:5),leading:Icon(h['reversed_at']!=null?Icons.history:Icons.receipt_long,color:h['reversed_at']!=null?muted:gold,size:19),title:Text(h['title']?.toString()??'پرداخت قسط',style:const TextStyle(fontSize:12)),subtitle:Text(_paymentHistoryDescription(h),style:const TextStyle(color:muted,fontSize:10)),trailing:Text(h['reversed_at']!=null?'لغوشده':cash((h['amount'] as num).round()),style:TextStyle(color:h['reversed_at']!=null?muted:gold,fontSize:11))))
    ]))
   ]))
  ]);
 }
 Widget tile(Map<String,dynamic> x){
 final total=(x['amount'] as num).round(),p=(x['paid'] as num).round(),left=total-p,d=DateTime.parse(x['due']);
 final now=DateTime.now(),today=DateTime(now.year,now.month,now.day),due=DateTime(d.year,d.month,d.day);
 final activity=_debtWindowActivity(x);
 final days=due.difference(today).inDays,done=left<=0,late=!done&&days<0;
 final urgency=Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
 final bank=x['bank']?.toString()??'بدون بانک';
 final dueText=days==0?'امروز، موعد پرداخت':days>0?(fa(days.toString())+' روز تا سررسید'):(fa((-days).toString())+' روز تأخیر');
 final isInstallment=x['type']=='قسط',isReceivable=_isReceivableItem(x),glowColor=done?Colors.lightBlueAccent:isReceivable?Colors.lightGreenAccent:isInstallment?gold:Colors.redAccent;
 return CometGlowFrame(animation:widget.cometAnimation,color:glowColor,radius:19,child:Container(
  margin:const EdgeInsets.only(bottom:11),
  decoration:BoxDecoration(
   borderRadius:BorderRadius.circular(19),
   gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:isInstallment?[const Color(0xFF29251D),const Color(0xFF171A22),const Color(0xFF101319)]:[const Color(0xFF202633),const Color(0xFF151922),const Color(0xFF101319)]),
   border:Border.all(color:isInstallment?gold.withOpacity(.34):Colors.white.withOpacity(.13)),
   boxShadow:[BoxShadow(color:(isInstallment?gold:Colors.blueGrey).withOpacity(.10),blurRadius:15,offset:const Offset(0,5)),const BoxShadow(color:Colors.black54,blurRadius:7,offset:Offset(0,3))],
  ),
  child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(19),child:InkWell(
   borderRadius:BorderRadius.circular(19),
   onTap:()=>showCaseDetails(x),
   child:Container(
    decoration:BoxDecoration(
     borderRadius:BorderRadius.circular(19),
     gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Colors.white.withOpacity(.055),Colors.transparent,gold.withOpacity(isInstallment ? .035 : .012)]),
    ),
    child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
     Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(x['title'],style:const TextStyle(fontWeight:FontWeight.bold)),
      Row(children:[Icon(Icons.account_balance,size:14,color:bankColor(bank)),const SizedBox(width:4),Text(bank+' • '+(x['category']??'شخصی'),style:const TextStyle(color:muted,fontSize:11))]),
      Text('سررسید '+jdate(d),style:const TextStyle(color:muted,fontSize:11)),
      if(!isInstallment)Text('آخرین فعالیت: '+jdate(activity)+' • '+fa(activity.hour.toString().padLeft(2,'0'))+':'+fa(activity.minute.toString().padLeft(2,'0'))+':'+fa(activity.second.toString().padLeft(2,'0')),style:const TextStyle(color:muted,fontSize:10))
     ])),Text(done?'تسویه':late?'معوق':'باز',style:TextStyle(color:done?Colors.green:late?Colors.redAccent:gold))]),
     const SizedBox(height:10),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('کل: '+cash(total),style:const TextStyle(color:muted,fontSize:11)),Text((isReceivable?'مانده طلب: ':'مانده بدهی: ')+cash(left),style:TextStyle(color:isReceivable?Colors.lightGreenAccent:isInstallment?gold:Colors.redAccent,fontSize:12,fontWeight:FontWeight.w700))]),
     const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:p/total,minHeight:5,color:isReceivable?Colors.lightGreenAccent:isInstallment?gold:Colors.redAccent,backgroundColor:Colors.white10)),
     if(!done)...[const SizedBox(height:9),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:days<=0?1:1-(days/30).clamp(0.0,1.0),minHeight:6,color:days<=0?Colors.redAccent:urgency,backgroundColor:Colors.white10)),Align(alignment:Alignment.centerRight,child:Text(dueText,style:TextStyle(color:days<=1?Colors.redAccent:urgency,fontSize:11,fontWeight:FontWeight.w600)))],
     Row(mainAxisAlignment:MainAxisAlignment.end,children:[
      IconButton(tooltip:'ویرایش همین مورد',visualDensity:VisualDensity.compact,onPressed:()=>editItem(x),icon:const Icon(Icons.edit_rounded,size:19,color:gold)),
      if(isInstallment)IconButton(tooltip:'ویرایش پرونده اقساط',visualDensity:VisualDensity.compact,onPressed:()=>editCase(x),icon:const Icon(Icons.edit_note_rounded,size:21,color:gold)),
      PopupMenuButton<String>(tooltip:'سایر عملیات',onSelected:(v){if(v=='delete_item')deleteItem(x);if(v=='details')showCaseDetails(x);if(v=='case_menu'&&isInstallment)_showBankTabMenu(x['caseId'].toString(),x['type'].toString());if(v=='reverse_payment')_reversePaymentForItem(x);},itemBuilder:(c)=>[const PopupMenuItem(value:'details',child:Text('جزئیات کامل پرونده')),if(isInstallment)const PopupMenuItem(value:'reverse_payment',child:Text('لغو ثبت یک تراکنش پرداخت')),const PopupMenuItem(value:'delete_item',child:Text('حذف فقط همین مورد')),if(isInstallment)const PopupMenuItem(value:'case_menu',child:Text('مدیریت پرونده اقساط'))],icon:const Icon(Icons.more_vert,color:muted,size:20)),
      if(!done&&isInstallment)IconButton(tooltip:'ثبت پرداخت قسط',visualDensity:VisualDensity.compact,onPressed:()=>payFor(x),icon:const Icon(Icons.payments_outlined,size:19,color:Colors.white70)),
     ])
    ])),
   ),
  )),
 ));
 }
Future<void> showBankSummary(String bank, String type) async {
  final bankItems = items.where((x) =>
   x['type'] == type && (x['bank']?.toString() ?? 'بدون بانک') == bank
  ).toList()..sort((a,b) => DateTime.parse(a['due'].toString()).compareTo(DateTime.parse(b['due'].toString())));
  final ids = bankItems.map((x) => x['id'].toString()).toSet();
  final payments = history.where((h) => ids.contains(h['id']?.toString())).toList()
   ..sort((a,b) => DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  final total = bankItems.fold<int>(0, (s,x) => s + (x['amount'] as num).round());
  final paidAmount = bankItems.fold<int>(0, (s,x) => s + (x['paid'] as num).round());
  final left = bankItems.fold<int>(0, (s,x) => s + ((x['amount'] as num).round() - (x['paid'] as num).round()).clamp(0,1<<60));
  await showDialog<void>(
   context: context,
   builder: (dc) => CometGlowFrame(child:AlertDialog(
    backgroundColor: panel,
    title: Text('خلاصه پرونده $bank'),
    content: SizedBox(
     width: double.maxFinite,
     child: SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
       Text(type == 'قسط' ? 'پرونده اقساط' : 'پرونده بدهی‌ها', style: const TextStyle(color: gold,fontWeight: FontWeight.bold)),
       const SizedBox(height: 10),
       Text('تعداد پرونده‌ها: ${fa(bankItems.length.toString())}'),
       Text('مجموع مبلغ: ${cash(total)}'),
       Text('پرداخت‌شده: ${cash(paidAmount)}'),
       Text('مانده: ${cash(left)}',style: const TextStyle(color: gold,fontWeight: FontWeight.bold)),
       const Divider(height: 22),
       const Text('جزئیات ثبت‌ها',style: TextStyle(fontWeight: FontWeight.bold)),
       if(bankItems.isEmpty) const Text('موردی ثبت نشده است.',style: TextStyle(color: muted)),
       ...bankItems.map((x) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(x['title'].toString()),
        subtitle: Text('سررسید: ${jdate(DateTime.parse(x['due'].toString()))}'),
        trailing: Text(cash(((x['amount'] as num).round() - (x['paid'] as num).round()).clamp(0,1<<60)),
         style: const TextStyle(color: gold,fontSize: 11)),
       )),
       const Divider(height: 22),
       const Text('تاریخچه پرداخت‌ها',style: TextStyle(fontWeight: FontWeight.bold)),
       if(payments.isEmpty) const Text('پرداختی ثبت نشده است.',style: TextStyle(color: muted)),
       ...payments.map((h) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(h['title'].toString()),
        subtitle: Text(_paymentHistoryDescription(h)),
        trailing: Text(h['reversed_at']!=null?'لغوشده':cash((h['amount'] as num).round()),style: TextStyle(color: h['reversed_at']!=null?muted:gold,fontSize: 11)),
       )),
      ]),
     ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('بستن'))],
   )),
  );
 }

 List<Map<String,dynamic>> get filteredReportPayments {
  final now=DateTime.now();
  DateTime? from;
  DateTime? until;
  if(reportPeriod=='ماه جاری') { from=DateTime(now.year,now.month); until=DateTime(now.year,now.month+1); }
  else if(reportPeriod=='ماه قبل') { from=DateTime(now.year,now.month-1); until=DateTime(now.year,now.month); }
  else if(reportPeriod=='سال جاری') { from=DateTime(now.year); until=DateTime(now.year+1); }
  final rows=<Map<String,dynamic>>[];
  for(final h in activePaymentHistory) {
   final date=DateTime.tryParse(h['date']?.toString()??'');
   if(date==null) continue;
   if(from!=null && date.isBefore(from)) continue;
   if(until!=null && !date.isBefore(until)) continue;
   rows.add(h);
  }
  rows.sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  return rows;
 }
 List<({DateTime month,int total})> get recentMonthlyPayments {
  final now=DateTime.now();
  final result=<({DateTime month,int total})>[];
  for(var offset=5;offset>=0;offset--) {
   final month=DateTime(now.year,now.month-offset);
   final total=activePaymentHistory.fold<int>(0,(sum,h) {
    final date=DateTime.tryParse(h['date']?.toString()??'');
    if(date==null || date.year!=month.year || date.month!=month.month) return sum;
    return sum+((h['amount'] as num?)?.round()??0);
   });
   result.add((month:month,total:total));
  }
  return result;
 }
 Widget report(){
  int sumType(String t)=>items.where((x)=>x['type']==t&&(t!='بدهی'||!_isReceivableItem(x))).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  int sumCat(String t)=>items.where((x)=>x['category']==t&&!_isReceivableItem(x)).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  List<Map<String,dynamic>> casesFor(String type)=>type=='قسط'?installmentCases:allDebtParents;
  Map<String,int> byCase(String type){
   final result=<String,int>{};
   for(final item in casesFor(type)){
    final id=item['caseId'].toString();
    final caseItems=_caseItems(id).where((x)=>type=='طلب'?_isReceivableItem(x):type=='بدهی'?!_isReceivableItem(x):true);
    final value=caseItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt());
    if(value>0)result[id]=value;
   }
   return result;
  }
  Map<String,String> caseLabels(String type){
   final result=<String,String>{};
   final cases=casesFor(type),counts=<String,int>{};
   final totals=<String,int>{};
   for(final item in cases){
    final base='${_caseTitle(item)} • ${item['bank']??'بدون بانک'}';
    totals[base]=(totals[base]??0)+1;
   }
   for(final item in cases){
    final base='${_caseTitle(item)} • ${item['bank']??'بدون بانک'}';
    counts[base]=(counts[base]??0)+1;
    final suffix=(totals[base]??0)>1?' • پرونده ${fa(counts[base].toString())}':'';
    result[item['caseId'].toString()]=base+suffix;
   }
   return result;
  }
  Map<String,Color> caseColors(String type){
   final result=<String,Color>{};final cases=casesFor(type);
   for(var i=0;i<cases.length;i++)result[cases[i]['caseId'].toString()]=bankColors[i%bankColors.length];
   return result;
  }
  final payments=filteredReportPayments;
  final periodPaid=payments.fold<int>(0,(s,h)=>s+((h['amount'] as num?)?.round()??0));
  final monthly=recentMonthlyPayments;
  final maxMonth=monthly.fold<int>(1,(m,x)=>x.total>m?x.total:m);
  String periodLabel=reportPeriod=='همه'?'تمام سوابق':reportPeriod;
  return ListView(padding:const EdgeInsets.all(18),children:[
   const Text('گزارش مالی',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
   Text('وضعیت فعلی تا ${jdate(DateTime.now())}',style:const TextStyle(color:muted,fontSize:12)),
   const SizedBox(height:14),
   Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14),border:Border.all(color:gold.withOpacity(.22))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('بازه گزارش پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:13)),
    const SizedBox(height:8),
    DropdownButtonFormField<String>(
     value:reportPeriod,
     isExpanded:true,
     decoration:const InputDecoration(contentPadding:EdgeInsets.symmetric(horizontal:12,vertical:8),border:OutlineInputBorder()),
     items:const ['همه','ماه جاری','ماه قبل','سال جاری'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
     onChanged:(v){if(v!=null)setState(()=>reportPeriod=v);},
    ),
    const SizedBox(height:7),
    Text('مبالغ پرداختی و فهرست تراکنش‌ها بر اساس تاریخ واقعی پرداخت فیلتر می‌شوند؛ مانده بدهی‌ها وضعیت امروز است.',style:const TextStyle(color:muted,fontSize:10,height:1.6)),
   ])),
   const SizedBox(height:14),
   reportCard('مانده کل بدهی‌ها • وضعیت فعلی',remaining),
   reportCard('مانده اقساط • وضعیت فعلی',sumType('قسط')),
   Material(color:Colors.transparent,child:InkWell(onTap:()=>_showDebtAuditReport(),borderRadius:BorderRadius.circular(14),child:Padding(padding:const EdgeInsets.only(top:12,bottom:3),child:Row(children:[const Expanded(child:Text('حسابرسی کل • گزارش کامل و نمودارها',style:TextStyle(color:gold,fontSize:14,fontWeight:FontWeight.w900))),Text(_signedNetAmount(_totalNetParentAudit),style:TextStyle(color:_netBalanceColor(_totalNetParentAudit),fontWeight:FontWeight.w900)),const Icon(Icons.chevron_left,color:gold)])))),
   reportCard('مجموع بدهی باز همه اشخاص',_totalOpenParentDebt),
   reportCard('مجموع طلب باز همه اشخاص',_totalOpenParentReceivable),
   Material(color:Colors.transparent,child:InkWell(onTap:()=>_showDebtAuditReport(),borderRadius:BorderRadius.circular(14),child:reportNetCard('مجموع خالص حسابرسی همه اشخاص',_totalNetParentAudit))),
   reportCard('پرداخت در بازه $periodLabel',periodPaid),
   Padding(padding:const EdgeInsets.only(top:8),child:Text('${fa(payments.length.toString())} تراکنش در این بازه',style:const TextStyle(color:muted,fontSize:11))),
   const SizedBox(height:18),
   const Text('روند پرداخت شش ماه اخیر',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
   const SizedBox(height:8),
   Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15)),child:Column(children:monthly.map((m){
    final ratio=(m.total/maxMonth).clamp(0.0,1.0);
    final label=' ${fa(m.month.month.toString().padLeft(2,'0'))} / ${fa(m.month.year.toString())}';
    return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
     SizedBox(width:76,child:Text(label,style:const TextStyle(color:muted,fontSize:10))),
     Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:ratio,minHeight:10,color:gold,backgroundColor:Colors.white10))),
     const SizedBox(width:8),
     SizedBox(width:92,child:Text(cash(m.total),textAlign:TextAlign.end,style:const TextStyle(fontSize:10,color:gold))),
    ]));
   }).toList())),
   const SizedBox(height:18),
   const Text('تفکیک مانده حساب‌ها • وضعیت فعلی',style:TextStyle(fontWeight:FontWeight.bold)),
   reportCard('شخصی',sumCat('شخصی')),
   reportCard('کاری',sumCat('کاری')),
   const SizedBox(height:16),
   const Text('پرونده‌های اقساط • لمس نام برای مشاهده جزئیات کامل',style:TextStyle(fontWeight:FontWeight.bold)),
    ...installmentCases.map((item)=>ListTile(contentPadding:EdgeInsets.zero,leading:caseBankLogo(item['bank']?.toString()??'بدون بانک',_caseTitle(item),size:34),title:Text(_caseTitle(item),style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text(item['bank']?.toString()??'بدون بانک',style:const TextStyle(color:muted,fontSize:11)),trailing:const Icon(Icons.chevron_left,color:gold),onTap:()=>showCaseDetails(item))),
    const Text('پرونده‌های بدهی • لمس نام برای مشاهده جزئیات کامل',style:TextStyle(fontWeight:FontWeight.bold)),
    ...allDebtParents.where((item)=>!_isDebtCaseArchived(item)).map((item)=>ListTile(contentPadding:EdgeInsets.zero,leading:caseBankLogo(item['bank']?.toString()??'بدون بانک',_caseTitle(item),size:34),title:Text(_caseTitle(item),style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text(item['bank']?.toString()??'بدون بانک',style:const TextStyle(color:muted,fontSize:11)),trailing:const Icon(Icons.chevron_left,color:gold),onTap:()=>showCaseDetails(item))),
    const Text('تفکیک مانده هر پرونده اقساط • بدون ادغام بانک‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('قسط'),labels:caseLabels('قسط'),colors:caseColors('قسط'),onSelect:(caseId)=>_openCaseFromChart(caseId,'قسط')),
   const SizedBox(height:16),
   const Text('تفکیک مانده هر پرونده بدهی • بدون ادغام نام‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('بدهی'),labels:caseLabels('بدهی'),colors:caseColors('بدهی'),onSelect:(caseId)=>_openCaseFromChart(caseId,'بدهی')),
   const SizedBox(height:12),
   const Text('تفکیک مانده طلب هر پرونده',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('طلب'),labels:caseLabels('طلب'),colors:caseColors('طلب'),onSelect:(caseId)=>_openCaseFromChart(caseId,'بدهی')),
   Row(children:[const Expanded(child:Text('تاریخچه پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text('${fa(payments.length.toString())} مورد',style:const TextStyle(color:muted,fontSize:10))]),
   if(payments.isEmpty)empty('در این بازه پرداختی ثبت نشده است.'),
   ...payments.map((h)=>ListTile(
    dense:true,
    leading:const Icon(Icons.check_circle_outline,color:gold),
    title:Text(h['title']?.toString()??'پرداخت'),
    subtitle:Text(_paymentHistoryDescription(h)),
    trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:12)),
   )),
  ]);
 }
 Widget reportNetCard(String title,int value)=>Padding(padding:const EdgeInsets.only(top:9),child:sadiGlassPanel(Row(children:[Expanded(child:Text(title,style:const TextStyle(color:muted,fontSize:11,fontWeight:FontWeight.w700))),const SizedBox(width:8),Flexible(child:Text(_signedNetAmount(value),textAlign:TextAlign.end,style:TextStyle(color:_netBalanceColor(value),fontWeight:FontWeight.w900,fontSize:13)))]),padding:const EdgeInsets.symmetric(horizontal:15,vertical:14),radius:17));
 Widget reportCard(String t,num n)=>Padding(padding:const EdgeInsets.only(top:9),child:sadiGlassPanel(Row(children:[Expanded(child:Text(t,style:const TextStyle(color:muted,fontSize:11,fontWeight:FontWeight.w600))),const SizedBox(width:8),Flexible(child:Text(cash(n),textAlign:TextAlign.end,style:const TextStyle(color:gold,fontWeight:FontWeight.w900,fontSize:12)))]),padding:const EdgeInsets.symmetric(horizontal:15,vertical:14),radius:17));
 Widget empty(String t)=>Padding(padding:const EdgeInsets.only(top:10),child:sadiGlassPanel(Row(children:[const Icon(Icons.inbox_outlined,color:gold,size:21),const SizedBox(width:10),Expanded(child:Text(t,textAlign:TextAlign.center,style:const TextStyle(color:muted,fontSize:11,height:1.6)))]),padding:const EdgeInsets.all(20),radius:18));
}

class DonutBreakdown extends StatefulWidget {
 final Map<String,int> values;
 final Map<String,String> labels;
 final Map<String,Color> colors;
 final ValueChanged<String> onSelect;
 const DonutBreakdown({super.key,required this.values,this.labels=const {},this.colors=const {},required this.onSelect});
 @override State<DonutBreakdown> createState()=>_DonutBreakdownState();
}
class _DonutBreakdownState extends State<DonutBreakdown>{
 String? selectedBank;
 @override
 Widget build(BuildContext context) {
  final values=widget.values;
  final onSelect=widget.onSelect;
  final entries = values.entries.where((e)=>e.value>0).toList()
   ..sort((a,b)=>b.value.compareTo(a.value));
  final total = entries.fold<int>(0,(s,e)=>s+e.value);
  if(total==0) return const Padding(
   padding: EdgeInsets.all(14),
   child: Text('اطلاعاتی برای نمایش نمودار وجود ندارد.',style: TextStyle(color:muted,fontSize:12)),
  );
  return ClipRRect(
   borderRadius: BorderRadius.circular(20),
   child: BackdropFilter(
    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
    child: Container(
     margin: const EdgeInsets.only(top:10),
     padding: const EdgeInsets.all(14),
     decoration: BoxDecoration(
      color: Colors.white.withOpacity(0.055),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white.withOpacity(0.16), width: 1),
      gradient: LinearGradient(
       begin: Alignment.topLeft,
       end: Alignment.bottomRight,
       colors: [
        Colors.white.withOpacity(0.13),
        Colors.white.withOpacity(0.035),
        gold.withOpacity(0.045),
       ],
      ),
      boxShadow: [
       BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 22, offset: const Offset(0, 8)),
       BoxShadow(color: gold.withOpacity(0.045), blurRadius: 18, spreadRadius: -4),
      ],
     ),
     child: Column(children:[
    LayoutBuilder(builder:(context,constraints) {
     const chartHeight = 180.0;
     return SizedBox(
      width: constraints.maxWidth,
      height: chartHeight,
      child: GestureDetector(
       behavior: HitTestBehavior.opaque,
       onTapUp:(details) {
        final center = Offset(constraints.maxWidth/2,chartHeight/2);
        final dx = details.localPosition.dx-center.dx;
        final dy = details.localPosition.dy-center.dy;
        final radius = math.sqrt(dx*dx+dy*dy);
        if(radius<55 || radius>90) return;
        final angle = (math.atan2(dy,dx)+math.pi/2+math.pi*2)%(math.pi*2);
        var cursor = 0.0;
        for(final entry in entries) {
         final sweep = entry.value/total*math.pi*2;
         if(angle>=cursor && angle<cursor+sweep) {
          setState(()=>selectedBank=entry.key);
          onSelect(entry.key);
          break;
         }
         cursor += sweep;
        }
       },
       child: CustomPaint(
        painter: DonutPainter(
         entries.map((e)=>e.value.toDouble()).toList(),
         entries.map((e)=>widget.colors[e.key]??bankColor(e.key)).toList(),
         entries.indexWhere((e)=>e.key==selectedBank),
        ),
        child: Center(child: Column(mainAxisSize:MainAxisSize.min,children:[
         const Text('مجموع مانده',style:TextStyle(color:muted,fontSize:11)),
         Text(cash(total),style:const TextStyle(color:gold,fontSize:12,fontWeight:FontWeight.bold)),
        ])),
       ),
      ),
     );
    }),
    const SizedBox(height:8),
    ...entries.map((e)=>InkWell(
     onTap:(){setState(()=>selectedBank=e.key);onSelect(e.key);},
     borderRadius:BorderRadius.circular(8),
     child:Padding(
      padding:const EdgeInsets.symmetric(vertical:6,horizontal:4),
      child:AnimatedContainer(duration:const Duration(milliseconds:180),padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),decoration:BoxDecoration(color:selectedBank==e.key?(widget.colors[e.key]??bankColor(e.key)).withOpacity(.16):Colors.transparent,borderRadius:BorderRadius.circular(9),border:selectedBank==e.key?Border.all(color:(widget.colors[e.key]??bankColor(e.key)).withOpacity(.65)):null),child:Row(children:[
       Container(width:12,height:12,decoration:BoxDecoration(color:widget.colors[e.key]??bankColor(e.key),shape:BoxShape.circle)),
       const SizedBox(width:8),
       Expanded(child:Text(widget.labels[e.key]??e.key,style:const TextStyle(fontSize:12))),
       Text(fa((e.value*100/total).toStringAsFixed(1))+'٪  ',style:const TextStyle(color:muted,fontSize:11)),
       Text(cash(e.value),style:const TextStyle(fontSize:11)),
       const SizedBox(width:4),
       if(selectedBank==e.key)const Icon(Icons.check_circle,color:gold,size:16) else const Icon(Icons.chevron_left,color:muted,size:16),
      ])),
     ),
    )),
     ]),
    ),
   ),
  );
 }
}
class DonutPainter extends CustomPainter{
 final List<double> values;final List<Color> colors;final int selectedIndex;DonutPainter(this.values,this.colors,[this.selectedIndex=-1]);
 @override void paint(Canvas canvas,Size size){final total=values.fold<double>(0,(a,b)=>a+b);if(total<=0)return;var start=-math.pi/2;for(var i=0;i<values.length;i++){final sweep=values[i]/total*math.pi*2;final selected=i==selectedIndex;final mid=start+sweep/2;final shift=selected?Offset(math.cos(mid)*6,math.sin(mid)*6):Offset.zero;final rect=Rect.fromCenter(center:Offset(size.width/2,size.height/2)+shift,width:selected?153:145,height:selected?153:145);if(selected){final glow=Paint()..color=colors[i].withOpacity(.55)..style=PaintingStyle.stroke..strokeWidth=32..maskFilter=const MaskFilter.blur(BlurStyle.normal,7);canvas.drawArc(rect,start,sweep,false,glow);}final p=Paint()..color=(selected?colors[i]:colors[i].withOpacity(.72))..style=PaintingStyle.stroke..strokeWidth=(selected?30:22)..strokeCap=StrokeCap.round;canvas.drawArc(rect,start,sweep,false,p);start+=sweep;}}
 @override bool shouldRepaint(covariant DonutPainter old)=>old.values!=values||old.colors!=colors||old.selectedIndex!=selectedIndex;
}



class MiniInstallmentBars extends StatelessWidget {
 final List<Map<String,dynamic>> items;
 final VoidCallback onTap;
 const MiniInstallmentBars({super.key,required this.items,required this.onTap});
 @override Widget build(BuildContext context){
  final rows=items.take(7).toList();
  if(rows.isEmpty)return const SizedBox(height:42,child:Center(child:Text('داده‌ای برای نمودار نیست',style:TextStyle(color:muted,fontSize:10))));
  final maxValue=rows.fold<double>(1,(m,x){final v=(x['amount'] as num).toDouble();return v>m?v:m;});
  return SizedBox(height:66,child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(10),child:Container(padding:const EdgeInsets.fromLTRB(6,5,6,2),decoration:BoxDecoration(color:Colors.black.withOpacity(.18),borderRadius:BorderRadius.circular(10),border:Border.all(color:gold.withOpacity(.14))),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:rows.asMap().entries.map((entry){
   final i=entry.key,item=entry.value,value=(item['amount'] as num).toDouble(),ratio=(value/maxValue).clamp(.06,1.0),due=DateTime.tryParse(item['due']?.toString()??'');
   final barColor=dueUrgencyColor(due);
   return Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
    Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[barColor,barColor.withOpacity(.38)]),borderRadius:const BorderRadius.vertical(top:Radius.circular(5)),boxShadow:[BoxShadow(color:barColor.withOpacity(.2),blurRadius:5)]))))),
    const SizedBox(height:3),Text(fa((i+1).toString()),style:const TextStyle(color:muted,fontSize:9))
   ])));
  }).toList()))));
 }
}

class CaseAnalyticsPanel extends StatelessWidget {
 final List<Map<String,dynamic>> items;
 final int total,paid,remaining;
 const CaseAnalyticsPanel({super.key,required this.items,required this.total,required this.paid,required this.remaining});
 @override Widget build(BuildContext context){
  final now=DateTime.now(),today=DateTime(now.year,now.month,now.day);
  final open=items.where((x)=>(x['amount'] as num)>(x['paid'] as num)).toList();
  final overdue=open.where((x){final d=DateTime.tryParse(x['due'].toString());return d!=null&&DateTime(d.year,d.month,d.day).isBefore(today);}).length;
  final upcoming=open.where((x){final d=DateTime.tryParse(x['due'].toString());if(d==null)return false;final day=DateTime(d.year,d.month,d.day);return !day.isBefore(today)&&day.difference(today).inDays<=30;}).length;
  final progress=total<=0?0.0:(paid/total).clamp(0.0,1.0);
  final maxValue=open.fold<double>(1,(m,x){final v=((x['amount'] as num)-(x['paid'] as num)).toDouble();return v>m?v:m;});
  return CometGlowFrame(color:remaining>0?gold:Colors.lightBlueAccent,radius:17,child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF191919)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:gold.withOpacity(.28)),boxShadow:[BoxShadow(color:gold.withOpacity(.07),blurRadius:12,offset:const Offset(0,4))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   const Text('تحلیل هوشمند پرونده',style:TextStyle(color:gold,fontSize:15,fontWeight:FontWeight.bold)),
   const SizedBox(height:12),
   Row(children:[
    SizedBox(width:86,height:86,child:Stack(alignment:Alignment.center,children:[
     SizedBox.expand(child:CircularProgressIndicator(value:progress,strokeWidth:9,backgroundColor:Colors.white12,valueColor:const AlwaysStoppedAnimation<Color>(gold))),
     Column(mainAxisSize:MainAxisSize.min,children:[Text(fa((progress*100).round().toString())+'٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:17)),const Text('پرداخت',style:TextStyle(color:muted,fontSize:9))])
    ])),
    const SizedBox(width:14),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text('مجموع تعهد: ${cash(total)}',style:const TextStyle(fontSize:11)),
     const SizedBox(height:5),Text('پرداخت‌شده: ${cash(paid)}',style:const TextStyle(color:Colors.greenAccent,fontSize:11)),
     const SizedBox(height:5),Text('مانده تعهد: ${cash(remaining)}',style:const TextStyle(color:gold,fontSize:12,fontWeight:FontWeight.bold))
    ]))
   ]),
   const SizedBox(height:12),
   Row(children:[
    Expanded(child:_metric('اقساط باز',open.length.toString(),Colors.white70)),
    const SizedBox(width:6),Expanded(child:_metric('معوق',overdue.toString(),Colors.redAccent)),
    const SizedBox(width:6),Expanded(child:_metric('تا ۳۰ روز',upcoming.toString(),Colors.lightGreenAccent))
   ]),
   const SizedBox(height:14),const Text('مقایسه مانده هر قسط',style:TextStyle(fontSize:12,fontWeight:FontWeight.bold)),
   const SizedBox(height:8),
   if(open.isEmpty)const Text('تمام تعهدات این پرونده تسویه شده‌اند.',style:TextStyle(color:muted,fontSize:11)),
   ...open.map((x){
    final left=((x['amount'] as num)-(x['paid'] as num)).clamp(0,1<<60).toDouble();
    final ratio=(left/maxValue).clamp(0.0,1.0);
    final due=DateTime.tryParse(x['due'].toString());
    final title=x['title']?.toString()??'قسط';
    return Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Row(children:[Expanded(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10))),Text(cash(left.round()),style:const TextStyle(color:gold,fontSize:10))]),
     const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:ratio,minHeight:8,color:dueUrgencyColor(due),backgroundColor:Colors.white10))
    ]));
   })
  ])));
 }
 Widget _metric(String label,String value,Color color)=>Container(padding:const EdgeInsets.symmetric(vertical:9,horizontal:4),decoration:BoxDecoration(color:Colors.black.withOpacity(.18),borderRadius:BorderRadius.circular(9)),child:Column(children:[Text(fa(value),style:TextStyle(color:color,fontWeight:FontWeight.bold,fontSize:15)),Text(label,style:const TextStyle(color:muted,fontSize:9))]));
}

class BankInstallmentsOverview extends StatefulWidget {
 final List<Map<String,dynamic>> cases;
 final List<Map<String,dynamic>> debtCases;
 final List<Map<String,dynamic>> items;
 final Color Function(String) bankColor;
 final bool hasRisk;
 final Widget Function() riskBannerBuilder;
 final void Function(String,String) onSelected;
 const BankInstallmentsOverview({super.key,required this.cases,required this.debtCases,required this.items,required this.bankColor,required this.hasRisk,required this.riskBannerBuilder,required this.onSelected});
 @override State<BankInstallmentsOverview> createState()=>_BankInstallmentsOverviewState();
}

class _BankInstallmentsOverviewState extends State<BankInstallmentsOverview> {
 bool showDebts=false;
 List<Map<String,dynamic>> get cases=>showDebts?widget.debtCases:widget.cases;
 String get caseType=>showDebts?'بدهی':'قسط';
 List<Map<String,dynamic>> _caseItems(String caseId)=>widget.items.where((item)=>item['caseId']?.toString()==caseId).toList();
 int _remaining(String caseId)=>_caseItems(caseId).fold<int>(0,(sum,item)=>sum+((item['amount'] as num).round()-(item['paid'] as num).round()).clamp(0,1<<60).toInt());
 DateTime? _nextDue(String caseId){
  final dates=_caseItems(caseId).where((item)=>(item['amount'] as num)>(item['paid'] as num)).map((item)=>DateTime.tryParse(item['due'].toString())).whereType<DateTime>().toList()..sort();
  return dates.isEmpty?null:dates.first;
 }
 String _title(Map<String,dynamic> item){
  final value=(item['caseTitle']??item['bankTitle']??item['title']??'پرونده').toString().trim();
  return value.replaceFirst(RegExp(r'\\s*-\\s*قسط\\s+\\d+\\s+از\\s+\\d+\\s*$'),'');
 }
 @override Widget build(BuildContext context){
  final currentCases=cases;
  final maxAmount=currentCases.fold<int>(1,(max,item){final value=_remaining(item['caseId'].toString());return value>max?value:max;});
  final groupLabel=showDebts?'بدهی':'اقساط';
  return Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:Text(showDebts?'نمودار همه بدهی‌ها':'نمودار همه بانک‌ها'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(context))),
   body:SafeArea(child:Stack(fit:StackFit.expand,children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:widget.hasRisk?48:0),child:SingleChildScrollView(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[
     Expanded(child:InkWell(onTap:()=>setState(()=>showDebts=false),borderRadius:BorderRadius.circular(13),child:AnimatedContainer(duration:const Duration(milliseconds:180),padding:const EdgeInsets.symmetric(vertical:13,horizontal:8),decoration:BoxDecoration(gradient:LinearGradient(colors:!showDebts?[const Color(0xFF5A4724),const Color(0xFF292116)]:[const Color(0xFF292929),const Color(0xFF171717)]),borderRadius:BorderRadius.circular(13),border:Border.all(color:!showDebts?gold:Colors.white24,width:!showDebts?1.5:1),boxShadow:[BoxShadow(color:!showDebts?gold.withOpacity(.22):Colors.black45,blurRadius:8,offset:const Offset(0,4))]),child:const Column(children:[Icon(Icons.account_balance,color:gold,size:25),SizedBox(height:5),Text('همه بانک‌ها',style:TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12))])))),
     const SizedBox(width:10),
     Expanded(child:InkWell(onTap:()=>setState(()=>showDebts=true),borderRadius:BorderRadius.circular(13),child:AnimatedContainer(duration:const Duration(milliseconds:180),padding:const EdgeInsets.symmetric(vertical:13,horizontal:8),decoration:BoxDecoration(gradient:LinearGradient(colors:showDebts?[const Color(0xFF5A4724),const Color(0xFF292116)]:[const Color(0xFF292929),const Color(0xFF171717)]),borderRadius:BorderRadius.circular(13),border:Border.all(color:showDebts?gold:Colors.white24,width:showDebts?1.5:1),boxShadow:[BoxShadow(color:showDebts?gold.withOpacity(.22):Colors.black45,blurRadius:8,offset:const Offset(0,4))]),child:const Column(children:[Icon(Icons.wallet,color:gold,size:25),SizedBox(height:5),Text('بدهی‌ها',style:TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12))])))),
    ]),
    const SizedBox(height:18),
    Text('نمودار میله‌ای مانده همه پرونده‌های $groupLabel • لمس هر میله برای جزئیات',style:const TextStyle(fontSize:14,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),
    if(currentCases.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:28),child:Center(child:Text('هنوز پرونده‌ای ثبت نشده است.',style:TextStyle(color:Colors.white70)))) else SizedBox(height:142,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:currentCases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),amount=_remaining(id),due=_nextDue(id);
     final barColor=dueUrgencyColor(due);
     final ratio=(amount/maxAmount).clamp(.035,1.0);
     return Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:InkWell(onTap:()=>widget.onSelected(id,caseType),borderRadius:BorderRadius.circular(10),child:SizedBox(width:76,height:138,child:Column(children:[
      SizedBox(height:15,child:Text(cash(amount),maxLines:1,overflow:TextOverflow.fade,softWrap:false,style:const TextStyle(color:gold,fontSize:8))),
      Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,widthFactor:.58,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[barColor,barColor.withOpacity(.35)]),borderRadius:const BorderRadius.vertical(top:Radius.circular(6)),boxShadow:[BoxShadow(color:barColor.withOpacity(.18),blurRadius:6,offset:const Offset(0,2))]))))),
      const SizedBox(height:5),Text(title,maxLines:2,textAlign:TextAlign.center,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w600)),
      Text(bank.replaceFirst('بانک ','').replaceFirst('ایران',''),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:8))
     ]))));
    }).toList()))),
    const SizedBox(height:16),
    Text('پرونده‌های مستقل $groupLabel',style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
    const SizedBox(height:10),
    if(currentCases.isNotEmpty) GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.55,children:currentCases.map((item){
      final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),color=widget.bankColor(bank),group=_caseItems(id);
      final openCount=group.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
      return InkWell(onTap:()=>widget.onSelected(id,caseType),borderRadius:BorderRadius.circular(15),child:Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15),border:Border.all(color:color.withOpacity(.4))),child:Row(children:[caseBankLogo(bank,title,size:44),const SizedBox(width:9),Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.bold)),Text(bank,style:const TextStyle(fontSize:10,color:muted)),Text(showDebts?'بدهی باز: ${fa(openCount.toString())}':'${fa(openCount.toString())} قسط باز',style:TextStyle(fontSize:10,color:color))]))])));
    }).toList()),
    const SizedBox(height:18),
    Text('مانده و اولویت سررسید هر پرونده $groupLabel',style:const TextStyle(fontSize:15,fontWeight:FontWeight.bold)),
    const SizedBox(height:5),
    const Text('هر میله نماینده یک پرونده مستقل است؛ موارد همنام با هم ادغام نمی‌شوند.',style:TextStyle(color:muted,fontSize:10)),
    const SizedBox(height:12),
    ...currentCases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final urgency=dueUrgencyColor(due);
     final amount=_remaining(id),ratio=(amount/maxAmount).clamp(0.0,1.0);
     final label=due==null?'تسویه':days<0?'${fa((-days).toString())} روز تأخیر':days==0?'امروز':'${fa(days.toString())} روز مانده';
     return Padding(padding:const EdgeInsets.only(bottom:13),child:InkWell(onTap:()=>widget.onSelected(id,caseType),child:Column(children:[
      Row(children:[SizedBox(width:116,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,fontWeight:FontWeight.bold)),Text(bank,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,color:muted))])),Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:ratio,minHeight:12,color:urgency,backgroundColor:Colors.white10))),const SizedBox(width:8),SizedBox(width:76,child:Text(label,textAlign:TextAlign.end,style:TextStyle(fontSize:9,color:urgency)))]),
      Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.only(top:3,right:116),child:Text(cash(amount),style:const TextStyle(fontSize:9,color:muted))))
     ])));
    }),
   ])))),widget.riskBannerBuilder()])),
  );
 }
}
