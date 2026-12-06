import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamsi_date/shamsi_date.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.initialize();
  runApp(const SadiApp());
}
const gold=Color(0xFFD6AD55), bg=Color(0xFF101010), panel=Color(0xFF1B1B1B), muted=Color(0xFF9B9B9B);
const banks=['بدون بانک','بانک ملی','بانک ملت','بانک تجارت','بانک سپه','بانک صادرات','بانک رفاه','بانک مسکن','بانک کشاورزی','بانک پاسارگاد','بانک پارسیان','بانک سامان','بانک اقتصاد نوین','بانک شهر','بانک دی','بانک آینده','بانک گردشگری','بانک سینا','بانک سرمایه','بانک کارآفرین','بانک خاورمیانه','بانک قرض‌الحسنه مهر ایران','بانک قرض‌الحسنه رسالت','پست بانک ایران','بانک توسعه تعاون','بانک صنعت و معدن','بانک توسعه صادرات'];
const bankColors=[Color(0xFF4FC3F7),Color(0xFFFFB74D),Color(0xFF81C784),Color(0xFFE57373),Color(0xFFBA68C8),Color(0xFFFFD54F),Color(0xFF4DB6AC),Color(0xFF7986CB),Color(0xFFA1887F),Color(0xFFF06292),Color(0xFF90A4AE),Color(0xFFDCE775)];
Color bankColor(String b){final i=banks.indexOf(b);return bankColors[(i<0?0:i)%bankColors.length];}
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
class _FinanceHomeState extends State<FinanceHome>{
 int tab=0;bool loading=true;bool remindersEnabled=true;int reminderHour=9,reminderMinute=0;List<Map<String,dynamic>> items=[],history=[];
 @override void initState(){super.initState();load();}
 Future<void> load()async{final p=await SharedPreferences.getInstance();remindersEnabled=p.getBool('sf_reminders_enabled')??true;reminderHour=p.getInt('sf_reminder_hour')??9;reminderMinute=p.getInt('sf_reminder_minute')??0;final a=p.getString('sf_items');final h=p.getString('sf_history');if(a!=null)items=List<Map<String,dynamic>>.from((jsonDecode(a) as List).map((e)=>Map<String,dynamic>.from(e)));if(h!=null)history=List<Map<String,dynamic>>.from((jsonDecode(h) as List).map((e)=>Map<String,dynamic>.from(e)));if(mounted)setState(()=>loading=false);await NotificationService.scheduleAll(items,hour:reminderHour,minute:reminderMinute,enabled:remindersEnabled);}
 Future<void> save()async{final p=await SharedPreferences.getInstance();await p.setString('sf_items',jsonEncode(items));await p.setString('sf_history',jsonEncode(history));await NotificationService.scheduleAll(items,hour:reminderHour,minute:reminderMinute,enabled:remindersEnabled);}
 int get remaining=>items.fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));
 int get paid=>history.fold(0,(s,x)=>s+(x['amount'] as num).round());
 List<Map<String,dynamic>> get open=>items.where((x)=>(x['amount'] as num)>(x['paid'] as num)).toList();
 Future<DateTime?> pick(DateTime d)=>showDatePicker(context:context,initialDate:d,firstDate:DateTime(2000),lastDate:DateTime(2100),builder:(c,w)=>Theme(data:Theme.of(c).copyWith(colorScheme:const ColorScheme.dark(primary:gold,surface:panel)),child:w!));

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
    'backupVersion': 1,
    'exportedAt': DateTime.now().toIso8601String(),
    'items': items,
    'history': history,
    'settings': {'remindersEnabled': remindersEnabled, 'reminderHour': reminderHour, 'reminderMinute': reminderMinute},
   };
   final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
   final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
   final saved = await FilePicker.saveFile(
    dialogTitle: 'ذخیره نسخه پشتیبان',
    fileName: 'sadi_finance_backup_$stamp.json',
    bytes: bytes,
    type: FileType.custom,
    allowedExtensions: ['json'],
   );
   if (!mounted || saved == null) return;
   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نسخه پشتیبان با موفقیت ذخیره شد.')));
  } catch (e) {
   if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ساخت نسخه پشتیبان ناموفق بود: $e')));
  }
 }

 Future<void> restoreData() async {
  try {
   final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['json']);
   if (file == null) return;
   final bytes = await file.readAsBytes();
   if (bytes.length > 20 * 1024 * 1024) throw const FormatException('حجم فایل پشتیبان بیش از حد مجاز است.');
   final decoded = jsonDecode(utf8.decode(bytes));
   if (decoded is! Map<String, dynamic> || decoded['app'] != 'sadi_finance' ||
       decoded['backupVersion'] != 1 || decoded['items'] is! List || decoded['history'] is! List) {
    throw const FormatException('ساختار فایل پشتیبان معتبر نیست.');
   }
   final restoredItems = <Map<String, dynamic>>[];
   for (final raw in decoded['items'] as List) {
    if (raw is! Map) throw const FormatException('یکی از ثبت‌ها ساختار نامعتبر دارد.');
    final item = Map<String, dynamic>.from(raw);
    if (item['id'] is! String || item['title'] is! String || item['amount'] is! num ||
        item['paid'] is! num || item['due'] is! String || DateTime.tryParse(item['due']) == null ||
        !['قسط', 'بدهی'].contains(item['type'])) {
     throw const FormatException('اطلاعات یکی از ثبت‌ها ناقص یا نامعتبر است.');
    }
    restoredItems.add(item);
   }
   final restoredHistory = <Map<String, dynamic>>[];
   for (final raw in decoded['history'] as List) {
    if (raw is! Map) throw const FormatException('یکی از سوابق پرداخت ساختار نامعتبر دارد.');
    final entry = Map<String, dynamic>.from(raw);
    if (entry['id'] is! String || entry['title'] is! String || entry['amount'] is! num ||
        entry['date'] is! String || DateTime.tryParse(entry['date']) == null) {
     throw const FormatException('اطلاعات یکی از سوابق پرداخت ناقص یا نامعتبر است.');
    }
    restoredHistory.add(entry);
   }
   final settings = decoded['settings'] is Map
       ? Map<String, dynamic>.from(decoded['settings'] as Map) : <String, dynamic>{};
   final enabled = settings['remindersEnabled'] is bool ? settings['remindersEnabled'] as bool : remindersEnabled;
   final hour = settings['reminderHour'] is int && settings['reminderHour'] >= 0 && settings['reminderHour'] <= 23
       ? settings['reminderHour'] as int : reminderHour;
   final minute = settings['reminderMinute'] is int && settings['reminderMinute'] >= 0 && settings['reminderMinute'] <= 59
       ? settings['reminderMinute'] as int : reminderMinute;
   if (!mounted) return;
   final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
     backgroundColor: panel,
     title: const Text('تأیید بازیابی پشتیبان'),
     content: Text('این عملیات اطلاعات فعلی را با اطلاعات فایل جایگزین می‌کند.\n'
      'ثبت‌ها: ${fa(restoredItems.length.toString())}\n'
      'سوابق پرداخت: ${fa(restoredHistory.length.toString())}\n\n'
      'قبل از ادامه مطمئن شو نسخه پشتیبان درستی انتخاب کرده‌ای.'),
     actions: [
      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
      FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('جایگزینی و بازیابی')),
     ],
    ),
   );
   if (confirmed != true || !mounted) return;
   final prefs = await SharedPreferences.getInstance();
   await prefs.setString('sf_items', jsonEncode(restoredItems));
   await prefs.setString('sf_history', jsonEncode(restoredHistory));
   await prefs.setBool('sf_reminders_enabled', enabled);
   await prefs.setInt('sf_reminder_hour', hour);
   await prefs.setInt('sf_reminder_minute', minute);
   items = restoredItems;
   history = restoredHistory;
   remindersEnabled = enabled;
   reminderHour = hour;
   reminderMinute = minute;
   await NotificationService.scheduleAll(items, hour: reminderHour, minute: reminderMinute, enabled: remindersEnabled);
   if (mounted) {
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اطلاعات با موفقیت بازیابی شد.')));
   }
  } catch (e) {
   if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('بازیابی انجام نشد؛ اطلاعات فعلی حفظ شد.\n$e')));
  }
 }

 Future<void> backupRestoreMenu() async {
  await showDialog<void>(
   context: context,
   builder: (dialogContext) => AlertDialog(
    backgroundColor: panel,
    title: const Text('پشتیبان‌گیری و بازیابی'),
    content: const Text('نسخه پشتیبان فقط در محل انتخابی تو ذخیره می‌شود. بازیابی، اطلاعات فعلی را جایگزین می‌کند.'),
    actions: [
     TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('بستن')),
     OutlinedButton.icon(onPressed: () { Navigator.pop(dialogContext); restoreData(); },
      icon: const Icon(Icons.restore), label: const Text('بازیابی از فایل')),
     FilledButton.icon(onPressed: () { Navigator.pop(dialogContext); backupData(); },
      icon: const Icon(Icons.save_alt), label: const Text('تهیه نسخه پشتیبان')),
    ],
   ),
  );
 }

 Future<void> add(String type)async{
 final name=TextEditingController(),amount=TextEditingController(),count=TextEditingController(text:'12');String category='شخصی',bank='بدون بانک';DateTime due=DateTime.now().add(const Duration(days:7));
 await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:panel,title:Text(type=='قسط'?'ثبت اقساط':'ثبت بدهی'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
 TextField(controller:name,decoration:const InputDecoration(labelText:'عنوان / نام طلبکار')),const SizedBox(height:10),
 TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:InputDecoration(labelText:type=='قسط'?'مبلغ هر قسط (تومان)':'مبلغ بدهی (تومان)')),
 if(type=='قسط')... [const SizedBox(height:10),TextField(controller:count,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'تعداد اقساط'))],
 const SizedBox(height:10),DropdownButtonFormField<String>(value:bank,decoration:const InputDecoration(labelText:'بانک'),isExpanded:true,items:banks.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>refresh(()=>bank=v??'بدون بانک')),
 const SizedBox(height:10),DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'نوع حساب'),items:const [DropdownMenuItem(value:'شخصی',child:Text('شخصی')),DropdownMenuItem(value:'کاری',child:Text('کاری'))],onChanged:(v)=>refresh(()=>category=v??'شخصی')),
 ListTile(contentPadding:EdgeInsets.zero,title:const Text('اولین سررسید'),subtitle:Text(jdate(due)),leading:const Icon(Icons.calendar_month,color:gold),onTap:()async{final d=await pick(due);if(d!=null)refresh(()=>due=d);})
 ])),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{
 final a=parseFaInt(amount.text),n=type=='قسط'?(parseFaInt(count.text)??0):1;
 if(name.text.trim().isEmpty||a==null||a<=0||n<1||n>600){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('اطلاعات واردشده معتبر نیست.')));return;}
 for(var i=0;i<n;i++){items.add({'id':'${DateTime.now().microsecondsSinceEpoch}_$i','title':type=='قسط'?'${name.text.trim()} - قسط ${i+1} از $n':name.text.trim(),'type':type,'amount':a,'paid':0,'due':DateTime(due.year,due.month+i,due.day).toIso8601String(),'category':category,'bank':bank});}
 await NotificationService.requestPermission();await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);
 },child:const Text('ذخیره'))])));
 }
 Future<void> editItem(Map<String,dynamic> x)async{
 final name=TextEditingController(text:x['title']?.toString()??'');
 final amount=TextEditingController(text:(x['amount'] as num).round().toString());
 String bank=x['bank']?.toString()??'بدون بانک',category=x['category']?.toString()??'شخصی';
 DateTime due=DateTime.parse(x['due']);
 await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:panel,title:const Text('ویرایش مورد'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
 TextField(controller:name,decoration:const InputDecoration(labelText:'عنوان')),
 const SizedBox(height:10),TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ کل (تومان)')),
 const SizedBox(height:10),DropdownButtonFormField<String>(value:bank,decoration:const InputDecoration(labelText:'بانک'),isExpanded:true,items:banks.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>refresh(()=>bank=v??'بدون بانک')),
 const SizedBox(height:10),DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'نوع حساب'),items:const [DropdownMenuItem(value:'شخصی',child:Text('شخصی')),DropdownMenuItem(value:'کاری',child:Text('کاری'))],onChanged:(v)=>refresh(()=>category=v??'شخصی')),
 ListTile(title:const Text('سررسید'),subtitle:Text(jdate(due)),onTap:()async{final d=await pick(due);if(d!=null)refresh(()=>due=d);})
 ])),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{final a=parseFaInt(amount.text);if(name.text.trim().isEmpty||a==null||a<=0||a<(x['paid'] as num).round()){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('مبلغ باید معتبر و حداقل برابر پرداخت‌های قبلی باشد.')));return;}x['title']=name.text.trim();x['amount']=a;x['bank']=bank;x['category']=category;x['due']=due.toIso8601String();await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);},child:const Text('ذخیره تغییرات'))])));
 }
 Future<void> payFor(Map<String,dynamic> x)async{final ctrl=TextEditingController();final left=(x['amount'] as num).round()-(x['paid'] as num).round();await showDialog(context:context,builder:(dc)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:Column(mainAxisSize:MainAxisSize.min,children:[Text(x['title'] as String),Text('مانده: ${cash(left)}',style:const TextStyle(color:gold)),TextField(controller:ctrl,keyboardType:TextInputType.number,inputFormatters:[ThousandsSeparatorInputFormatter()],decoration:const InputDecoration(labelText:'مبلغ پرداختی')),TextButton(onPressed:()=>ctrl.text=left.toString(),child:const Text('پرداخت کامل'))]),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:()async{final a=parseFaInt(ctrl.text);if(a==null||a<=0||a>left)return;x['paid']=(x['paid'] as num).round()+a;history.insert(0,{'title':x['title'],'amount':a,'date':DateTime.now().toIso8601String(),'id':x['id']});await save();if(mounted)setState((){});if(dc.mounted)Navigator.pop(dc);},child:const Text('ثبت پرداخت'))]));}
 Future<void> pay()async{if(open.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ابتدا یک بدهی یا قسط ثبت کنید.')));return;}String id=open.first['id'] as String;await showDialog(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:panel,title:const Text('ثبت پرداخت'),content:DropdownButtonFormField<String>(isExpanded:true,value:id,items:open.map((x)=>DropdownMenuItem(value:x['id'] as String,child:Text(x['title'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>refresh(()=>id=v??id)),actions:[TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('انصراف')),FilledButton(onPressed:(){final x=items.firstWhere((e)=>e['id']==id);Navigator.pop(dc);payFor(x);},child:const Text('ادامه'))])));}
 @override Widget build(BuildContext c){if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator(color:gold)));final pages=[dashboard(),listing('قسط'),listing('بدهی'),report()];return Scaffold(body:SafeArea(child:pages[tab]),floatingActionButton:tab==1||tab==2?FloatingActionButton(backgroundColor:gold,foregroundColor:bg,onPressed:()=>add(tab==1?'قسط':'بدهی'),child:const Icon(Icons.add)):null,bottomNavigationBar:NavigationBar(backgroundColor:panel,indicatorColor:gold.withOpacity(.16),selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.grid_view),label:'خانه'),NavigationDestination(icon:Icon(Icons.event_note),label:'اقساط'),NavigationDestination(icon:Icon(Icons.wallet),label:'بدهی‌ها'),NavigationDestination(icon:Icon(Icons.bar_chart),label:'گزارش')]));}
 Widget dashboard()=>ListView(padding:const EdgeInsets.all(18),children:[
 Row(children:[const Icon(Icons.account_balance_wallet,color:gold,size:32),const SizedBox(width:10),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('SADI FINANCE',style:TextStyle(color:gold,fontWeight:FontWeight.bold,letterSpacing:2)),Text('مدیریت هوشمند مالی',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))])),IconButton(tooltip:'پشتیبان‌گیری و بازیابی',onPressed:backupRestoreMenu,icon:const Icon(Icons.backup_outlined,color:gold)),IconButton(tooltip:'تنظیمات یادآوری',onPressed:notificationSettings,icon:const Icon(Icons.notifications_active_outlined,color:gold))]),
 const SizedBox(height:22),Text('امروز  ${jdate(DateTime.now())}',style:const TextStyle(color:muted)),
 const SizedBox(height:12),Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),gradient:const LinearGradient(colors:[Color(0xFF3B301C),Color(0xFF191919)]),border:Border.all(color:gold.withOpacity(.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('مجموع مانده بدهی'),const SizedBox(height:10),Text(cash(remaining),style:const TextStyle(color:gold,fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:15),Row(children:[Expanded(child:Text('پرداخت‌شده\n${cash(paid)}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('اقساط باز\n${items.where((x)=>x['type']=='قسط'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12))),Expanded(child:Text('بدهی باز\n${items.where((x)=>x['type']=='بدهی'&&(x['amount'] as num)>(x['paid'] as num)).length}',style:const TextStyle(color:Colors.white70,fontSize:12)))]) ])),
 const SizedBox(height:22),const Text('دسترسی سریع',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:10),Row(children:[quick(Icons.add_card,'ثبت قسط',()=>add('قسط')),const SizedBox(width:8),quick(Icons.add,'ثبت بدهی',()=>add('بدهی')),const SizedBox(width:8),quick(Icons.payments,'ثبت پرداخت',pay)]),
 const SizedBox(height:22),const Text('سررسیدهای پیش‌رو',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:8),...open.take(4).map(tile),if(open.isEmpty)empty('هنوز موردی ثبت نشده است'),const SizedBox(height:12),const Text('اطلاعات به‌صورت محلی روی گوشی ذخیره می‌شود.',style:TextStyle(color:muted,fontSize:12))
 ]);
 Widget quick(IconData i,String t,VoidCallback f)=>Expanded(child:InkWell(onTap:f,borderRadius:BorderRadius.circular(14),child:Container(padding:const EdgeInsets.symmetric(vertical:17,horizontal:3),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Column(children:[Icon(i,color:gold),const SizedBox(height:8),Text(t,style:const TextStyle(fontSize:11))]))));
 Widget listing(String type){final list=items.where((x)=>x['type']==type).toList()..sort((a,b)=>DateTime.parse(a['due']).compareTo(DateTime.parse(b['due'])));return ListView(padding:const EdgeInsets.all(18),children:[Text(type=='قسط'?'مدیریت اقساط':'مدیریت بدهی‌ها',style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),Text('${fa(list.length.toString())} مورد ثبت‌شده',style:const TextStyle(color:muted)),const SizedBox(height:14),if(list.isEmpty)empty('هنوز موردی ثبت نشده؛ دکمه + را بزن.'),...list.map(tile),const SizedBox(height:20),const Text('تاریخچه پرداخت',style:TextStyle(fontWeight:FontWeight.bold)),...history.where((h)=>list.any((x)=>x['id']==h['id'])).take(8).map((h)=>ListTile(title:Text(h['title']),subtitle:Text(jdate(DateTime.parse(h['date']))),trailing:Text(cash(h['amount']),style:const TextStyle(color:gold))))]);}
 Widget tile(Map<String,dynamic> x){
 final total=(x['amount'] as num).round(),p=(x['paid'] as num).round(),left=total-p,d=DateTime.parse(x['due']);
 final now=DateTime.now(),today=DateTime(now.year,now.month,now.day),due=DateTime(d.year,d.month,d.day);
 final days=due.difference(today).inDays,done=left<=0,late=!done&&days<0;
 final urgency=Color.lerp(Colors.redAccent,Colors.green,(days/30).clamp(0.0,1.0))??gold;
 final bank=x['bank']?.toString()??'بدون بانک';
 final dueText=days==0?'امروز، موعد پرداخت':days>0?(fa(days.toString())+' روز تا سررسید'):(fa((-days).toString())+' روز تأخیر');
 return Card(color:panel,margin:const EdgeInsets.only(bottom:10),child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
 Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
 Text(x['title'],style:const TextStyle(fontWeight:FontWeight.bold)),
 Row(children:[Icon(Icons.account_balance,size:14,color:bankColor(bank)),const SizedBox(width:4),Text(bank+' • '+(x['category']??'شخصی'),style:const TextStyle(color:muted,fontSize:11))]),
 Text('سررسید '+jdate(d),style:const TextStyle(color:muted,fontSize:11))
 ])),Text(done?'تسویه':late?'معوق':'باز',style:TextStyle(color:done?Colors.green:late?Colors.redAccent:gold))]),
 const SizedBox(height:10),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('کل: '+cash(total),style:const TextStyle(color:muted,fontSize:11)),Text('مانده: '+cash(left),style:const TextStyle(color:gold,fontSize:12))]),
 const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:total==0?0:p/total,minHeight:5,color:gold,backgroundColor:Colors.white10)),
 if(!done)...[const SizedBox(height:9),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:days<=0?1:1-(days/30).clamp(0.0,1.0),minHeight:6,color:days<=0?Colors.redAccent:urgency,backgroundColor:Colors.white10)),Align(alignment:Alignment.centerRight,child:Text(dueText,style:TextStyle(color:days<=1?Colors.redAccent:urgency,fontSize:11,fontWeight:FontWeight.w600)))],
 Row(mainAxisAlignment:MainAxisAlignment.end,children:[TextButton.icon(onPressed:()=>editItem(x),icon:const Icon(Icons.edit,size:16),label:const Text('ویرایش')),if(!done)TextButton.icon(onPressed:()=>payFor(x),icon:const Icon(Icons.payments,size:17),label:const Text('ثبت پرداخت'))])
 ])));
 }
 Widget report(){int sumType(String t)=>items.where((x)=>x['type']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));int sumCat(String t)=>items.where((x)=>x['category']==t).fold(0,(s,x)=>s+((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60));Map<String,int> byBank(String t){final m=<String,int>{};for(final x in items.where((x)=>x['type']==t)){final v=((x['amount'] as num).round()-(x['paid'] as num).round()).clamp(0,1<<60);if(v>0){final k=x['bank']?.toString()??'بدون بانک';m[k]=(m[k]??0)+v;}}return m;}return ListView(padding:const EdgeInsets.all(18),children:[const Text('گزارش مالی',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),Text('بر اساس اطلاعات ثبت‌شده تا ${jdate(DateTime.now())}',style:const TextStyle(color:muted,fontSize:12)),const SizedBox(height:16),reportCard('مانده کل بدهی‌ها',remaining),reportCard('مانده اقساط',sumType('قسط')),reportCard('مانده بدهی‌های عادی',sumType('بدهی')),reportCard('مجموع پرداخت‌ها',paid),const SizedBox(height:10),const Text('تفکیک حساب‌ها',style:TextStyle(fontWeight:FontWeight.bold)),reportCard('شخصی',sumCat('شخصی')),reportCard('کاری',sumCat('کاری')),const SizedBox(height:16),const Text('تفکیک اقساط بر اساس بانک',style:TextStyle(fontWeight:FontWeight.bold)),DonutBreakdown(values:byBank('قسط')),const SizedBox(height:16),const Text('تفکیک بدهی‌ها بر اساس بانک',style:TextStyle(fontWeight:FontWeight.bold)),DonutBreakdown(values:byBank('بدهی')),const SizedBox(height:10),const Text('تاریخچه پرداخت‌ها',style:TextStyle(fontWeight:FontWeight.bold)),if(history.isEmpty)empty('هنوز پرداختی ثبت نشده است'),...history.take(50).map((h)=>ListTile(leading:const Icon(Icons.check_circle_outline,color:gold),title:Text(h['title']),subtitle:Text(jdate(DateTime.parse(h['date']))),trailing:Text(cash(h['amount']),style:const TextStyle(color:gold,fontSize:12))))]);}
 Widget reportCard(String t,num n)=>Container(margin:const EdgeInsets.only(top:9),padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Row(children:[Expanded(child:Text(t,style:const TextStyle(color:muted))),Text(cash(n),style:const TextStyle(color:gold,fontWeight:FontWeight.bold))]));
 Widget empty(String t)=>Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(14)),child:Center(child:Text(t,textAlign:TextAlign.center,style:const TextStyle(color:muted))));
}

class DonutBreakdown extends StatelessWidget{
 final Map<String,int> values;const DonutBreakdown({super.key,required this.values});
 @override Widget build(BuildContext context){final entries=values.entries.where((e)=>e.value>0).toList()..sort((a,b)=>b.value.compareTo(a.value));final total=entries.fold<int>(0,(s,e)=>s+e.value);if(total==0)return const Padding(padding:EdgeInsets.all(14),child:Text('اطلاعاتی برای نمایش نمودار وجود ندارد.',style:TextStyle(color:muted,fontSize:12)));return Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(16)),child:Column(children:[SizedBox(height:180,child:CustomPaint(painter:DonutPainter(entries.map((e)=>e.value.toDouble()).toList(),entries.map((e)=>bankColor(e.key)).toList()),child:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[const Text('مجموع مانده',style:TextStyle(color:muted,fontSize:11)),Text(cash(total),style:const TextStyle(color:gold,fontSize:12,fontWeight:FontWeight.bold))])))),const SizedBox(height:8),...entries.map((e)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[Container(width:10,height:10,decoration:BoxDecoration(color:bankColor(e.key),shape:BoxShape.circle)),const SizedBox(width:8),Expanded(child:Text(e.key,style:const TextStyle(fontSize:12))),Text(fa((e.value*100/total).toStringAsFixed(1))+'٪  ',style:const TextStyle(color:muted,fontSize:11)),Text(cash(e.value),style:const TextStyle(fontSize:11))]))) ]));}
}
class DonutPainter extends CustomPainter{
 final List<double> values;final List<Color> colors;DonutPainter(this.values,this.colors);
 @override void paint(Canvas canvas,Size size){final total=values.fold<double>(0,(a,b)=>a+b);if(total<=0)return;final rect=Rect.fromCenter(center:Offset(size.width/2,size.height/2),width:145,height:145);var start=-math.pi/2;for(var i=0;i<values.length;i++){final sweep=values[i]/total*math.pi*2;final p=Paint()..color=colors[i]..style=PaintingStyle.stroke..strokeWidth=22;canvas.drawArc(rect,start,sweep,false,p);start+=sweep;}}
 @override bool shouldRepaint(covariant DonutPainter old)=>old.values!=values||old.colors!=colors;
}
