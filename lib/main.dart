import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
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
import 'sadi_ai.dart';
import 'finance_dashboard_metrics.dart';
import 'finance_dashboard_summary.dart';
import 'finance_section.dart';
import 'finance_sections_manager.dart';
import 'finance_case_risk.dart';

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
    final rawTitle = (item['bankTitle'] ?? item['caseTitle'] ?? item['title'] ?? 'پرونده').toString().trim();
    final match = RegExp(r'\s*-\s*قسط\s+(\d+)\s+از\s+(\d+)\s*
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

  final deletedAt = DateTime.now().toUtc().toIso8601String();
  for (final id in List<String>.of(deletedIds)) {
    await client.from('finance_items').update({'deleted_at': deletedAt})
        .eq('user_id', userId).eq('client_id', id);
  }

  final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
  final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{
      'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
      'title': h['title'].toString(), 'amount': amount, 'paid_at': date,
    };
  }).toList();
  if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
  }

  final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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

  final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
  final mergedPayments = <String, Map<String, dynamic>>{};
  for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
  }
  for (final raw in remotePayments as List) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {
      'cloud_id': key, 'id': r['item_client_id'].toString(),
      'title': r['title'], 'amount': r['amount'],
      'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String(),
    });
  }

  items = mergedItems.values.toList();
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
const appReleaseVersion = '0.4.4+24';
const banks=['بدون بانک','بانک ملی','بانک ملت','بانک تجارت','بانک سپه','بانک صادرات','بانک رفاه','بانک مسکن','بانک کشاورزی','بانک پاسارگاد','بانک پارسیان','بانک سامان','بانک اقتصاد نوین','بانک شهر','بانک دی','بانک آینده','بانک گردشگری','بانک سینا','بانک سرمایه','بانک کارآفرین','بانک خاورمیانه','بانک قرض‌الحسنه مهر ایران','بانک قرض‌الحسنه رسالت','پست بانک ایران','بانک توسعه تعاون','بانک صنعت و معدن','بانک توسعه صادرات'];
const bankColors=[Color(0xFF4FC3F7),Color(0xFFFFB74D),Color(0xFF81C784),Color(0xFFE57373),Color(0xFFBA68C8),Color(0xFFFFD54F),Color(0xFF4DB6AC),Color(0xFF7986CB),Color(0xFFA1887F),Color(0xFFF06292),Color(0xFF90A4AE),Color(0xFFDCE775)];
Color bankColor(String b){final i=banks.indexOf(b);return bankColors[(i<0?0:i)%bankColors.length];}
String? bankLogoName(String bank) {
 const logos={
  'بانک ملی':'melli','بانک ملت':'mellat','بانک تجارت':'tejarat','بانک سپه':'sepah',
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
class SadiApp extends StatelessWidget{const SadiApp({super.key});@override Widget build(BuildContext c)=>MaterialApp(title:'Sadi Finance',debugShowCheckedModeBanner:false,theme:ThemeData(brightness:Brightness.dark,scaffoldBackgroundColor:bg,colorScheme:const ColorScheme.dark(primary:gold,secondary:gold,surface:panel),useMaterial3:true,inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:panel,border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none))),home:const Directionality(textDirection:TextDirection.rtl,child:FinanceHome()));}

class FinanceHome extends StatefulWidget{const FinanceHome({super.key});@override State<FinanceHome> createState()=>_FinanceHomeState();}
class _FinanceHomeState extends State<FinanceHome> with WidgetsBindingObserver, TickerProviderStateMixin{
 bool authBusy=false; bool syncBusy=false;
 Future<void>? _syncInFlight;
 bool _syncAgainRequested=false;
 Timer? _autoSyncTimer;
 bool _cloudChangesPending=false;
 int _localChangeRevision=0;
 Future<void> _notificationQueue = Future<void>.value();
 String? syncError;
 DateTime? lastSyncAt;
 int lastUploadedItems=0,lastUploadedPayments=0,lastDownloadedItems=0,lastDownloadedPayments=0;
 final AudioPlayer _musicPlayer=AudioPlayer();
 bool musicEnabled=false;
 double musicVolume=0.18;
 int _musicFadeToken=0;
 late final AnimationController _riskBannerController;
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
   // A save/delete may happen while an older sync is still using its snapshot.
   // Remember the request and run one fresh pass as soon as the current pass ends.
   _syncAgainRequested = true;
   return running;
  }
  final operation = _runCloudSyncWithRetry(showMessage: showMessage);
  _syncInFlight = operation;
  return operation.whenComplete(() {
   if (identical(_syncInFlight, operation)) _syncInFlight = null;
   if (_syncAgainRequested) {
    _syncAgainRequested = false;
    unawaited(syncCloud(showMessage: showMessage));
   }
  });
 }

 // Retry transient network resets. Upserts use stable user/client IDs, so replaying
 // a partially completed sync is safe and does not create duplicate finance rows.
 Future<void> _runCloudSyncWithRetry({bool showMessage=false}) async {
  const retryDelays = <int>[1, 2, 4];
  for (var attempt = 0; ; attempt++) {
   try {
    await _performCloudSync(showMessage: showMessage);
    return;
   } catch (error) {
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
    if (!isNetworkFailure || attempt >= retryDelays.length) rethrow;
    await Future.delayed(Duration(seconds: retryDelays[attempt]));
   }
  }
 }

 Future<void> _performCloudSync({bool showMessage=false}) async {
  final revisionAtSyncStart = _localChangeRevision;
  if (!supabaseConfigured) throw StateError('تنظیمات اتصال Supabase کامل نیست.');
  if (signedInUser == null) throw StateError('حساب Google به Supabase متصل نیست.');
  syncBusy = true;
  syncError = null;
  if (mounted) setState(() {});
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
   for (final id in deletedIdsToSync) {
    await client.from('finance_items').update({'deleted_at':deletedAt}).eq('user_id',userId).eq('client_id',id);
   }

   final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
   final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
     'title': h['title'].toString(), 'amount': amount, 'paid_at': date};
   }).toList();
   if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
    sentPayments = paymentRows.length;
   }

   final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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
   final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
   final remotePaymentList = remotePayments as List;
   final mergedPayments = <String, Map<String, dynamic>>{};
   for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
   }
   for (final raw in remotePaymentList) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {'cloud_id': key, 'id': r['item_client_id'].toString(),
     'title': r['title'], 'amount': r['amount'], 'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String()});
   }
   items = mergedItems.values.toList();
   history = mergedPayments.values.toList()..sort((a,b) => DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
   final prefs = await SharedPreferences.getInstance();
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
   if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content:Text('همگام‌سازی موفق. ارسال: $sentItems پرونده و $sentPayments پرداخت؛ بازیابی: ${items.length} پرونده و ${remotePaymentList.length} پرداخت.'),
    duration:const Duration(seconds:6)));
  } catch (e) {
   syncError = e.toString();
   if (mounted) setState(() {});
   rethrow;
  } finally {
   syncBusy = false;
   if (mounted) setState(() {});
  }
 }

 int tab=0;bool loading=true;bool remindersEnabled=true;int reminderHour=9,reminderMinute=0;String? selectedInstallmentBank, selectedDebtBank; String reportPeriod='همه';
 List<String> installmentBankOrder=[], debtBankOrder=[];
 List<Map<String,dynamic>> items=[],history=[]; Set<String> deletedItemIds={};
 List<FinanceSection> financeSections=FinanceSection.defaults();
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);_riskBannerController=AnimationController(vsync:this,duration:const Duration(seconds:12))..repeat();load();_loadMusicSettings();}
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
  unawaited(_musicPlayer.dispose());
  _riskBannerController.dispose();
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
   final encoded=await rootBundle.loadString('assets/audio/sadi_calm.ogg.b64');
   final bytes=base64Decode(encoded.trim());
   await _musicPlayer.setReleaseMode(ReleaseMode.loop);
   await _musicPlayer.setVolume(0);
   await _musicPlayer.play(BytesSource(bytes,mimeType:'audio/ogg'));
   await _fadeMusic(0,musicVolume);
  } catch(error) {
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
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,
   title:const Row(children:[Icon(Icons.music_note,color:gold),SizedBox(width:8),Text('تنظیم صدای موسیقی')]),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('${(value*100).round()}٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:18)),
    Slider(value:value,min:0,max:1,activeColor:gold,inactiveColor:Colors.white12,onChanged:(v){refresh(()=>value=v);musicVolume=v;unawaited(_musicPlayer.setVolume(v));}),
    const Text('برای تغییر صدا، نشان موسیقی را چند لحظه نگه دار.',style:TextStyle(color:muted,fontSize:11)),
   ]),
   actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('بستن'))],
  )));
  musicVolume=value;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setDouble('sf_music_volume',value);
 }
 Widget _musicFloatingControl()=>Positioned(
  right:16,bottom:tab==1||tab==2?88:14,
  child:Tooltip(message:musicEnabled?'خاموش کردن موسیقی • نگه‌داشتن برای تنظیم صدا':'پخش موسیقی ملایم • نگه‌داشتن برای تنظیم صدا',
   child:GestureDetector(onTap:_toggleMusic,onLongPress:_showMusicVolumeControl,
    child:Container(width:50,height:50,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xFF28231A),border:Border.all(color:gold.withOpacity(.8)),boxShadow:[BoxShadow(color:gold.withOpacity(.22),blurRadius:14,offset:const Offset(0,4))]),child:Icon(musicEnabled?Icons.music_note_rounded:Icons.music_off_rounded,color:gold,size:25)),
   ),
  ),
 );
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
   builder: (dialogContext) => AlertDialog(
    backgroundColor: panel,
    title: const Text('تغییرات نسخه جدید'),
    content: SingleChildScrollView(
     child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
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
     FilledButton(
      style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: bg),
      onPressed: () => Navigator.of(dialogContext).pop(),
      child: const Text('متوجه شدم'),
     ),
    ],
   ),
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
   _ensureCaseIds();
  final deleted=p.getStringList('sf_deleted_item_ids')??<String>[];
  deletedItemIds=deleted.toSet();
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
  final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   backgroundColor:panel,
   title:const Text('حذف پرونده'),
   content:Text('«${item['title']}» از فهرست حذف شود؟ این حذف روی دستگاه‌های دیگر همگام می‌شود.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))],
  ));
  if(confirmed!=true)return;
  setState((){deletedItemIds.add(id);items.removeWhere((x)=>x['id'].toString()==id);});
  await save();
 }
 Future<void> save() async {
  // Persist locally first so the form never waits for notifications or network sync.
  final p = await SharedPreferences.getInstance();
  await p.setString('sf_items', jsonEncode(items));
  await p.setString('sf_history', jsonEncode(history));
  await p.setStringList('sf_deleted_item_ids', deletedItemIds.toList());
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('اطلاعات ذخیره شد؛ به‌روزرسانی یادآورها با خطا روبه‌رو شد.')),
          );
        }
      });

  // Keep edits local immediately; sync after an idle period or when leaving the app.
  _scheduleAutoSync();
}
 int get remaining=>items.fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
 // Only payments belonging to currently active cases contribute to totals and reports.
 List<Map<String,dynamic>> get activePaymentHistory {
  final activeIds=items.map((item)=>item['id']?.toString()).whereType<String>().toSet();
  return history.where((entry){
   final id=entry['id']?.toString();
   return id!=null && activeIds.contains(id) && !deletedItemIds.contains(id);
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
          child: AlertDialog(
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
          ),
        );
      },
    ),
  );
 }

 Future<void> notificationSettings() async {
  var enabled=remindersEnabled;
  var selected=TimeOfDay(hour:reminderHour,minute:reminderMinute);
  await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:const Text('تنظیمات یادآوری'),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('فعال‌سازی یادآوری سررسید'),subtitle:const Text('یک روز قبل از موعد پرداخت'),activeColor:gold,value:enabled,onChanged:(v)=>refresh(()=>enabled=v)),
    ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.access_time,color:gold),title:const Text('ساعت نمایش اعلان'),subtitle:Text('ساعت انتخاب‌شده: ${selected.format(c)}'),onTap:()async{final t=await showTimePicker(context:c,initialTime:selected,builder:(ctx,w)=>Theme(data:Theme.of(ctx).copyWith(colorScheme:const ColorScheme.dark(primary:gold,surface:panel)),child:w!));if(t!=null)refresh(()=>selected=t);}),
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
  )));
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
    builder: (dialogContext) => AlertDialog(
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
    ),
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
   builder: (dialogContext) => AlertDialog(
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
   ),
  );
 }

  void _ensureCaseIds() => _ensureParentCaseIds(items);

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
  List<Map<String,dynamic>> get debtCases=>_casesForType('بدهی');
 Future<void> add(String type) async {
  final name = TextEditingController();
  final amount = TextEditingController();
  final count = TextEditingController(text: '12');
  String category = financeSections.isNotEmpty ? financeSections.first.name : 'شخصی', bank = 'بدون بانک';
  String selectedType = type;
  DateTime? due;
  var submitting = false;

  await showDialog(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (c, refresh) => AlertDialog(
        backgroundColor: panel,
        title: const Text('ثبت قسط یا بدهی'),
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
                ],
                onChanged: submitting ? null : (value) => refresh(() => selectedType = value ?? selectedType),
              ),
              const SizedBox(height: 10),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'عنوان / نام طلبکار')),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: InputDecoration(labelText: selectedType == 'قسط' ? 'مبلغ هر قسط (تومان)' : 'مبلغ بدهی (تومان)'),
              ),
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
                title: const Text('تاریخ شروع اولین قسط / سررسید *'),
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
      ),
    ),
  );
  name.dispose();
  amount.dispose();
  count.dispose();
 }
 Future<void> editItem(Map<String,dynamic> x) async {
  final name=TextEditingController(text:x['title']?.toString()??'');
  final amount=TextEditingController(text:(x['amount'] as num).round().toString());
  var bank=x['bank']?.toString()??'بدون بانک',category=x['category']?.toString()??'شخصی';
  var due=DateTime.parse(x['due'].toString());
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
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
  )));
  name.dispose();amount.dispose();
 }
 Future<void> editCase(Map<String,dynamic> source) async {
  _ensureCaseIds();
  final caseId=source['caseId'].toString(),group=_caseItems(source['caseId'].toString());
  if(group.isEmpty)return;
  final first=group.first;
  final title=TextEditingController(text:_caseTitle(first));
  final amount=TextEditingController(text:(first['amount'] as num).round().toString());
  final count=TextEditingController(text:group.length.toString());
  var bank=first['bank']?.toString()??'بدون بانک',category=first['category']?.toString()??'شخصی';
  var due=DateTime.parse(first['due'].toString()),busy=false;
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:Text('ویرایش کامل پرونده '+_caseTitle(first)),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:title,decoration:const InputDecoration(labelText:'عنوان اصلی پرونده')),
    const SizedBox(height:10),
    TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:InputDecoration(labelText:first['type']=='قسط'?'مبلغ هر قسط (تومان)':'مبلغ بدهی (تومان)')),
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
    const Text('این تغییرات روی تمام اقساط همین پرونده اعمال می‌شود. برای تغییر مستقل، گزینه ویرایش همان قسط را انتخاب کن.',style:TextStyle(color:muted,fontSize:11,height:1.6))
   ])),
   actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:busy?null:()async{
    final a=parseFaInt(amount.text),n=first['type']=='قسط'?(parseFaInt(count.text)??0):1;
    if(title.text.trim().isEmpty||a==null||a<=0||n<1||n>600){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('عنوان، مبلغ و تعداد اقساط را بررسی کنید.')));return;}
    final ordered=_caseItems(caseId);
    if(ordered.any((item)=>(item['paid'] as num).round()>a)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('مبلغ هر قسط نمی‌تواند کمتر از پرداخت‌های ثبت‌شده همان قسط باشد.')));return;}
    if(n<ordered.length && ordered.skip(n).any((item)=>(item['paid'] as num).round()>0)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تعداد را نمی‌توان کمتر از اقساط انتهایی دارای پرداخت کرد.')));return;}
    refresh(()=>busy=true);
    try{
     final j=Jalali.fromDateTime(due),keep=math.min(n,ordered.length);
     for(var i=0;i<keep;i++){
      final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
      final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
      final item=ordered[i];
      item['caseTitle']=title.text.trim();item['bankTitle']=title.text.trim();
      item['title']=first['type']=='قسط'?title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString():title.text.trim();
      item['amount']=a;item['bank']=bank;item['category']=category;item['due']=nextDue.toIso8601String();
     }
     if(n>ordered.length){
      for(var i=ordered.length;i<n;i++){
       final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
       final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
       items.add({'id':DateTime.now().microsecondsSinceEpoch.toString()+'_'+i.toString(),'caseId':caseId,'caseTitle':title.text.trim(),'bankTitle':title.text.trim(),'title':title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString(),'type':'قسط','amount':a,'paid':0,'due':nextDue.toIso8601String(),'category':category,'bank':bank});
      }
     }else if(n<ordered.length){
      final removed=ordered.skip(n).map((item)=>item['id'].toString()).toSet();
      deletedItemIds.addAll(removed);items.removeWhere((item)=>removed.contains(item['id'].toString()));
     }
     await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
    }catch(error){if(dc.mounted)refresh(()=>busy=false);if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('ویرایش پرونده انجام نشد: '+error.toString())));}
   },child:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('اعمال تغییرات روی پرونده'))]
  )));
  title.dispose();amount.dispose();count.dispose();
 }
 Future<void> payFor(Map<String,dynamic> x)async{final ctrl=TextEditingController();final left=(x['amount'] as num).round()-(x['paid'] as num).round();await showDialog(context:context,builder:(dc)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:Column(mainAxisSize:MainAxisSize.min,children:[Text(x['title'] as String),Text('مانده: ${cash(left)}',style:const TextStyle(color:gold)),TextField(controller:ctrl,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ پرداختی')),TextButton(onPressed:()=>ctrl.text=left.toString(),child:const Text('پرداخت کامل'))]),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{final a=parseFaInt(ctrl.text);if(a==null||a<=0||a>left)return;x['paid']=(x['paid'] as num).round()+a;history.insert(0,{'title':x['title'],'amount':a,'date':DateTime.now().toIso8601String(),'id':x['id']});await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);},child:const Text('ثبت پرداخت'))]));}
 Future<void> pay()async{if(open.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ابتدا یک بدهی یا قسط ثبت کنید.')));return;}String id=open.first['id'] as String;await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:DropdownButtonFormField<String>(isExpanded:true,value:id,items:open.map((x)=>DropdownMenuItem(value:x['id'] as String,child:Text(x['title'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>refresh(()=>id=v??id)),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:(){final x=items.firstWhere((e)=>e['id']==id);Navigator.pop(dc);payFor(x);},child:const Text('ادامه'))])));}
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
   builder:(sheetContext)=>SafeArea(child:Container(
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
   )),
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
  await showDialog<void>(context:context,barrierDismissible:false,builder:(dialogContext)=>Dialog.fullscreen(child:Scaffold(backgroundColor:bg,
   appBar:AppBar(automaticallyImplyLeading:false,backgroundColor:panel,title:const Text('هشدار مهم بانکی',style:TextStyle(color:Colors.redAccent,fontWeight:FontWeight.bold)),actions:[IconButton(onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close))]),
   body:ListView(padding:const EdgeInsets.all(18),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Colors.redAccent.withOpacity(.10),borderRadius:BorderRadius.circular(16),border:Border.all(color:Colors.redAccent.withOpacity(.55))),child:const Text('بانک ممکن است با رسیدن تعداد اقساط معوق هر پرونده به سه مورد، حساب را مسدود کند. برای جلوگیری از رسیدن به این وضعیت، پرونده‌های زیر را بررسی کن.',style:TextStyle(height:1.8,fontWeight:FontWeight.w600))),
    const SizedBox(height:16),
    ...risks.map((risk)=>Card(color:panel,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15),side:BorderSide(color:Colors.redAccent.withOpacity(.55))),child:ListTile(contentPadding:const EdgeInsets.all(12),leading:const Icon(Icons.warning_amber_rounded,color:Colors.redAccent,size:32),title:Text(risk.caseTitle,style:const TextStyle(fontWeight:FontWeight.bold)),
     subtitle:Text(risk.alreadyAtThreshold?'${risk.bank} • ${fa(risk.overdueCount.toString())} قسط معوق؛ حد خطر رد شده است':'${risk.bank} • دو قسط معوق؛ سررسید سوم ${risk.daysUntilThirdDue==0?'امروز':'تا '+fa(risk.daysUntilThirdDue.toString())+' روز دیگر'}'),
     trailing:const Icon(Icons.chevron_left,color:gold),onTap:(){Navigator.pop(dialogContext);WidgetsBinding.instance.addPostFrameCallback((_){final found=items.where((item)=>item['caseId']?.toString()==risk.caseId);if(mounted&&found.isNotEmpty)showCaseDetails(found.first);});}))),
   ]),
   bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg,padding:const EdgeInsets.symmetric(vertical:15)),onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.check_circle_outline),label:const Text('متوجه شدم؛ بررسی می‌کنم')))),
  )));
 }
 Widget _thirdOverdueRiskBanner(){
  final risks=thirdOverdueRisks;
  if(risks.isEmpty)return const SizedBox.shrink();
  final first=risks.first;
  final message=first.alreadyAtThreshold?'هشدار فوری: ${first.caseTitle} • ${first.bank} • سه قسط یا بیشتر معوق':'هشدار بانکی: ${first.caseTitle} • ${first.bank} • سررسید سوم تا ${fa(first.daysUntilThirdDue.toString())} روز دیگر';
  return Positioned(top:3,left:8,right:8,height:34,child:Container(decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF7B3030),Color(0xFF351313),Color(0xFF1E0B0B)]),borderRadius:BorderRadius.circular(10),border:Border.all(color:Colors.redAccent.withOpacity(.65),width:1),boxShadow:[BoxShadow(color:Colors.redAccent.withOpacity(.20),blurRadius:9,offset:const Offset(0,3)),const BoxShadow(color:Colors.black54,blurRadius:3,offset:Offset(0,2))]),child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(10),child:InkWell(borderRadius:BorderRadius.circular(10),onTap:()=>_showThirdOverdueRiskDialog(risks),
   child:Row(children:[const Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Icon(Icons.warning_amber_rounded,color:Colors.orangeAccent,size:18)),
    Expanded(child:ClipRect(child:SlideTransition(position:Tween<Offset>(begin:const Offset(1,0),end:const Offset(-1,0)).animate(CurvedAnimation(parent:_riskBannerController,curve:Curves.linear)),child:Text(message,maxLines:1,softWrap:false,overflow:TextOverflow.visible,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12))))),
    const Padding(padding:EdgeInsets.symmetric(horizontal:7),child:Icon(Icons.touch_app_rounded,color:Colors.white70,size:16))])))));
 }
@override Widget build(BuildContext c){if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator(color:gold)));final pages=[dashboard(),listing('قسط'),listing('بدهی'),report(),SadiAiScreen(items:items,history:activePaymentHistory)];final hasRisk=thirdOverdueRisks.isNotEmpty;return Listener(onPointerDown:(_)=>_restartAutoSyncTimer(),child:Scaffold(body:SafeArea(child:Stack(fit:StackFit.expand,children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?39:0),child:pages[tab])),_thirdOverdueRiskBanner(),_musicFloatingControl()])),floatingActionButton:tab==1||tab==2?FloatingActionButton(backgroundColor:gold,foregroundColor:bg,onPressed:()=>add(tab==1?'قسط':'بدهی'),child:const Icon(Icons.add)):null,bottomNavigationBar:NavigationBar(backgroundColor:panel,indicatorColor:gold.withOpacity(.16),selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.grid_view),label:'خانه'),NavigationDestination(icon:Icon(Icons.event_note),label:'اقساط'),NavigationDestination(icon:Icon(Icons.wallet),label:'بدهی‌ها'),NavigationDestination(icon:Icon(Icons.bar_chart),label:'گزارش'),NavigationDestination(icon:Icon(Icons.auto_awesome),label:'Sadi AI')])));}
 Widget dashboard(){
 final now=DateTime.now();
 final upcomingDue=FinanceDashboardMetrics.upcomingOpenItems(items:items,today:now,days:3);
 final jalaliMonth=Jalali.fromDateTime(now);
 final monthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).toDateTime();
 final nextMonthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).addMonths(1).toDateTime();
 final dashboardMetrics=FinanceDashboardMetrics.calculate(items:items,paymentHistory:activePaymentHistory,monthStart:monthStart,nextMonthStart:nextMonthStart,today:now);
 return ListView(padding:const EdgeInsets.all(18),children:[
 Row(children:[const Icon(Icons.account_balance_wallet,color:gold,size:32),const SizedBox(width:10),Expanded(child:InkWell(onTap:showAboutMaker,borderRadius:BorderRadius.circular(13),child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),decoration:BoxDecoration(color:gold.withOpacity(.055),borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withOpacity(.28))),child:Row(children:[const Icon(Icons.touch_app_rounded,color:gold,size:17),const SizedBox(width:8),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('SADI FINANCE',style:TextStyle(color:gold,fontWeight:FontWeight.bold,letterSpacing:2)),Text('مدیریت هوشمند مالی',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),Text('ارتباط و پشتیبانی',style:TextStyle(color:muted,fontSize:10))])),const Icon(Icons.chevron_left_rounded,color:gold,size:19)])))),IconButton(tooltip:signedInUser?.email??'ورود با Google',onPressed:authBusy?null:()=>signedInUser==null?signInWithGoogle():signOutGoogle(),icon:authBusy?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2,color:gold)):Icon(signedInUser==null?Icons.account_circle_outlined:Icons.verified_user,color:gold)),IconButton(tooltip:'پشتیبان‌گیری و بازیابی',onPressed:backupRestoreMenu,icon:const Icon(Icons.backup_outlined,color:gold)),IconButton(tooltip:'تنظیمات یادآوری',onPressed:notificationSettings,icon:const Icon(Icons.notifications_active_outlined,color:gold))]),
 Row(children:[
  Expanded(child:Text(syncBusy?'در حال همگام‌سازی...':lastSyncAt!=null?'آخرین همگام‌سازی موفق: ${jdate(lastSyncAt!)} ساعت ${fa(lastSyncAt!.hour.toString().padLeft(2,'0'))}:${fa(lastSyncAt!.minute.toString().padLeft(2,'0'))}':'وضعیت همگام‌سازی: هنوز انجام نشده',style:const TextStyle(color:muted,fontSize:11))),
  FilledButton.tonalIcon(onPressed:syncBusy?null:()async{try{await syncCloud(showMessage:true);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('همگام‌سازی ناموفق: $e'),duration:const Duration(seconds:8)));}},icon:syncBusy?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.cloud_sync),label:const Text('همگام‌سازی')),
 ]),
 if(lastSyncAt!=null) Padding(padding:const EdgeInsets.only(top:7),child:Text('ارسال: $lastUploadedItems مورد / $lastUploadedPayments پرداخت  •  سرور: $lastDownloadedItems مورد / $lastDownloadedPayments پرداخت',style:const TextStyle(color:muted,fontSize:10))),
 if(syncError!=null) Padding(padding:const EdgeInsets.only(top:5),child:Text('آخرین خطا: $syncError',style:const TextStyle(color:Colors.redAccent,fontSize:10))),
 const SizedBox(height:22),Text('امروز  ${jdate(DateTime.now())}',style:const TextStyle(color:muted)),
 const SizedBox(height:12),Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF191919)]),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('مجموع مانده بدهی'),const SizedBox(height:10),Text(cash(dashboardMetrics.remainingBalance),style:const TextStyle(color:gold,fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:15),Row(children:[Expanded(child:Text('پرداخت‌شده\n${cash(dashboardMetrics.paidTotal)}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('اقساط باز\n${items.where((x)=>x['type']=='قسط'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('بدهی باز\n${items.where((x)=>x['type']=='بدهی'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12)))]) ])),
 const SizedBox(height:14),FinanceDashboardSummary(metrics:dashboardMetrics,formatMoney:(value)=>cash(value.round()),formatDate:jdate,formatDigits:fa),const SizedBox(height:22),Row(children:[const Expanded(child:Text('دسترسی سریع',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold))),IconButton(tooltip:'مدیریت بخش‌های مالی',onPressed:_manageFinanceSections,icon:const Icon(Icons.tune_rounded,color:gold))]),const SizedBox(height:10),Row(children:[quick(Icons.add_card,'ثبت قسط',()=>add('قسط')),const SizedBox(width:8),quick(Icons.add,'ثبت بدهی',()=>add('بدهی')),const SizedBox(width:8),quick(Icons.payments,'ثبت پرداخت',pay)]),
 const SizedBox(height:22),const Text('سررسیدهای سه روز آینده',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:8),...upcomingDue.map(tile),if(upcomingDue.isEmpty)empty('در سه روز آینده سررسید بازی وجود ندارد'),const SizedBox(height:12),const Text('اطلاعات به‌صورت محلی روی گوشی ذخیره می‌شود.',style:TextStyle(color:muted,fontSize:12))
 ]);
}
Widget quick(IconData i,String t,VoidCallback f)=>Expanded(child:InkWell(onTap:f,borderRadius:BorderRadius.circular(14),child:Container(padding:const EdgeInsets.symmetric(vertical:17,horizontal:3),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Column(children:[Icon(i,color:gold),const SizedBox(height:8),Text(t,style:const TextStyle(fontSize:11))]))));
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
 Future<void> _manageFinanceSections() async {
  await showDialog<void>(context:context,builder:(dialogContext)=>FinanceSectionsManager(initialSections:financeSections,onSave:_saveFinanceSections));
 }
 Future<void> _saveFinanceSections(List<FinanceSection> updated) async {
  final previous=List<FinanceSection>.of(financeSections);
  final originalItems=items.map((item)=>Map<String,dynamic>.from(item)).toList();
  final oldByName={for(final section in previous)section.name:section};
  final newById={for(final section in updated)section.id:section};
  final prefs=await SharedPreferences.getInstance();
  final previousSectionsJson=jsonEncode(previous.map((section)=>section.toJson()).toList());
  final previousItemsJson=jsonEncode(originalItems);
  final updatedSectionsJson=jsonEncode(updated.map((section)=>section.toJson()).toList());
  final updatedItems=originalItems.map((item)=>Map<String,dynamic>.from(item)).toList();
  var recordsChanged=false;
  for(final item in updatedItems){
   final oldName=(item['category']??'شخصی').toString();
   final oldSection=oldByName[oldName];
   if(oldSection==null)continue;
   final newSection=newById[oldSection.id];
   if(newSection!=null && newSection.name!=oldName){item['category']=newSection.name;recordsChanged=true;}
  }
  try{
   await prefs.setString('sf_finance_sections_v1',updatedSectionsJson);
   if(recordsChanged){
    items=updatedItems;
    await save();
   }
   financeSections=List<FinanceSection>.of(updated);
   if(mounted)setState((){});
  }catch(error){
   financeSections=previous;
   items=originalItems;
   try{
    await prefs.setString('sf_finance_sections_v1',previousSectionsJson);
    await prefs.setString('sf_items',previousItemsJson);
   }catch(_){}
   rethrow;
  }
 }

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
      builder: (context, refresh) => AlertDialog(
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
      ),
    ),
  );
 }
 Future<void> showCaseDetails(Map<String,dynamic> source) async {
  final group=_caseItems(source['caseId'].toString());if(group.isEmpty)return;
  final ids=group.map((x)=>x['id'].toString()).toSet();
  final payments=history.where((h)=>ids.contains(h['id']?.toString())).toList()..sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  final total=group.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paid=group.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
  final left=(total-paid).clamp(0,1<<60),bank=source['bank']?.toString()??'بدون بانک';
  await Navigator.push(context,MaterialPageRoute(builder:(routeContext)=>Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:Text(_caseTitle(source),maxLines:1,overflow:TextOverflow.ellipsis),actions:[IconButton(tooltip:'ویرایش کامل پرونده',onPressed:(){Navigator.pop(routeContext);editCase(source);},icon:const Icon(Icons.edit_note,color:gold))]),
   body:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:thirdOverdueRisks.isEmpty?0:39),child:ListView(padding:const EdgeInsets.all(16),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Row(children:[caseBankLogo(bank,_caseTitle(source),size:52),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(bank,style:const TextStyle(color:muted,fontSize:12)),Text(_caseTitle(source),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18))]))])),
    const SizedBox(height:12),Row(children:[bankMetric('مجموع',total),const SizedBox(width:8),bankMetric('پرداخت‌شده',paid),const SizedBox(width:8),bankMetric('مانده',left)]),
    const SizedBox(height:16),Text('پیشرفت پرداخت پرونده • '+(total==0?'۰':fa((paid*100/total).round().toString()))+'٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:paid/total,minHeight:12,color:gold,backgroundColor:Colors.white12)),
    const SizedBox(height:18),CaseAnalyticsPanel(items:group,total:total,paid:paid,remaining:left),
    const SizedBox(height:20),const Text('برنامه اقساط و سررسیدها',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    ...group.asMap().entries.map((entry){final i=entry.key,x=entry.value;final due=DateTime.parse(x['due'].toString()),a=(x['amount'] as num).round(),p=(x['paid'] as num).round();return Card(color:panel,child:ListTile(onTap:(){Navigator.pop(routeContext);editItem(x);},leading:CircleAvatar(backgroundColor:gold.withOpacity(.14),child:Text(fa((i+1).toString()),style:const TextStyle(color:gold))),title:Text(x['title'].toString()),subtitle:Text('سررسید: '+jdate(due)+' • پرداخت: '+cash(p)),trailing:Text(cash(a-p),style:const TextStyle(color:gold,fontSize:11))));}),
    const SizedBox(height:18),const Text('نمودار پرداخت‌ها و سوابق تراکنش',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
    ...payments.map((h){final a=(h['amount'] as num).round(),ratio=total==0?0.0:(a/total).clamp(0.0,1.0);return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:Text(h['title']?.toString()??'پرداخت',style:const TextStyle(fontSize:12))),Text(cash(a),style:const TextStyle(color:gold,fontSize:11))]),const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(value:ratio,minHeight:7,color:gold,backgroundColor:Colors.white10)),Text(jdate(DateTime.parse(h['date'].toString())),style:const TextStyle(color:muted,fontSize:10))]));})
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
  final action=await showModalBottomSheet<String>(context:context,backgroundColor:panel,builder:(c)=>SafeArea(child:Wrap(children:[
   ListTile(leading:const Icon(Icons.edit,color:gold),title:const Text('ویرایش کامل پرونده مادر'),onTap:()=>Navigator.pop(c,'edit')),
   ListTile(leading:const Icon(Icons.drive_file_rename_outline,color:gold),title:const Text('تغییر عنوان پرونده'),onTap:()=>Navigator.pop(c,'rename')),
   ListTile(leading:const Icon(Icons.analytics_outlined,color:gold),title:const Text('مشاهده جزئیات و نمودارها'),onTap:()=>Navigator.pop(c,'details')),
   ListTile(leading:const Icon(Icons.swap_vert,color:gold),title:const Text('تغییر ترتیب بانک‌ها'),onTap:()=>Navigator.pop(c,'reorder')),
   ListTile(leading:const Icon(Icons.delete_forever,color:Colors.redAccent),title:const Text('حذف کامل این پرونده'),onTap:()=>Navigator.pop(c,'delete'))
  ])));
  if(action=='edit'){await editCase(first);return;}if(action=='details'){await showCaseDetails(first);return;}if(action=='reorder'){await _editBankOrder(type);return;}
  if(action=='rename'){
   final ctrl=TextEditingController(text:_caseTitle(first));
   final nextName=await showDialog<String>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('تغییر عنوان پرونده'),content:TextField(controller:ctrl,decoration:const InputDecoration(labelText:'عنوان نمایشی جدید')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,ctrl.text.trim()),child:const Text('ذخیره'))]));
   if(nextName!=null&&nextName.isNotEmpty){for(final item in group){item['caseTitle']=nextName;item['bankTitle']=nextName;if(item['type']=='قسط'){final match=RegExp(r'قسط (\d+) از (\d+)').firstMatch(item['title'].toString());final suffix=match==null?'':' - قسط '+match.group(1)!+' از '+match.group(2)!;item['title']=nextName+suffix;}else{item['title']=nextName;}}await save();if(mounted)setState((){});}ctrl.dispose();return;
  }
  if(action=='delete'){
   final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('حذف کامل پرونده'),content:Text('تمام اقساط یا بدهی‌های «'+_caseTitle(first)+'» حذف شوند؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف کامل'))]));
   if(confirmed==true){final ids=group.map((x)=>x['id'].toString()).toSet();deletedItemIds.addAll(ids);items.removeWhere((x)=>ids.contains(x['id'].toString()));await save();if(mounted)setState((){});}
  }
 }
 Future<void> _openInstallmentBanksOverview() async {
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>BankInstallmentsOverview(cases:installmentCases,items:items,bankColor:bankColor,hasRisk:thirdOverdueRisks.isNotEmpty,riskBannerBuilder:_thirdOverdueRiskBanner,onSelected:(caseId){Navigator.pop(context);WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_openCaseFromChart(caseId,'قسط');});})));
 }
 Widget bankDebtListing(){
  final available=debtCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده بدهی‌ها',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز بدهی بانکی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedDebtBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId),ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده بدهی‌ها',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل، حتی در یک بانک مشترک',style:TextStyle(color:muted,fontSize:11))])),const Icon(Icons.wallet,color:gold,size:27)])),Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankDebtRailTab(item,item['caseId'].toString()==caseId)).toList())),
   Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
    Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[caseBankLogo(bank,_caseTitle(selected),size:40),const SizedBox(width:9),Expanded(child:Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)))]),const SizedBox(height:8),Text(bank,style:const TextStyle(color:muted,fontSize:11)),Text('مانده کل: '+cash(bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt())),style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده'))])),
    const SizedBox(height:14),...bankItems.map(tile),
    const SizedBox(height:12),const Text('تاریخچه پرداخت',style:TextStyle(fontWeight:FontWeight.bold)),...payments.take(30).map((h)=>ListTile(dense:true,title:Text(h['title'].toString()),subtitle:Text(jdate(DateTime.parse(h['date']))),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
   ]))
  ]))]);
 }
 Widget bankDebtRailTab(Map<String,dynamic> item,bool selected){
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedDebtBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'بدهی'),child:Container(padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(color:selected?gold.withOpacity(.15):panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:selected?gold:color.withOpacity(.3))),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(color:color.withOpacity(.2),borderRadius:BorderRadius.circular(13),border:Border.all(color:color.withOpacity(.55))),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:6),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,color:selected?gold:Colors.white70)),const SizedBox(height:5),Text(fa(count.toString()),style:const TextStyle(color:gold,fontSize:10))]))));
 }
 String bankMark(String bank) {
  const marks={'بدون بانک':'—','بانک ملی':'مل','بانک ملت':'مت','بانک تجارت':'تج','بانک سپه':'سپ','بانک صادرات':'صا','بانک رفاه':'رف','بانک مسکن':'مس','بانک کشاورزی':'کش','بانک پاسارگاد':'پا','بانک پارسیان':'پر','بانک سامان':'سا','بانک اقتصاد نوین':'ان','بانک شهر':'شه','بانک دی':'دی','بانک آینده':'آی','بانک گردشگری':'گر','بانک سینا':'سی','بانک سرمایه':'سر','بانک کارآفرین':'کا','بانک خاورمیانه':'خم','بانک قرض‌الحسنه مهر ایران':'مه','بانک قرض‌الحسنه رسالت':'رس','پست بانک ایران':'پب','بانک توسعه تعاون':'تت','بانک صنعت و معدن':'صم','بانک توسعه صادرات':'تص'};
  return marks[bank]??(bank.length>2?bank.substring(0,2):bank);
 }
 Widget bankRailTab(Map<String,dynamic> item,bool selected) {
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedInstallmentBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'قسط'),child:AnimatedContainer(duration:const Duration(milliseconds:190),curve:Curves.easeOutCubic,padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:selected?[const Color(0xFF5A4724),const Color(0xFF292116)]:[const Color(0xFF292929),const Color(0xFF171717)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:selected?gold.withOpacity(.95):color.withOpacity(.28),width:selected?1.5:1),boxShadow:[BoxShadow(color:selected?gold.withOpacity(.22):Colors.black.withOpacity(.45),blurRadius:selected?13:7,offset:Offset(0,selected?4:3))]),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(gradient:LinearGradient(colors:[color.withOpacity(.85),color.withOpacity(.28)]),borderRadius:BorderRadius.circular(14),border:Border.all(color:Colors.white.withOpacity(.18)),boxShadow:[BoxShadow(color:color.withOpacity(.20),blurRadius:8,offset:const Offset(0,3))]),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:7),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,fontWeight:selected?FontWeight.bold:FontWeight.w500,color:selected?gold:Colors.white70,height:1.2)),const SizedBox(height:6),Container(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),decoration:BoxDecoration(color:count>0?gold.withOpacity(.16):Colors.white10,borderRadius:BorderRadius.circular(20)),child:Text(fa(count.toString()),style:TextStyle(fontSize:10,color:count>0?gold:muted,fontWeight:FontWeight.bold)))]))));
 }
 Widget bankMetric(String label,int value) => Expanded(child:Container(padding:const EdgeInsets.symmetric(horizontal:5,vertical:10),decoration:BoxDecoration(color:Colors.black.withOpacity(.20),borderRadius:BorderRadius.circular(12)),child:Column(children:[Text(label,style:const TextStyle(color:Colors.white60,fontSize:10),textAlign:TextAlign.center),const SizedBox(height:5),Text(cash(value),style:const TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis)])));
 Widget bankInstallmentListing(){
  final available=installmentCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده اقساط',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز قسطی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedInstallmentBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId)..sort((a,b){final ad=(a['paid'] as num)>=(a['amount'] as num),bd=(b['paid'] as num)>=(b['amount'] as num);if(ad!=bd)return ad?1:-1;return DateTime.parse(a['due']).compareTo(DateTime.parse(b['due']));});
  final ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  final total=bankItems.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paidAmount=bankItems.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round()),left=bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt()),openCount=bankItems.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
  return Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده اقساط',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل؛ امکان ثبت چند پرونده از یک بانک',style:TextStyle(color:muted,fontSize:11))])),IconButton(tooltip:'نمای کلی بانک‌ها',onPressed:_openInstallmentBanksOverview,icon:const Icon(Icons.account_balance,color:gold,size:27))])),
   Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankRailTab(item,item['caseId'].toString()==caseId)).toList())),
    Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
     Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(19),border:Border.all(color:gold.withOpacity(.38)),boxShadow:[BoxShadow(color:gold.withOpacity(.08),blurRadius:15,offset:const Offset(0,5))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[caseBankLogo(bank,_caseTitle(selected),size:42),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),Text(bank,style:const TextStyle(color:muted,fontSize:10))])),Text(fa(bankItems.length.toString())+' قسط',style:const TextStyle(color:gold,fontSize:11))]),
      const SizedBox(height:14),Row(children:[bankMetric('مجموع اقساط',total),const SizedBox(width:6),bankMetric('پرداخت‌شده',paidAmount),const SizedBox(width:6),bankMetric('مانده',left)]),
      const SizedBox(height:12),Row(children:[const Icon(Icons.bar_chart_rounded,color:gold,size:17),const SizedBox(width:6),const Text('نمودار میله‌ای اقساط این پرونده',style:TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold))]),const SizedBox(height:6),MiniInstallmentBars(items:bankItems,onTap:()=>_openCaseFromChart(caseId,'قسط')),
      const SizedBox(height:9),Row(children:[const Icon(Icons.pending_actions,color:gold,size:15),const SizedBox(width:5),Text(fa(openCount.toString())+' قسط باز',style:const TextStyle(color:Colors.white70,fontSize:11)),const Spacer(),Text(fa(payments.length.toString())+' تراکنش',style:const TextStyle(color:muted,fontSize:10))]),
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده')))
     ])),
     const SizedBox(height:16),Row(children:[const Expanded(child:Text('اقساط این پرونده',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text(fa(bankItems.length.toString())+' مورد',style:const TextStyle(color:muted,fontSize:11))]),
     const SizedBox(height:8),...bankItems.map(tile),
     const SizedBox(height:13),const Text('دفتر حسابرسی پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:14)),
     if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
     ...payments.take(30).map((h)=>ListTile(dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:5),leading:const Icon(Icons.receipt_long,color:gold,size:19),title:Text(h['title']?.toString()??'پرداخت قسط',style:const TextStyle(fontSize:12)),subtitle:Text(jdate(DateTime.parse(h['date'])),style:const TextStyle(color:muted,fontSize:10)),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
    ]))
   ]))
  ]);
 }
 Widget tile(Map<String,dynamic> x){
 final total=(x['amount'] as num).round(),p=(x['paid'] as num).round(),left=total-p,d=DateTime.parse(x['due']);
 final now=DateTime.now(),today=DateTime(now.year,now.month,now.day),due=DateTime(d.year,d.month,d.day);
 final days=due.difference(today).inDays,done=left<=0,late=!done&&days<0;
 final urgency=Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
 final bank=x['bank']?.toString()??'بدون بانک';
 final dueText=days==0?'امروز، موعد پرداخت':days>0?(fa(days.toString())+' روز تا سررسید'):(fa((-days).toString())+' روز تأخیر');
 final isInstallment=x['type']=='قسط';
 return Card(
  color:isInstallment?gold.withOpacity(.055):panel,
  elevation:0,
  margin:const EdgeInsets.only(bottom:10),
  shape:RoundedRectangleBorder(
   borderRadius:BorderRadius.circular(15),
   side:BorderSide(color:isInstallment?gold.withOpacity(.19):Colors.white.withOpacity(.055)),
  ),
  child:InkWell(
   borderRadius:BorderRadius.circular(15),
   onTap:()=>showCaseDetails(x),
   child:Container(
    decoration:BoxDecoration(
     borderRadius:BorderRadius.circular(15),
     gradient:isInstallment?LinearGradient(
      begin:Alignment.topRight,end:Alignment.bottomLeft,
      colors:[gold.withOpacity(.075),gold.withOpacity(.025),Colors.white.withOpacity(.012)],
     ):null,
    ),
    child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
     Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(x['title'],style:const TextStyle(fontWeight:FontWeight.bold)),
      Row(children:[Icon(Icons.account_balance,size:14,color:bankColor(bank)),const SizedBox(width:4),Text(bank+' • '+(x['category']??'شخصی'),style:const TextStyle(color:muted,fontSize:11))]),
      Text('سررسید '+jdate(d),style:const TextStyle(color:muted,fontSize:11))
     ])),Text(done?'تسویه':late?'معوق':'باز',style:TextStyle(color:done?Colors.green:late?Colors.redAccent:gold))]),
     const SizedBox(height:10),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('کل: '+cash(total),style:const TextStyle(color:muted,fontSize:11)),Text('مانده: '+cash(left),style:const TextStyle(color:gold,fontSize:12))]),
     const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:p/total,minHeight:5,color:gold,backgroundColor:Colors.white10)),
     if(!done)...[const SizedBox(height:9),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:days<=0?1:1-(days/30).clamp(0.0,1.0),minHeight:6,color:days<=0?Colors.redAccent:urgency,backgroundColor:Colors.white10)),Align(alignment:Alignment.centerRight,child:Text(dueText,style:TextStyle(color:days<=1?Colors.redAccent:urgency,fontSize:11,fontWeight:FontWeight.w600)))],
     Row(mainAxisAlignment:MainAxisAlignment.end,children:[
      IconButton(tooltip:'ویرایش همین قسط',visualDensity:VisualDensity.compact,onPressed:()=>editItem(x),icon:const Icon(Icons.edit_rounded,size:19,color:gold)),
      IconButton(tooltip:'ویرایش پرونده مادر',visualDensity:VisualDensity.compact,onPressed:()=>editCase(x),icon:const Icon(Icons.edit_note_rounded,size:21,color:gold)),
      PopupMenuButton<String>(tooltip:'سایر عملیات',onSelected:(v){if(v=='delete_item')deleteItem(x);if(v=='details')showCaseDetails(x);if(v=='case_menu')_showBankTabMenu(x['caseId'].toString(),x['type'].toString());},itemBuilder:(c)=>const [PopupMenuItem(value:'details',child:Text('جزئیات کامل پرونده')),PopupMenuItem(value:'delete_item',child:Text('حذف فقط همین قسط')),PopupMenuItem(value:'case_menu',child:Text('مدیریت پرونده مادر'))],icon:const Icon(Icons.more_vert,color:muted,size:20)),
      if(!done)IconButton(tooltip:'ثبت پرداخت',visualDensity:VisualDensity.compact,onPressed:()=>payFor(x),icon:const Icon(Icons.payments_outlined,size:19,color:Colors.white70)),
     ])
    ])),
   ),
  ),
 );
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
   builder: (dc) => AlertDialog(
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
        subtitle: Text(jdate(DateTime.parse(h['date'].toString()))),
        trailing: Text(cash((h['amount'] as num).round()),style: const TextStyle(color: gold,fontSize: 11)),
       )),
      ]),
     ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('بستن'))],
   ),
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
  int sumType(String t)=>items.where((x)=>x['type']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  int sumCat(String t)=>items.where((x)=>x['category']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  List<Map<String,dynamic>> casesFor(String type)=>type=='قسط'?installmentCases:debtCases;
  Map<String,int> byCase(String type){
   final result=<String,int>{};
   for(final item in casesFor(type)){
    final id=item['caseId'].toString();
    final value=_caseItems(id).fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt());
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
   reportCard('مانده بدهی‌های عادی • وضعیت فعلی',sumType('بدهی')),
   reportCard('پرداخت در بازه $periodLabel',periodPaid),
   Padding(padding:const EdgeInsets.only(top:8),child:Text('${fa(payments.length.toString())} تراکنش در این بازه',style:const TextStyle(color:muted,fontSize:11))),
   const SizedBox(height:18),
   const Text('روند پرداخت شش ماه اخیر',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
   const SizedBox(height:8),
   Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15)),child:Column(children:monthly.map((m){
    final ratio=m.total/maxMonth;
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
    ...debtCases.map((item)=>ListTile(contentPadding:EdgeInsets.zero,leading:caseBankLogo(item['bank']?.toString()??'بدون بانک',_caseTitle(item),size:34),title:Text(_caseTitle(item),style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text(item['bank']?.toString()??'بدون بانک',style:const TextStyle(color:muted,fontSize:11)),trailing:const Icon(Icons.chevron_left,color:gold),onTap:()=>showCaseDetails(item))),
    const Text('تفکیک مانده هر پرونده اقساط • بدون ادغام بانک‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('قسط'),labels:caseLabels('قسط'),colors:caseColors('قسط'),onSelect:(caseId)=>_openCaseFromChart(caseId,'قسط')),
   const SizedBox(height:16),
   const Text('تفکیک مانده هر پرونده بدهی • بدون ادغام نام‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('بدهی'),labels:caseLabels('بدهی'),colors:caseColors('بدهی'),onSelect:(caseId)=>_openCaseFromChart(caseId,'بدهی')),
   const SizedBox(height:12),
   Row(children:[const Expanded(child:Text('تاریخچه پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text('${fa(payments.length.toString())} مورد',style:const TextStyle(color:muted,fontSize:10))]),
   if(payments.isEmpty)empty('در این بازه پرداختی ثبت نشده است.'),
   ...payments.take(100).map((h)=>ListTile(
    dense:true,
    leading:const Icon(Icons.check_circle_outline,color:gold),
    title:Text(h['title']?.toString()??'پرداخت'),
    subtitle:Text(jdate(DateTime.parse(h['date'].toString()))),
    trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:12)),
   )),
  ]);
 }
 Widget reportCard(String t,num n)=>Container(margin:const EdgeInsets.only(top:9),padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Row(children:[Expanded(child:Text(t,style:const TextStyle(color:muted))),Text(cash(n),style:const TextStyle(color:gold,fontWeight:FontWeight.bold))]));
 Widget empty(String t)=>Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Center(child:Text(t,textAlign:TextAlign.center,style:const TextStyle(color:muted))));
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
   final i=entry.key,item=entry.value,value=(item['amount'] as num).toDouble(),ratio=(value/maxValue).clamp(.06,1.0);
   return Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
    Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[gold,Color.lerp(gold,const Color(0xFF76551F),.65)!]),borderRadius:const BorderRadius.vertical(top:Radius.circular(5)),boxShadow:[BoxShadow(color:gold.withOpacity(.16),blurRadius:5)]))))),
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
  return Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF191919)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:gold.withOpacity(.28)),boxShadow:[BoxShadow(color:gold.withOpacity(.07),blurRadius:12,offset:const Offset(0,4))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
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
     const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:ratio,minHeight:8,color:due!=null&&DateTime(due.year,due.month,due.day).isBefore(today)?Colors.redAccent:gold,backgroundColor:Colors.white10))
    ]));
   })
  ]));
 }
 Widget _metric(String label,String value,Color color)=>Container(padding:const EdgeInsets.symmetric(vertical:9,horizontal:4),decoration:BoxDecoration(color:Colors.black.withOpacity(.18),borderRadius:BorderRadius.circular(9)),child:Column(children:[Text(fa(value),style:TextStyle(color:color,fontWeight:FontWeight.bold,fontSize:15)),Text(label,style:const TextStyle(color:muted,fontSize:9))]));
}

class BankInstallmentsOverview extends StatelessWidget {
 final List<Map<String,dynamic>> cases;
 final List<Map<String,dynamic>> items;
 final Color Function(String) bankColor;
 final bool hasRisk;
 final Widget Function() riskBannerBuilder;
 final ValueChanged<String> onSelected;
 const BankInstallmentsOverview({super.key,required this.cases,required this.items,required this.bankColor,required this.hasRisk,required this.riskBannerBuilder,required this.onSelected});

 List<Map<String,dynamic>> _caseItems(String caseId)=>items.where((item)=>item['caseId']?.toString()==caseId).toList();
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
  final maxAmount=cases.fold<int>(1,(max,item){final value=_remaining(item['caseId'].toString());return value>max?value:max;});
  return Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:const Text('همه پرونده‌های اقساط'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(context))),
   body:SafeArea(child:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?48:0),child:SingleChildScrollView(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('نمودار میله‌ای مانده پرونده‌ها • لمس هر میله برای خلاصه پرونده',style:TextStyle(fontSize:15,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),
    SizedBox(height:142,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),amount=_remaining(id),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final barColor=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??bankColor(bank);
     final ratio=(amount/maxAmount).clamp(.035,1.0);
     return Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(10),child:SizedBox(width:76,height:138,child:Column(children:[
      SizedBox(height:15,child:Text(cash(amount),maxLines:1,overflow:TextOverflow.fade,softWrap:false,style:const TextStyle(color:gold,fontSize:8))),
      Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,widthFactor:.58,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[barColor,barColor.withOpacity(.35)]),borderRadius:const BorderRadius.vertical(top:Radius.circular(6)),boxShadow:[BoxShadow(color:barColor.withOpacity(.18),blurRadius:6,offset:const Offset(0,2))]))))),
      const SizedBox(height:5),
      Text(title,maxLines:2,textAlign:TextAlign.center,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w600)),
      Text(bank.replaceFirst('بانک ','').replaceFirst('ایران',''),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:8))
     ]))));
    }).toList()))),
    const SizedBox(height:16),
    const Text('انتخاب پرونده',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    const SizedBox(height:12),
    GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.55,
     children:cases.map((item){
      final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),color=bankColor(bank),group=_caseItems(id);
      final openCount=group.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
      return InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(15),child:Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15),border:Border.all(color:color.withOpacity(.4))),child:Row(children:[
       caseBankLogo(bank,title,size:44),const SizedBox(width:9),Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.bold)),
        Text(bank,style:const TextStyle(fontSize:10,color:muted)),
        Text('${fa(openCount.toString())} قسط باز',style:TextStyle(fontSize:10,color:color)),
       ])),
      ])));
     }).toList()),
    const SizedBox(height:22),
    const Text('نمودار مانده و اولویت سررسید هر پرونده',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    const SizedBox(height:5),
    const Text('هر میله نماینده یک پرونده مستقل است؛ پرونده‌های یک بانک با هم جمع نمی‌شوند.',style:TextStyle(color:muted,fontSize:10)),
    const SizedBox(height:12),
    ...cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final urgency=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
     final amount=_remaining(id),ratio=amount/maxAmount;
     final label=due==null?'تسویه':days<0?'${fa((-days).toString())} روز تأخیر':days==0?'امروز':'${fa(days.toString())} روز مانده';
     return Padding(padding:const EdgeInsets.only(bottom:13),child:InkWell(onTap:()=>onSelected(id),child:Column(children:[
      Row(children:[
       SizedBox(width:116,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,fontWeight:FontWeight.bold)),Text(bank,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,color:muted))])),
       Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:ratio,minHeight:12,color:urgency,backgroundColor:Colors.white10))),
       const SizedBox(width:8),
       SizedBox(width:76,child:Text(label,textAlign:TextAlign.end,style:TextStyle(fontSize:9,color:urgency))),
      ]),
      Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.only(top:3,right:116),child:Text(cash(amount),style:const TextStyle(fontSize:9,color:muted)))),
     ])));
    }),
   ])))),riskBannerBuilder()])),
  );
 }
}
).firstMatch(rawTitle);
    final title = rawTitle.replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*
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

    for (final item in items) {
    if ((item['caseId']?.toString() ?? '').isNotEmpty) continue;
    final type = item['type']?.toString() ?? 'بدهی';
    final bank = item['bank']?.toString() ?? 'بدون بانک';
    var title = item['bankTitle']?.toString().trim() ?? '';
    if (title.isEmpty) {
      title = (item['title']?.toString() ?? '').replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*$'), '');
    }
    item['caseId'] = 'legacy_' + Uri.encodeComponent(type + '|' + bank + '|' + title);
    item['caseTitle'] = title;
    item['bankTitle'] = title;
  }
final activeItems = items
      .where((x) => !deletedIds.contains(x['id'].toString()))
      .toList();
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

  final deletedAt = DateTime.now().toUtc().toIso8601String();
  for (final id in List<String>.of(deletedIds)) {
    await client.from('finance_items').update({'deleted_at': deletedAt})
        .eq('user_id', userId).eq('client_id', id);
  }

  final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
  final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{
      'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
      'title': h['title'].toString(), 'amount': amount, 'paid_at': date,
    };
  }).toList();
  if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
  }

  final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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

  final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
  final mergedPayments = <String, Map<String, dynamic>>{};
  for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
  }
  for (final raw in remotePayments as List) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {
      'cloud_id': key, 'id': r['item_client_id'].toString(),
      'title': r['title'], 'amount': r['amount'],
      'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String(),
    });
  }

  items = mergedItems.values.toList();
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
const appReleaseVersion = '0.4.4+24';
const banks=['بدون بانک','بانک ملی','بانک ملت','بانک تجارت','بانک سپه','بانک صادرات','بانک رفاه','بانک مسکن','بانک کشاورزی','بانک پاسارگاد','بانک پارسیان','بانک سامان','بانک اقتصاد نوین','بانک شهر','بانک دی','بانک آینده','بانک گردشگری','بانک سینا','بانک سرمایه','بانک کارآفرین','بانک خاورمیانه','بانک قرض‌الحسنه مهر ایران','بانک قرض‌الحسنه رسالت','پست بانک ایران','بانک توسعه تعاون','بانک صنعت و معدن','بانک توسعه صادرات'];
const bankColors=[Color(0xFF4FC3F7),Color(0xFFFFB74D),Color(0xFF81C784),Color(0xFFE57373),Color(0xFFBA68C8),Color(0xFFFFD54F),Color(0xFF4DB6AC),Color(0xFF7986CB),Color(0xFFA1887F),Color(0xFFF06292),Color(0xFF90A4AE),Color(0xFFDCE775)];
Color bankColor(String b){final i=banks.indexOf(b);return bankColors[(i<0?0:i)%bankColors.length];}
String? bankLogoName(String bank) {
 const logos={
  'بانک ملی':'melli','بانک ملت':'mellat','بانک تجارت':'tejarat','بانک سپه':'sepah',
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
class SadiApp extends StatelessWidget{const SadiApp({super.key});@override Widget build(BuildContext c)=>MaterialApp(title:'Sadi Finance',debugShowCheckedModeBanner:false,theme:ThemeData(brightness:Brightness.dark,scaffoldBackgroundColor:bg,colorScheme:const ColorScheme.dark(primary:gold,secondary:gold,surface:panel),useMaterial3:true,inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:panel,border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none))),home:const Directionality(textDirection:TextDirection.rtl,child:FinanceHome()));}

class FinanceHome extends StatefulWidget{const FinanceHome({super.key});@override State<FinanceHome> createState()=>_FinanceHomeState();}
class _FinanceHomeState extends State<FinanceHome> with WidgetsBindingObserver, TickerProviderStateMixin{
 bool authBusy=false; bool syncBusy=false;
 Future<void>? _syncInFlight;
 bool _syncAgainRequested=false;
 Timer? _autoSyncTimer;
 bool _cloudChangesPending=false;
 int _localChangeRevision=0;
 Future<void> _notificationQueue = Future<void>.value();
 String? syncError;
 DateTime? lastSyncAt;
 int lastUploadedItems=0,lastUploadedPayments=0,lastDownloadedItems=0,lastDownloadedPayments=0;
 final AudioPlayer _musicPlayer=AudioPlayer();
 bool musicEnabled=false;
 double musicVolume=0.18;
 int _musicFadeToken=0;
 late final AnimationController _riskBannerController;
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
   // A save/delete may happen while an older sync is still using its snapshot.
   // Remember the request and run one fresh pass as soon as the current pass ends.
   _syncAgainRequested = true;
   return running;
  }
  final operation = _runCloudSyncWithRetry(showMessage: showMessage);
  _syncInFlight = operation;
  return operation.whenComplete(() {
   if (identical(_syncInFlight, operation)) _syncInFlight = null;
   if (_syncAgainRequested) {
    _syncAgainRequested = false;
    unawaited(syncCloud(showMessage: showMessage));
   }
  });
 }

 // Retry transient network resets. Upserts use stable user/client IDs, so replaying
 // a partially completed sync is safe and does not create duplicate finance rows.
 Future<void> _runCloudSyncWithRetry({bool showMessage=false}) async {
  const retryDelays = <int>[1, 2, 4];
  for (var attempt = 0; ; attempt++) {
   try {
    await _performCloudSync(showMessage: showMessage);
    return;
   } catch (error) {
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
    if (!isNetworkFailure || attempt >= retryDelays.length) rethrow;
    await Future.delayed(Duration(seconds: retryDelays[attempt]));
   }
  }
 }

 Future<void> _performCloudSync({bool showMessage=false}) async {
  final revisionAtSyncStart = _localChangeRevision;
  if (!supabaseConfigured) throw StateError('تنظیمات اتصال Supabase کامل نیست.');
  if (signedInUser == null) throw StateError('حساب Google به Supabase متصل نیست.');
  syncBusy = true;
  syncError = null;
  if (mounted) setState(() {});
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
   for (final id in deletedIdsToSync) {
    await client.from('finance_items').update({'deleted_at':deletedAt}).eq('user_id',userId).eq('client_id',id);
   }

   final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
   final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
     'title': h['title'].toString(), 'amount': amount, 'paid_at': date};
   }).toList();
   if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
    sentPayments = paymentRows.length;
   }

   final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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
   final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
   final remotePaymentList = remotePayments as List;
   final mergedPayments = <String, Map<String, dynamic>>{};
   for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
   }
   for (final raw in remotePaymentList) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {'cloud_id': key, 'id': r['item_client_id'].toString(),
     'title': r['title'], 'amount': r['amount'], 'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String()});
   }
   items = mergedItems.values.toList();
   history = mergedPayments.values.toList()..sort((a,b) => DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
   final prefs = await SharedPreferences.getInstance();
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
   if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content:Text('همگام‌سازی موفق. ارسال: $sentItems پرونده و $sentPayments پرداخت؛ بازیابی: ${items.length} پرونده و ${remotePaymentList.length} پرداخت.'),
    duration:const Duration(seconds:6)));
  } catch (e) {
   syncError = e.toString();
   if (mounted) setState(() {});
   rethrow;
  } finally {
   syncBusy = false;
   if (mounted) setState(() {});
  }
 }

 int tab=0;bool loading=true;bool remindersEnabled=true;int reminderHour=9,reminderMinute=0;String? selectedInstallmentBank, selectedDebtBank; String reportPeriod='همه';
 List<String> installmentBankOrder=[], debtBankOrder=[];
 List<Map<String,dynamic>> items=[],history=[]; Set<String> deletedItemIds={};
 List<FinanceSection> financeSections=FinanceSection.defaults();
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);_riskBannerController=AnimationController(vsync:this,duration:const Duration(seconds:12))..repeat();load();_loadMusicSettings();}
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
  unawaited(_musicPlayer.dispose());
  _riskBannerController.dispose();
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
   final encoded=await rootBundle.loadString('assets/audio/sadi_calm.ogg.b64');
   final bytes=base64Decode(encoded.trim());
   await _musicPlayer.setReleaseMode(ReleaseMode.loop);
   await _musicPlayer.setVolume(0);
   await _musicPlayer.play(BytesSource(bytes,mimeType:'audio/ogg'));
   await _fadeMusic(0,musicVolume);
  } catch(error) {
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
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,
   title:const Row(children:[Icon(Icons.music_note,color:gold),SizedBox(width:8),Text('تنظیم صدای موسیقی')]),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('${(value*100).round()}٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:18)),
    Slider(value:value,min:0,max:1,activeColor:gold,inactiveColor:Colors.white12,onChanged:(v){refresh(()=>value=v);musicVolume=v;unawaited(_musicPlayer.setVolume(v));}),
    const Text('برای تغییر صدا، نشان موسیقی را چند لحظه نگه دار.',style:TextStyle(color:muted,fontSize:11)),
   ]),
   actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('بستن'))],
  )));
  musicVolume=value;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setDouble('sf_music_volume',value);
 }
 Widget _musicFloatingControl()=>Positioned(
  right:16,bottom:tab==1||tab==2?88:14,
  child:Tooltip(message:musicEnabled?'خاموش کردن موسیقی • نگه‌داشتن برای تنظیم صدا':'پخش موسیقی ملایم • نگه‌داشتن برای تنظیم صدا',
   child:GestureDetector(onTap:_toggleMusic,onLongPress:_showMusicVolumeControl,
    child:Container(width:50,height:50,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xFF28231A),border:Border.all(color:gold.withOpacity(.8)),boxShadow:[BoxShadow(color:gold.withOpacity(.22),blurRadius:14,offset:const Offset(0,4))]),child:Icon(musicEnabled?Icons.music_note_rounded:Icons.music_off_rounded,color:gold,size:25)),
   ),
  ),
 );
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
   builder: (dialogContext) => AlertDialog(
    backgroundColor: panel,
    title: const Text('تغییرات نسخه جدید'),
    content: SingleChildScrollView(
     child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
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
     FilledButton(
      style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: bg),
      onPressed: () => Navigator.of(dialogContext).pop(),
      child: const Text('متوجه شدم'),
     ),
    ],
   ),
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
   _ensureCaseIds();
  final deleted=p.getStringList('sf_deleted_item_ids')??<String>[];
  deletedItemIds=deleted.toSet();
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
  final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   backgroundColor:panel,
   title:const Text('حذف پرونده'),
   content:Text('«${item['title']}» از فهرست حذف شود؟ این حذف روی دستگاه‌های دیگر همگام می‌شود.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))],
  ));
  if(confirmed!=true)return;
  setState((){deletedItemIds.add(id);items.removeWhere((x)=>x['id'].toString()==id);});
  await save();
 }
 Future<void> save() async {
  // Persist locally first so the form never waits for notifications or network sync.
  final p = await SharedPreferences.getInstance();
  await p.setString('sf_items', jsonEncode(items));
  await p.setString('sf_history', jsonEncode(history));
  await p.setStringList('sf_deleted_item_ids', deletedItemIds.toList());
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('اطلاعات ذخیره شد؛ به‌روزرسانی یادآورها با خطا روبه‌رو شد.')),
          );
        }
      });

  // Keep edits local immediately; sync after an idle period or when leaving the app.
  _scheduleAutoSync();
}
 int get remaining=>items.fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
 // Only payments belonging to currently active cases contribute to totals and reports.
 List<Map<String,dynamic>> get activePaymentHistory {
  final activeIds=items.map((item)=>item['id']?.toString()).whereType<String>().toSet();
  return history.where((entry){
   final id=entry['id']?.toString();
   return id!=null && activeIds.contains(id) && !deletedItemIds.contains(id);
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
          child: AlertDialog(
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
          ),
        );
      },
    ),
  );
 }

 Future<void> notificationSettings() async {
  var enabled=remindersEnabled;
  var selected=TimeOfDay(hour:reminderHour,minute:reminderMinute);
  await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:const Text('تنظیمات یادآوری'),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('فعال‌سازی یادآوری سررسید'),subtitle:const Text('یک روز قبل از موعد پرداخت'),activeColor:gold,value:enabled,onChanged:(v)=>refresh(()=>enabled=v)),
    ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.access_time,color:gold),title:const Text('ساعت نمایش اعلان'),subtitle:Text('ساعت انتخاب‌شده: ${selected.format(c)}'),onTap:()async{final t=await showTimePicker(context:c,initialTime:selected,builder:(ctx,w)=>Theme(data:Theme.of(ctx).copyWith(colorScheme:const ColorScheme.dark(primary:gold,surface:panel)),child:w!));if(t!=null)refresh(()=>selected=t);}),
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
  )));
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
    builder: (dialogContext) => AlertDialog(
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
    ),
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
   builder: (dialogContext) => AlertDialog(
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
   ),
  );
 }

  void _ensureCaseIds() {
   for (final item in items) {
    if ((item['caseId']?.toString() ?? '').isNotEmpty) continue;
    final type=item['type']?.toString()??'بدهی',bank=item['bank']?.toString()??'بدون بانک';
    var title=item['bankTitle']?.toString().trim()??'';
    if(title.isEmpty){title=item['title']?.toString()??'';title=title.replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*$'),'');}
    item['caseId']='legacy_'+Uri.encodeComponent(type+'|'+bank+'|'+title);
    item['caseTitle']=title;item['bankTitle']=title;
   }
  }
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
  List<Map<String,dynamic>> get debtCases=>_casesForType('بدهی');
 Future<void> add(String type) async {
  final name = TextEditingController();
  final amount = TextEditingController();
  final count = TextEditingController(text: '12');
  String category = financeSections.isNotEmpty ? financeSections.first.name : 'شخصی', bank = 'بدون بانک';
  String selectedType = type;
  DateTime? due;
  var submitting = false;

  await showDialog(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (c, refresh) => AlertDialog(
        backgroundColor: panel,
        title: const Text('ثبت قسط یا بدهی'),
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
                ],
                onChanged: submitting ? null : (value) => refresh(() => selectedType = value ?? selectedType),
              ),
              const SizedBox(height: 10),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'عنوان / نام طلبکار')),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: InputDecoration(labelText: selectedType == 'قسط' ? 'مبلغ هر قسط (تومان)' : 'مبلغ بدهی (تومان)'),
              ),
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
                title: const Text('تاریخ شروع اولین قسط / سررسید *'),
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
      ),
    ),
  );
  name.dispose();
  amount.dispose();
  count.dispose();
 }
 Future<void> editItem(Map<String,dynamic> x) async {
  final name=TextEditingController(text:x['title']?.toString()??'');
  final amount=TextEditingController(text:(x['amount'] as num).round().toString());
  var bank=x['bank']?.toString()??'بدون بانک',category=x['category']?.toString()??'شخصی';
  var due=DateTime.parse(x['due'].toString());
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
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
  )));
  name.dispose();amount.dispose();
 }
 Future<void> editCase(Map<String,dynamic> source) async {
  _ensureCaseIds();
  final caseId=source['caseId'].toString(),group=_caseItems(source['caseId'].toString());
  if(group.isEmpty)return;
  final first=group.first;
  final title=TextEditingController(text:_caseTitle(first));
  final amount=TextEditingController(text:(first['amount'] as num).round().toString());
  final count=TextEditingController(text:group.length.toString());
  var bank=first['bank']?.toString()??'بدون بانک',category=first['category']?.toString()??'شخصی';
  var due=DateTime.parse(first['due'].toString()),busy=false;
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:Text('ویرایش کامل پرونده '+_caseTitle(first)),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:title,decoration:const InputDecoration(labelText:'عنوان اصلی پرونده')),
    const SizedBox(height:10),
    TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:InputDecoration(labelText:first['type']=='قسط'?'مبلغ هر قسط (تومان)':'مبلغ بدهی (تومان)')),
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
    const Text('این تغییرات روی تمام اقساط همین پرونده اعمال می‌شود. برای تغییر مستقل، گزینه ویرایش همان قسط را انتخاب کن.',style:TextStyle(color:muted,fontSize:11,height:1.6))
   ])),
   actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:busy?null:()async{
    final a=parseFaInt(amount.text),n=first['type']=='قسط'?(parseFaInt(count.text)??0):1;
    if(title.text.trim().isEmpty||a==null||a<=0||n<1||n>600){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('عنوان، مبلغ و تعداد اقساط را بررسی کنید.')));return;}
    final ordered=_caseItems(caseId);
    if(ordered.any((item)=>(item['paid'] as num).round()>a)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('مبلغ هر قسط نمی‌تواند کمتر از پرداخت‌های ثبت‌شده همان قسط باشد.')));return;}
    if(n<ordered.length && ordered.skip(n).any((item)=>(item['paid'] as num).round()>0)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تعداد را نمی‌توان کمتر از اقساط انتهایی دارای پرداخت کرد.')));return;}
    refresh(()=>busy=true);
    try{
     final j=Jalali.fromDateTime(due),keep=math.min(n,ordered.length);
     for(var i=0;i<keep;i++){
      final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
      final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
      final item=ordered[i];
      item['caseTitle']=title.text.trim();item['bankTitle']=title.text.trim();
      item['title']=first['type']=='قسط'?title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString():title.text.trim();
      item['amount']=a;item['bank']=bank;item['category']=category;item['due']=nextDue.toIso8601String();
     }
     if(n>ordered.length){
      for(var i=ordered.length;i<n;i++){
       final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
       final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
       items.add({'id':DateTime.now().microsecondsSinceEpoch.toString()+'_'+i.toString(),'caseId':caseId,'caseTitle':title.text.trim(),'bankTitle':title.text.trim(),'title':title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString(),'type':'قسط','amount':a,'paid':0,'due':nextDue.toIso8601String(),'category':category,'bank':bank});
      }
     }else if(n<ordered.length){
      final removed=ordered.skip(n).map((item)=>item['id'].toString()).toSet();
      deletedItemIds.addAll(removed);items.removeWhere((item)=>removed.contains(item['id'].toString()));
     }
     await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
    }catch(error){if(dc.mounted)refresh(()=>busy=false);if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('ویرایش پرونده انجام نشد: '+error.toString())));}
   },child:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('اعمال تغییرات روی پرونده'))]
  )));
  title.dispose();amount.dispose();count.dispose();
 }
 Future<void> payFor(Map<String,dynamic> x)async{final ctrl=TextEditingController();final left=(x['amount'] as num).round()-(x['paid'] as num).round();await showDialog(context:context,builder:(dc)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:Column(mainAxisSize:MainAxisSize.min,children:[Text(x['title'] as String),Text('مانده: ${cash(left)}',style:const TextStyle(color:gold)),TextField(controller:ctrl,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ پرداختی')),TextButton(onPressed:()=>ctrl.text=left.toString(),child:const Text('پرداخت کامل'))]),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{final a=parseFaInt(ctrl.text);if(a==null||a<=0||a>left)return;x['paid']=(x['paid'] as num).round()+a;history.insert(0,{'title':x['title'],'amount':a,'date':DateTime.now().toIso8601String(),'id':x['id']});await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);},child:const Text('ثبت پرداخت'))]));}
 Future<void> pay()async{if(open.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ابتدا یک بدهی یا قسط ثبت کنید.')));return;}String id=open.first['id'] as String;await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:DropdownButtonFormField<String>(isExpanded:true,value:id,items:open.map((x)=>DropdownMenuItem(value:x['id'] as String,child:Text(x['title'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>refresh(()=>id=v??id)),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:(){final x=items.firstWhere((e)=>e['id']==id);Navigator.pop(dc);payFor(x);},child:const Text('ادامه'))])));}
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
   builder:(sheetContext)=>SafeArea(child:Container(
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
   )),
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
  await showDialog<void>(context:context,barrierDismissible:false,builder:(dialogContext)=>Dialog.fullscreen(child:Scaffold(backgroundColor:bg,
   appBar:AppBar(automaticallyImplyLeading:false,backgroundColor:panel,title:const Text('هشدار مهم بانکی',style:TextStyle(color:Colors.redAccent,fontWeight:FontWeight.bold)),actions:[IconButton(onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close))]),
   body:ListView(padding:const EdgeInsets.all(18),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Colors.redAccent.withOpacity(.10),borderRadius:BorderRadius.circular(16),border:Border.all(color:Colors.redAccent.withOpacity(.55))),child:const Text('بانک ممکن است با رسیدن تعداد اقساط معوق هر پرونده به سه مورد، حساب را مسدود کند. برای جلوگیری از رسیدن به این وضعیت، پرونده‌های زیر را بررسی کن.',style:TextStyle(height:1.8,fontWeight:FontWeight.w600))),
    const SizedBox(height:16),
    ...risks.map((risk)=>Card(color:panel,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15),side:BorderSide(color:Colors.redAccent.withOpacity(.55))),child:ListTile(contentPadding:const EdgeInsets.all(12),leading:const Icon(Icons.warning_amber_rounded,color:Colors.redAccent,size:32),title:Text(risk.caseTitle,style:const TextStyle(fontWeight:FontWeight.bold)),
     subtitle:Text(risk.alreadyAtThreshold?'${risk.bank} • ${fa(risk.overdueCount.toString())} قسط معوق؛ حد خطر رد شده است':'${risk.bank} • دو قسط معوق؛ سررسید سوم ${risk.daysUntilThirdDue==0?'امروز':'تا '+fa(risk.daysUntilThirdDue.toString())+' روز دیگر'}'),
     trailing:const Icon(Icons.chevron_left,color:gold),onTap:(){Navigator.pop(dialogContext);WidgetsBinding.instance.addPostFrameCallback((_){final found=items.where((item)=>item['caseId']?.toString()==risk.caseId);if(mounted&&found.isNotEmpty)showCaseDetails(found.first);});}))),
   ]),
   bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg,padding:const EdgeInsets.symmetric(vertical:15)),onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.check_circle_outline),label:const Text('متوجه شدم؛ بررسی می‌کنم')))),
  )));
 }
 Widget _thirdOverdueRiskBanner(){
  final risks=thirdOverdueRisks;
  if(risks.isEmpty)return const SizedBox.shrink();
  final first=risks.first;
  final message=first.alreadyAtThreshold?'هشدار فوری: ${first.caseTitle} • ${first.bank} • سه قسط یا بیشتر معوق':'هشدار بانکی: ${first.caseTitle} • ${first.bank} • سررسید سوم تا ${fa(first.daysUntilThirdDue.toString())} روز دیگر';
  return Positioned(top:3,left:8,right:8,height:34,child:Container(decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF7B3030),Color(0xFF351313),Color(0xFF1E0B0B)]),borderRadius:BorderRadius.circular(10),border:Border.all(color:Colors.redAccent.withOpacity(.65),width:1),boxShadow:[BoxShadow(color:Colors.redAccent.withOpacity(.20),blurRadius:9,offset:const Offset(0,3)),const BoxShadow(color:Colors.black54,blurRadius:3,offset:Offset(0,2))]),child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(10),child:InkWell(borderRadius:BorderRadius.circular(10),onTap:()=>_showThirdOverdueRiskDialog(risks),
   child:Row(children:[const Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Icon(Icons.warning_amber_rounded,color:Colors.orangeAccent,size:18)),
    Expanded(child:ClipRect(child:SlideTransition(position:Tween<Offset>(begin:const Offset(1,0),end:const Offset(-1,0)).animate(CurvedAnimation(parent:_riskBannerController,curve:Curves.linear)),child:Text(message,maxLines:1,softWrap:false,overflow:TextOverflow.visible,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12))))),
    const Padding(padding:EdgeInsets.symmetric(horizontal:7),child:Icon(Icons.touch_app_rounded,color:Colors.white70,size:16))])))));
 }
@override Widget build(BuildContext c){if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator(color:gold)));final pages=[dashboard(),listing('قسط'),listing('بدهی'),report(),SadiAiScreen(items:items,history:activePaymentHistory)];final hasRisk=thirdOverdueRisks.isNotEmpty;return Listener(onPointerDown:(_)=>_restartAutoSyncTimer(),child:Scaffold(body:SafeArea(child:Stack(fit:StackFit.expand,children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?39:0),child:pages[tab])),_thirdOverdueRiskBanner(),_musicFloatingControl()])),floatingActionButton:tab==1||tab==2?FloatingActionButton(backgroundColor:gold,foregroundColor:bg,onPressed:()=>add(tab==1?'قسط':'بدهی'),child:const Icon(Icons.add)):null,bottomNavigationBar:NavigationBar(backgroundColor:panel,indicatorColor:gold.withOpacity(.16),selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.grid_view),label:'خانه'),NavigationDestination(icon:Icon(Icons.event_note),label:'اقساط'),NavigationDestination(icon:Icon(Icons.wallet),label:'بدهی‌ها'),NavigationDestination(icon:Icon(Icons.bar_chart),label:'گزارش'),NavigationDestination(icon:Icon(Icons.auto_awesome),label:'Sadi AI')])));}
 Widget dashboard(){
 final now=DateTime.now();
 final upcomingDue=FinanceDashboardMetrics.upcomingOpenItems(items:items,today:now,days:3);
 final jalaliMonth=Jalali.fromDateTime(now);
 final monthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).toDateTime();
 final nextMonthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).addMonths(1).toDateTime();
 final dashboardMetrics=FinanceDashboardMetrics.calculate(items:items,paymentHistory:activePaymentHistory,monthStart:monthStart,nextMonthStart:nextMonthStart,today:now);
 return ListView(padding:const EdgeInsets.all(18),children:[
 Row(children:[const Icon(Icons.account_balance_wallet,color:gold,size:32),const SizedBox(width:10),Expanded(child:InkWell(onTap:showAboutMaker,borderRadius:BorderRadius.circular(13),child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),decoration:BoxDecoration(color:gold.withOpacity(.055),borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withOpacity(.28))),child:Row(children:[const Icon(Icons.touch_app_rounded,color:gold,size:17),const SizedBox(width:8),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('SADI FINANCE',style:TextStyle(color:gold,fontWeight:FontWeight.bold,letterSpacing:2)),Text('مدیریت هوشمند مالی',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),Text('ارتباط و پشتیبانی',style:TextStyle(color:muted,fontSize:10))])),const Icon(Icons.chevron_left_rounded,color:gold,size:19)])))),IconButton(tooltip:signedInUser?.email??'ورود با Google',onPressed:authBusy?null:()=>signedInUser==null?signInWithGoogle():signOutGoogle(),icon:authBusy?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2,color:gold)):Icon(signedInUser==null?Icons.account_circle_outlined:Icons.verified_user,color:gold)),IconButton(tooltip:'پشتیبان‌گیری و بازیابی',onPressed:backupRestoreMenu,icon:const Icon(Icons.backup_outlined,color:gold)),IconButton(tooltip:'تنظیمات یادآوری',onPressed:notificationSettings,icon:const Icon(Icons.notifications_active_outlined,color:gold))]),
 Row(children:[
  Expanded(child:Text(syncBusy?'در حال همگام‌سازی...':lastSyncAt!=null?'آخرین همگام‌سازی موفق: ${jdate(lastSyncAt!)} ساعت ${fa(lastSyncAt!.hour.toString().padLeft(2,'0'))}:${fa(lastSyncAt!.minute.toString().padLeft(2,'0'))}':'وضعیت همگام‌سازی: هنوز انجام نشده',style:const TextStyle(color:muted,fontSize:11))),
  FilledButton.tonalIcon(onPressed:syncBusy?null:()async{try{await syncCloud(showMessage:true);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('همگام‌سازی ناموفق: $e'),duration:const Duration(seconds:8)));}},icon:syncBusy?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.cloud_sync),label:const Text('همگام‌سازی')),
 ]),
 if(lastSyncAt!=null) Padding(padding:const EdgeInsets.only(top:7),child:Text('ارسال: $lastUploadedItems مورد / $lastUploadedPayments پرداخت  •  سرور: $lastDownloadedItems مورد / $lastDownloadedPayments پرداخت',style:const TextStyle(color:muted,fontSize:10))),
 if(syncError!=null) Padding(padding:const EdgeInsets.only(top:5),child:Text('آخرین خطا: $syncError',style:const TextStyle(color:Colors.redAccent,fontSize:10))),
 const SizedBox(height:22),Text('امروز  ${jdate(DateTime.now())}',style:const TextStyle(color:muted)),
 const SizedBox(height:12),Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF191919)]),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('مجموع مانده بدهی'),const SizedBox(height:10),Text(cash(dashboardMetrics.remainingBalance),style:const TextStyle(color:gold,fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:15),Row(children:[Expanded(child:Text('پرداخت‌شده\n${cash(dashboardMetrics.paidTotal)}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('اقساط باز\n${items.where((x)=>x['type']=='قسط'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('بدهی باز\n${items.where((x)=>x['type']=='بدهی'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12)))]) ])),
 const SizedBox(height:14),FinanceDashboardSummary(metrics:dashboardMetrics,formatMoney:(value)=>cash(value.round()),formatDate:jdate,formatDigits:fa),const SizedBox(height:22),Row(children:[const Expanded(child:Text('دسترسی سریع',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold))),IconButton(tooltip:'مدیریت بخش‌های مالی',onPressed:_manageFinanceSections,icon:const Icon(Icons.tune_rounded,color:gold))]),const SizedBox(height:10),Row(children:[quick(Icons.add_card,'ثبت قسط',()=>add('قسط')),const SizedBox(width:8),quick(Icons.add,'ثبت بدهی',()=>add('بدهی')),const SizedBox(width:8),quick(Icons.payments,'ثبت پرداخت',pay)]),
 const SizedBox(height:22),const Text('سررسیدهای سه روز آینده',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:8),...upcomingDue.map(tile),if(upcomingDue.isEmpty)empty('در سه روز آینده سررسید بازی وجود ندارد'),const SizedBox(height:12),const Text('اطلاعات به‌صورت محلی روی گوشی ذخیره می‌شود.',style:TextStyle(color:muted,fontSize:12))
 ]);
}
Widget quick(IconData i,String t,VoidCallback f)=>Expanded(child:InkWell(onTap:f,borderRadius:BorderRadius.circular(14),child:Container(padding:const EdgeInsets.symmetric(vertical:17,horizontal:3),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Column(children:[Icon(i,color:gold),const SizedBox(height:8),Text(t,style:const TextStyle(fontSize:11))]))));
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
 Future<void> _manageFinanceSections() async {
  await showDialog<void>(context:context,builder:(dialogContext)=>FinanceSectionsManager(initialSections:financeSections,onSave:_saveFinanceSections));
 }
 Future<void> _saveFinanceSections(List<FinanceSection> updated) async {
  final previous=List<FinanceSection>.of(financeSections);
  final originalItems=items.map((item)=>Map<String,dynamic>.from(item)).toList();
  final oldByName={for(final section in previous)section.name:section};
  final newById={for(final section in updated)section.id:section};
  final prefs=await SharedPreferences.getInstance();
  final previousSectionsJson=jsonEncode(previous.map((section)=>section.toJson()).toList());
  final previousItemsJson=jsonEncode(originalItems);
  final updatedSectionsJson=jsonEncode(updated.map((section)=>section.toJson()).toList());
  final updatedItems=originalItems.map((item)=>Map<String,dynamic>.from(item)).toList();
  var recordsChanged=false;
  for(final item in updatedItems){
   final oldName=(item['category']??'شخصی').toString();
   final oldSection=oldByName[oldName];
   if(oldSection==null)continue;
   final newSection=newById[oldSection.id];
   if(newSection!=null && newSection.name!=oldName){item['category']=newSection.name;recordsChanged=true;}
  }
  try{
   await prefs.setString('sf_finance_sections_v1',updatedSectionsJson);
   if(recordsChanged){
    items=updatedItems;
    await save();
   }
   financeSections=List<FinanceSection>.of(updated);
   if(mounted)setState((){});
  }catch(error){
   financeSections=previous;
   items=originalItems;
   try{
    await prefs.setString('sf_finance_sections_v1',previousSectionsJson);
    await prefs.setString('sf_items',previousItemsJson);
   }catch(_){}
   rethrow;
  }
 }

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
      builder: (context, refresh) => AlertDialog(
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
      ),
    ),
  );
 }
 Future<void> showCaseDetails(Map<String,dynamic> source) async {
  final group=_caseItems(source['caseId'].toString());if(group.isEmpty)return;
  final ids=group.map((x)=>x['id'].toString()).toSet();
  final payments=history.where((h)=>ids.contains(h['id']?.toString())).toList()..sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  final total=group.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paid=group.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
  final left=(total-paid).clamp(0,1<<60),bank=source['bank']?.toString()??'بدون بانک';
  await Navigator.push(context,MaterialPageRoute(builder:(routeContext)=>Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:Text(_caseTitle(source),maxLines:1,overflow:TextOverflow.ellipsis),actions:[IconButton(tooltip:'ویرایش کامل پرونده',onPressed:(){Navigator.pop(routeContext);editCase(source);},icon:const Icon(Icons.edit_note,color:gold))]),
   body:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:thirdOverdueRisks.isEmpty?0:39),child:ListView(padding:const EdgeInsets.all(16),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Row(children:[caseBankLogo(bank,_caseTitle(source),size:52),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(bank,style:const TextStyle(color:muted,fontSize:12)),Text(_caseTitle(source),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18))]))])),
    const SizedBox(height:12),Row(children:[bankMetric('مجموع',total),const SizedBox(width:8),bankMetric('پرداخت‌شده',paid),const SizedBox(width:8),bankMetric('مانده',left)]),
    const SizedBox(height:16),Text('پیشرفت پرداخت پرونده • '+(total==0?'۰':fa((paid*100/total).round().toString()))+'٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:paid/total,minHeight:12,color:gold,backgroundColor:Colors.white12)),
    const SizedBox(height:18),CaseAnalyticsPanel(items:group,total:total,paid:paid,remaining:left),
    const SizedBox(height:20),const Text('برنامه اقساط و سررسیدها',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    ...group.asMap().entries.map((entry){final i=entry.key,x=entry.value;final due=DateTime.parse(x['due'].toString()),a=(x['amount'] as num).round(),p=(x['paid'] as num).round();return Card(color:panel,child:ListTile(onTap:(){Navigator.pop(routeContext);editItem(x);},leading:CircleAvatar(backgroundColor:gold.withOpacity(.14),child:Text(fa((i+1).toString()),style:const TextStyle(color:gold))),title:Text(x['title'].toString()),subtitle:Text('سررسید: '+jdate(due)+' • پرداخت: '+cash(p)),trailing:Text(cash(a-p),style:const TextStyle(color:gold,fontSize:11))));}),
    const SizedBox(height:18),const Text('نمودار پرداخت‌ها و سوابق تراکنش',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
    ...payments.map((h){final a=(h['amount'] as num).round(),ratio=total==0?0.0:(a/total).clamp(0.0,1.0);return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:Text(h['title']?.toString()??'پرداخت',style:const TextStyle(fontSize:12))),Text(cash(a),style:const TextStyle(color:gold,fontSize:11))]),const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(value:ratio,minHeight:7,color:gold,backgroundColor:Colors.white10)),Text(jdate(DateTime.parse(h['date'].toString())),style:const TextStyle(color:muted,fontSize:10))]));})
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
  final action=await showModalBottomSheet<String>(context:context,backgroundColor:panel,builder:(c)=>SafeArea(child:Wrap(children:[
   ListTile(leading:const Icon(Icons.edit,color:gold),title:const Text('ویرایش کامل پرونده مادر'),onTap:()=>Navigator.pop(c,'edit')),
   ListTile(leading:const Icon(Icons.drive_file_rename_outline,color:gold),title:const Text('تغییر عنوان پرونده'),onTap:()=>Navigator.pop(c,'rename')),
   ListTile(leading:const Icon(Icons.analytics_outlined,color:gold),title:const Text('مشاهده جزئیات و نمودارها'),onTap:()=>Navigator.pop(c,'details')),
   ListTile(leading:const Icon(Icons.swap_vert,color:gold),title:const Text('تغییر ترتیب بانک‌ها'),onTap:()=>Navigator.pop(c,'reorder')),
   ListTile(leading:const Icon(Icons.delete_forever,color:Colors.redAccent),title:const Text('حذف کامل این پرونده'),onTap:()=>Navigator.pop(c,'delete'))
  ])));
  if(action=='edit'){await editCase(first);return;}if(action=='details'){await showCaseDetails(first);return;}if(action=='reorder'){await _editBankOrder(type);return;}
  if(action=='rename'){
   final ctrl=TextEditingController(text:_caseTitle(first));
   final nextName=await showDialog<String>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('تغییر عنوان پرونده'),content:TextField(controller:ctrl,decoration:const InputDecoration(labelText:'عنوان نمایشی جدید')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,ctrl.text.trim()),child:const Text('ذخیره'))]));
   if(nextName!=null&&nextName.isNotEmpty){for(final item in group){item['caseTitle']=nextName;item['bankTitle']=nextName;if(item['type']=='قسط'){final match=RegExp(r'قسط (\d+) از (\d+)').firstMatch(item['title'].toString());final suffix=match==null?'':' - قسط '+match.group(1)!+' از '+match.group(2)!;item['title']=nextName+suffix;}else{item['title']=nextName;}}await save();if(mounted)setState((){});}ctrl.dispose();return;
  }
  if(action=='delete'){
   final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('حذف کامل پرونده'),content:Text('تمام اقساط یا بدهی‌های «'+_caseTitle(first)+'» حذف شوند؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف کامل'))]));
   if(confirmed==true){final ids=group.map((x)=>x['id'].toString()).toSet();deletedItemIds.addAll(ids);items.removeWhere((x)=>ids.contains(x['id'].toString()));await save();if(mounted)setState((){});}
  }
 }
 Future<void> _openInstallmentBanksOverview() async {
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>BankInstallmentsOverview(cases:installmentCases,items:items,bankColor:bankColor,hasRisk:thirdOverdueRisks.isNotEmpty,riskBannerBuilder:_thirdOverdueRiskBanner,onSelected:(caseId){Navigator.pop(context);WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_openCaseFromChart(caseId,'قسط');});})));
 }
 Widget bankDebtListing(){
  final available=debtCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده بدهی‌ها',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز بدهی بانکی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedDebtBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId),ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده بدهی‌ها',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل، حتی در یک بانک مشترک',style:TextStyle(color:muted,fontSize:11))])),const Icon(Icons.wallet,color:gold,size:27)])),Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankDebtRailTab(item,item['caseId'].toString()==caseId)).toList())),
   Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
    Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[caseBankLogo(bank,_caseTitle(selected),size:40),const SizedBox(width:9),Expanded(child:Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)))]),const SizedBox(height:8),Text(bank,style:const TextStyle(color:muted,fontSize:11)),Text('مانده کل: '+cash(bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt())),style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده'))])),
    const SizedBox(height:14),...bankItems.map(tile),
    const SizedBox(height:12),const Text('تاریخچه پرداخت',style:TextStyle(fontWeight:FontWeight.bold)),...payments.take(30).map((h)=>ListTile(dense:true,title:Text(h['title'].toString()),subtitle:Text(jdate(DateTime.parse(h['date']))),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
   ]))
  ]))]);
 }
 Widget bankDebtRailTab(Map<String,dynamic> item,bool selected){
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedDebtBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'بدهی'),child:Container(padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(color:selected?gold.withOpacity(.15):panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:selected?gold:color.withOpacity(.3))),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(color:color.withOpacity(.2),borderRadius:BorderRadius.circular(13),border:Border.all(color:color.withOpacity(.55))),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:6),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,color:selected?gold:Colors.white70)),const SizedBox(height:5),Text(fa(count.toString()),style:const TextStyle(color:gold,fontSize:10))]))));
 }
 String bankMark(String bank) {
  const marks={'بدون بانک':'—','بانک ملی':'مل','بانک ملت':'مت','بانک تجارت':'تج','بانک سپه':'سپ','بانک صادرات':'صا','بانک رفاه':'رف','بانک مسکن':'مس','بانک کشاورزی':'کش','بانک پاسارگاد':'پا','بانک پارسیان':'پر','بانک سامان':'سا','بانک اقتصاد نوین':'ان','بانک شهر':'شه','بانک دی':'دی','بانک آینده':'آی','بانک گردشگری':'گر','بانک سینا':'سی','بانک سرمایه':'سر','بانک کارآفرین':'کا','بانک خاورمیانه':'خم','بانک قرض‌الحسنه مهر ایران':'مه','بانک قرض‌الحسنه رسالت':'رس','پست بانک ایران':'پب','بانک توسعه تعاون':'تت','بانک صنعت و معدن':'صم','بانک توسعه صادرات':'تص'};
  return marks[bank]??(bank.length>2?bank.substring(0,2):bank);
 }
 Widget bankRailTab(Map<String,dynamic> item,bool selected) {
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedInstallmentBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'قسط'),child:AnimatedContainer(duration:const Duration(milliseconds:190),curve:Curves.easeOutCubic,padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:selected?[const Color(0xFF5A4724),const Color(0xFF292116)]:[const Color(0xFF292929),const Color(0xFF171717)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:selected?gold.withOpacity(.95):color.withOpacity(.28),width:selected?1.5:1),boxShadow:[BoxShadow(color:selected?gold.withOpacity(.22):Colors.black.withOpacity(.45),blurRadius:selected?13:7,offset:Offset(0,selected?4:3))]),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(gradient:LinearGradient(colors:[color.withOpacity(.85),color.withOpacity(.28)]),borderRadius:BorderRadius.circular(14),border:Border.all(color:Colors.white.withOpacity(.18)),boxShadow:[BoxShadow(color:color.withOpacity(.20),blurRadius:8,offset:const Offset(0,3))]),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:7),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,fontWeight:selected?FontWeight.bold:FontWeight.w500,color:selected?gold:Colors.white70,height:1.2)),const SizedBox(height:6),Container(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),decoration:BoxDecoration(color:count>0?gold.withOpacity(.16):Colors.white10,borderRadius:BorderRadius.circular(20)),child:Text(fa(count.toString()),style:TextStyle(fontSize:10,color:count>0?gold:muted,fontWeight:FontWeight.bold)))]))));
 }
 Widget bankMetric(String label,int value) => Expanded(child:Container(padding:const EdgeInsets.symmetric(horizontal:5,vertical:10),decoration:BoxDecoration(color:Colors.black.withOpacity(.20),borderRadius:BorderRadius.circular(12)),child:Column(children:[Text(label,style:const TextStyle(color:Colors.white60,fontSize:10),textAlign:TextAlign.center),const SizedBox(height:5),Text(cash(value),style:const TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis)])));
 Widget bankInstallmentListing(){
  final available=installmentCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده اقساط',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز قسطی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedInstallmentBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId)..sort((a,b){final ad=(a['paid'] as num)>=(a['amount'] as num),bd=(b['paid'] as num)>=(b['amount'] as num);if(ad!=bd)return ad?1:-1;return DateTime.parse(a['due']).compareTo(DateTime.parse(b['due']));});
  final ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  final total=bankItems.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paidAmount=bankItems.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round()),left=bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt()),openCount=bankItems.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
  return Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده اقساط',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل؛ امکان ثبت چند پرونده از یک بانک',style:TextStyle(color:muted,fontSize:11))])),IconButton(tooltip:'نمای کلی بانک‌ها',onPressed:_openInstallmentBanksOverview,icon:const Icon(Icons.account_balance,color:gold,size:27))])),
   Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankRailTab(item,item['caseId'].toString()==caseId)).toList())),
    Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
     Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(19),border:Border.all(color:gold.withOpacity(.38)),boxShadow:[BoxShadow(color:gold.withOpacity(.08),blurRadius:15,offset:const Offset(0,5))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[caseBankLogo(bank,_caseTitle(selected),size:42),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),Text(bank,style:const TextStyle(color:muted,fontSize:10))])),Text(fa(bankItems.length.toString())+' قسط',style:const TextStyle(color:gold,fontSize:11))]),
      const SizedBox(height:14),Row(children:[bankMetric('مجموع اقساط',total),const SizedBox(width:6),bankMetric('پرداخت‌شده',paidAmount),const SizedBox(width:6),bankMetric('مانده',left)]),
      const SizedBox(height:12),Row(children:[const Icon(Icons.bar_chart_rounded,color:gold,size:17),const SizedBox(width:6),const Text('نمودار میله‌ای اقساط این پرونده',style:TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold))]),const SizedBox(height:6),MiniInstallmentBars(items:bankItems,onTap:()=>_openCaseFromChart(caseId,'قسط')),
      const SizedBox(height:9),Row(children:[const Icon(Icons.pending_actions,color:gold,size:15),const SizedBox(width:5),Text(fa(openCount.toString())+' قسط باز',style:const TextStyle(color:Colors.white70,fontSize:11)),const Spacer(),Text(fa(payments.length.toString())+' تراکنش',style:const TextStyle(color:muted,fontSize:10))]),
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده')))
     ])),
     const SizedBox(height:16),Row(children:[const Expanded(child:Text('اقساط این پرونده',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text(fa(bankItems.length.toString())+' مورد',style:const TextStyle(color:muted,fontSize:11))]),
     const SizedBox(height:8),...bankItems.map(tile),
     const SizedBox(height:13),const Text('دفتر حسابرسی پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:14)),
     if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
     ...payments.take(30).map((h)=>ListTile(dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:5),leading:const Icon(Icons.receipt_long,color:gold,size:19),title:Text(h['title']?.toString()??'پرداخت قسط',style:const TextStyle(fontSize:12)),subtitle:Text(jdate(DateTime.parse(h['date'])),style:const TextStyle(color:muted,fontSize:10)),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
    ]))
   ]))
  ]);
 }
 Widget tile(Map<String,dynamic> x){
 final total=(x['amount'] as num).round(),p=(x['paid'] as num).round(),left=total-p,d=DateTime.parse(x['due']);
 final now=DateTime.now(),today=DateTime(now.year,now.month,now.day),due=DateTime(d.year,d.month,d.day);
 final days=due.difference(today).inDays,done=left<=0,late=!done&&days<0;
 final urgency=Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
 final bank=x['bank']?.toString()??'بدون بانک';
 final dueText=days==0?'امروز، موعد پرداخت':days>0?(fa(days.toString())+' روز تا سررسید'):(fa((-days).toString())+' روز تأخیر');
 final isInstallment=x['type']=='قسط';
 return Card(
  color:isInstallment?gold.withOpacity(.055):panel,
  elevation:0,
  margin:const EdgeInsets.only(bottom:10),
  shape:RoundedRectangleBorder(
   borderRadius:BorderRadius.circular(15),
   side:BorderSide(color:isInstallment?gold.withOpacity(.19):Colors.white.withOpacity(.055)),
  ),
  child:InkWell(
   borderRadius:BorderRadius.circular(15),
   onTap:()=>showCaseDetails(x),
   child:Container(
    decoration:BoxDecoration(
     borderRadius:BorderRadius.circular(15),
     gradient:isInstallment?LinearGradient(
      begin:Alignment.topRight,end:Alignment.bottomLeft,
      colors:[gold.withOpacity(.075),gold.withOpacity(.025),Colors.white.withOpacity(.012)],
     ):null,
    ),
    child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
     Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(x['title'],style:const TextStyle(fontWeight:FontWeight.bold)),
      Row(children:[Icon(Icons.account_balance,size:14,color:bankColor(bank)),const SizedBox(width:4),Text(bank+' • '+(x['category']??'شخصی'),style:const TextStyle(color:muted,fontSize:11))]),
      Text('سررسید '+jdate(d),style:const TextStyle(color:muted,fontSize:11))
     ])),Text(done?'تسویه':late?'معوق':'باز',style:TextStyle(color:done?Colors.green:late?Colors.redAccent:gold))]),
     const SizedBox(height:10),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('کل: '+cash(total),style:const TextStyle(color:muted,fontSize:11)),Text('مانده: '+cash(left),style:const TextStyle(color:gold,fontSize:12))]),
     const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:p/total,minHeight:5,color:gold,backgroundColor:Colors.white10)),
     if(!done)...[const SizedBox(height:9),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:days<=0?1:1-(days/30).clamp(0.0,1.0),minHeight:6,color:days<=0?Colors.redAccent:urgency,backgroundColor:Colors.white10)),Align(alignment:Alignment.centerRight,child:Text(dueText,style:TextStyle(color:days<=1?Colors.redAccent:urgency,fontSize:11,fontWeight:FontWeight.w600)))],
     Row(mainAxisAlignment:MainAxisAlignment.end,children:[
      IconButton(tooltip:'ویرایش همین قسط',visualDensity:VisualDensity.compact,onPressed:()=>editItem(x),icon:const Icon(Icons.edit_rounded,size:19,color:gold)),
      IconButton(tooltip:'ویرایش پرونده مادر',visualDensity:VisualDensity.compact,onPressed:()=>editCase(x),icon:const Icon(Icons.edit_note_rounded,size:21,color:gold)),
      PopupMenuButton<String>(tooltip:'سایر عملیات',onSelected:(v){if(v=='delete_item')deleteItem(x);if(v=='details')showCaseDetails(x);if(v=='case_menu')_showBankTabMenu(x['caseId'].toString(),x['type'].toString());},itemBuilder:(c)=>const [PopupMenuItem(value:'details',child:Text('جزئیات کامل پرونده')),PopupMenuItem(value:'delete_item',child:Text('حذف فقط همین قسط')),PopupMenuItem(value:'case_menu',child:Text('مدیریت پرونده مادر'))],icon:const Icon(Icons.more_vert,color:muted,size:20)),
      if(!done)IconButton(tooltip:'ثبت پرداخت',visualDensity:VisualDensity.compact,onPressed:()=>payFor(x),icon:const Icon(Icons.payments_outlined,size:19,color:Colors.white70)),
     ])
    ])),
   ),
  ),
 );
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
   builder: (dc) => AlertDialog(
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
        subtitle: Text(jdate(DateTime.parse(h['date'].toString()))),
        trailing: Text(cash((h['amount'] as num).round()),style: const TextStyle(color: gold,fontSize: 11)),
       )),
      ]),
     ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('بستن'))],
   ),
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
  int sumType(String t)=>items.where((x)=>x['type']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  int sumCat(String t)=>items.where((x)=>x['category']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  List<Map<String,dynamic>> casesFor(String type)=>type=='قسط'?installmentCases:debtCases;
  Map<String,int> byCase(String type){
   final result=<String,int>{};
   for(final item in casesFor(type)){
    final id=item['caseId'].toString();
    final value=_caseItems(id).fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt());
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
   reportCard('مانده بدهی‌های عادی • وضعیت فعلی',sumType('بدهی')),
   reportCard('پرداخت در بازه $periodLabel',periodPaid),
   Padding(padding:const EdgeInsets.only(top:8),child:Text('${fa(payments.length.toString())} تراکنش در این بازه',style:const TextStyle(color:muted,fontSize:11))),
   const SizedBox(height:18),
   const Text('روند پرداخت شش ماه اخیر',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
   const SizedBox(height:8),
   Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15)),child:Column(children:monthly.map((m){
    final ratio=m.total/maxMonth;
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
    ...debtCases.map((item)=>ListTile(contentPadding:EdgeInsets.zero,leading:caseBankLogo(item['bank']?.toString()??'بدون بانک',_caseTitle(item),size:34),title:Text(_caseTitle(item),style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text(item['bank']?.toString()??'بدون بانک',style:const TextStyle(color:muted,fontSize:11)),trailing:const Icon(Icons.chevron_left,color:gold),onTap:()=>showCaseDetails(item))),
    const Text('تفکیک مانده هر پرونده اقساط • بدون ادغام بانک‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('قسط'),labels:caseLabels('قسط'),colors:caseColors('قسط'),onSelect:(caseId)=>_openCaseFromChart(caseId,'قسط')),
   const SizedBox(height:16),
   const Text('تفکیک مانده هر پرونده بدهی • بدون ادغام نام‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('بدهی'),labels:caseLabels('بدهی'),colors:caseColors('بدهی'),onSelect:(caseId)=>_openCaseFromChart(caseId,'بدهی')),
   const SizedBox(height:12),
   Row(children:[const Expanded(child:Text('تاریخچه پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text('${fa(payments.length.toString())} مورد',style:const TextStyle(color:muted,fontSize:10))]),
   if(payments.isEmpty)empty('در این بازه پرداختی ثبت نشده است.'),
   ...payments.take(100).map((h)=>ListTile(
    dense:true,
    leading:const Icon(Icons.check_circle_outline,color:gold),
    title:Text(h['title']?.toString()??'پرداخت'),
    subtitle:Text(jdate(DateTime.parse(h['date'].toString()))),
    trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:12)),
   )),
  ]);
 }
 Widget reportCard(String t,num n)=>Container(margin:const EdgeInsets.only(top:9),padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Row(children:[Expanded(child:Text(t,style:const TextStyle(color:muted))),Text(cash(n),style:const TextStyle(color:gold,fontWeight:FontWeight.bold))]));
 Widget empty(String t)=>Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Center(child:Text(t,textAlign:TextAlign.center,style:const TextStyle(color:muted))));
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
   final i=entry.key,item=entry.value,value=(item['amount'] as num).toDouble(),ratio=(value/maxValue).clamp(.06,1.0);
   return Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
    Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[gold,Color.lerp(gold,const Color(0xFF76551F),.65)!]),borderRadius:const BorderRadius.vertical(top:Radius.circular(5)),boxShadow:[BoxShadow(color:gold.withOpacity(.16),blurRadius:5)]))))),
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
  return Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF191919)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:gold.withOpacity(.28)),boxShadow:[BoxShadow(color:gold.withOpacity(.07),blurRadius:12,offset:const Offset(0,4))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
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
     const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:ratio,minHeight:8,color:due!=null&&DateTime(due.year,due.month,due.day).isBefore(today)?Colors.redAccent:gold,backgroundColor:Colors.white10))
    ]));
   })
  ]));
 }
 Widget _metric(String label,String value,Color color)=>Container(padding:const EdgeInsets.symmetric(vertical:9,horizontal:4),decoration:BoxDecoration(color:Colors.black.withOpacity(.18),borderRadius:BorderRadius.circular(9)),child:Column(children:[Text(fa(value),style:TextStyle(color:color,fontWeight:FontWeight.bold,fontSize:15)),Text(label,style:const TextStyle(color:muted,fontSize:9))]));
}

class BankInstallmentsOverview extends StatelessWidget {
 final List<Map<String,dynamic>> cases;
 final List<Map<String,dynamic>> items;
 final Color Function(String) bankColor;
 final bool hasRisk;
 final Widget Function() riskBannerBuilder;
 final ValueChanged<String> onSelected;
 const BankInstallmentsOverview({super.key,required this.cases,required this.items,required this.bankColor,required this.hasRisk,required this.riskBannerBuilder,required this.onSelected});

 List<Map<String,dynamic>> _caseItems(String caseId)=>items.where((item)=>item['caseId']?.toString()==caseId).toList();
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
  final maxAmount=cases.fold<int>(1,(max,item){final value=_remaining(item['caseId'].toString());return value>max?value:max;});
  return Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:const Text('همه پرونده‌های اقساط'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(context))),
   body:SafeArea(child:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?48:0),child:SingleChildScrollView(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('نمودار میله‌ای مانده پرونده‌ها • لمس هر میله برای خلاصه پرونده',style:TextStyle(fontSize:15,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),
    SizedBox(height:142,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),amount=_remaining(id),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final barColor=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??bankColor(bank);
     final ratio=(amount/maxAmount).clamp(.035,1.0);
     return Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(10),child:SizedBox(width:76,height:138,child:Column(children:[
      SizedBox(height:15,child:Text(cash(amount),maxLines:1,overflow:TextOverflow.fade,softWrap:false,style:const TextStyle(color:gold,fontSize:8))),
      Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,widthFactor:.58,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[barColor,barColor.withOpacity(.35)]),borderRadius:const BorderRadius.vertical(top:Radius.circular(6)),boxShadow:[BoxShadow(color:barColor.withOpacity(.18),blurRadius:6,offset:const Offset(0,2))]))))),
      const SizedBox(height:5),
      Text(title,maxLines:2,textAlign:TextAlign.center,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w600)),
      Text(bank.replaceFirst('بانک ','').replaceFirst('ایران',''),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:8))
     ]))));
    }).toList()))),
    const SizedBox(height:16),
    const Text('انتخاب پرونده',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    const SizedBox(height:12),
    GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.55,
     children:cases.map((item){
      final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),color=bankColor(bank),group=_caseItems(id);
      final openCount=group.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
      return InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(15),child:Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15),border:Border.all(color:color.withOpacity(.4))),child:Row(children:[
       caseBankLogo(bank,title,size:44),const SizedBox(width:9),Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.bold)),
        Text(bank,style:const TextStyle(fontSize:10,color:muted)),
        Text('${fa(openCount.toString())} قسط باز',style:TextStyle(fontSize:10,color:color)),
       ])),
      ])));
     }).toList()),
    const SizedBox(height:22),
    const Text('نمودار مانده و اولویت سررسید هر پرونده',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    const SizedBox(height:5),
    const Text('هر میله نماینده یک پرونده مستقل است؛ پرونده‌های یک بانک با هم جمع نمی‌شوند.',style:TextStyle(color:muted,fontSize:10)),
    const SizedBox(height:12),
    ...cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final urgency=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
     final amount=_remaining(id),ratio=amount/maxAmount;
     final label=due==null?'تسویه':days<0?'${fa((-days).toString())} روز تأخیر':days==0?'امروز':'${fa(days.toString())} روز مانده';
     return Padding(padding:const EdgeInsets.only(bottom:13),child:InkWell(onTap:()=>onSelected(id),child:Column(children:[
      Row(children:[
       SizedBox(width:116,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,fontWeight:FontWeight.bold)),Text(bank,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,color:muted))])),
       Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:ratio,minHeight:12,color:urgency,backgroundColor:Colors.white10))),
       const SizedBox(width:8),
       SizedBox(width:76,child:Text(label,textAlign:TextAlign.end,style:TextStyle(fontSize:9,color:urgency))),
      ]),
      Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.only(top:3,right:116),child:Text(cash(amount),style:const TextStyle(fontSize:9,color:muted)))),
     ])));
    }),
   ])))),riskBannerBuilder()])),
  );
 }
}
), '').trim();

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
    final idMatch = RegExp(r'^(\d+)_\d+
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

    for (final item in items) {
    if ((item['caseId']?.toString() ?? '').isNotEmpty) continue;
    final type = item['type']?.toString() ?? 'بدهی';
    final bank = item['bank']?.toString() ?? 'بدون بانک';
    var title = item['bankTitle']?.toString().trim() ?? '';
    if (title.isEmpty) {
      title = (item['title']?.toString() ?? '').replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*$'), '');
    }
    item['caseId'] = 'legacy_' + Uri.encodeComponent(type + '|' + bank + '|' + title);
    item['caseTitle'] = title;
    item['bankTitle'] = title;
  }
final activeItems = items
      .where((x) => !deletedIds.contains(x['id'].toString()))
      .toList();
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

  final deletedAt = DateTime.now().toUtc().toIso8601String();
  for (final id in List<String>.of(deletedIds)) {
    await client.from('finance_items').update({'deleted_at': deletedAt})
        .eq('user_id', userId).eq('client_id', id);
  }

  final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
  final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{
      'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
      'title': h['title'].toString(), 'amount': amount, 'paid_at': date,
    };
  }).toList();
  if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
  }

  final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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

  final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
  final mergedPayments = <String, Map<String, dynamic>>{};
  for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
  }
  for (final raw in remotePayments as List) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {
      'cloud_id': key, 'id': r['item_client_id'].toString(),
      'title': r['title'], 'amount': r['amount'],
      'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String(),
    });
  }

  items = mergedItems.values.toList();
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
const appReleaseVersion = '0.4.4+24';
const banks=['بدون بانک','بانک ملی','بانک ملت','بانک تجارت','بانک سپه','بانک صادرات','بانک رفاه','بانک مسکن','بانک کشاورزی','بانک پاسارگاد','بانک پارسیان','بانک سامان','بانک اقتصاد نوین','بانک شهر','بانک دی','بانک آینده','بانک گردشگری','بانک سینا','بانک سرمایه','بانک کارآفرین','بانک خاورمیانه','بانک قرض‌الحسنه مهر ایران','بانک قرض‌الحسنه رسالت','پست بانک ایران','بانک توسعه تعاون','بانک صنعت و معدن','بانک توسعه صادرات'];
const bankColors=[Color(0xFF4FC3F7),Color(0xFFFFB74D),Color(0xFF81C784),Color(0xFFE57373),Color(0xFFBA68C8),Color(0xFFFFD54F),Color(0xFF4DB6AC),Color(0xFF7986CB),Color(0xFFA1887F),Color(0xFFF06292),Color(0xFF90A4AE),Color(0xFFDCE775)];
Color bankColor(String b){final i=banks.indexOf(b);return bankColors[(i<0?0:i)%bankColors.length];}
String? bankLogoName(String bank) {
 const logos={
  'بانک ملی':'melli','بانک ملت':'mellat','بانک تجارت':'tejarat','بانک سپه':'sepah',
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
class SadiApp extends StatelessWidget{const SadiApp({super.key});@override Widget build(BuildContext c)=>MaterialApp(title:'Sadi Finance',debugShowCheckedModeBanner:false,theme:ThemeData(brightness:Brightness.dark,scaffoldBackgroundColor:bg,colorScheme:const ColorScheme.dark(primary:gold,secondary:gold,surface:panel),useMaterial3:true,inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:panel,border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none))),home:const Directionality(textDirection:TextDirection.rtl,child:FinanceHome()));}

class FinanceHome extends StatefulWidget{const FinanceHome({super.key});@override State<FinanceHome> createState()=>_FinanceHomeState();}
class _FinanceHomeState extends State<FinanceHome> with WidgetsBindingObserver, TickerProviderStateMixin{
 bool authBusy=false; bool syncBusy=false;
 Future<void>? _syncInFlight;
 bool _syncAgainRequested=false;
 Timer? _autoSyncTimer;
 bool _cloudChangesPending=false;
 int _localChangeRevision=0;
 Future<void> _notificationQueue = Future<void>.value();
 String? syncError;
 DateTime? lastSyncAt;
 int lastUploadedItems=0,lastUploadedPayments=0,lastDownloadedItems=0,lastDownloadedPayments=0;
 final AudioPlayer _musicPlayer=AudioPlayer();
 bool musicEnabled=false;
 double musicVolume=0.18;
 int _musicFadeToken=0;
 late final AnimationController _riskBannerController;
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
   // A save/delete may happen while an older sync is still using its snapshot.
   // Remember the request and run one fresh pass as soon as the current pass ends.
   _syncAgainRequested = true;
   return running;
  }
  final operation = _runCloudSyncWithRetry(showMessage: showMessage);
  _syncInFlight = operation;
  return operation.whenComplete(() {
   if (identical(_syncInFlight, operation)) _syncInFlight = null;
   if (_syncAgainRequested) {
    _syncAgainRequested = false;
    unawaited(syncCloud(showMessage: showMessage));
   }
  });
 }

 // Retry transient network resets. Upserts use stable user/client IDs, so replaying
 // a partially completed sync is safe and does not create duplicate finance rows.
 Future<void> _runCloudSyncWithRetry({bool showMessage=false}) async {
  const retryDelays = <int>[1, 2, 4];
  for (var attempt = 0; ; attempt++) {
   try {
    await _performCloudSync(showMessage: showMessage);
    return;
   } catch (error) {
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
    if (!isNetworkFailure || attempt >= retryDelays.length) rethrow;
    await Future.delayed(Duration(seconds: retryDelays[attempt]));
   }
  }
 }

 Future<void> _performCloudSync({bool showMessage=false}) async {
  final revisionAtSyncStart = _localChangeRevision;
  if (!supabaseConfigured) throw StateError('تنظیمات اتصال Supabase کامل نیست.');
  if (signedInUser == null) throw StateError('حساب Google به Supabase متصل نیست.');
  syncBusy = true;
  syncError = null;
  if (mounted) setState(() {});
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
   for (final id in deletedIdsToSync) {
    await client.from('finance_items').update({'deleted_at':deletedAt}).eq('user_id',userId).eq('client_id',id);
   }

   final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
   final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
     'title': h['title'].toString(), 'amount': amount, 'paid_at': date};
   }).toList();
   if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
    sentPayments = paymentRows.length;
   }

   final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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
   final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
   final remotePaymentList = remotePayments as List;
   final mergedPayments = <String, Map<String, dynamic>>{};
   for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
   }
   for (final raw in remotePaymentList) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {'cloud_id': key, 'id': r['item_client_id'].toString(),
     'title': r['title'], 'amount': r['amount'], 'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String()});
   }
   items = mergedItems.values.toList();
   history = mergedPayments.values.toList()..sort((a,b) => DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
   final prefs = await SharedPreferences.getInstance();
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
   if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content:Text('همگام‌سازی موفق. ارسال: $sentItems پرونده و $sentPayments پرداخت؛ بازیابی: ${items.length} پرونده و ${remotePaymentList.length} پرداخت.'),
    duration:const Duration(seconds:6)));
  } catch (e) {
   syncError = e.toString();
   if (mounted) setState(() {});
   rethrow;
  } finally {
   syncBusy = false;
   if (mounted) setState(() {});
  }
 }

 int tab=0;bool loading=true;bool remindersEnabled=true;int reminderHour=9,reminderMinute=0;String? selectedInstallmentBank, selectedDebtBank; String reportPeriod='همه';
 List<String> installmentBankOrder=[], debtBankOrder=[];
 List<Map<String,dynamic>> items=[],history=[]; Set<String> deletedItemIds={};
 List<FinanceSection> financeSections=FinanceSection.defaults();
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);_riskBannerController=AnimationController(vsync:this,duration:const Duration(seconds:12))..repeat();load();_loadMusicSettings();}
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
  unawaited(_musicPlayer.dispose());
  _riskBannerController.dispose();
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
   final encoded=await rootBundle.loadString('assets/audio/sadi_calm.ogg.b64');
   final bytes=base64Decode(encoded.trim());
   await _musicPlayer.setReleaseMode(ReleaseMode.loop);
   await _musicPlayer.setVolume(0);
   await _musicPlayer.play(BytesSource(bytes,mimeType:'audio/ogg'));
   await _fadeMusic(0,musicVolume);
  } catch(error) {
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
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,
   title:const Row(children:[Icon(Icons.music_note,color:gold),SizedBox(width:8),Text('تنظیم صدای موسیقی')]),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('${(value*100).round()}٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:18)),
    Slider(value:value,min:0,max:1,activeColor:gold,inactiveColor:Colors.white12,onChanged:(v){refresh(()=>value=v);musicVolume=v;unawaited(_musicPlayer.setVolume(v));}),
    const Text('برای تغییر صدا، نشان موسیقی را چند لحظه نگه دار.',style:TextStyle(color:muted,fontSize:11)),
   ]),
   actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('بستن'))],
  )));
  musicVolume=value;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setDouble('sf_music_volume',value);
 }
 Widget _musicFloatingControl()=>Positioned(
  right:16,bottom:tab==1||tab==2?88:14,
  child:Tooltip(message:musicEnabled?'خاموش کردن موسیقی • نگه‌داشتن برای تنظیم صدا':'پخش موسیقی ملایم • نگه‌داشتن برای تنظیم صدا',
   child:GestureDetector(onTap:_toggleMusic,onLongPress:_showMusicVolumeControl,
    child:Container(width:50,height:50,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xFF28231A),border:Border.all(color:gold.withOpacity(.8)),boxShadow:[BoxShadow(color:gold.withOpacity(.22),blurRadius:14,offset:const Offset(0,4))]),child:Icon(musicEnabled?Icons.music_note_rounded:Icons.music_off_rounded,color:gold,size:25)),
   ),
  ),
 );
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
   builder: (dialogContext) => AlertDialog(
    backgroundColor: panel,
    title: const Text('تغییرات نسخه جدید'),
    content: SingleChildScrollView(
     child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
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
     FilledButton(
      style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: bg),
      onPressed: () => Navigator.of(dialogContext).pop(),
      child: const Text('متوجه شدم'),
     ),
    ],
   ),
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
   _ensureCaseIds();
  final deleted=p.getStringList('sf_deleted_item_ids')??<String>[];
  deletedItemIds=deleted.toSet();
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
  final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   backgroundColor:panel,
   title:const Text('حذف پرونده'),
   content:Text('«${item['title']}» از فهرست حذف شود؟ این حذف روی دستگاه‌های دیگر همگام می‌شود.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))],
  ));
  if(confirmed!=true)return;
  setState((){deletedItemIds.add(id);items.removeWhere((x)=>x['id'].toString()==id);});
  await save();
 }
 Future<void> save() async {
  // Persist locally first so the form never waits for notifications or network sync.
  final p = await SharedPreferences.getInstance();
  await p.setString('sf_items', jsonEncode(items));
  await p.setString('sf_history', jsonEncode(history));
  await p.setStringList('sf_deleted_item_ids', deletedItemIds.toList());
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('اطلاعات ذخیره شد؛ به‌روزرسانی یادآورها با خطا روبه‌رو شد.')),
          );
        }
      });

  // Keep edits local immediately; sync after an idle period or when leaving the app.
  _scheduleAutoSync();
}
 int get remaining=>items.fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
 // Only payments belonging to currently active cases contribute to totals and reports.
 List<Map<String,dynamic>> get activePaymentHistory {
  final activeIds=items.map((item)=>item['id']?.toString()).whereType<String>().toSet();
  return history.where((entry){
   final id=entry['id']?.toString();
   return id!=null && activeIds.contains(id) && !deletedItemIds.contains(id);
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
          child: AlertDialog(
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
          ),
        );
      },
    ),
  );
 }

 Future<void> notificationSettings() async {
  var enabled=remindersEnabled;
  var selected=TimeOfDay(hour:reminderHour,minute:reminderMinute);
  await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:const Text('تنظیمات یادآوری'),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('فعال‌سازی یادآوری سررسید'),subtitle:const Text('یک روز قبل از موعد پرداخت'),activeColor:gold,value:enabled,onChanged:(v)=>refresh(()=>enabled=v)),
    ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.access_time,color:gold),title:const Text('ساعت نمایش اعلان'),subtitle:Text('ساعت انتخاب‌شده: ${selected.format(c)}'),onTap:()async{final t=await showTimePicker(context:c,initialTime:selected,builder:(ctx,w)=>Theme(data:Theme.of(ctx).copyWith(colorScheme:const ColorScheme.dark(primary:gold,surface:panel)),child:w!));if(t!=null)refresh(()=>selected=t);}),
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
  )));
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
    builder: (dialogContext) => AlertDialog(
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
    ),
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
   builder: (dialogContext) => AlertDialog(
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
   ),
  );
 }

  void _ensureCaseIds() {
   for (final item in items) {
    if ((item['caseId']?.toString() ?? '').isNotEmpty) continue;
    final type=item['type']?.toString()??'بدهی',bank=item['bank']?.toString()??'بدون بانک';
    var title=item['bankTitle']?.toString().trim()??'';
    if(title.isEmpty){title=item['title']?.toString()??'';title=title.replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*$'),'');}
    item['caseId']='legacy_'+Uri.encodeComponent(type+'|'+bank+'|'+title);
    item['caseTitle']=title;item['bankTitle']=title;
   }
  }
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
  List<Map<String,dynamic>> get debtCases=>_casesForType('بدهی');
 Future<void> add(String type) async {
  final name = TextEditingController();
  final amount = TextEditingController();
  final count = TextEditingController(text: '12');
  String category = financeSections.isNotEmpty ? financeSections.first.name : 'شخصی', bank = 'بدون بانک';
  String selectedType = type;
  DateTime? due;
  var submitting = false;

  await showDialog(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (c, refresh) => AlertDialog(
        backgroundColor: panel,
        title: const Text('ثبت قسط یا بدهی'),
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
                ],
                onChanged: submitting ? null : (value) => refresh(() => selectedType = value ?? selectedType),
              ),
              const SizedBox(height: 10),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'عنوان / نام طلبکار')),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: InputDecoration(labelText: selectedType == 'قسط' ? 'مبلغ هر قسط (تومان)' : 'مبلغ بدهی (تومان)'),
              ),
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
                title: const Text('تاریخ شروع اولین قسط / سررسید *'),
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
      ),
    ),
  );
  name.dispose();
  amount.dispose();
  count.dispose();
 }
 Future<void> editItem(Map<String,dynamic> x) async {
  final name=TextEditingController(text:x['title']?.toString()??'');
  final amount=TextEditingController(text:(x['amount'] as num).round().toString());
  var bank=x['bank']?.toString()??'بدون بانک',category=x['category']?.toString()??'شخصی';
  var due=DateTime.parse(x['due'].toString());
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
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
  )));
  name.dispose();amount.dispose();
 }
 Future<void> editCase(Map<String,dynamic> source) async {
  _ensureCaseIds();
  final caseId=source['caseId'].toString(),group=_caseItems(source['caseId'].toString());
  if(group.isEmpty)return;
  final first=group.first;
  final title=TextEditingController(text:_caseTitle(first));
  final amount=TextEditingController(text:(first['amount'] as num).round().toString());
  final count=TextEditingController(text:group.length.toString());
  var bank=first['bank']?.toString()??'بدون بانک',category=first['category']?.toString()??'شخصی';
  var due=DateTime.parse(first['due'].toString()),busy=false;
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:Text('ویرایش کامل پرونده '+_caseTitle(first)),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:title,decoration:const InputDecoration(labelText:'عنوان اصلی پرونده')),
    const SizedBox(height:10),
    TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:InputDecoration(labelText:first['type']=='قسط'?'مبلغ هر قسط (تومان)':'مبلغ بدهی (تومان)')),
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
    const Text('این تغییرات روی تمام اقساط همین پرونده اعمال می‌شود. برای تغییر مستقل، گزینه ویرایش همان قسط را انتخاب کن.',style:TextStyle(color:muted,fontSize:11,height:1.6))
   ])),
   actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:busy?null:()async{
    final a=parseFaInt(amount.text),n=first['type']=='قسط'?(parseFaInt(count.text)??0):1;
    if(title.text.trim().isEmpty||a==null||a<=0||n<1||n>600){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('عنوان، مبلغ و تعداد اقساط را بررسی کنید.')));return;}
    final ordered=_caseItems(caseId);
    if(ordered.any((item)=>(item['paid'] as num).round()>a)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('مبلغ هر قسط نمی‌تواند کمتر از پرداخت‌های ثبت‌شده همان قسط باشد.')));return;}
    if(n<ordered.length && ordered.skip(n).any((item)=>(item['paid'] as num).round()>0)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تعداد را نمی‌توان کمتر از اقساط انتهایی دارای پرداخت کرد.')));return;}
    refresh(()=>busy=true);
    try{
     final j=Jalali.fromDateTime(due),keep=math.min(n,ordered.length);
     for(var i=0;i<keep;i++){
      final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
      final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
      final item=ordered[i];
      item['caseTitle']=title.text.trim();item['bankTitle']=title.text.trim();
      item['title']=first['type']=='قسط'?title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString():title.text.trim();
      item['amount']=a;item['bank']=bank;item['category']=category;item['due']=nextDue.toIso8601String();
     }
     if(n>ordered.length){
      for(var i=ordered.length;i<n;i++){
       final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
       final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
       items.add({'id':DateTime.now().microsecondsSinceEpoch.toString()+'_'+i.toString(),'caseId':caseId,'caseTitle':title.text.trim(),'bankTitle':title.text.trim(),'title':title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString(),'type':'قسط','amount':a,'paid':0,'due':nextDue.toIso8601String(),'category':category,'bank':bank});
      }
     }else if(n<ordered.length){
      final removed=ordered.skip(n).map((item)=>item['id'].toString()).toSet();
      deletedItemIds.addAll(removed);items.removeWhere((item)=>removed.contains(item['id'].toString()));
     }
     await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
    }catch(error){if(dc.mounted)refresh(()=>busy=false);if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('ویرایش پرونده انجام نشد: '+error.toString())));}
   },child:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('اعمال تغییرات روی پرونده'))]
  )));
  title.dispose();amount.dispose();count.dispose();
 }
 Future<void> payFor(Map<String,dynamic> x)async{final ctrl=TextEditingController();final left=(x['amount'] as num).round()-(x['paid'] as num).round();await showDialog(context:context,builder:(dc)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:Column(mainAxisSize:MainAxisSize.min,children:[Text(x['title'] as String),Text('مانده: ${cash(left)}',style:const TextStyle(color:gold)),TextField(controller:ctrl,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ پرداختی')),TextButton(onPressed:()=>ctrl.text=left.toString(),child:const Text('پرداخت کامل'))]),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{final a=parseFaInt(ctrl.text);if(a==null||a<=0||a>left)return;x['paid']=(x['paid'] as num).round()+a;history.insert(0,{'title':x['title'],'amount':a,'date':DateTime.now().toIso8601String(),'id':x['id']});await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);},child:const Text('ثبت پرداخت'))]));}
 Future<void> pay()async{if(open.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ابتدا یک بدهی یا قسط ثبت کنید.')));return;}String id=open.first['id'] as String;await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:DropdownButtonFormField<String>(isExpanded:true,value:id,items:open.map((x)=>DropdownMenuItem(value:x['id'] as String,child:Text(x['title'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>refresh(()=>id=v??id)),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:(){final x=items.firstWhere((e)=>e['id']==id);Navigator.pop(dc);payFor(x);},child:const Text('ادامه'))])));}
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
   builder:(sheetContext)=>SafeArea(child:Container(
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
   )),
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
  await showDialog<void>(context:context,barrierDismissible:false,builder:(dialogContext)=>Dialog.fullscreen(child:Scaffold(backgroundColor:bg,
   appBar:AppBar(automaticallyImplyLeading:false,backgroundColor:panel,title:const Text('هشدار مهم بانکی',style:TextStyle(color:Colors.redAccent,fontWeight:FontWeight.bold)),actions:[IconButton(onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close))]),
   body:ListView(padding:const EdgeInsets.all(18),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Colors.redAccent.withOpacity(.10),borderRadius:BorderRadius.circular(16),border:Border.all(color:Colors.redAccent.withOpacity(.55))),child:const Text('بانک ممکن است با رسیدن تعداد اقساط معوق هر پرونده به سه مورد، حساب را مسدود کند. برای جلوگیری از رسیدن به این وضعیت، پرونده‌های زیر را بررسی کن.',style:TextStyle(height:1.8,fontWeight:FontWeight.w600))),
    const SizedBox(height:16),
    ...risks.map((risk)=>Card(color:panel,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15),side:BorderSide(color:Colors.redAccent.withOpacity(.55))),child:ListTile(contentPadding:const EdgeInsets.all(12),leading:const Icon(Icons.warning_amber_rounded,color:Colors.redAccent,size:32),title:Text(risk.caseTitle,style:const TextStyle(fontWeight:FontWeight.bold)),
     subtitle:Text(risk.alreadyAtThreshold?'${risk.bank} • ${fa(risk.overdueCount.toString())} قسط معوق؛ حد خطر رد شده است':'${risk.bank} • دو قسط معوق؛ سررسید سوم ${risk.daysUntilThirdDue==0?'امروز':'تا '+fa(risk.daysUntilThirdDue.toString())+' روز دیگر'}'),
     trailing:const Icon(Icons.chevron_left,color:gold),onTap:(){Navigator.pop(dialogContext);WidgetsBinding.instance.addPostFrameCallback((_){final found=items.where((item)=>item['caseId']?.toString()==risk.caseId);if(mounted&&found.isNotEmpty)showCaseDetails(found.first);});}))),
   ]),
   bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg,padding:const EdgeInsets.symmetric(vertical:15)),onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.check_circle_outline),label:const Text('متوجه شدم؛ بررسی می‌کنم')))),
  )));
 }
 Widget _thirdOverdueRiskBanner(){
  final risks=thirdOverdueRisks;
  if(risks.isEmpty)return const SizedBox.shrink();
  final first=risks.first;
  final message=first.alreadyAtThreshold?'هشدار فوری: ${first.caseTitle} • ${first.bank} • سه قسط یا بیشتر معوق':'هشدار بانکی: ${first.caseTitle} • ${first.bank} • سررسید سوم تا ${fa(first.daysUntilThirdDue.toString())} روز دیگر';
  return Positioned(top:3,left:8,right:8,height:34,child:Container(decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF7B3030),Color(0xFF351313),Color(0xFF1E0B0B)]),borderRadius:BorderRadius.circular(10),border:Border.all(color:Colors.redAccent.withOpacity(.65),width:1),boxShadow:[BoxShadow(color:Colors.redAccent.withOpacity(.20),blurRadius:9,offset:const Offset(0,3)),const BoxShadow(color:Colors.black54,blurRadius:3,offset:Offset(0,2))]),child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(10),child:InkWell(borderRadius:BorderRadius.circular(10),onTap:()=>_showThirdOverdueRiskDialog(risks),
   child:Row(children:[const Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Icon(Icons.warning_amber_rounded,color:Colors.orangeAccent,size:18)),
    Expanded(child:ClipRect(child:SlideTransition(position:Tween<Offset>(begin:const Offset(1,0),end:const Offset(-1,0)).animate(CurvedAnimation(parent:_riskBannerController,curve:Curves.linear)),child:Text(message,maxLines:1,softWrap:false,overflow:TextOverflow.visible,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12))))),
    const Padding(padding:EdgeInsets.symmetric(horizontal:7),child:Icon(Icons.touch_app_rounded,color:Colors.white70,size:16))])))));
 }
@override Widget build(BuildContext c){if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator(color:gold)));final pages=[dashboard(),listing('قسط'),listing('بدهی'),report(),SadiAiScreen(items:items,history:activePaymentHistory)];final hasRisk=thirdOverdueRisks.isNotEmpty;return Listener(onPointerDown:(_)=>_restartAutoSyncTimer(),child:Scaffold(body:SafeArea(child:Stack(fit:StackFit.expand,children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?39:0),child:pages[tab])),_thirdOverdueRiskBanner(),_musicFloatingControl()])),floatingActionButton:tab==1||tab==2?FloatingActionButton(backgroundColor:gold,foregroundColor:bg,onPressed:()=>add(tab==1?'قسط':'بدهی'),child:const Icon(Icons.add)):null,bottomNavigationBar:NavigationBar(backgroundColor:panel,indicatorColor:gold.withOpacity(.16),selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.grid_view),label:'خانه'),NavigationDestination(icon:Icon(Icons.event_note),label:'اقساط'),NavigationDestination(icon:Icon(Icons.wallet),label:'بدهی‌ها'),NavigationDestination(icon:Icon(Icons.bar_chart),label:'گزارش'),NavigationDestination(icon:Icon(Icons.auto_awesome),label:'Sadi AI')])));}
 Widget dashboard(){
 final now=DateTime.now();
 final upcomingDue=FinanceDashboardMetrics.upcomingOpenItems(items:items,today:now,days:3);
 final jalaliMonth=Jalali.fromDateTime(now);
 final monthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).toDateTime();
 final nextMonthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).addMonths(1).toDateTime();
 final dashboardMetrics=FinanceDashboardMetrics.calculate(items:items,paymentHistory:activePaymentHistory,monthStart:monthStart,nextMonthStart:nextMonthStart,today:now);
 return ListView(padding:const EdgeInsets.all(18),children:[
 Row(children:[const Icon(Icons.account_balance_wallet,color:gold,size:32),const SizedBox(width:10),Expanded(child:InkWell(onTap:showAboutMaker,borderRadius:BorderRadius.circular(13),child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),decoration:BoxDecoration(color:gold.withOpacity(.055),borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withOpacity(.28))),child:Row(children:[const Icon(Icons.touch_app_rounded,color:gold,size:17),const SizedBox(width:8),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('SADI FINANCE',style:TextStyle(color:gold,fontWeight:FontWeight.bold,letterSpacing:2)),Text('مدیریت هوشمند مالی',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),Text('ارتباط و پشتیبانی',style:TextStyle(color:muted,fontSize:10))])),const Icon(Icons.chevron_left_rounded,color:gold,size:19)])))),IconButton(tooltip:signedInUser?.email??'ورود با Google',onPressed:authBusy?null:()=>signedInUser==null?signInWithGoogle():signOutGoogle(),icon:authBusy?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2,color:gold)):Icon(signedInUser==null?Icons.account_circle_outlined:Icons.verified_user,color:gold)),IconButton(tooltip:'پشتیبان‌گیری و بازیابی',onPressed:backupRestoreMenu,icon:const Icon(Icons.backup_outlined,color:gold)),IconButton(tooltip:'تنظیمات یادآوری',onPressed:notificationSettings,icon:const Icon(Icons.notifications_active_outlined,color:gold))]),
 Row(children:[
  Expanded(child:Text(syncBusy?'در حال همگام‌سازی...':lastSyncAt!=null?'آخرین همگام‌سازی موفق: ${jdate(lastSyncAt!)} ساعت ${fa(lastSyncAt!.hour.toString().padLeft(2,'0'))}:${fa(lastSyncAt!.minute.toString().padLeft(2,'0'))}':'وضعیت همگام‌سازی: هنوز انجام نشده',style:const TextStyle(color:muted,fontSize:11))),
  FilledButton.tonalIcon(onPressed:syncBusy?null:()async{try{await syncCloud(showMessage:true);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('همگام‌سازی ناموفق: $e'),duration:const Duration(seconds:8)));}},icon:syncBusy?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.cloud_sync),label:const Text('همگام‌سازی')),
 ]),
 if(lastSyncAt!=null) Padding(padding:const EdgeInsets.only(top:7),child:Text('ارسال: $lastUploadedItems مورد / $lastUploadedPayments پرداخت  •  سرور: $lastDownloadedItems مورد / $lastDownloadedPayments پرداخت',style:const TextStyle(color:muted,fontSize:10))),
 if(syncError!=null) Padding(padding:const EdgeInsets.only(top:5),child:Text('آخرین خطا: $syncError',style:const TextStyle(color:Colors.redAccent,fontSize:10))),
 const SizedBox(height:22),Text('امروز  ${jdate(DateTime.now())}',style:const TextStyle(color:muted)),
 const SizedBox(height:12),Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF191919)]),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('مجموع مانده بدهی'),const SizedBox(height:10),Text(cash(dashboardMetrics.remainingBalance),style:const TextStyle(color:gold,fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:15),Row(children:[Expanded(child:Text('پرداخت‌شده\n${cash(dashboardMetrics.paidTotal)}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('اقساط باز\n${items.where((x)=>x['type']=='قسط'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('بدهی باز\n${items.where((x)=>x['type']=='بدهی'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12)))]) ])),
 const SizedBox(height:14),FinanceDashboardSummary(metrics:dashboardMetrics,formatMoney:(value)=>cash(value.round()),formatDate:jdate,formatDigits:fa),const SizedBox(height:22),Row(children:[const Expanded(child:Text('دسترسی سریع',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold))),IconButton(tooltip:'مدیریت بخش‌های مالی',onPressed:_manageFinanceSections,icon:const Icon(Icons.tune_rounded,color:gold))]),const SizedBox(height:10),Row(children:[quick(Icons.add_card,'ثبت قسط',()=>add('قسط')),const SizedBox(width:8),quick(Icons.add,'ثبت بدهی',()=>add('بدهی')),const SizedBox(width:8),quick(Icons.payments,'ثبت پرداخت',pay)]),
 const SizedBox(height:22),const Text('سررسیدهای سه روز آینده',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:8),...upcomingDue.map(tile),if(upcomingDue.isEmpty)empty('در سه روز آینده سررسید بازی وجود ندارد'),const SizedBox(height:12),const Text('اطلاعات به‌صورت محلی روی گوشی ذخیره می‌شود.',style:TextStyle(color:muted,fontSize:12))
 ]);
}
Widget quick(IconData i,String t,VoidCallback f)=>Expanded(child:InkWell(onTap:f,borderRadius:BorderRadius.circular(14),child:Container(padding:const EdgeInsets.symmetric(vertical:17,horizontal:3),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Column(children:[Icon(i,color:gold),const SizedBox(height:8),Text(t,style:const TextStyle(fontSize:11))]))));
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
 Future<void> _manageFinanceSections() async {
  await showDialog<void>(context:context,builder:(dialogContext)=>FinanceSectionsManager(initialSections:financeSections,onSave:_saveFinanceSections));
 }
 Future<void> _saveFinanceSections(List<FinanceSection> updated) async {
  final previous=List<FinanceSection>.of(financeSections);
  final originalItems=items.map((item)=>Map<String,dynamic>.from(item)).toList();
  final oldByName={for(final section in previous)section.name:section};
  final newById={for(final section in updated)section.id:section};
  final prefs=await SharedPreferences.getInstance();
  final previousSectionsJson=jsonEncode(previous.map((section)=>section.toJson()).toList());
  final previousItemsJson=jsonEncode(originalItems);
  final updatedSectionsJson=jsonEncode(updated.map((section)=>section.toJson()).toList());
  final updatedItems=originalItems.map((item)=>Map<String,dynamic>.from(item)).toList();
  var recordsChanged=false;
  for(final item in updatedItems){
   final oldName=(item['category']??'شخصی').toString();
   final oldSection=oldByName[oldName];
   if(oldSection==null)continue;
   final newSection=newById[oldSection.id];
   if(newSection!=null && newSection.name!=oldName){item['category']=newSection.name;recordsChanged=true;}
  }
  try{
   await prefs.setString('sf_finance_sections_v1',updatedSectionsJson);
   if(recordsChanged){
    items=updatedItems;
    await save();
   }
   financeSections=List<FinanceSection>.of(updated);
   if(mounted)setState((){});
  }catch(error){
   financeSections=previous;
   items=originalItems;
   try{
    await prefs.setString('sf_finance_sections_v1',previousSectionsJson);
    await prefs.setString('sf_items',previousItemsJson);
   }catch(_){}
   rethrow;
  }
 }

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
      builder: (context, refresh) => AlertDialog(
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
      ),
    ),
  );
 }
 Future<void> showCaseDetails(Map<String,dynamic> source) async {
  final group=_caseItems(source['caseId'].toString());if(group.isEmpty)return;
  final ids=group.map((x)=>x['id'].toString()).toSet();
  final payments=history.where((h)=>ids.contains(h['id']?.toString())).toList()..sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  final total=group.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paid=group.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
  final left=(total-paid).clamp(0,1<<60),bank=source['bank']?.toString()??'بدون بانک';
  await Navigator.push(context,MaterialPageRoute(builder:(routeContext)=>Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:Text(_caseTitle(source),maxLines:1,overflow:TextOverflow.ellipsis),actions:[IconButton(tooltip:'ویرایش کامل پرونده',onPressed:(){Navigator.pop(routeContext);editCase(source);},icon:const Icon(Icons.edit_note,color:gold))]),
   body:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:thirdOverdueRisks.isEmpty?0:39),child:ListView(padding:const EdgeInsets.all(16),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Row(children:[caseBankLogo(bank,_caseTitle(source),size:52),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(bank,style:const TextStyle(color:muted,fontSize:12)),Text(_caseTitle(source),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18))]))])),
    const SizedBox(height:12),Row(children:[bankMetric('مجموع',total),const SizedBox(width:8),bankMetric('پرداخت‌شده',paid),const SizedBox(width:8),bankMetric('مانده',left)]),
    const SizedBox(height:16),Text('پیشرفت پرداخت پرونده • '+(total==0?'۰':fa((paid*100/total).round().toString()))+'٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:paid/total,minHeight:12,color:gold,backgroundColor:Colors.white12)),
    const SizedBox(height:18),CaseAnalyticsPanel(items:group,total:total,paid:paid,remaining:left),
    const SizedBox(height:20),const Text('برنامه اقساط و سررسیدها',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    ...group.asMap().entries.map((entry){final i=entry.key,x=entry.value;final due=DateTime.parse(x['due'].toString()),a=(x['amount'] as num).round(),p=(x['paid'] as num).round();return Card(color:panel,child:ListTile(onTap:(){Navigator.pop(routeContext);editItem(x);},leading:CircleAvatar(backgroundColor:gold.withOpacity(.14),child:Text(fa((i+1).toString()),style:const TextStyle(color:gold))),title:Text(x['title'].toString()),subtitle:Text('سررسید: '+jdate(due)+' • پرداخت: '+cash(p)),trailing:Text(cash(a-p),style:const TextStyle(color:gold,fontSize:11))));}),
    const SizedBox(height:18),const Text('نمودار پرداخت‌ها و سوابق تراکنش',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
    ...payments.map((h){final a=(h['amount'] as num).round(),ratio=total==0?0.0:(a/total).clamp(0.0,1.0);return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:Text(h['title']?.toString()??'پرداخت',style:const TextStyle(fontSize:12))),Text(cash(a),style:const TextStyle(color:gold,fontSize:11))]),const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(value:ratio,minHeight:7,color:gold,backgroundColor:Colors.white10)),Text(jdate(DateTime.parse(h['date'].toString())),style:const TextStyle(color:muted,fontSize:10))]));})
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
  final action=await showModalBottomSheet<String>(context:context,backgroundColor:panel,builder:(c)=>SafeArea(child:Wrap(children:[
   ListTile(leading:const Icon(Icons.edit,color:gold),title:const Text('ویرایش کامل پرونده مادر'),onTap:()=>Navigator.pop(c,'edit')),
   ListTile(leading:const Icon(Icons.drive_file_rename_outline,color:gold),title:const Text('تغییر عنوان پرونده'),onTap:()=>Navigator.pop(c,'rename')),
   ListTile(leading:const Icon(Icons.analytics_outlined,color:gold),title:const Text('مشاهده جزئیات و نمودارها'),onTap:()=>Navigator.pop(c,'details')),
   ListTile(leading:const Icon(Icons.swap_vert,color:gold),title:const Text('تغییر ترتیب بانک‌ها'),onTap:()=>Navigator.pop(c,'reorder')),
   ListTile(leading:const Icon(Icons.delete_forever,color:Colors.redAccent),title:const Text('حذف کامل این پرونده'),onTap:()=>Navigator.pop(c,'delete'))
  ])));
  if(action=='edit'){await editCase(first);return;}if(action=='details'){await showCaseDetails(first);return;}if(action=='reorder'){await _editBankOrder(type);return;}
  if(action=='rename'){
   final ctrl=TextEditingController(text:_caseTitle(first));
   final nextName=await showDialog<String>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('تغییر عنوان پرونده'),content:TextField(controller:ctrl,decoration:const InputDecoration(labelText:'عنوان نمایشی جدید')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,ctrl.text.trim()),child:const Text('ذخیره'))]));
   if(nextName!=null&&nextName.isNotEmpty){for(final item in group){item['caseTitle']=nextName;item['bankTitle']=nextName;if(item['type']=='قسط'){final match=RegExp(r'قسط (\d+) از (\d+)').firstMatch(item['title'].toString());final suffix=match==null?'':' - قسط '+match.group(1)!+' از '+match.group(2)!;item['title']=nextName+suffix;}else{item['title']=nextName;}}await save();if(mounted)setState((){});}ctrl.dispose();return;
  }
  if(action=='delete'){
   final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('حذف کامل پرونده'),content:Text('تمام اقساط یا بدهی‌های «'+_caseTitle(first)+'» حذف شوند؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف کامل'))]));
   if(confirmed==true){final ids=group.map((x)=>x['id'].toString()).toSet();deletedItemIds.addAll(ids);items.removeWhere((x)=>ids.contains(x['id'].toString()));await save();if(mounted)setState((){});}
  }
 }
 Future<void> _openInstallmentBanksOverview() async {
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>BankInstallmentsOverview(cases:installmentCases,items:items,bankColor:bankColor,hasRisk:thirdOverdueRisks.isNotEmpty,riskBannerBuilder:_thirdOverdueRiskBanner,onSelected:(caseId){Navigator.pop(context);WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_openCaseFromChart(caseId,'قسط');});})));
 }
 Widget bankDebtListing(){
  final available=debtCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده بدهی‌ها',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز بدهی بانکی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedDebtBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId),ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده بدهی‌ها',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل، حتی در یک بانک مشترک',style:TextStyle(color:muted,fontSize:11))])),const Icon(Icons.wallet,color:gold,size:27)])),Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankDebtRailTab(item,item['caseId'].toString()==caseId)).toList())),
   Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
    Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[caseBankLogo(bank,_caseTitle(selected),size:40),const SizedBox(width:9),Expanded(child:Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)))]),const SizedBox(height:8),Text(bank,style:const TextStyle(color:muted,fontSize:11)),Text('مانده کل: '+cash(bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt())),style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده'))])),
    const SizedBox(height:14),...bankItems.map(tile),
    const SizedBox(height:12),const Text('تاریخچه پرداخت',style:TextStyle(fontWeight:FontWeight.bold)),...payments.take(30).map((h)=>ListTile(dense:true,title:Text(h['title'].toString()),subtitle:Text(jdate(DateTime.parse(h['date']))),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
   ]))
  ]))]);
 }
 Widget bankDebtRailTab(Map<String,dynamic> item,bool selected){
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedDebtBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'بدهی'),child:Container(padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(color:selected?gold.withOpacity(.15):panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:selected?gold:color.withOpacity(.3))),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(color:color.withOpacity(.2),borderRadius:BorderRadius.circular(13),border:Border.all(color:color.withOpacity(.55))),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:6),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,color:selected?gold:Colors.white70)),const SizedBox(height:5),Text(fa(count.toString()),style:const TextStyle(color:gold,fontSize:10))]))));
 }
 String bankMark(String bank) {
  const marks={'بدون بانک':'—','بانک ملی':'مل','بانک ملت':'مت','بانک تجارت':'تج','بانک سپه':'سپ','بانک صادرات':'صا','بانک رفاه':'رف','بانک مسکن':'مس','بانک کشاورزی':'کش','بانک پاسارگاد':'پا','بانک پارسیان':'پر','بانک سامان':'سا','بانک اقتصاد نوین':'ان','بانک شهر':'شه','بانک دی':'دی','بانک آینده':'آی','بانک گردشگری':'گر','بانک سینا':'سی','بانک سرمایه':'سر','بانک کارآفرین':'کا','بانک خاورمیانه':'خم','بانک قرض‌الحسنه مهر ایران':'مه','بانک قرض‌الحسنه رسالت':'رس','پست بانک ایران':'پب','بانک توسعه تعاون':'تت','بانک صنعت و معدن':'صم','بانک توسعه صادرات':'تص'};
  return marks[bank]??(bank.length>2?bank.substring(0,2):bank);
 }
 Widget bankRailTab(Map<String,dynamic> item,bool selected) {
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedInstallmentBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'قسط'),child:AnimatedContainer(duration:const Duration(milliseconds:190),curve:Curves.easeOutCubic,padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:selected?[const Color(0xFF5A4724),const Color(0xFF292116)]:[const Color(0xFF292929),const Color(0xFF171717)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:selected?gold.withOpacity(.95):color.withOpacity(.28),width:selected?1.5:1),boxShadow:[BoxShadow(color:selected?gold.withOpacity(.22):Colors.black.withOpacity(.45),blurRadius:selected?13:7,offset:Offset(0,selected?4:3))]),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(gradient:LinearGradient(colors:[color.withOpacity(.85),color.withOpacity(.28)]),borderRadius:BorderRadius.circular(14),border:Border.all(color:Colors.white.withOpacity(.18)),boxShadow:[BoxShadow(color:color.withOpacity(.20),blurRadius:8,offset:const Offset(0,3))]),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:7),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,fontWeight:selected?FontWeight.bold:FontWeight.w500,color:selected?gold:Colors.white70,height:1.2)),const SizedBox(height:6),Container(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),decoration:BoxDecoration(color:count>0?gold.withOpacity(.16):Colors.white10,borderRadius:BorderRadius.circular(20)),child:Text(fa(count.toString()),style:TextStyle(fontSize:10,color:count>0?gold:muted,fontWeight:FontWeight.bold)))]))));
 }
 Widget bankMetric(String label,int value) => Expanded(child:Container(padding:const EdgeInsets.symmetric(horizontal:5,vertical:10),decoration:BoxDecoration(color:Colors.black.withOpacity(.20),borderRadius:BorderRadius.circular(12)),child:Column(children:[Text(label,style:const TextStyle(color:Colors.white60,fontSize:10),textAlign:TextAlign.center),const SizedBox(height:5),Text(cash(value),style:const TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis)])));
 Widget bankInstallmentListing(){
  final available=installmentCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده اقساط',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز قسطی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedInstallmentBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId)..sort((a,b){final ad=(a['paid'] as num)>=(a['amount'] as num),bd=(b['paid'] as num)>=(b['amount'] as num);if(ad!=bd)return ad?1:-1;return DateTime.parse(a['due']).compareTo(DateTime.parse(b['due']));});
  final ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  final total=bankItems.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paidAmount=bankItems.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round()),left=bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt()),openCount=bankItems.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
  return Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده اقساط',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل؛ امکان ثبت چند پرونده از یک بانک',style:TextStyle(color:muted,fontSize:11))])),IconButton(tooltip:'نمای کلی بانک‌ها',onPressed:_openInstallmentBanksOverview,icon:const Icon(Icons.account_balance,color:gold,size:27))])),
   Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankRailTab(item,item['caseId'].toString()==caseId)).toList())),
    Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
     Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(19),border:Border.all(color:gold.withOpacity(.38)),boxShadow:[BoxShadow(color:gold.withOpacity(.08),blurRadius:15,offset:const Offset(0,5))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[caseBankLogo(bank,_caseTitle(selected),size:42),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),Text(bank,style:const TextStyle(color:muted,fontSize:10))])),Text(fa(bankItems.length.toString())+' قسط',style:const TextStyle(color:gold,fontSize:11))]),
      const SizedBox(height:14),Row(children:[bankMetric('مجموع اقساط',total),const SizedBox(width:6),bankMetric('پرداخت‌شده',paidAmount),const SizedBox(width:6),bankMetric('مانده',left)]),
      const SizedBox(height:12),Row(children:[const Icon(Icons.bar_chart_rounded,color:gold,size:17),const SizedBox(width:6),const Text('نمودار میله‌ای اقساط این پرونده',style:TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold))]),const SizedBox(height:6),MiniInstallmentBars(items:bankItems,onTap:()=>_openCaseFromChart(caseId,'قسط')),
      const SizedBox(height:9),Row(children:[const Icon(Icons.pending_actions,color:gold,size:15),const SizedBox(width:5),Text(fa(openCount.toString())+' قسط باز',style:const TextStyle(color:Colors.white70,fontSize:11)),const Spacer(),Text(fa(payments.length.toString())+' تراکنش',style:const TextStyle(color:muted,fontSize:10))]),
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده')))
     ])),
     const SizedBox(height:16),Row(children:[const Expanded(child:Text('اقساط این پرونده',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text(fa(bankItems.length.toString())+' مورد',style:const TextStyle(color:muted,fontSize:11))]),
     const SizedBox(height:8),...bankItems.map(tile),
     const SizedBox(height:13),const Text('دفتر حسابرسی پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:14)),
     if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
     ...payments.take(30).map((h)=>ListTile(dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:5),leading:const Icon(Icons.receipt_long,color:gold,size:19),title:Text(h['title']?.toString()??'پرداخت قسط',style:const TextStyle(fontSize:12)),subtitle:Text(jdate(DateTime.parse(h['date'])),style:const TextStyle(color:muted,fontSize:10)),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
    ]))
   ]))
  ]);
 }
 Widget tile(Map<String,dynamic> x){
 final total=(x['amount'] as num).round(),p=(x['paid'] as num).round(),left=total-p,d=DateTime.parse(x['due']);
 final now=DateTime.now(),today=DateTime(now.year,now.month,now.day),due=DateTime(d.year,d.month,d.day);
 final days=due.difference(today).inDays,done=left<=0,late=!done&&days<0;
 final urgency=Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
 final bank=x['bank']?.toString()??'بدون بانک';
 final dueText=days==0?'امروز، موعد پرداخت':days>0?(fa(days.toString())+' روز تا سررسید'):(fa((-days).toString())+' روز تأخیر');
 final isInstallment=x['type']=='قسط';
 return Card(
  color:isInstallment?gold.withOpacity(.055):panel,
  elevation:0,
  margin:const EdgeInsets.only(bottom:10),
  shape:RoundedRectangleBorder(
   borderRadius:BorderRadius.circular(15),
   side:BorderSide(color:isInstallment?gold.withOpacity(.19):Colors.white.withOpacity(.055)),
  ),
  child:InkWell(
   borderRadius:BorderRadius.circular(15),
   onTap:()=>showCaseDetails(x),
   child:Container(
    decoration:BoxDecoration(
     borderRadius:BorderRadius.circular(15),
     gradient:isInstallment?LinearGradient(
      begin:Alignment.topRight,end:Alignment.bottomLeft,
      colors:[gold.withOpacity(.075),gold.withOpacity(.025),Colors.white.withOpacity(.012)],
     ):null,
    ),
    child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
     Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(x['title'],style:const TextStyle(fontWeight:FontWeight.bold)),
      Row(children:[Icon(Icons.account_balance,size:14,color:bankColor(bank)),const SizedBox(width:4),Text(bank+' • '+(x['category']??'شخصی'),style:const TextStyle(color:muted,fontSize:11))]),
      Text('سررسید '+jdate(d),style:const TextStyle(color:muted,fontSize:11))
     ])),Text(done?'تسویه':late?'معوق':'باز',style:TextStyle(color:done?Colors.green:late?Colors.redAccent:gold))]),
     const SizedBox(height:10),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('کل: '+cash(total),style:const TextStyle(color:muted,fontSize:11)),Text('مانده: '+cash(left),style:const TextStyle(color:gold,fontSize:12))]),
     const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:p/total,minHeight:5,color:gold,backgroundColor:Colors.white10)),
     if(!done)...[const SizedBox(height:9),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:days<=0?1:1-(days/30).clamp(0.0,1.0),minHeight:6,color:days<=0?Colors.redAccent:urgency,backgroundColor:Colors.white10)),Align(alignment:Alignment.centerRight,child:Text(dueText,style:TextStyle(color:days<=1?Colors.redAccent:urgency,fontSize:11,fontWeight:FontWeight.w600)))],
     Row(mainAxisAlignment:MainAxisAlignment.end,children:[
      IconButton(tooltip:'ویرایش همین قسط',visualDensity:VisualDensity.compact,onPressed:()=>editItem(x),icon:const Icon(Icons.edit_rounded,size:19,color:gold)),
      IconButton(tooltip:'ویرایش پرونده مادر',visualDensity:VisualDensity.compact,onPressed:()=>editCase(x),icon:const Icon(Icons.edit_note_rounded,size:21,color:gold)),
      PopupMenuButton<String>(tooltip:'سایر عملیات',onSelected:(v){if(v=='delete_item')deleteItem(x);if(v=='details')showCaseDetails(x);if(v=='case_menu')_showBankTabMenu(x['caseId'].toString(),x['type'].toString());},itemBuilder:(c)=>const [PopupMenuItem(value:'details',child:Text('جزئیات کامل پرونده')),PopupMenuItem(value:'delete_item',child:Text('حذف فقط همین قسط')),PopupMenuItem(value:'case_menu',child:Text('مدیریت پرونده مادر'))],icon:const Icon(Icons.more_vert,color:muted,size:20)),
      if(!done)IconButton(tooltip:'ثبت پرداخت',visualDensity:VisualDensity.compact,onPressed:()=>payFor(x),icon:const Icon(Icons.payments_outlined,size:19,color:Colors.white70)),
     ])
    ])),
   ),
  ),
 );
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
   builder: (dc) => AlertDialog(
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
        subtitle: Text(jdate(DateTime.parse(h['date'].toString()))),
        trailing: Text(cash((h['amount'] as num).round()),style: const TextStyle(color: gold,fontSize: 11)),
       )),
      ]),
     ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('بستن'))],
   ),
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
  int sumType(String t)=>items.where((x)=>x['type']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  int sumCat(String t)=>items.where((x)=>x['category']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  List<Map<String,dynamic>> casesFor(String type)=>type=='قسط'?installmentCases:debtCases;
  Map<String,int> byCase(String type){
   final result=<String,int>{};
   for(final item in casesFor(type)){
    final id=item['caseId'].toString();
    final value=_caseItems(id).fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt());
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
   reportCard('مانده بدهی‌های عادی • وضعیت فعلی',sumType('بدهی')),
   reportCard('پرداخت در بازه $periodLabel',periodPaid),
   Padding(padding:const EdgeInsets.only(top:8),child:Text('${fa(payments.length.toString())} تراکنش در این بازه',style:const TextStyle(color:muted,fontSize:11))),
   const SizedBox(height:18),
   const Text('روند پرداخت شش ماه اخیر',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
   const SizedBox(height:8),
   Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15)),child:Column(children:monthly.map((m){
    final ratio=m.total/maxMonth;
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
    ...debtCases.map((item)=>ListTile(contentPadding:EdgeInsets.zero,leading:caseBankLogo(item['bank']?.toString()??'بدون بانک',_caseTitle(item),size:34),title:Text(_caseTitle(item),style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text(item['bank']?.toString()??'بدون بانک',style:const TextStyle(color:muted,fontSize:11)),trailing:const Icon(Icons.chevron_left,color:gold),onTap:()=>showCaseDetails(item))),
    const Text('تفکیک مانده هر پرونده اقساط • بدون ادغام بانک‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('قسط'),labels:caseLabels('قسط'),colors:caseColors('قسط'),onSelect:(caseId)=>_openCaseFromChart(caseId,'قسط')),
   const SizedBox(height:16),
   const Text('تفکیک مانده هر پرونده بدهی • بدون ادغام نام‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('بدهی'),labels:caseLabels('بدهی'),colors:caseColors('بدهی'),onSelect:(caseId)=>_openCaseFromChart(caseId,'بدهی')),
   const SizedBox(height:12),
   Row(children:[const Expanded(child:Text('تاریخچه پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text('${fa(payments.length.toString())} مورد',style:const TextStyle(color:muted,fontSize:10))]),
   if(payments.isEmpty)empty('در این بازه پرداختی ثبت نشده است.'),
   ...payments.take(100).map((h)=>ListTile(
    dense:true,
    leading:const Icon(Icons.check_circle_outline,color:gold),
    title:Text(h['title']?.toString()??'پرداخت'),
    subtitle:Text(jdate(DateTime.parse(h['date'].toString()))),
    trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:12)),
   )),
  ]);
 }
 Widget reportCard(String t,num n)=>Container(margin:const EdgeInsets.only(top:9),padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Row(children:[Expanded(child:Text(t,style:const TextStyle(color:muted))),Text(cash(n),style:const TextStyle(color:gold,fontWeight:FontWeight.bold))]));
 Widget empty(String t)=>Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Center(child:Text(t,textAlign:TextAlign.center,style:const TextStyle(color:muted))));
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
   final i=entry.key,item=entry.value,value=(item['amount'] as num).toDouble(),ratio=(value/maxValue).clamp(.06,1.0);
   return Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
    Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[gold,Color.lerp(gold,const Color(0xFF76551F),.65)!]),borderRadius:const BorderRadius.vertical(top:Radius.circular(5)),boxShadow:[BoxShadow(color:gold.withOpacity(.16),blurRadius:5)]))))),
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
  return Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF191919)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:gold.withOpacity(.28)),boxShadow:[BoxShadow(color:gold.withOpacity(.07),blurRadius:12,offset:const Offset(0,4))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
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
     const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:ratio,minHeight:8,color:due!=null&&DateTime(due.year,due.month,due.day).isBefore(today)?Colors.redAccent:gold,backgroundColor:Colors.white10))
    ]));
   })
  ]));
 }
 Widget _metric(String label,String value,Color color)=>Container(padding:const EdgeInsets.symmetric(vertical:9,horizontal:4),decoration:BoxDecoration(color:Colors.black.withOpacity(.18),borderRadius:BorderRadius.circular(9)),child:Column(children:[Text(fa(value),style:TextStyle(color:color,fontWeight:FontWeight.bold,fontSize:15)),Text(label,style:const TextStyle(color:muted,fontSize:9))]));
}

class BankInstallmentsOverview extends StatelessWidget {
 final List<Map<String,dynamic>> cases;
 final List<Map<String,dynamic>> items;
 final Color Function(String) bankColor;
 final bool hasRisk;
 final Widget Function() riskBannerBuilder;
 final ValueChanged<String> onSelected;
 const BankInstallmentsOverview({super.key,required this.cases,required this.items,required this.bankColor,required this.hasRisk,required this.riskBannerBuilder,required this.onSelected});

 List<Map<String,dynamic>> _caseItems(String caseId)=>items.where((item)=>item['caseId']?.toString()==caseId).toList();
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
  final maxAmount=cases.fold<int>(1,(max,item){final value=_remaining(item['caseId'].toString());return value>max?value:max;});
  return Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:const Text('همه پرونده‌های اقساط'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(context))),
   body:SafeArea(child:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?48:0),child:SingleChildScrollView(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('نمودار میله‌ای مانده پرونده‌ها • لمس هر میله برای خلاصه پرونده',style:TextStyle(fontSize:15,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),
    SizedBox(height:142,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),amount=_remaining(id),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final barColor=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??bankColor(bank);
     final ratio=(amount/maxAmount).clamp(.035,1.0);
     return Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(10),child:SizedBox(width:76,height:138,child:Column(children:[
      SizedBox(height:15,child:Text(cash(amount),maxLines:1,overflow:TextOverflow.fade,softWrap:false,style:const TextStyle(color:gold,fontSize:8))),
      Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,widthFactor:.58,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[barColor,barColor.withOpacity(.35)]),borderRadius:const BorderRadius.vertical(top:Radius.circular(6)),boxShadow:[BoxShadow(color:barColor.withOpacity(.18),blurRadius:6,offset:const Offset(0,2))]))))),
      const SizedBox(height:5),
      Text(title,maxLines:2,textAlign:TextAlign.center,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w600)),
      Text(bank.replaceFirst('بانک ','').replaceFirst('ایران',''),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:8))
     ]))));
    }).toList()))),
    const SizedBox(height:16),
    const Text('انتخاب پرونده',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    const SizedBox(height:12),
    GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.55,
     children:cases.map((item){
      final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),color=bankColor(bank),group=_caseItems(id);
      final openCount=group.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
      return InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(15),child:Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15),border:Border.all(color:color.withOpacity(.4))),child:Row(children:[
       caseBankLogo(bank,title,size:44),const SizedBox(width:9),Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.bold)),
        Text(bank,style:const TextStyle(fontSize:10,color:muted)),
        Text('${fa(openCount.toString())} قسط باز',style:TextStyle(fontSize:10,color:color)),
       ])),
      ])));
     }).toList()),
    const SizedBox(height:22),
    const Text('نمودار مانده و اولویت سررسید هر پرونده',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    const SizedBox(height:5),
    const Text('هر میله نماینده یک پرونده مستقل است؛ پرونده‌های یک بانک با هم جمع نمی‌شوند.',style:TextStyle(color:muted,fontSize:10)),
    const SizedBox(height:12),
    ...cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final urgency=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
     final amount=_remaining(id),ratio=amount/maxAmount;
     final label=due==null?'تسویه':days<0?'${fa((-days).toString())} روز تأخیر':days==0?'امروز':'${fa(days.toString())} روز مانده';
     return Padding(padding:const EdgeInsets.only(bottom:13),child:InkWell(onTap:()=>onSelected(id),child:Column(children:[
      Row(children:[
       SizedBox(width:116,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,fontWeight:FontWeight.bold)),Text(bank,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,color:muted))])),
       Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:ratio,minHeight:12,color:urgency,backgroundColor:Colors.white10))),
       const SizedBox(width:8),
       SizedBox(width:76,child:Text(label,textAlign:TextAlign.end,style:TextStyle(fontSize:9,color:urgency))),
      ]),
      Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.only(top:3,right:116),child:Text(cash(amount),style:const TextStyle(fontSize:9,color:muted)))),
     ])));
    }),
   ])))),riskBannerBuilder()])),
  );
 }
}
).firstMatch(id);
    final createdAt = idMatch == null ? null : int.tryParse(idMatch.group(1) ?? '');
    installmentGroups.putIfAbsent(groupKey, () => []).add({
      'item': item,
      'position': position,
      'number': installmentNumber,
      'createdAt': createdAt,
      'itemId': id.isEmpty ? 'row_$position' : id,
      'title': title,
    });
  }

  for (final rows in installmentGroups.values) {
    final allHaveCreationTime = rows.every((row) => row['createdAt'] != null);
    rows.sort((a, b) {
      if (allHaveCreationTime) {
        final timeCompare = (a['createdAt'] as int).compareTo(b['createdAt'] as int);
        if (timeCompare != 0) return timeCompare;
      }
      return (a['position'] as int).compareTo(b['position'] as int);
    });

    var previousInstallment = 0;
    int? previousCreatedAt;
    String? firstItemId;

    for (final row in rows) {
      final installmentNumber = row['number'] as int;
      final createdAt = row['createdAt'] as int?;
      final startsNewCase = firstItemId == null ||
          installmentNumber <= previousInstallment ||
          (createdAt != null && previousCreatedAt != null &&
              createdAt - previousCreatedAt > 5000000);
      if (startsNewCase) {
        firstItemId = row['itemId'] as String;
        previousInstallment = 0;
      }

      final item = row['item'] as Map<String, dynamic>;
      item['caseId'] = 'recovered_case_' + Uri.encodeComponent(firstItemId);
      item['caseTitle'] = row['title'];
      item['bankTitle'] = row['title'];
      previousInstallment = installmentNumber;
      previousCreatedAt = createdAt;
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

    for (final item in items) {
    if ((item['caseId']?.toString() ?? '').isNotEmpty) continue;
    final type = item['type']?.toString() ?? 'بدهی';
    final bank = item['bank']?.toString() ?? 'بدون بانک';
    var title = item['bankTitle']?.toString().trim() ?? '';
    if (title.isEmpty) {
      title = (item['title']?.toString() ?? '').replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*$'), '');
    }
    item['caseId'] = 'legacy_' + Uri.encodeComponent(type + '|' + bank + '|' + title);
    item['caseTitle'] = title;
    item['bankTitle'] = title;
  }
final activeItems = items
      .where((x) => !deletedIds.contains(x['id'].toString()))
      .toList();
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

  final deletedAt = DateTime.now().toUtc().toIso8601String();
  for (final id in List<String>.of(deletedIds)) {
    await client.from('finance_items').update({'deleted_at': deletedAt})
        .eq('user_id', userId).eq('client_id', id);
  }

  final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
  final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{
      'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
      'title': h['title'].toString(), 'amount': amount, 'paid_at': date,
    };
  }).toList();
  if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
  }

  final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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

  final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
  final mergedPayments = <String, Map<String, dynamic>>{};
  for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
  }
  for (final raw in remotePayments as List) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {
      'cloud_id': key, 'id': r['item_client_id'].toString(),
      'title': r['title'], 'amount': r['amount'],
      'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String(),
    });
  }

  items = mergedItems.values.toList();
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
const appReleaseVersion = '0.4.4+24';
const banks=['بدون بانک','بانک ملی','بانک ملت','بانک تجارت','بانک سپه','بانک صادرات','بانک رفاه','بانک مسکن','بانک کشاورزی','بانک پاسارگاد','بانک پارسیان','بانک سامان','بانک اقتصاد نوین','بانک شهر','بانک دی','بانک آینده','بانک گردشگری','بانک سینا','بانک سرمایه','بانک کارآفرین','بانک خاورمیانه','بانک قرض‌الحسنه مهر ایران','بانک قرض‌الحسنه رسالت','پست بانک ایران','بانک توسعه تعاون','بانک صنعت و معدن','بانک توسعه صادرات'];
const bankColors=[Color(0xFF4FC3F7),Color(0xFFFFB74D),Color(0xFF81C784),Color(0xFFE57373),Color(0xFFBA68C8),Color(0xFFFFD54F),Color(0xFF4DB6AC),Color(0xFF7986CB),Color(0xFFA1887F),Color(0xFFF06292),Color(0xFF90A4AE),Color(0xFFDCE775)];
Color bankColor(String b){final i=banks.indexOf(b);return bankColors[(i<0?0:i)%bankColors.length];}
String? bankLogoName(String bank) {
 const logos={
  'بانک ملی':'melli','بانک ملت':'mellat','بانک تجارت':'tejarat','بانک سپه':'sepah',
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
class SadiApp extends StatelessWidget{const SadiApp({super.key});@override Widget build(BuildContext c)=>MaterialApp(title:'Sadi Finance',debugShowCheckedModeBanner:false,theme:ThemeData(brightness:Brightness.dark,scaffoldBackgroundColor:bg,colorScheme:const ColorScheme.dark(primary:gold,secondary:gold,surface:panel),useMaterial3:true,inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:panel,border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none))),home:const Directionality(textDirection:TextDirection.rtl,child:FinanceHome()));}

class FinanceHome extends StatefulWidget{const FinanceHome({super.key});@override State<FinanceHome> createState()=>_FinanceHomeState();}
class _FinanceHomeState extends State<FinanceHome> with WidgetsBindingObserver, TickerProviderStateMixin{
 bool authBusy=false; bool syncBusy=false;
 Future<void>? _syncInFlight;
 bool _syncAgainRequested=false;
 Timer? _autoSyncTimer;
 bool _cloudChangesPending=false;
 int _localChangeRevision=0;
 Future<void> _notificationQueue = Future<void>.value();
 String? syncError;
 DateTime? lastSyncAt;
 int lastUploadedItems=0,lastUploadedPayments=0,lastDownloadedItems=0,lastDownloadedPayments=0;
 final AudioPlayer _musicPlayer=AudioPlayer();
 bool musicEnabled=false;
 double musicVolume=0.18;
 int _musicFadeToken=0;
 late final AnimationController _riskBannerController;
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
   // A save/delete may happen while an older sync is still using its snapshot.
   // Remember the request and run one fresh pass as soon as the current pass ends.
   _syncAgainRequested = true;
   return running;
  }
  final operation = _runCloudSyncWithRetry(showMessage: showMessage);
  _syncInFlight = operation;
  return operation.whenComplete(() {
   if (identical(_syncInFlight, operation)) _syncInFlight = null;
   if (_syncAgainRequested) {
    _syncAgainRequested = false;
    unawaited(syncCloud(showMessage: showMessage));
   }
  });
 }

 // Retry transient network resets. Upserts use stable user/client IDs, so replaying
 // a partially completed sync is safe and does not create duplicate finance rows.
 Future<void> _runCloudSyncWithRetry({bool showMessage=false}) async {
  const retryDelays = <int>[1, 2, 4];
  for (var attempt = 0; ; attempt++) {
   try {
    await _performCloudSync(showMessage: showMessage);
    return;
   } catch (error) {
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
    if (!isNetworkFailure || attempt >= retryDelays.length) rethrow;
    await Future.delayed(Duration(seconds: retryDelays[attempt]));
   }
  }
 }

 Future<void> _performCloudSync({bool showMessage=false}) async {
  final revisionAtSyncStart = _localChangeRevision;
  if (!supabaseConfigured) throw StateError('تنظیمات اتصال Supabase کامل نیست.');
  if (signedInUser == null) throw StateError('حساب Google به Supabase متصل نیست.');
  syncBusy = true;
  syncError = null;
  if (mounted) setState(() {});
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
   for (final id in deletedIdsToSync) {
    await client.from('finance_items').update({'deleted_at':deletedAt}).eq('user_id',userId).eq('client_id',id);
   }

   final itemIds = activeItems.map((x) => x['id'].toString()).toSet();
   final paymentRows = history.where((h) => itemIds.contains(h['id']?.toString())).map((h) {
    final itemId = h['id'].toString();
    final date = DateTime.parse(h['date'].toString()).toUtc().toIso8601String();
    final amount = (h['amount'] as num).round();
    final stableId = (h['cloud_id'] ?? '${itemId}_${date}_${amount}').toString();
    h['cloud_id'] = stableId;
    return <String, dynamic>{'user_id': userId, 'client_id': stableId, 'item_client_id': itemId,
     'title': h['title'].toString(), 'amount': amount, 'paid_at': date};
   }).toList();
   if (paymentRows.isNotEmpty) {
    await client.from('payment_history').upsert(paymentRows, onConflict: 'user_id,client_id');
    sentPayments = paymentRows.length;
   }

   final remoteItems = await client.from('finance_items').select().eq('user_id', userId);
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
   final remotePayments = await client.from('payment_history').select().eq('user_id', userId);
   final remotePaymentList = remotePayments as List;
   final mergedPayments = <String, Map<String, dynamic>>{};
   for (final h in history) {
    final key = (h['cloud_id'] ?? '${h['id']}_${h['date']}_${h['amount']}').toString();
    mergedPayments[key] = Map<String, dynamic>.from(h)..['cloud_id'] = key;
   }
   for (final raw in remotePaymentList) {
    final r = Map<String, dynamic>.from(raw as Map);
    final key = r['client_id'].toString();
    mergedPayments.putIfAbsent(key, () => {'cloud_id': key, 'id': r['item_client_id'].toString(),
     'title': r['title'], 'amount': r['amount'], 'date': DateTime.parse(r['paid_at'].toString()).toLocal().toIso8601String()});
   }
   items = mergedItems.values.toList();
   history = mergedPayments.values.toList()..sort((a,b) => DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
   final prefs = await SharedPreferences.getInstance();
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
   if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content:Text('همگام‌سازی موفق. ارسال: $sentItems پرونده و $sentPayments پرداخت؛ بازیابی: ${items.length} پرونده و ${remotePaymentList.length} پرداخت.'),
    duration:const Duration(seconds:6)));
  } catch (e) {
   syncError = e.toString();
   if (mounted) setState(() {});
   rethrow;
  } finally {
   syncBusy = false;
   if (mounted) setState(() {});
  }
 }

 int tab=0;bool loading=true;bool remindersEnabled=true;int reminderHour=9,reminderMinute=0;String? selectedInstallmentBank, selectedDebtBank; String reportPeriod='همه';
 List<String> installmentBankOrder=[], debtBankOrder=[];
 List<Map<String,dynamic>> items=[],history=[]; Set<String> deletedItemIds={};
 List<FinanceSection> financeSections=FinanceSection.defaults();
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);_riskBannerController=AnimationController(vsync:this,duration:const Duration(seconds:12))..repeat();load();_loadMusicSettings();}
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
  unawaited(_musicPlayer.dispose());
  _riskBannerController.dispose();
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
   final encoded=await rootBundle.loadString('assets/audio/sadi_calm.ogg.b64');
   final bytes=base64Decode(encoded.trim());
   await _musicPlayer.setReleaseMode(ReleaseMode.loop);
   await _musicPlayer.setVolume(0);
   await _musicPlayer.play(BytesSource(bytes,mimeType:'audio/ogg'));
   await _fadeMusic(0,musicVolume);
  } catch(error) {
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
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,
   title:const Row(children:[Icon(Icons.music_note,color:gold),SizedBox(width:8),Text('تنظیم صدای موسیقی')]),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('${(value*100).round()}٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold,fontSize:18)),
    Slider(value:value,min:0,max:1,activeColor:gold,inactiveColor:Colors.white12,onChanged:(v){refresh(()=>value=v);musicVolume=v;unawaited(_musicPlayer.setVolume(v));}),
    const Text('برای تغییر صدا، نشان موسیقی را چند لحظه نگه دار.',style:TextStyle(color:muted,fontSize:11)),
   ]),
   actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('بستن'))],
  )));
  musicVolume=value;
  final prefs=await SharedPreferences.getInstance();
  await prefs.setDouble('sf_music_volume',value);
 }
 Widget _musicFloatingControl()=>Positioned(
  right:16,bottom:tab==1||tab==2?88:14,
  child:Tooltip(message:musicEnabled?'خاموش کردن موسیقی • نگه‌داشتن برای تنظیم صدا':'پخش موسیقی ملایم • نگه‌داشتن برای تنظیم صدا',
   child:GestureDetector(onTap:_toggleMusic,onLongPress:_showMusicVolumeControl,
    child:Container(width:50,height:50,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xFF28231A),border:Border.all(color:gold.withOpacity(.8)),boxShadow:[BoxShadow(color:gold.withOpacity(.22),blurRadius:14,offset:const Offset(0,4))]),child:Icon(musicEnabled?Icons.music_note_rounded:Icons.music_off_rounded,color:gold,size:25)),
   ),
  ),
 );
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
   builder: (dialogContext) => AlertDialog(
    backgroundColor: panel,
    title: const Text('تغییرات نسخه جدید'),
    content: SingleChildScrollView(
     child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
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
     FilledButton(
      style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: bg),
      onPressed: () => Navigator.of(dialogContext).pop(),
      child: const Text('متوجه شدم'),
     ),
    ],
   ),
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
   _ensureCaseIds();
  final deleted=p.getStringList('sf_deleted_item_ids')??<String>[];
  deletedItemIds=deleted.toSet();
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
  final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   backgroundColor:panel,
   title:const Text('حذف پرونده'),
   content:Text('«${item['title']}» از فهرست حذف شود؟ این حذف روی دستگاه‌های دیگر همگام می‌شود.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))],
  ));
  if(confirmed!=true)return;
  setState((){deletedItemIds.add(id);items.removeWhere((x)=>x['id'].toString()==id);});
  await save();
 }
 Future<void> save() async {
  // Persist locally first so the form never waits for notifications or network sync.
  final p = await SharedPreferences.getInstance();
  await p.setString('sf_items', jsonEncode(items));
  await p.setString('sf_history', jsonEncode(history));
  await p.setStringList('sf_deleted_item_ids', deletedItemIds.toList());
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('اطلاعات ذخیره شد؛ به‌روزرسانی یادآورها با خطا روبه‌رو شد.')),
          );
        }
      });

  // Keep edits local immediately; sync after an idle period or when leaving the app.
  _scheduleAutoSync();
}
 int get remaining=>items.fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
 // Only payments belonging to currently active cases contribute to totals and reports.
 List<Map<String,dynamic>> get activePaymentHistory {
  final activeIds=items.map((item)=>item['id']?.toString()).whereType<String>().toSet();
  return history.where((entry){
   final id=entry['id']?.toString();
   return id!=null && activeIds.contains(id) && !deletedItemIds.contains(id);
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
          child: AlertDialog(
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
          ),
        );
      },
    ),
  );
 }

 Future<void> notificationSettings() async {
  var enabled=remindersEnabled;
  var selected=TimeOfDay(hour:reminderHour,minute:reminderMinute);
  await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:const Text('تنظیمات یادآوری'),
   content:Column(mainAxisSize:MainAxisSize.min,children:[
    SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('فعال‌سازی یادآوری سررسید'),subtitle:const Text('یک روز قبل از موعد پرداخت'),activeColor:gold,value:enabled,onChanged:(v)=>refresh(()=>enabled=v)),
    ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.access_time,color:gold),title:const Text('ساعت نمایش اعلان'),subtitle:Text('ساعت انتخاب‌شده: ${selected.format(c)}'),onTap:()async{final t=await showTimePicker(context:c,initialTime:selected,builder:(ctx,w)=>Theme(data:Theme.of(ctx).copyWith(colorScheme:const ColorScheme.dark(primary:gold,surface:panel)),child:w!));if(t!=null)refresh(()=>selected=t);}),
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
  )));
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
    builder: (dialogContext) => AlertDialog(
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
    ),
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
   builder: (dialogContext) => AlertDialog(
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
   ),
  );
 }

  void _ensureCaseIds() {
   for (final item in items) {
    if ((item['caseId']?.toString() ?? '').isNotEmpty) continue;
    final type=item['type']?.toString()??'بدهی',bank=item['bank']?.toString()??'بدون بانک';
    var title=item['bankTitle']?.toString().trim()??'';
    if(title.isEmpty){title=item['title']?.toString()??'';title=title.replaceFirst(RegExp(r'\s*-\s*قسط\s+\d+\s+از\s+\d+\s*$'),'');}
    item['caseId']='legacy_'+Uri.encodeComponent(type+'|'+bank+'|'+title);
    item['caseTitle']=title;item['bankTitle']=title;
   }
  }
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
  List<Map<String,dynamic>> get debtCases=>_casesForType('بدهی');
 Future<void> add(String type) async {
  final name = TextEditingController();
  final amount = TextEditingController();
  final count = TextEditingController(text: '12');
  String category = financeSections.isNotEmpty ? financeSections.first.name : 'شخصی', bank = 'بدون بانک';
  String selectedType = type;
  DateTime? due;
  var submitting = false;

  await showDialog(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (c, refresh) => AlertDialog(
        backgroundColor: panel,
        title: const Text('ثبت قسط یا بدهی'),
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
                ],
                onChanged: submitting ? null : (value) => refresh(() => selectedType = value ?? selectedType),
              ),
              const SizedBox(height: 10),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'عنوان / نام طلبکار')),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: InputDecoration(labelText: selectedType == 'قسط' ? 'مبلغ هر قسط (تومان)' : 'مبلغ بدهی (تومان)'),
              ),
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
                title: const Text('تاریخ شروع اولین قسط / سررسید *'),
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
      ),
    ),
  );
  name.dispose();
  amount.dispose();
  count.dispose();
 }
 Future<void> editItem(Map<String,dynamic> x) async {
  final name=TextEditingController(text:x['title']?.toString()??'');
  final amount=TextEditingController(text:(x['amount'] as num).round().toString());
  var bank=x['bank']?.toString()??'بدون بانک',category=x['category']?.toString()??'شخصی';
  var due=DateTime.parse(x['due'].toString());
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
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
  )));
  name.dispose();amount.dispose();
 }
 Future<void> editCase(Map<String,dynamic> source) async {
  _ensureCaseIds();
  final caseId=source['caseId'].toString(),group=_caseItems(source['caseId'].toString());
  if(group.isEmpty)return;
  final first=group.first;
  final title=TextEditingController(text:_caseTitle(first));
  final amount=TextEditingController(text:(first['amount'] as num).round().toString());
  final count=TextEditingController(text:group.length.toString());
  var bank=first['bank']?.toString()??'بدون بانک',category=first['category']?.toString()??'شخصی';
  var due=DateTime.parse(first['due'].toString()),busy=false;
  await showDialog<void>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
   backgroundColor:panel,title:Text('ویرایش کامل پرونده '+_caseTitle(first)),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:title,decoration:const InputDecoration(labelText:'عنوان اصلی پرونده')),
    const SizedBox(height:10),
    TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:InputDecoration(labelText:first['type']=='قسط'?'مبلغ هر قسط (تومان)':'مبلغ بدهی (تومان)')),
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
    const Text('این تغییرات روی تمام اقساط همین پرونده اعمال می‌شود. برای تغییر مستقل، گزینه ویرایش همان قسط را انتخاب کن.',style:TextStyle(color:muted,fontSize:11,height:1.6))
   ])),
   actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:busy?null:()async{
    final a=parseFaInt(amount.text),n=first['type']=='قسط'?(parseFaInt(count.text)??0):1;
    if(title.text.trim().isEmpty||a==null||a<=0||n<1||n>600){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('عنوان، مبلغ و تعداد اقساط را بررسی کنید.')));return;}
    final ordered=_caseItems(caseId);
    if(ordered.any((item)=>(item['paid'] as num).round()>a)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('مبلغ هر قسط نمی‌تواند کمتر از پرداخت‌های ثبت‌شده همان قسط باشد.')));return;}
    if(n<ordered.length && ordered.skip(n).any((item)=>(item['paid'] as num).round()>0)){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تعداد را نمی‌توان کمتر از اقساط انتهایی دارای پرداخت کرد.')));return;}
    refresh(()=>busy=true);
    try{
     final j=Jalali.fromDateTime(due),keep=math.min(n,ordered.length);
     for(var i=0;i<keep;i++){
      final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
      final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
      final item=ordered[i];
      item['caseTitle']=title.text.trim();item['bankTitle']=title.text.trim();
      item['title']=first['type']=='قسط'?title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString():title.text.trim();
      item['amount']=a;item['bank']=bank;item['category']=category;item['due']=nextDue.toIso8601String();
     }
     if(n>ordered.length){
      for(var i=ordered.length;i<n;i++){
       final month=Jalali(j.year,j.month,1).addMonths(i),next=month.addMonths(1).toDateTime(),start=month.toDateTime();
       final length=next.difference(start).inDays,nextDue=Jalali(month.year,month.month,math.min(j.day,length)).toDateTime();
       items.add({'id':DateTime.now().microsecondsSinceEpoch.toString()+'_'+i.toString(),'caseId':caseId,'caseTitle':title.text.trim(),'bankTitle':title.text.trim(),'title':title.text.trim()+' - قسط '+(i+1).toString()+' از '+n.toString(),'type':'قسط','amount':a,'paid':0,'due':nextDue.toIso8601String(),'category':category,'bank':bank});
      }
     }else if(n<ordered.length){
      final removed=ordered.skip(n).map((item)=>item['id'].toString()).toSet();
      deletedItemIds.addAll(removed);items.removeWhere((item)=>removed.contains(item['id'].toString()));
     }
     await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
    }catch(error){if(dc.mounted)refresh(()=>busy=false);if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('ویرایش پرونده انجام نشد: '+error.toString())));}
   },child:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('اعمال تغییرات روی پرونده'))]
  )));
  title.dispose();amount.dispose();count.dispose();
 }
 Future<void> payFor(Map<String,dynamic> x)async{final ctrl=TextEditingController();final left=(x['amount'] as num).round()-(x['paid'] as num).round();await showDialog(context:context,builder:(dc)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:Column(mainAxisSize:MainAxisSize.min,children:[Text(x['title'] as String),Text('مانده: ${cash(left)}',style:const TextStyle(color:gold)),TextField(controller:ctrl,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ پرداختی')),TextButton(onPressed:()=>ctrl.text=left.toString(),child:const Text('پرداخت کامل'))]),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{final a=parseFaInt(ctrl.text);if(a==null||a<=0||a>left)return;x['paid']=(x['paid'] as num).round()+a;history.insert(0,{'title':x['title'],'amount':a,'date':DateTime.now().toIso8601String(),'id':x['id']});await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);},child:const Text('ثبت پرداخت'))]));}
 Future<void> pay()async{if(open.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ابتدا یک بدهی یا قسط ثبت کنید.')));return;}String id=open.first['id'] as String;await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:DropdownButtonFormField<String>(isExpanded:true,value:id,items:open.map((x)=>DropdownMenuItem(value:x['id'] as String,child:Text(x['title'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>refresh(()=>id=v??id)),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:(){final x=items.firstWhere((e)=>e['id']==id);Navigator.pop(dc);payFor(x);},child:const Text('ادامه'))])));}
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
   builder:(sheetContext)=>SafeArea(child:Container(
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
   )),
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
  await showDialog<void>(context:context,barrierDismissible:false,builder:(dialogContext)=>Dialog.fullscreen(child:Scaffold(backgroundColor:bg,
   appBar:AppBar(automaticallyImplyLeading:false,backgroundColor:panel,title:const Text('هشدار مهم بانکی',style:TextStyle(color:Colors.redAccent,fontWeight:FontWeight.bold)),actions:[IconButton(onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close))]),
   body:ListView(padding:const EdgeInsets.all(18),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Colors.redAccent.withOpacity(.10),borderRadius:BorderRadius.circular(16),border:Border.all(color:Colors.redAccent.withOpacity(.55))),child:const Text('بانک ممکن است با رسیدن تعداد اقساط معوق هر پرونده به سه مورد، حساب را مسدود کند. برای جلوگیری از رسیدن به این وضعیت، پرونده‌های زیر را بررسی کن.',style:TextStyle(height:1.8,fontWeight:FontWeight.w600))),
    const SizedBox(height:16),
    ...risks.map((risk)=>Card(color:panel,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15),side:BorderSide(color:Colors.redAccent.withOpacity(.55))),child:ListTile(contentPadding:const EdgeInsets.all(12),leading:const Icon(Icons.warning_amber_rounded,color:Colors.redAccent,size:32),title:Text(risk.caseTitle,style:const TextStyle(fontWeight:FontWeight.bold)),
     subtitle:Text(risk.alreadyAtThreshold?'${risk.bank} • ${fa(risk.overdueCount.toString())} قسط معوق؛ حد خطر رد شده است':'${risk.bank} • دو قسط معوق؛ سررسید سوم ${risk.daysUntilThirdDue==0?'امروز':'تا '+fa(risk.daysUntilThirdDue.toString())+' روز دیگر'}'),
     trailing:const Icon(Icons.chevron_left,color:gold),onTap:(){Navigator.pop(dialogContext);WidgetsBinding.instance.addPostFrameCallback((_){final found=items.where((item)=>item['caseId']?.toString()==risk.caseId);if(mounted&&found.isNotEmpty)showCaseDetails(found.first);});}))),
   ]),
   bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:bg,padding:const EdgeInsets.symmetric(vertical:15)),onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.check_circle_outline),label:const Text('متوجه شدم؛ بررسی می‌کنم')))),
  )));
 }
 Widget _thirdOverdueRiskBanner(){
  final risks=thirdOverdueRisks;
  if(risks.isEmpty)return const SizedBox.shrink();
  final first=risks.first;
  final message=first.alreadyAtThreshold?'هشدار فوری: ${first.caseTitle} • ${first.bank} • سه قسط یا بیشتر معوق':'هشدار بانکی: ${first.caseTitle} • ${first.bank} • سررسید سوم تا ${fa(first.daysUntilThirdDue.toString())} روز دیگر';
  return Positioned(top:3,left:8,right:8,height:34,child:Container(decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF7B3030),Color(0xFF351313),Color(0xFF1E0B0B)]),borderRadius:BorderRadius.circular(10),border:Border.all(color:Colors.redAccent.withOpacity(.65),width:1),boxShadow:[BoxShadow(color:Colors.redAccent.withOpacity(.20),blurRadius:9,offset:const Offset(0,3)),const BoxShadow(color:Colors.black54,blurRadius:3,offset:Offset(0,2))]),child:Material(color:Colors.transparent,borderRadius:BorderRadius.circular(10),child:InkWell(borderRadius:BorderRadius.circular(10),onTap:()=>_showThirdOverdueRiskDialog(risks),
   child:Row(children:[const Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Icon(Icons.warning_amber_rounded,color:Colors.orangeAccent,size:18)),
    Expanded(child:ClipRect(child:SlideTransition(position:Tween<Offset>(begin:const Offset(1,0),end:const Offset(-1,0)).animate(CurvedAnimation(parent:_riskBannerController,curve:Curves.linear)),child:Text(message,maxLines:1,softWrap:false,overflow:TextOverflow.visible,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12))))),
    const Padding(padding:EdgeInsets.symmetric(horizontal:7),child:Icon(Icons.touch_app_rounded,color:Colors.white70,size:16))])))));
 }
@override Widget build(BuildContext c){if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator(color:gold)));final pages=[dashboard(),listing('قسط'),listing('بدهی'),report(),SadiAiScreen(items:items,history:activePaymentHistory)];final hasRisk=thirdOverdueRisks.isNotEmpty;return Listener(onPointerDown:(_)=>_restartAutoSyncTimer(),child:Scaffold(body:SafeArea(child:Stack(fit:StackFit.expand,children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?39:0),child:pages[tab])),_thirdOverdueRiskBanner(),_musicFloatingControl()])),floatingActionButton:tab==1||tab==2?FloatingActionButton(backgroundColor:gold,foregroundColor:bg,onPressed:()=>add(tab==1?'قسط':'بدهی'),child:const Icon(Icons.add)):null,bottomNavigationBar:NavigationBar(backgroundColor:panel,indicatorColor:gold.withOpacity(.16),selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.grid_view),label:'خانه'),NavigationDestination(icon:Icon(Icons.event_note),label:'اقساط'),NavigationDestination(icon:Icon(Icons.wallet),label:'بدهی‌ها'),NavigationDestination(icon:Icon(Icons.bar_chart),label:'گزارش'),NavigationDestination(icon:Icon(Icons.auto_awesome),label:'Sadi AI')])));}
 Widget dashboard(){
 final now=DateTime.now();
 final upcomingDue=FinanceDashboardMetrics.upcomingOpenItems(items:items,today:now,days:3);
 final jalaliMonth=Jalali.fromDateTime(now);
 final monthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).toDateTime();
 final nextMonthStart=Jalali(jalaliMonth.year,jalaliMonth.month,1).addMonths(1).toDateTime();
 final dashboardMetrics=FinanceDashboardMetrics.calculate(items:items,paymentHistory:activePaymentHistory,monthStart:monthStart,nextMonthStart:nextMonthStart,today:now);
 return ListView(padding:const EdgeInsets.all(18),children:[
 Row(children:[const Icon(Icons.account_balance_wallet,color:gold,size:32),const SizedBox(width:10),Expanded(child:InkWell(onTap:showAboutMaker,borderRadius:BorderRadius.circular(13),child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),decoration:BoxDecoration(color:gold.withOpacity(.055),borderRadius:BorderRadius.circular(13),border:Border.all(color:gold.withOpacity(.28))),child:Row(children:[const Icon(Icons.touch_app_rounded,color:gold,size:17),const SizedBox(width:8),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('SADI FINANCE',style:TextStyle(color:gold,fontWeight:FontWeight.bold,letterSpacing:2)),Text('مدیریت هوشمند مالی',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),Text('ارتباط و پشتیبانی',style:TextStyle(color:muted,fontSize:10))])),const Icon(Icons.chevron_left_rounded,color:gold,size:19)])))),IconButton(tooltip:signedInUser?.email??'ورود با Google',onPressed:authBusy?null:()=>signedInUser==null?signInWithGoogle():signOutGoogle(),icon:authBusy?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2,color:gold)):Icon(signedInUser==null?Icons.account_circle_outlined:Icons.verified_user,color:gold)),IconButton(tooltip:'پشتیبان‌گیری و بازیابی',onPressed:backupRestoreMenu,icon:const Icon(Icons.backup_outlined,color:gold)),IconButton(tooltip:'تنظیمات یادآوری',onPressed:notificationSettings,icon:const Icon(Icons.notifications_active_outlined,color:gold))]),
 Row(children:[
  Expanded(child:Text(syncBusy?'در حال همگام‌سازی...':lastSyncAt!=null?'آخرین همگام‌سازی موفق: ${jdate(lastSyncAt!)} ساعت ${fa(lastSyncAt!.hour.toString().padLeft(2,'0'))}:${fa(lastSyncAt!.minute.toString().padLeft(2,'0'))}':'وضعیت همگام‌سازی: هنوز انجام نشده',style:const TextStyle(color:muted,fontSize:11))),
  FilledButton.tonalIcon(onPressed:syncBusy?null:()async{try{await syncCloud(showMessage:true);}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('همگام‌سازی ناموفق: $e'),duration:const Duration(seconds:8)));}},icon:syncBusy?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.cloud_sync),label:const Text('همگام‌سازی')),
 ]),
 if(lastSyncAt!=null) Padding(padding:const EdgeInsets.only(top:7),child:Text('ارسال: $lastUploadedItems مورد / $lastUploadedPayments پرداخت  •  سرور: $lastDownloadedItems مورد / $lastDownloadedPayments پرداخت',style:const TextStyle(color:muted,fontSize:10))),
 if(syncError!=null) Padding(padding:const EdgeInsets.only(top:5),child:Text('آخرین خطا: $syncError',style:const TextStyle(color:Colors.redAccent,fontSize:10))),
 const SizedBox(height:22),Text('امروز  ${jdate(DateTime.now())}',style:const TextStyle(color:muted)),
 const SizedBox(height:12),Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF191919)]),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('مجموع مانده بدهی'),const SizedBox(height:10),Text(cash(dashboardMetrics.remainingBalance),style:const TextStyle(color:gold,fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:15),Row(children:[Expanded(child:Text('پرداخت‌شده\n${cash(dashboardMetrics.paidTotal)}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('اقساط باز\n${items.where((x)=>x['type']=='قسط'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('بدهی باز\n${items.where((x)=>x['type']=='بدهی'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12)))]) ])),
 const SizedBox(height:14),FinanceDashboardSummary(metrics:dashboardMetrics,formatMoney:(value)=>cash(value.round()),formatDate:jdate,formatDigits:fa),const SizedBox(height:22),Row(children:[const Expanded(child:Text('دسترسی سریع',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold))),IconButton(tooltip:'مدیریت بخش‌های مالی',onPressed:_manageFinanceSections,icon:const Icon(Icons.tune_rounded,color:gold))]),const SizedBox(height:10),Row(children:[quick(Icons.add_card,'ثبت قسط',()=>add('قسط')),const SizedBox(width:8),quick(Icons.add,'ثبت بدهی',()=>add('بدهی')),const SizedBox(width:8),quick(Icons.payments,'ثبت پرداخت',pay)]),
 const SizedBox(height:22),const Text('سررسیدهای سه روز آینده',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:8),...upcomingDue.map(tile),if(upcomingDue.isEmpty)empty('در سه روز آینده سررسید بازی وجود ندارد'),const SizedBox(height:12),const Text('اطلاعات به‌صورت محلی روی گوشی ذخیره می‌شود.',style:TextStyle(color:muted,fontSize:12))
 ]);
}
Widget quick(IconData i,String t,VoidCallback f)=>Expanded(child:InkWell(onTap:f,borderRadius:BorderRadius.circular(14),child:Container(padding:const EdgeInsets.symmetric(vertical:17,horizontal:3),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Column(children:[Icon(i,color:gold),const SizedBox(height:8),Text(t,style:const TextStyle(fontSize:11))]))));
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
 Future<void> _manageFinanceSections() async {
  await showDialog<void>(context:context,builder:(dialogContext)=>FinanceSectionsManager(initialSections:financeSections,onSave:_saveFinanceSections));
 }
 Future<void> _saveFinanceSections(List<FinanceSection> updated) async {
  final previous=List<FinanceSection>.of(financeSections);
  final originalItems=items.map((item)=>Map<String,dynamic>.from(item)).toList();
  final oldByName={for(final section in previous)section.name:section};
  final newById={for(final section in updated)section.id:section};
  final prefs=await SharedPreferences.getInstance();
  final previousSectionsJson=jsonEncode(previous.map((section)=>section.toJson()).toList());
  final previousItemsJson=jsonEncode(originalItems);
  final updatedSectionsJson=jsonEncode(updated.map((section)=>section.toJson()).toList());
  final updatedItems=originalItems.map((item)=>Map<String,dynamic>.from(item)).toList();
  var recordsChanged=false;
  for(final item in updatedItems){
   final oldName=(item['category']??'شخصی').toString();
   final oldSection=oldByName[oldName];
   if(oldSection==null)continue;
   final newSection=newById[oldSection.id];
   if(newSection!=null && newSection.name!=oldName){item['category']=newSection.name;recordsChanged=true;}
  }
  try{
   await prefs.setString('sf_finance_sections_v1',updatedSectionsJson);
   if(recordsChanged){
    items=updatedItems;
    await save();
   }
   financeSections=List<FinanceSection>.of(updated);
   if(mounted)setState((){});
  }catch(error){
   financeSections=previous;
   items=originalItems;
   try{
    await prefs.setString('sf_finance_sections_v1',previousSectionsJson);
    await prefs.setString('sf_items',previousItemsJson);
   }catch(_){}
   rethrow;
  }
 }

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
      builder: (context, refresh) => AlertDialog(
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
      ),
    ),
  );
 }
 Future<void> showCaseDetails(Map<String,dynamic> source) async {
  final group=_caseItems(source['caseId'].toString());if(group.isEmpty)return;
  final ids=group.map((x)=>x['id'].toString()).toSet();
  final payments=history.where((h)=>ids.contains(h['id']?.toString())).toList()..sort((a,b)=>DateTime.parse(b['date'].toString()).compareTo(DateTime.parse(a['date'].toString())));
  final total=group.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paid=group.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round());
  final left=(total-paid).clamp(0,1<<60),bank=source['bank']?.toString()??'بدون بانک';
  await Navigator.push(context,MaterialPageRoute(builder:(routeContext)=>Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:Text(_caseTitle(source),maxLines:1,overflow:TextOverflow.ellipsis),actions:[IconButton(tooltip:'ویرایش کامل پرونده',onPressed:(){Navigator.pop(routeContext);editCase(source);},icon:const Icon(Icons.edit_note,color:gold))]),
   body:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:thirdOverdueRisks.isEmpty?0:39),child:ListView(padding:const EdgeInsets.all(16),children:[
    Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Row(children:[caseBankLogo(bank,_caseTitle(source),size:52),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(bank,style:const TextStyle(color:muted,fontSize:12)),Text(_caseTitle(source),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18))]))])),
    const SizedBox(height:12),Row(children:[bankMetric('مجموع',total),const SizedBox(width:8),bankMetric('پرداخت‌شده',paid),const SizedBox(width:8),bankMetric('مانده',left)]),
    const SizedBox(height:16),Text('پیشرفت پرداخت پرونده • '+(total==0?'۰':fa((paid*100/total).round().toString()))+'٪',style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:paid/total,minHeight:12,color:gold,backgroundColor:Colors.white12)),
    const SizedBox(height:18),CaseAnalyticsPanel(items:group,total:total,paid:paid,remaining:left),
    const SizedBox(height:20),const Text('برنامه اقساط و سررسیدها',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    ...group.asMap().entries.map((entry){final i=entry.key,x=entry.value;final due=DateTime.parse(x['due'].toString()),a=(x['amount'] as num).round(),p=(x['paid'] as num).round();return Card(color:panel,child:ListTile(onTap:(){Navigator.pop(routeContext);editItem(x);},leading:CircleAvatar(backgroundColor:gold.withOpacity(.14),child:Text(fa((i+1).toString()),style:const TextStyle(color:gold))),title:Text(x['title'].toString()),subtitle:Text('سررسید: '+jdate(due)+' • پرداخت: '+cash(p)),trailing:Text(cash(a-p),style:const TextStyle(color:gold,fontSize:11))));}),
    const SizedBox(height:18),const Text('نمودار پرداخت‌ها و سوابق تراکنش',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
    ...payments.map((h){final a=(h['amount'] as num).round(),ratio=total==0?0.0:(a/total).clamp(0.0,1.0);return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:Text(h['title']?.toString()??'پرداخت',style:const TextStyle(fontSize:12))),Text(cash(a),style:const TextStyle(color:gold,fontSize:11))]),const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(value:ratio,minHeight:7,color:gold,backgroundColor:Colors.white10)),Text(jdate(DateTime.parse(h['date'].toString())),style:const TextStyle(color:muted,fontSize:10))]));})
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
  final action=await showModalBottomSheet<String>(context:context,backgroundColor:panel,builder:(c)=>SafeArea(child:Wrap(children:[
   ListTile(leading:const Icon(Icons.edit,color:gold),title:const Text('ویرایش کامل پرونده مادر'),onTap:()=>Navigator.pop(c,'edit')),
   ListTile(leading:const Icon(Icons.drive_file_rename_outline,color:gold),title:const Text('تغییر عنوان پرونده'),onTap:()=>Navigator.pop(c,'rename')),
   ListTile(leading:const Icon(Icons.analytics_outlined,color:gold),title:const Text('مشاهده جزئیات و نمودارها'),onTap:()=>Navigator.pop(c,'details')),
   ListTile(leading:const Icon(Icons.swap_vert,color:gold),title:const Text('تغییر ترتیب بانک‌ها'),onTap:()=>Navigator.pop(c,'reorder')),
   ListTile(leading:const Icon(Icons.delete_forever,color:Colors.redAccent),title:const Text('حذف کامل این پرونده'),onTap:()=>Navigator.pop(c,'delete'))
  ])));
  if(action=='edit'){await editCase(first);return;}if(action=='details'){await showCaseDetails(first);return;}if(action=='reorder'){await _editBankOrder(type);return;}
  if(action=='rename'){
   final ctrl=TextEditingController(text:_caseTitle(first));
   final nextName=await showDialog<String>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('تغییر عنوان پرونده'),content:TextField(controller:ctrl,decoration:const InputDecoration(labelText:'عنوان نمایشی جدید')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('انصراف')),FilledButton(onPressed:()=>Navigator.pop(c,ctrl.text.trim()),child:const Text('ذخیره'))]));
   if(nextName!=null&&nextName.isNotEmpty){for(final item in group){item['caseTitle']=nextName;item['bankTitle']=nextName;if(item['type']=='قسط'){final match=RegExp(r'قسط (\d+) از (\d+)').firstMatch(item['title'].toString());final suffix=match==null?'':' - قسط '+match.group(1)!+' از '+match.group(2)!;item['title']=nextName+suffix;}else{item['title']=nextName;}}await save();if(mounted)setState((){});}ctrl.dispose();return;
  }
  if(action=='delete'){
   final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(backgroundColor:panel,title:const Text('حذف کامل پرونده'),content:Text('تمام اقساط یا بدهی‌های «'+_caseTitle(first)+'» حذف شوند؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('انصراف')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.redAccent),onPressed:()=>Navigator.pop(c,true),child:const Text('حذف کامل'))]));
   if(confirmed==true){final ids=group.map((x)=>x['id'].toString()).toSet();deletedItemIds.addAll(ids);items.removeWhere((x)=>ids.contains(x['id'].toString()));await save();if(mounted)setState((){});}
  }
 }
 Future<void> _openInstallmentBanksOverview() async {
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>BankInstallmentsOverview(cases:installmentCases,items:items,bankColor:bankColor,hasRisk:thirdOverdueRisks.isNotEmpty,riskBannerBuilder:_thirdOverdueRiskBanner,onSelected:(caseId){Navigator.pop(context);WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_openCaseFromChart(caseId,'قسط');});})));
 }
 Widget bankDebtListing(){
  final available=debtCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده بدهی‌ها',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز بدهی بانکی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedDebtBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId),ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  return Column(children:[Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده بدهی‌ها',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل، حتی در یک بانک مشترک',style:TextStyle(color:muted,fontSize:11))])),const Icon(Icons.wallet,color:gold,size:27)])),Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankDebtRailTab(item,item['caseId'].toString()==caseId)).toList())),
   Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
    Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[caseBankLogo(bank,_caseTitle(selected),size:40),const SizedBox(width:9),Expanded(child:Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)))]),const SizedBox(height:8),Text(bank,style:const TextStyle(color:muted,fontSize:11)),Text('مانده کل: '+cash(bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt())),style:const TextStyle(color:gold,fontWeight:FontWeight.bold)),TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده'))])),
    const SizedBox(height:14),...bankItems.map(tile),
    const SizedBox(height:12),const Text('تاریخچه پرداخت',style:TextStyle(fontWeight:FontWeight.bold)),...payments.take(30).map((h)=>ListTile(dense:true,title:Text(h['title'].toString()),subtitle:Text(jdate(DateTime.parse(h['date']))),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
   ]))
  ]))]);
 }
 Widget bankDebtRailTab(Map<String,dynamic> item,bool selected){
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedDebtBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'بدهی'),child:Container(padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(color:selected?gold.withOpacity(.15):panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:selected?gold:color.withOpacity(.3))),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(color:color.withOpacity(.2),borderRadius:BorderRadius.circular(13),border:Border.all(color:color.withOpacity(.55))),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:6),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,color:selected?gold:Colors.white70)),const SizedBox(height:5),Text(fa(count.toString()),style:const TextStyle(color:gold,fontSize:10))]))));
 }
 String bankMark(String bank) {
  const marks={'بدون بانک':'—','بانک ملی':'مل','بانک ملت':'مت','بانک تجارت':'تج','بانک سپه':'سپ','بانک صادرات':'صا','بانک رفاه':'رف','بانک مسکن':'مس','بانک کشاورزی':'کش','بانک پاسارگاد':'پا','بانک پارسیان':'پر','بانک سامان':'سا','بانک اقتصاد نوین':'ان','بانک شهر':'شه','بانک دی':'دی','بانک آینده':'آی','بانک گردشگری':'گر','بانک سینا':'سی','بانک سرمایه':'سر','بانک کارآفرین':'کا','بانک خاورمیانه':'خم','بانک قرض‌الحسنه مهر ایران':'مه','بانک قرض‌الحسنه رسالت':'رس','پست بانک ایران':'پب','بانک توسعه تعاون':'تت','بانک صنعت و معدن':'صم','بانک توسعه صادرات':'تص'};
  return marks[bank]??(bank.length>2?bank.substring(0,2):bank);
 }
 Widget bankRailTab(Map<String,dynamic> item,bool selected) {
  final bank=item['bank']?.toString()??'بدون بانک',caseId=item['caseId'].toString();
  final count=_caseItems(caseId).where((x)=>(x['amount'] as num)>(x['paid'] as num)).length,color=bankColor(bank);
  return Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:5),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>setState(()=>selectedInstallmentBank=caseId),onLongPress:()=>_showBankTabMenu(caseId,'قسط'),child:AnimatedContainer(duration:const Duration(milliseconds:190),curve:Curves.easeOutCubic,padding:const EdgeInsets.symmetric(horizontal:4,vertical:10),decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:selected?[const Color(0xFF5A4724),const Color(0xFF292116)]:[const Color(0xFF292929),const Color(0xFF171717)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:selected?gold.withOpacity(.95):color.withOpacity(.28),width:selected?1.5:1),boxShadow:[BoxShadow(color:selected?gold.withOpacity(.22):Colors.black.withOpacity(.45),blurRadius:selected?13:7,offset:Offset(0,selected?4:3))]),child:Column(mainAxisSize:MainAxisSize.min,children:[Container(width:43,height:43,decoration:BoxDecoration(gradient:LinearGradient(colors:[color.withOpacity(.85),color.withOpacity(.28)]),borderRadius:BorderRadius.circular(14),border:Border.all(color:Colors.white.withOpacity(.18)),boxShadow:[BoxShadow(color:color.withOpacity(.20),blurRadius:8,offset:const Offset(0,3))]),child:Center(child:caseBankLogo(bank,_caseTitle(item),size:43))),const SizedBox(height:7),Text(_caseTitle(item),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:9,fontWeight:selected?FontWeight.bold:FontWeight.w500,color:selected?gold:Colors.white70,height:1.2)),const SizedBox(height:6),Container(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),decoration:BoxDecoration(color:count>0?gold.withOpacity(.16):Colors.white10,borderRadius:BorderRadius.circular(20)),child:Text(fa(count.toString()),style:TextStyle(fontSize:10,color:count>0?gold:muted,fontWeight:FontWeight.bold)))]))));
 }
 Widget bankMetric(String label,int value) => Expanded(child:Container(padding:const EdgeInsets.symmetric(horizontal:5,vertical:10),decoration:BoxDecoration(color:Colors.black.withOpacity(.20),borderRadius:BorderRadius.circular(12)),child:Column(children:[Text(label,style:const TextStyle(color:Colors.white60,fontSize:10),textAlign:TextAlign.center),const SizedBox(height:5),Text(cash(value),style:const TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold),textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis)])));
 Widget bankInstallmentListing(){
  final available=installmentCases;if(available.isEmpty)return ListView(padding:const EdgeInsets.all(18),children:[const Text('پرونده اقساط',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:14),empty('هنوز قسطی ثبت نشده است.')]);
  final selected=available.firstWhere((x)=>x['caseId'].toString()==selectedInstallmentBank,orElse:()=>available.first),caseId=selected['caseId'].toString(),bank=selected['bank']?.toString()??'بدون بانک';
  final bankItems=_caseItems(caseId)..sort((a,b){final ad=(a['paid'] as num)>=(a['amount'] as num),bd=(b['paid'] as num)>=(b['amount'] as num);if(ad!=bd)return ad?1:-1;return DateTime.parse(a['due']).compareTo(DateTime.parse(b['due']));});
  final ids=bankItems.map((x)=>x['id']?.toString()??'').toSet(),payments=history.where((h)=>ids.contains(h['id']?.toString())).toList();
  final total=bankItems.fold<int>(0,(sum,x)=>sum+(x['amount'] as num).round()),paidAmount=bankItems.fold<int>(0,(sum,x)=>sum+(x['paid'] as num).round()),left=bankItems.fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt()),openCount=bankItems.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
  return Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(18,16,18,12),child:Row(children:[const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('پرونده اقساط',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text('هر پرونده مستقل؛ امکان ثبت چند پرونده از یک بانک',style:TextStyle(color:muted,fontSize:11))])),IconButton(tooltip:'نمای کلی بانک‌ها',onPressed:_openInstallmentBanksOverview,icon:const Icon(Icons.account_balance,color:gold,size:27))])),
   Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    SizedBox(width:94,child:ListView(padding:const EdgeInsets.only(top:3,bottom:12),children:available.map((item)=>bankRailTab(item,item['caseId'].toString()==caseId)).toList())),
    Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(7,3,14,20),children:[
     Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF3B301C),Color(0xFF1B1B1B)]),borderRadius:BorderRadius.circular(19),border:Border.all(color:gold.withOpacity(.38)),boxShadow:[BoxShadow(color:gold.withOpacity(.08),blurRadius:15,offset:const Offset(0,5))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[caseBankLogo(bank,_caseTitle(selected),size:42),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_caseTitle(selected),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),Text(bank,style:const TextStyle(color:muted,fontSize:10))])),Text(fa(bankItems.length.toString())+' قسط',style:const TextStyle(color:gold,fontSize:11))]),
      const SizedBox(height:14),Row(children:[bankMetric('مجموع اقساط',total),const SizedBox(width:6),bankMetric('پرداخت‌شده',paidAmount),const SizedBox(width:6),bankMetric('مانده',left)]),
      const SizedBox(height:12),Row(children:[const Icon(Icons.bar_chart_rounded,color:gold,size:17),const SizedBox(width:6),const Text('نمودار میله‌ای اقساط این پرونده',style:TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold))]),const SizedBox(height:6),MiniInstallmentBars(items:bankItems,onTap:()=>_openCaseFromChart(caseId,'قسط')),
      const SizedBox(height:9),Row(children:[const Icon(Icons.pending_actions,color:gold,size:15),const SizedBox(width:5),Text(fa(openCount.toString())+' قسط باز',style:const TextStyle(color:Colors.white70,fontSize:11)),const Spacer(),Text(fa(payments.length.toString())+' تراکنش',style:const TextStyle(color:muted,fontSize:10))]),
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>showCaseDetails(selected),icon:const Icon(Icons.analytics_outlined),label:const Text('جزئیات کامل پرونده')))
     ])),
     const SizedBox(height:16),Row(children:[const Expanded(child:Text('اقساط این پرونده',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text(fa(bankItems.length.toString())+' مورد',style:const TextStyle(color:muted,fontSize:11))]),
     const SizedBox(height:8),...bankItems.map(tile),
     const SizedBox(height:13),const Text('دفتر حسابرسی پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:14)),
     if(payments.isEmpty)empty('هنوز پرداختی برای این پرونده ثبت نشده است.'),
     ...payments.take(30).map((h)=>ListTile(dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:5),leading:const Icon(Icons.receipt_long,color:gold,size:19),title:Text(h['title']?.toString()??'پرداخت قسط',style:const TextStyle(fontSize:12)),subtitle:Text(jdate(DateTime.parse(h['date'])),style:const TextStyle(color:muted,fontSize:10)),trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:11))))
    ]))
   ]))
  ]);
 }
 Widget tile(Map<String,dynamic> x){
 final total=(x['amount'] as num).round(),p=(x['paid'] as num).round(),left=total-p,d=DateTime.parse(x['due']);
 final now=DateTime.now(),today=DateTime(now.year,now.month,now.day),due=DateTime(d.year,d.month,d.day);
 final days=due.difference(today).inDays,done=left<=0,late=!done&&days<0;
 final urgency=Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
 final bank=x['bank']?.toString()??'بدون بانک';
 final dueText=days==0?'امروز، موعد پرداخت':days>0?(fa(days.toString())+' روز تا سررسید'):(fa((-days).toString())+' روز تأخیر');
 final isInstallment=x['type']=='قسط';
 return Card(
  color:isInstallment?gold.withOpacity(.055):panel,
  elevation:0,
  margin:const EdgeInsets.only(bottom:10),
  shape:RoundedRectangleBorder(
   borderRadius:BorderRadius.circular(15),
   side:BorderSide(color:isInstallment?gold.withOpacity(.19):Colors.white.withOpacity(.055)),
  ),
  child:InkWell(
   borderRadius:BorderRadius.circular(15),
   onTap:()=>showCaseDetails(x),
   child:Container(
    decoration:BoxDecoration(
     borderRadius:BorderRadius.circular(15),
     gradient:isInstallment?LinearGradient(
      begin:Alignment.topRight,end:Alignment.bottomLeft,
      colors:[gold.withOpacity(.075),gold.withOpacity(.025),Colors.white.withOpacity(.012)],
     ):null,
    ),
    child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
     Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(x['title'],style:const TextStyle(fontWeight:FontWeight.bold)),
      Row(children:[Icon(Icons.account_balance,size:14,color:bankColor(bank)),const SizedBox(width:4),Text(bank+' • '+(x['category']??'شخصی'),style:const TextStyle(color:muted,fontSize:11))]),
      Text('سررسید '+jdate(d),style:const TextStyle(color:muted,fontSize:11))
     ])),Text(done?'تسویه':late?'معوق':'باز',style:TextStyle(color:done?Colors.green:late?Colors.redAccent:gold))]),
     const SizedBox(height:10),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('کل: '+cash(total),style:const TextStyle(color:muted,fontSize:11)),Text('مانده: '+cash(left),style:const TextStyle(color:gold,fontSize:12))]),
     const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:p/total,minHeight:5,color:gold,backgroundColor:Colors.white10)),
     if(!done)...[const SizedBox(height:9),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:days<=0?1:1-(days/30).clamp(0.0,1.0),minHeight:6,color:days<=0?Colors.redAccent:urgency,backgroundColor:Colors.white10)),Align(alignment:Alignment.centerRight,child:Text(dueText,style:TextStyle(color:days<=1?Colors.redAccent:urgency,fontSize:11,fontWeight:FontWeight.w600)))],
     Row(mainAxisAlignment:MainAxisAlignment.end,children:[
      IconButton(tooltip:'ویرایش همین قسط',visualDensity:VisualDensity.compact,onPressed:()=>editItem(x),icon:const Icon(Icons.edit_rounded,size:19,color:gold)),
      IconButton(tooltip:'ویرایش پرونده مادر',visualDensity:VisualDensity.compact,onPressed:()=>editCase(x),icon:const Icon(Icons.edit_note_rounded,size:21,color:gold)),
      PopupMenuButton<String>(tooltip:'سایر عملیات',onSelected:(v){if(v=='delete_item')deleteItem(x);if(v=='details')showCaseDetails(x);if(v=='case_menu')_showBankTabMenu(x['caseId'].toString(),x['type'].toString());},itemBuilder:(c)=>const [PopupMenuItem(value:'details',child:Text('جزئیات کامل پرونده')),PopupMenuItem(value:'delete_item',child:Text('حذف فقط همین قسط')),PopupMenuItem(value:'case_menu',child:Text('مدیریت پرونده مادر'))],icon:const Icon(Icons.more_vert,color:muted,size:20)),
      if(!done)IconButton(tooltip:'ثبت پرداخت',visualDensity:VisualDensity.compact,onPressed:()=>payFor(x),icon:const Icon(Icons.payments_outlined,size:19,color:Colors.white70)),
     ])
    ])),
   ),
  ),
 );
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
   builder: (dc) => AlertDialog(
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
        subtitle: Text(jdate(DateTime.parse(h['date'].toString()))),
        trailing: Text(cash((h['amount'] as num).round()),style: const TextStyle(color: gold,fontSize: 11)),
       )),
      ]),
     ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('بستن'))],
   ),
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
  int sumType(String t)=>items.where((x)=>x['type']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  int sumCat(String t)=>items.where((x)=>x['category']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
  List<Map<String,dynamic>> casesFor(String type)=>type=='قسط'?installmentCases:debtCases;
  Map<String,int> byCase(String type){
   final result=<String,int>{};
   for(final item in casesFor(type)){
    final id=item['caseId'].toString();
    final value=_caseItems(id).fold<int>(0,(sum,x)=>sum+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60).toInt());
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
   reportCard('مانده بدهی‌های عادی • وضعیت فعلی',sumType('بدهی')),
   reportCard('پرداخت در بازه $periodLabel',periodPaid),
   Padding(padding:const EdgeInsets.only(top:8),child:Text('${fa(payments.length.toString())} تراکنش در این بازه',style:const TextStyle(color:muted,fontSize:11))),
   const SizedBox(height:18),
   const Text('روند پرداخت شش ماه اخیر',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15)),
   const SizedBox(height:8),
   Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15)),child:Column(children:monthly.map((m){
    final ratio=m.total/maxMonth;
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
    ...debtCases.map((item)=>ListTile(contentPadding:EdgeInsets.zero,leading:caseBankLogo(item['bank']?.toString()??'بدون بانک',_caseTitle(item),size:34),title:Text(_caseTitle(item),style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text(item['bank']?.toString()??'بدون بانک',style:const TextStyle(color:muted,fontSize:11)),trailing:const Icon(Icons.chevron_left,color:gold),onTap:()=>showCaseDetails(item))),
    const Text('تفکیک مانده هر پرونده اقساط • بدون ادغام بانک‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('قسط'),labels:caseLabels('قسط'),colors:caseColors('قسط'),onSelect:(caseId)=>_openCaseFromChart(caseId,'قسط')),
   const SizedBox(height:16),
   const Text('تفکیک مانده هر پرونده بدهی • بدون ادغام نام‌ها',style:TextStyle(fontWeight:FontWeight.bold)),
   DonutBreakdown(values:byCase('بدهی'),labels:caseLabels('بدهی'),colors:caseColors('بدهی'),onSelect:(caseId)=>_openCaseFromChart(caseId,'بدهی')),
   const SizedBox(height:12),
   Row(children:[const Expanded(child:Text('تاریخچه پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold,fontSize:15))),Text('${fa(payments.length.toString())} مورد',style:const TextStyle(color:muted,fontSize:10))]),
   if(payments.isEmpty)empty('در این بازه پرداختی ثبت نشده است.'),
   ...payments.take(100).map((h)=>ListTile(
    dense:true,
    leading:const Icon(Icons.check_circle_outline,color:gold),
    title:Text(h['title']?.toString()??'پرداخت'),
    subtitle:Text(jdate(DateTime.parse(h['date'].toString()))),
    trailing:Text(cash((h['amount'] as num).round()),style:const TextStyle(color:gold,fontSize:12)),
   )),
  ]);
 }
 Widget reportCard(String t,num n)=>Container(margin:const EdgeInsets.only(top:9),padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Row(children:[Expanded(child:Text(t,style:const TextStyle(color:muted))),Text(cash(n),style:const TextStyle(color:gold,fontWeight:FontWeight.bold))]));
 Widget empty(String t)=>Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Center(child:Text(t,textAlign:TextAlign.center,style:const TextStyle(color:muted))));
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
   final i=entry.key,item=entry.value,value=(item['amount'] as num).toDouble(),ratio=(value/maxValue).clamp(.06,1.0);
   return Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
    Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[gold,Color.lerp(gold,const Color(0xFF76551F),.65)!]),borderRadius:const BorderRadius.vertical(top:Radius.circular(5)),boxShadow:[BoxShadow(color:gold.withOpacity(.16),blurRadius:5)]))))),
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
  return Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF302719),Color(0xFF191919)]),borderRadius:BorderRadius.circular(17),border:Border.all(color:gold.withOpacity(.28)),boxShadow:[BoxShadow(color:gold.withOpacity(.07),blurRadius:12,offset:const Offset(0,4))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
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
     const SizedBox(height:4),ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:ratio,minHeight:8,color:due!=null&&DateTime(due.year,due.month,due.day).isBefore(today)?Colors.redAccent:gold,backgroundColor:Colors.white10))
    ]));
   })
  ]));
 }
 Widget _metric(String label,String value,Color color)=>Container(padding:const EdgeInsets.symmetric(vertical:9,horizontal:4),decoration:BoxDecoration(color:Colors.black.withOpacity(.18),borderRadius:BorderRadius.circular(9)),child:Column(children:[Text(fa(value),style:TextStyle(color:color,fontWeight:FontWeight.bold,fontSize:15)),Text(label,style:const TextStyle(color:muted,fontSize:9))]));
}

class BankInstallmentsOverview extends StatelessWidget {
 final List<Map<String,dynamic>> cases;
 final List<Map<String,dynamic>> items;
 final Color Function(String) bankColor;
 final bool hasRisk;
 final Widget Function() riskBannerBuilder;
 final ValueChanged<String> onSelected;
 const BankInstallmentsOverview({super.key,required this.cases,required this.items,required this.bankColor,required this.hasRisk,required this.riskBannerBuilder,required this.onSelected});

 List<Map<String,dynamic>> _caseItems(String caseId)=>items.where((item)=>item['caseId']?.toString()==caseId).toList();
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
  final maxAmount=cases.fold<int>(1,(max,item){final value=_remaining(item['caseId'].toString());return value>max?value:max;});
  return Scaffold(
   backgroundColor:bg,
   appBar:AppBar(backgroundColor:panel,title:const Text('همه پرونده‌های اقساط'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(context))),
   body:SafeArea(child:Stack(children:[Positioned.fill(child:Padding(padding:EdgeInsets.only(top:hasRisk?48:0),child:SingleChildScrollView(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('نمودار میله‌ای مانده پرونده‌ها • لمس هر میله برای خلاصه پرونده',style:TextStyle(fontSize:15,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),
    SizedBox(height:142,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),amount=_remaining(id),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final barColor=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??bankColor(bank);
     final ratio=(amount/maxAmount).clamp(.035,1.0);
     return Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(10),child:SizedBox(width:76,height:138,child:Column(children:[
      SizedBox(height:15,child:Text(cash(amount),maxLines:1,overflow:TextOverflow.fade,softWrap:false,style:const TextStyle(color:gold,fontSize:8))),
      Expanded(child:Align(alignment:Alignment.bottomCenter,child:FractionallySizedBox(heightFactor:ratio,widthFactor:.58,child:Container(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[barColor,barColor.withOpacity(.35)]),borderRadius:const BorderRadius.vertical(top:Radius.circular(6)),boxShadow:[BoxShadow(color:barColor.withOpacity(.18),blurRadius:6,offset:const Offset(0,2))]))))),
      const SizedBox(height:5),
      Text(title,maxLines:2,textAlign:TextAlign.center,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w600)),
      Text(bank.replaceFirst('بانک ','').replaceFirst('ایران',''),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:muted,fontSize:8))
     ]))));
    }).toList()))),
    const SizedBox(height:16),
    const Text('انتخاب پرونده',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    const SizedBox(height:12),
    GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.55,
     children:cases.map((item){
      final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),color=bankColor(bank),group=_caseItems(id);
      final openCount=group.where((x)=>(x['amount'] as num)>(x['paid'] as num)).length;
      return InkWell(onTap:()=>onSelected(id),borderRadius:BorderRadius.circular(15),child:Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(15),border:Border.all(color:color.withOpacity(.4))),child:Row(children:[
       caseBankLogo(bank,title,size:44),const SizedBox(width:9),Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.bold)),
        Text(bank,style:const TextStyle(fontSize:10,color:muted)),
        Text('${fa(openCount.toString())} قسط باز',style:TextStyle(fontSize:10,color:color)),
       ])),
      ])));
     }).toList()),
    const SizedBox(height:22),
    const Text('نمودار مانده و اولویت سررسید هر پرونده',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    const SizedBox(height:5),
    const Text('هر میله نماینده یک پرونده مستقل است؛ پرونده‌های یک بانک با هم جمع نمی‌شوند.',style:TextStyle(color:muted,fontSize:10)),
    const SizedBox(height:12),
    ...cases.map((item){
     final id=item['caseId'].toString(),bank=(item['bank']??'بدون بانک').toString(),title=_title(item),due=_nextDue(id),now=DateTime.now();
     final days=due==null?999:DateTime(due.year,due.month,due.day).difference(DateTime(now.year,now.month,now.day)).inDays;
     final urgency=due==null?Colors.grey:Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
     final amount=_remaining(id),ratio=amount/maxAmount;
     final label=due==null?'تسویه':days<0?'${fa((-days).toString())} روز تأخیر':days==0?'امروز':'${fa(days.toString())} روز مانده';
     return Padding(padding:const EdgeInsets.only(bottom:13),child:InkWell(onTap:()=>onSelected(id),child:Column(children:[
      Row(children:[
       SizedBox(width:116,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,fontWeight:FontWeight.bold)),Text(bank,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,color:muted))])),
       Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:ratio,minHeight:12,color:urgency,backgroundColor:Colors.white10))),
       const SizedBox(width:8),
       SizedBox(width:76,child:Text(label,textAlign:TextAlign.end,style:TextStyle(fontSize:9,color:urgency))),
      ]),
      Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.only(top:3,right:116),child:Text(cash(amount),style:const TextStyle(fontSize:9,color:muted)))),
     ])));
    }),
   ])))),riskBannerBuilder()])),
  );
 }
}
