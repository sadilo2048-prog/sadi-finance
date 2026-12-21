import 'dart:async';\nimport 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bank_sms_inbox.dart';

const _gold = Color(0xFFD6AD55), _panel = Color(0xFF1B1B1B), _muted = Color(0xFF9B9B9B);
const _banks = <String>['بانک ملی','بانک ملی ایران','بانک ملت','بانک تجارت','بانک سپه','بانک صادرات','بانک رفاه','بانک مسکن','بانک کشاورزی','بانک پاسارگاد','بانک پارسیان','بانک سامان','بانک اقتصاد نوین','بانک شهر','بانک دی','بانک آینده','بانک گردشگری','بانک سینا','بانک سرمایه','بانک کارآفرین','بانک خاورمیانه','بانک قرض‌الحسنه مهر ایران','بانک قرض‌الحسنه رسالت','پست بانک ایران','بانک توسعه تعاون','بانک صنعت و معدن','بانک توسعه صادرات','پتروکارت'];
const _logos = <String,String>{'بانک ملی':'melli','بانک ملی ایران':'melli','بانک ملت':'mellat','بانک تجارت':'tejarat','بانک سپه':'sepah','بانک صادرات':'saderat','بانک رفاه':'refah','بانک مسکن':'maskan','بانک کشاورزی':'keshavarzi','بانک پاسارگاد':'pasargad','بانک پارسیان':'parsian','بانک سامان':'saman','بانک اقتصاد نوین':'eghtesad-novin','بانک شهر':'shahr','بانک دی':'dey','بانک آینده':'ayandeh','بانک گردشگری':'gardeshgari','بانک سینا':'sina','بانک سرمایه':'sarmayeh','بانک کارآفرین':'karafarin','بانک خاورمیانه':'khavarmianeh','بانک قرض‌الحسنه مهر ایران':'mehr-iran','بانک قرض‌الحسنه رسالت':'resalat','پست بانک ایران':'post','بانک توسعه تعاون':'tosee-taavon','بانک صنعت و معدن':'sanat-madan','بانک توسعه صادرات':'tosee-saderat'};
String _fa(String s){const d='۰۱۲۳۴۵۶۷۸۹';for(var i=0;i<10;i++){s=s.replaceAll('$i',d[i]);}return s;}
String _money(int n){final s=n.abs().toString();final b=StringBuffer();for(var i=0;i<s.length;i++){b.write(s[i]);final r=s.length-i-1;if(r>0&&r%3==0)b.write('.');}return _fa(b.toString())+' ریال';}

class _Account {
  _Account(this.id,this.bank,this.name,this.mask,this.opening,{this.accountNumber='',this.cards=const [],this.observedBalance,this.observedAt});
  final String id,bank,name,mask,accountNumber; final int opening; final List<String> cards; final int? observedBalance,observedAt;
  Map<String,dynamic> toJson()=>{'id':id,'bank':bank,'name':name,'mask':mask,'opening':opening,'accountNumber':accountNumber,'cards':cards,'observedBalance':observedBalance,'observedAt':observedAt};
  factory _Account.fromJson(Map<String,dynamic> j)=>_Account(j['id'].toString(),j['bank'].toString(),j['name'].toString(),(j['mask']??'').toString(),(j['opening'] as num?)?.round()??0,accountNumber:(j['accountNumber']??'').toString(),cards:List<String>.from(j['cards'] is List?j['cards']:const []),observedBalance:(j['observedBalance'] as num?)?.round(),observedAt:(j['observedAt'] as num?)?.toInt());
}
class _Entry {
  _Entry(this.accountId,this.bank,this.title,this.amount,this.credit,this.at,{this.transfer=false,this.source='manual',this.smsId});
  final String accountId,bank,title,source; final int amount; final bool credit,transfer; final DateTime at; final String? smsId;
  Map<String,dynamic> toJson()=>{'accountId':accountId,'bank':bank,'title':title,'amount':amount,'credit':credit,'at':at.toIso8601String(),'transfer':transfer,'source':source,'smsId':smsId};
  factory _Entry.fromJson(Map<String,dynamic> j)=>_Entry(j['accountId'].toString(),j['bank'].toString(),j['title'].toString(),(j['amount'] as num).round(),j['credit']==true,DateTime.tryParse(j['at']?.toString()??'')??DateTime.now(),transfer:j['transfer']==true,source:(j['source']??'manual').toString(),smsId:j['smsId']?.toString());
}

class BanksCardsPage extends StatefulWidget{const BanksCardsPage({super.key});@override State<BanksCardsPage> createState()=>_BanksCardsPageState();}
class _BanksCardsPageState extends State<BanksCardsPage>{
  static const _ak='sf_bank_accounts_v1',_tk='sf_bank_transactions_v1';
  List<_Account> accounts=[];List<_Entry> entries=[];bool loading=true;\n  Timer? _smsRefreshTimer;
  @override void initState(){super.initState();_load();_smsRefreshTimer=Timer.periodic(const Duration(seconds:20),(_){if(mounted)_load();});}\n  @override void dispose(){_smsRefreshTimer?.cancel();super.dispose();}
  Future<void> _load()async{final p=await SharedPreferences.getInstance();await p.reload();try{accounts=(jsonDecode(p.getString(_ak)??'[]') as List).map((e)=>_Account.fromJson(Map<String,dynamic>.from(e))).toList();entries=(jsonDecode(p.getString(_tk)??'[]') as List).map((e)=>_Entry.fromJson(Map<String,dynamic>.from(e))).toList();}catch(_){accounts=[];entries=[];}if(mounted)setState(()=>loading=false);}
  Future<void> _save()async{final p=await SharedPreferences.getInstance();await p.setString(_ak,jsonEncode(accounts.map((e)=>e.toJson()).toList()));await p.setString(_tk,jsonEncode(entries.map((e)=>e.toJson()).toList()));}
  int _balance(_Account a){if(a.observedBalance!=null&&a.observedAt!=null){return a.observedBalance!+entries.where((e)=>e.accountId==a.id&&e.at.millisecondsSinceEpoch>a.observedAt!).fold<int>(0,(s,e)=>s+(e.credit?e.amount:-e.amount));}return a.opening+entries.where((e)=>e.accountId==a.id).fold<int>(0,(s,e)=>s+(e.credit?e.amount:-e.amount));}
  int get _assets=>accounts.fold<int>(0,(s,a)=>s+_balance(a));
  int get _expenses=>entries.where((e)=>!e.credit&&!e.transfer).fold<int>(0,(s,e)=>s+e.amount);
  List<String> get _usedBanks{final v=accounts.map((e)=>e.bank).toSet().toList();int total(String bank)=>accounts.where((a)=>a.bank==bank).fold<int>(0,(sum,a)=>sum+_balance(a));v.sort((a,b){final byAssets=total(b).compareTo(total(a));if(byAssets!=0)return byAssets;return _banks.indexOf(a).compareTo(_banks.indexOf(b));});return v;}
  Widget _logo(String bank){final l=_logos[bank];return SizedBox(width:40,height:40,child:l==null?const Icon(Icons.account_balance,color:_gold):SvgPicture.asset('assets/banks/'+l+'.svg',fit:BoxFit.contain,placeholderBuilder:(_)=>const Icon(Icons.account_balance,color:_gold)));}
  Widget _metric(String label,int n,Color c,IconData i)=>Expanded(child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:_panel,borderRadius:BorderRadius.circular(15),border:Border.all(color:c.withOpacity(.28))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(i,color:c),const SizedBox(height:8),Text(label,style:const TextStyle(color:_muted,fontSize:10)),const SizedBox(height:5),FittedBox(child:Text(_money(n),style:TextStyle(color:c,fontWeight:FontWeight.w900,fontSize:13)))])));
  Future<void> _addAccount()async{
    String bank=_banks.first;final name=TextEditingController(),mask=TextEditingController(),accountNumber=TextEditingController(),opening=TextEditingController(text:'0');final key=GlobalKey<FormState>();
    final ok=await showDialog<bool>(context:context,builder:(dc)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(backgroundColor:_panel,title:const Text('افزودن حساب بانکی'),content:SizedBox(width:400,child:Form(key:key,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:bank,isExpanded:true,decoration:const InputDecoration(labelText:'بانک'),items:_banks.map((b)=>DropdownMenuItem(value:b,child:Text(b))).toList(),onChanged:(v)=>refresh(()=>bank=v??bank)),
      const SizedBox(height:10),TextFormField(controller:name,decoration:const InputDecoration(labelText:'عنوان حساب'),validator:(v)=>(v??'').trim().isEmpty?'عنوان حساب را وارد کن':null),
      const SizedBox(height:10),TextFormField(controller:accountNumber,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'شماره کامل حساب بانکی (شناسه یکتا)')),
      const SizedBox(height:10),TextFormField(controller:mask,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'چهار رقم آخر کارت متصل به همین حساب')),
      const SizedBox(height:10),TextFormField(controller:opening,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'موجودی اولیه به ریال'),validator:(v)=>int.tryParse((v??'').replaceAll(RegExp(r'[^0-9]'),''))==null?'موجودی معتبر وارد کن':null),
      const SizedBox(height:8),const Text('اطلاعات حساب روی همین گوشی ذخیره می‌شود. پیامک‌های بانکی از صندوق پیامک بررسی و در صورت شناسایی قطعی ثبت می‌شوند.',style:TextStyle(color:_muted,fontSize:10,height:1.6))
    ])))),actions:[TextButton(onPressed:()=>Navigator.pop(dc,false),child:const Text('انصراف')),FilledButton(onPressed:()=>key.currentState?.validate()==true?Navigator.pop(dc,true):null,child:const Text('ذخیره حساب'))])));
    if(ok==true){final suffix=mask.text.replaceAll(RegExp(r'[^0-9]'),'');setState(()=>accounts.add(_Account(DateTime.now().microsecondsSinceEpoch.toString(),bank,name.text.trim(),suffix.length==4?suffix:'',int.parse(opening.text.replaceAll(RegExp(r'[^0-9]'),'')),accountNumber:accountNumber.text.replaceAll(RegExp(r'[^0-9]'),''),cards:suffix.length==4?[suffix]:const [])));await _save();}
    name.dispose();mask.dispose();accountNumber.dispose();opening.dispose();
  }
  Future<void> _details(String bank,bool credit)async{
    final allRows=entries.where((e)=>e.bank==bank&&e.credit==credit).toList()..sort((a,b)=>b.at.compareTo(a.at));
    var sectionFilter='همه';
    await showModalBottomSheet<void>(
      context:context,
      isScrollControlled:true,
      backgroundColor:_panel,
      builder:(c)=>StatefulBuilder(builder:(c,refresh)=>Directionality(
        textDirection:TextDirection.rtl,
        child:SafeArea(child:SizedBox(
          height:MediaQuery.of(c).size.height*.75,
          child:Column(children:[
            Padding(
              padding:const EdgeInsets.all(16),
              child:Row(children:[
                Expanded(child:Text(bank+' • '+(credit?'افزایش موجودی':'برداشت و هزینه'),style:const TextStyle(fontWeight:FontWeight.bold))),
                IconButton(onPressed:()=>Navigator.pop(c),icon:const Icon(Icons.close)),
              ]),
            ),
            if(bank=='پتروکارت') Padding(
              padding:const EdgeInsets.fromLTRB(12,0,12,10),
              child:Wrap(spacing:8,children:['همه','رستوران','ورزشی'].map((label)=>ChoiceChip(
                label:Text(label),
                selected:sectionFilter==label,
                selectedColor:_gold.withOpacity(.2),
                backgroundColor:Colors.white10,
                labelStyle:TextStyle(color:sectionFilter==label?_gold:Colors.white70,fontSize:11),
                side:BorderSide(color:sectionFilter==label?_gold:Colors.white24),
                onSelected:(_)=>refresh(()=>sectionFilter=label),
              )).toList()),
            ),
            Expanded(child:Builder(builder:(context){
              final rows=allRows.where((entry){
                if(sectionFilter=='رستوران')return entry.title.contains('رستوران');
                if(sectionFilter=='ورزشی')return entry.title.contains('ورزشی');
                return true;
              }).toList();
              if(rows.isEmpty)return const Center(child:Text('تراکنشی برای این فیلتر وجود ندارد.',style:TextStyle(color:_muted)));
              return ListView.separated(
                itemCount:rows.length,
                padding:const EdgeInsets.all(12),
                separatorBuilder:(_,__)=>const Divider(color:Colors.white12),
                itemBuilder:(c,i){
                  final e=rows[i];
                  final stamp=e.at.toString().substring(0,16);
                  return ListTile(
                    leading:Icon(e.credit?Icons.south_west:Icons.north_east,color:e.credit?Colors.greenAccent:Colors.redAccent),
                    title:Text(e.title),
                    subtitle:Text(_fa(stamp)+' • '+(e.source=='sms'?'پیامک بانک':'ثبت دستی')),
                    trailing:Text((e.credit?'+':'−')+_money(e.amount),style:TextStyle(color:e.credit?Colors.greenAccent:Colors.redAccent,fontSize:10,fontWeight:FontWeight.bold)),
                  );
                },
              );
            })),
          ]),
        )),
      )),
    );
  }
  Widget _bar(String label,int n,Color color,VoidCallback tap)=>Expanded(child:Material(color:color.withOpacity(.07),borderRadius:BorderRadius.circular(12),child:InkWell(onTap:tap,borderRadius:BorderRadius.circular(12),child:Container(padding:const EdgeInsets.all(11),decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),border:Border.all(color:color.withOpacity(.25))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:TextStyle(color:color,fontSize:10,fontWeight:FontWeight.bold)),const SizedBox(height:7),Text(_money(n),style:TextStyle(color:color,fontWeight:FontWeight.w900,fontSize:12)),const SizedBox(height:3),const Text('لمس برای جزئیات',style:TextStyle(color:_muted,fontSize:8))])))));
  Widget _bankCard(String bank){
    final ac=accounts.where((a)=>a.bank==bank).toList();final plus=entries.where((e)=>e.bank==bank&&e.credit).fold<int>(0,(s,e)=>s+e.amount);final minus=entries.where((e)=>e.bank==bank&&!e.credit).fold<int>(0,(s,e)=>s+e.amount);final bal=ac.fold<int>(0,(s,a)=>s+_balance(a));
    return Container(margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:_panel,borderRadius:BorderRadius.circular(18),border:Border.all(color:_gold.withOpacity(.22))),child:Column(children:[
      Row(children:[_logo(bank),const SizedBox(width:9),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(bank,style:const TextStyle(fontWeight:FontWeight.w900)),Text(_fa(ac.length.toString())+' حساب مستقل',style:const TextStyle(color:_muted,fontSize:9))])),Text(_money(bal),style:const TextStyle(color:_gold,fontSize:11,fontWeight:FontWeight.bold))]),
      const SizedBox(height:12),Row(children:[_bar('افزایش موجودی',plus,Colors.greenAccent,()=>_details(bank,true)),const SizedBox(width:8),_bar('برداشت و هزینه',minus,Colors.redAccent,()=>_details(bank,false))]),
      ...ac.map((a)=>Padding(padding:const EdgeInsets.only(top:8),child:Row(children:[const Icon(Icons.credit_card,color:_muted,size:14),const SizedBox(width:7),Expanded(child:Text(a.name+(a.cards.isEmpty?'':' •••• '+a.cards.join(' / ')),style:const TextStyle(color:Colors.white70,fontSize:10))),Text(_money(_balance(a)),style:const TextStyle(fontSize:10,fontWeight:FontWeight.bold))])))
    ]));
  }
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(backgroundColor:const Color(0xFF101010),appBar:AppBar(backgroundColor:_panel,title:const Text('بانک‌ها و کارت‌ها',style:TextStyle(fontWeight:FontWeight.w900)),actions:[IconButton(tooltip:'پیامک‌های بانکی',onPressed:loading?null:()async{await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const BankSmsInboxPage()));await _load();},icon:const Icon(Icons.sms_outlined,color:_gold)),IconButton(onPressed:loading?null:_addAccount,icon:const Icon(Icons.add_card,color:_gold))]),body:loading?const Center(child:CircularProgressIndicator(color:_gold)):ListView(padding:const EdgeInsets.all(15),children:[
    Row(children:[_metric('مجموع دارایی',_assets,Colors.greenAccent,Icons.account_balance_wallet),const SizedBox(width:8),_metric('مجموع هزینه',_expenses,Colors.redAccent,Icons.trending_down)]),
    const SizedBox(height:8),const Text('مبالغ به ریال • انتقال بین حساب‌های خودت در مجموع هزینه دوباره‌شماری نمی‌شود.',style:TextStyle(color:_muted,fontSize:9)),
    const SizedBox(height:16),Row(children:[const Expanded(child:Text('حساب‌های بانکی',style:TextStyle(fontWeight:FontWeight.w900,fontSize:15))),TextButton.icon(onPressed:_addAccount,icon:const Icon(Icons.add),label:const Text('افزودن حساب'))]),
    if(accounts.isEmpty)Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:_panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:_gold.withOpacity(.2))),child:const Column(children:[Icon(Icons.account_balance_outlined,color:_gold,size:36),SizedBox(height:9),Text('هنوز حساب بانکی اضافه نشده است',style:TextStyle(fontWeight:FontWeight.bold)),SizedBox(height:6),Text('اولین حساب را اضافه کن. با دریافت نمونه پیامک هر بانک، الگوی تشخیص و اتصال خودکار آن را مرحله‌به‌مرحله فعال می‌کنیم.',textAlign:TextAlign.center,style:TextStyle(color:_muted,fontSize:10,height:1.7))])) else ..._usedBanks.map(_bankCard),
    const SizedBox(height:10),Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:_panel,borderRadius:BorderRadius.circular(14)),child:const Text('پیامک‌های بانکی پس از شناسایی بانک، شماره کامل حساب و مانده پس از تراکنش می‌توانند حساب مستقل بسازند یا به حساب موجود متصل شوند. موارد مبهم برای بررسی دستی می‌مانند.',style:TextStyle(color:_muted,fontSize:10,height:1.8)))
  ]),floatingActionButton:!loading&&accounts.isEmpty?FloatingActionButton.extended(backgroundColor:_gold,foregroundColor:Colors.black,onPressed:_addAccount,icon:const Icon(Icons.add_card),label:const Text('افزودن اولین حساب')):null));
}
