import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bank_sms_parser.dart';
import 'bank_sms_auto_processor.dart';
import 'bank_sms_identity_repository.dart';
import 'bank_sms_ledger.dart';
import 'bank_sms_sender_rule_sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class BankSmsInboxPage extends StatefulWidget {
  const BankSmsInboxPage({super.key});
  @override
  State<BankSmsInboxPage> createState() => _BankSmsInboxPageState();
}
class _BankSmsInboxPageState extends State<BankSmsInboxPage> {
  static const _channel = MethodChannel('com.sadi.finance/bank_sms');
  static const _key = 'sf_bank_sms_inbox_v1';
  static const _accountIdentityKey = 'sf_bank_sms_account_banks_v1';
  static const _senderIdentityKey = 'sf_bank_sms_sender_banks_v1';
  static const _gold = Color(0xFFD6AD55);
  static const _panel = Color(0xFF1B1B1B);
  bool _loading = true, _permission = false, _busy = false;
  List<Map<String, dynamic>> _messages = [];
  List<String> _bankNames = [];
  List<Map<String, dynamic>> _accounts = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try { _messages = (jsonDecode(prefs.getString(_key) ?? '[]') as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(); }
    catch (_) { _messages = []; }
    try {
      _accounts = (jsonDecode(prefs.getString('sf_bank_accounts_v1') ?? '[]') as List)
          .map((value) => Map<String, dynamic>.from(value as Map))
          .toList();
    } catch (_) { _accounts = []; }
    _refreshBankNames(prefs);
    try { _permission = await _channel.invokeMethod<bool>('hasSmsPermission') ?? false; }
    catch (_) { _permission = false; }
    try { await _collectPending(); } catch (_) { /* Keep locally stored messages for retry. */ }
    try { await _importStoredMessages(); } catch (_) { /* Per-message errors are shown on the affected card. */ }
    if (mounted) setState(() => _loading = false);
  }
  void _refreshBankNames(SharedPreferences prefs) {
    final names = <String>{
      ...BankSmsIdentityRepository.profiles.map((profile) => profile.bankName),
    };
    try {
      final saved = jsonDecode(
        prefs.getString(_senderIdentityKey) ?? '{}',
      ) as Map<String, dynamic>;
      for (final value in saved.values) {
        final name = value.toString().trim();
        if (name.isNotEmpty) names.add(name);
      }
    } catch (_) {}
    _bankNames = names.toList()..sort();
  }

  Future<void> _manageSenderIdentity() async {
    final senderController = TextEditingController();
    final bankController = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: _panel,
          title: const Text('ثبت شناسه فرستنده بانک'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: senderController,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'سرشماره عددی یا شناسه نامی',
                  hintText: 'مثلاً 09999987641 یا Bloo',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: bankController,
                decoration: const InputDecoration(
                  labelText: 'نام اصلی بانک یا مؤسسه',
                  hintText: 'مثلاً بانک سامان یا پتروکارت',
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'شناسه‌های ثبت‌شده فقط پس از همگام‌سازی به دستگاه‌های دیگر همین حساب منتقل می‌شوند. متن پیامک و اطلاعات مالی ارسال نمی‌شود.',
                style: TextStyle(color: Colors.white60, fontSize: 10, height: 1.6),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ذخیره شناسه'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final sender = senderController.text.trim();
      final bank = bankController.text.trim();
      final key = BankSmsIdentityRepository.normalizeSender(sender);
      if (key.isEmpty || bank.isEmpty) {
        _toast('شناسه فرستنده و نام بانک را کامل وارد کن.');
      } else {
        try {
          await BankSmsSenderRuleSync.saveLocalRule(
            sender: sender,
            bankName: bank,
          );
          final prefs = await SharedPreferences.getInstance();
          _refreshBankNames(prefs);
          await _importStoredMessages();
          if (mounted) {
            setState(() {});
            _toast('شناسه $sender برای $bank ذخیره شد. برای انتقال به گوشی دیگر، همگام‌سازی را اجرا کن.');
          }
        } catch (error) {
          _toast('ذخیره شناسه انجام نشد: $error');
        }
      }
    }
    senderController.dispose();
    bankController.dispose();
  }

  Future<void> _syncSenderRules() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) {
        _toast('برای همگام‌سازی شناسه‌ها ابتدا وارد حساب گوگل شو.');
        return;
      }
      final result = await BankSmsSenderRuleSync.sync(
        client: Supabase.instance.client,
        userId: user.id,
      );
      final prefs = await SharedPreferences.getInstance();
      _refreshBankNames(prefs);
      await _importStoredMessages();
      if (mounted) {
        setState(() {});
        _toast(result.conflicts.isNotEmpty
            ? 'همگام‌سازی انجام شد؛ ${result.conflicts.length} شناسه تعارض دارد و نیازمند اصلاح دستی است.'
            : 'همگام‌سازی شناسه‌ها موفق بود؛ ارسال ${result.uploaded} و دریافت ${result.downloaded} قاعده.');
      }
    } catch (error) {
      _toast('شناسه‌ها روی گوشی حفظ شدند؛ همگام‌سازی ابری هنوز آماده نیست یا خطا دارد: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<BankSmsParseResult> _parseMessage(Map<String, dynamic> item) async {
    final prefs = await SharedPreferences.getInstance();
    final accountBanks = await BankSmsLedger.accountBankIndex();
    try {
      final saved = jsonDecode(prefs.getString(_accountIdentityKey) ?? '{}')
          as Map<String, dynamic>;
      for (final entry in saved.entries) {
        final number = BankSmsIdentityRepository.normalizeAccountNumber(entry.key);
        final bank = entry.value.toString().trim();
        if (number.isEmpty || bank.isEmpty) continue;
        // An explicit user confirmation is the authoritative account mapping.
        accountBanks[number] = <String>[bank];
      }
    } catch (_) {}
    final learnedSenders = <String, String>{};
    try {
      final saved = jsonDecode(prefs.getString(_senderIdentityKey) ?? '{}')
          as Map<String, dynamic>;
      for (final entry in saved.entries) {
        learnedSenders[BankSmsIdentityRepository.normalizeSender(entry.key)] =
            entry.value.toString();
      }
    } catch (_) {}
    return BankSmsParser.parse(
      senderId: (item['sender'] ?? '').toString(),
      body: (item['body'] ?? '').toString(),
      knownAccountBanks: accountBanks,
      learnedSenderBanks: learnedSenders,
      bankOverride: (item['manualBank'] ?? '').toString().trim().isEmpty
          ? null
          : item['manualBank'].toString(),
    );
  }

  Future<void> _chooseBank(Map<String, dynamic> item, String bank) async {
    final parsed = BankSmsParser.parse(
      senderId: (item['sender'] ?? '').toString(),
      body: (item['body'] ?? '').toString(),
      bankOverride: bank,
    );
    final tx = parsed.transaction;
    if (tx == null) {
      _toast(parsed.reason ?? 'این پیامک با قالب انتخاب‌شده قابل پردازش نیست.');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    item['manualBank'] = bank;
    final accountNumber = BankSmsIdentityRepository.normalizeAccountNumber(
      tx.accountNumber ?? '',
    );
    if (accountNumber.isNotEmpty) {
      Map<String, dynamic> saved = <String, dynamic>{};
      try {
        saved = Map<String, dynamic>.from(
          jsonDecode(prefs.getString(_accountIdentityKey) ?? '{}') as Map,
        );
      } catch (_) {}
      saved[accountNumber] = bank;
      await prefs.setString(_accountIdentityKey, jsonEncode(saved));
    }
    final sender = (item['sender'] ?? '').toString().trim();
    if (sender.isNotEmpty) {
      await BankSmsSenderRuleSync.saveLocalRule(
        sender: sender,
        bankName: bank,
      );
    }
    await _save();
    await _importStoredMessages();
    if (mounted) setState(() {});
  }

  Future<void> _chooseAccount(Map<String, dynamic> item, String accountId) async {
    final selected = _accounts.where((account) => account['id']?.toString() == accountId).toList();
    if (selected.length != 1) {
      _toast('حساب انتخاب‌شده دیگر در فهرست حساب‌ها وجود ندارد؛ صندوق را بازخوانی کن.');
      return;
    }
    final account = selected.single;
    final bank = (item['manualBank'] ?? item['bank'] ?? '').toString().trim();
    if (bank.isEmpty || account['bank']?.toString() != bank) {
      _toast('حساب انتخاب‌شده با بانک پیامک یکسان نیست.');
      return;
    }
    final smsAccount = BankSmsIdentityRepository.normalizeAccountNumber(
      (item['accountNumber'] ?? '').toString(),
    );
    final storedAccount = BankSmsIdentityRepository.normalizeAccountNumber(
      (account['accountNumber'] ?? '').toString(),
    );
    if (smsAccount.isNotEmpty && smsAccount != storedAccount) {
      _toast('شماره حساب پیامک با حساب انتخاب‌شده متفاوت است؛ تطبیق دستی مجاز نیست.');
      return;
    }
    item['manualBank'] = bank;
    item['manualAccountId'] = accountId;
    await _save();
    await _importStoredMessages();
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_messages));
  }
  Future<void> _importStoredMessages() async {
    var changed = false;
    for (final item in _messages) {
      // Re-run every stored message, including entries previously marked imported.
      // The ledger is idempotent and can repair an account missing after a partial write.
      try {
        final parsed = await _parseMessage(item);
        final tx = parsed.transaction;
        if (tx == null) {
          item['imported'] = false;
          item['review'] = true;
          item['parseStatus'] = 'review';
          item['ledgerStatus'] = 'not_attempted';
          item['ledgerReason'] = (parsed.reason ?? '').trim().isEmpty
              ? 'اطلاعات پیامک برای ثبت خودکار کافی نیست؛ بررسی دستی لازم است.'
              : parsed.reason;
          item['reason'] = item['ledgerReason'];
          changed = true;
          continue;
        }

        item['parseStatus'] = 'parsed';
        item['bank'] = tx.bank;
        item['amount'] = tx.amount;
        item['credit'] = tx.isCredit;
        item['balance'] = tx.balance;
        item['accountNumber'] = tx.accountNumber;
        item['cardLast4'] = tx.cardLast4;
        item['section'] = tx.section;

        final result = await BankSmsLedger.importMessage(
          smsId: item['id'].toString(),
          bank: tx.bank,
          amount: tx.amount,
          credit: tx.isCredit,
          balance: tx.balance,
          accountNumber: tx.accountNumber,
          cardLast4: tx.cardLast4,
          section: tx.section,
          receivedAt: (item['receivedAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
          manualAccountId: item['manualAccountId']?.toString(),
        );
        item['imported'] = result.imported;
        item['review'] = !result.imported;
        item['ledgerStatus'] = result.imported ? 'saved' : 'blocked';
        item['ledgerReason'] = (result.reason ?? '').trim().isEmpty
            ? (result.imported ? 'ثبت پیامک تأیید شد.' : 'ثبت انجام نشد؛ دوباره تلاش کنید.')
            : result.reason;
        item['reason'] = item['ledgerReason'];
        changed = true;
      } catch (error) {
        item['imported'] = false;
        item['review'] = true;
        item['ledgerStatus'] = 'error';
        item['ledgerReason'] = 'خطای داخلی ذخیره‌سازی (${error.runtimeType})؛ برای تلاش دوباره، بازخوانی را بزنید.';
        item['reason'] = item['ledgerReason'];
        changed = true;
      }
    }
    if (changed) await _save();
  }
  Future<void> _collectPending() async {
    await BankSmsAutoProcessor.processPendingMessages();
    final prefs = await SharedPreferences.getInstance();
    try {
      _messages = (jsonDecode(prefs.getString(_key) ?? '[]') as List)
          .map((value) => Map<String, dynamic>.from(value as Map))
          .toList();
    } catch (_) {
      // Preserve the current in-memory list if the saved inbox cannot be read.
    }
  }
  Future<void> _enable() async {
    setState(() => _busy = true);
    try {
      final granted = await _channel.invokeMethod<bool>('requestSmsPermission') ?? false;
      if (!mounted) return;
      setState(() => _permission = granted);
      if (granted) { await _collectPending(); await _importStoredMessages(); _toast('مجوز دریافت پیامک فعال شد.'); }
      else { _toast('مجوز داده نشد؛ دریافت پیامک فعال نیست.'); }
    } catch (e) { _toast('فعال‌سازی انجام نشد: ' + e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _retry() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_permission) await _collectPending();
      await _importStoredMessages();
      if (mounted) {
        final imported = _messages.where((e) => e['imported'] == true).length;
        setState(() {});
        _toast('بازخوانی انجام شد؛ $imported پیامک ثبت‌شده است.');
      }
    } catch (_) {
      if (mounted) _toast('بازخوانی کامل نشد؛ پیامک‌ها در صندوق باقی مانده‌اند. دوباره تلاش کن.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  void _toast(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  String _money(dynamic value) {
    final n = (value as num?)?.round();
    if (n == null) return 'نامشخص';
    final s = n.toString(), out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      out.write(s[i]); final left = s.length - i - 1;
      if (left > 0 && left % 3 == 0) out.write(',');
    }
    return out.toString() + ' ریال';
  }
  String _safeBody(String body) => body.replaceAllMapped(
    RegExp(r'((?:شماره\s*حساب|حساب(?:\s*(?:بانکی|شماره))?)\s*[:：]?\s*)([0-9۰-۹٠-٩][0-9۰-۹٠-٩ -]{6,}[0-9۰-۹٠-٩])'),
    (m) {
      final digits = (m.group(2) ?? '').replaceAll(RegExp(r'[^0-9۰-۹٠-٩]'), '');
      final suffix = digits.length >= 4 ? digits.substring(digits.length - 4) : digits;
      return (m.group(1) ?? '') + '••••' + suffix;
    },
  );
  Widget _diagnostic(Map<String, dynamic> item) {
    final sender = (item['sender'] ?? '').toString();
    final raw = (item['body'] ?? '').toString();
    final parsed = BankSmsParser.parse(senderId: sender, body: raw);
    final tx = parsed.transaction;
    final account = (item['accountNumber'] ?? tx?.accountNumber)?.toString();
    final masked = account == null || account.length < 4
        ? 'استخراج نشد'
        : '••••${account.substring(account.length - 4)}';
    final amountValue = item['amount'] ?? tx?.amount;
    final amount = amountValue == null ? 'استخراج نشد' : _money(amountValue);
    final balanceValue = item['balance'] ?? tx?.balance;
    final balance = balanceValue == null ? 'استخراج نشد' : _money(balanceValue);
    final details = <String>[
      'طول متن دریافتی: ${raw.length} نویسه | تعداد سطر: ${raw.split('\n').length}',
      'بانک: ${item['bank'] ?? tx?.bank ?? 'شناسایی نشد'}',
      'شماره حساب: $masked',
      'نوع/مبلغ: ${item['credit'] == null && tx == null ? 'نامشخص' : ((item['credit'] ?? tx?.isCredit) == true ? 'واریز' : 'برداشت')} — $amount',
      'مانده: $balance',
      'نتیجه پردازش: ${item['parseStatus'] == 'parsed' ? 'موفق' : (parsed.reason ?? 'نامشخص')}',
      'ثبت در دفتر حساب: ${item['ledgerStatus'] == 'saved' ? 'موفق' : item['ledgerStatus'] == 'blocked' ? 'متوقف' : item['ledgerStatus'] == 'error' ? 'خطای ذخیره‌سازی' : 'انجام نشده'}',
      'علت/نتیجه ثبت: ${item['ledgerReason'] ?? item['reason'] ?? 'ثبت هنوز انجام نشده'}',
    ];
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(9)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('جزئیات تشخیص پیامک', style: TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        ...details.map((line) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(line, textDirection: TextDirection.rtl, style: const TextStyle(color: Colors.white70, fontSize: 10, height: 1.45)),
        )),
      ]),
    );
  }
  String _buildReport() {
    final imported = _messages.where((e) => e['imported'] == true).length;
    final parsed = _messages.where((e) => e['parseStatus'] == 'parsed').length;
    final failed = _messages.where((e) => e['ledgerStatus'] == 'blocked' || e['ledgerStatus'] == 'error').length;
    final lines = <String>[
      'گزارش تشخیصی صندوق پیامک بانکی — Sadi Finance',
      'زمان تهیه: ${DateTime.now().toLocal().toString()}',
      'مجوز دریافت پیامک: ${_permission ? 'فعال' : 'غیرفعال'}',
      'تعداد پیامک‌های ذخیره‌شده: ${_messages.length}',
      'پیامک‌های قابل‌تشخیص: $parsed',
      'ثبت موفق در دفتر حساب: $imported',
      'ثبت ناموفق/متوقف: $failed',
      '--- جزئیات هر پیامک ---',
    ];
    for (var i = 0; i < _messages.length; i++) {
      final item = _messages[i];
      final raw = (item['body'] ?? '').toString();
      final parsedResult = BankSmsParser.parse(
        senderId: (item['sender'] ?? '').toString(),
        body: raw,
      );
      final tx = parsedResult.transaction;
      final account = (item['accountNumber'] ?? tx?.accountNumber ?? '').toString();
      final sender = (item['sender'] ?? '').toString();
      final receivedAt = (item['receivedAt'] as num?)?.toInt();
      final stamp = receivedAt == null
          ? 'نامشخص'
          : DateTime.fromMillisecondsSinceEpoch(receivedAt).toLocal().toString();
      lines.addAll([
        '',
        'پیامک ${i + 1} — $stamp',
        'شناسه فرستنده: ${sender.length > 4 ? '••••${sender.substring(sender.length - 4)}' : 'پنهان'}',
        'طول متن دریافتی: ${raw.length} نویسه؛ تعداد سطر: ${raw.split('\n').length}',
        'بانک: ${item['bank'] ?? tx?.bank ?? 'شناسایی نشد'}',
        'حساب: ${account.length >= 4 ? '••••${account.substring(account.length - 4)}' : 'استخراج نشد'}',
        'مبلغ: ${(item['amount'] ?? tx?.amount) == null ? 'استخراج نشد' : _money(item['amount'] ?? tx?.amount)}',
        'مانده: ${(item['balance'] ?? tx?.balance) == null ? 'استخراج نشد' : _money(item['balance'] ?? tx?.balance)}',
        'تشخیص پیامک: ${item['parseStatus'] ?? (tx == null ? 'review' : 'parsed')}',
        'وضعیت ثبت دفتر: ${item['ledgerStatus'] ?? 'نامشخص'}',
        'علت ثبت/عدم ثبت: ${item['ledgerReason'] ?? item['reason'] ?? parsedResult.reason ?? 'ثبت نشده'}',
      ]);
    }
    lines.addAll([
      '',
      'حریم خصوصی: متن خام پیامک، شماره کامل حساب و شماره کامل فرستنده در این گزارش درج نشده است.',
    ]);
    return lines.join('\n');
  }

  Future<void> _copyReport() async {
    await Clipboard.setData(ClipboardData(text: _buildReport()));
    if (mounted) _toast('گزارش تشخیصی کپی شد؛ می‌توانی آن را اینجا جای‌گذاری کنی.');
  }

  Future<void> _delete(String id) async {
    setState(() => _messages.removeWhere((e) => e['id'] == id));
    await _save();
  }
  Future<void> _clear() async { setState(() => _messages.clear()); await _save(); }
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: const Color(0xFF101010),
      appBar: AppBar(backgroundColor: _panel, title: const Text('دریافت پیامک بانکی'),
        actions: [
          IconButton(tooltip: 'ثبت شناسه عددی یا نامی', onPressed: _manageSenderIdentity,
            icon: const Icon(Icons.add_link_rounded, color: _gold)),
          IconButton(tooltip: 'همگام‌سازی شناسه‌ها', onPressed: _busy ? null : _syncSenderRules,
            icon: const Icon(Icons.cloud_sync_outlined, color: _gold)),
          IconButton(tooltip: 'کپی گزارش تشخیصی', onPressed: _copyReport,
            icon: const Icon(Icons.copy_all_outlined, color: _gold)),
          IconButton(tooltip: 'بازخوانی و تلاش دوباره', onPressed: _busy ? null : _retry,
            icon: const Icon(Icons.refresh, color: _gold)),
          if (_messages.isNotEmpty) IconButton(onPressed: _clear, icon: const Icon(Icons.delete_sweep_outlined)),
        ]),
      body: _loading ? const Center(child: CircularProgressIndicator(color: _gold)) :
      ListView(padding: const EdgeInsets.all(14), children: [
        Container(padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _gold.withOpacity(.35))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(_permission ? Icons.sms : Icons.sms_failed_outlined, color: _permission ? Colors.greenAccent : _gold),
              const SizedBox(width: 8),
              Expanded(child: Text(_permission ? 'مجوز دریافت پیامک فعال است' : 'دریافت پیامک هنوز فعال نیست', style: const TextStyle(fontWeight: FontWeight.bold))),
            ]),
            const SizedBox(height: 10),
            const Text('برای دریافت پیامک‌های جدید بانکی در پس‌زمینه، مجوز RECEIVE_SMS لازم است. پیامک‌ها فقط روی همین گوشی پردازش می‌شوند و به سرور ارسال نمی‌شوند. پیامک‌های دریافت‌شده تا زمان پردازش در حافظه محلی گوشی نگهداری می‌شوند.',
              style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.7)),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _busy || _permission ? null : _enable,
              icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.verified_user_outlined),
              label: Text(_permission ? 'مجوز فعال است' : 'فعال‌سازی دریافت پیامک'),
              style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black),
            )),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          const Expanded(child: Text('پیامک‌های دریافت‌شده', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
          Text(_messages.length.toString() + ' مورد', style: const TextStyle(color: Colors.white54, fontSize: 11)),
        ]),
        const SizedBox(height: 8),
        if (_messages.isEmpty)
          Container(padding: const EdgeInsets.all(22), decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14)),
            child: const Text('هنوز پیامکی دریافت نشده است. پس از فعال‌سازی، پیامک‌های جدید اینجا بررسی می‌شوند.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60, height: 1.7)))
        else ..._messages.map(_card),
        const SizedBox(height: 10),
        const Text('پیامک دارای شماره حساب و مانده معتبر به‌صورت خودکار به همان حساب متصل می‌شود. اگر شماره حساب در پیامک نباشد، پس از تشخیص بانک می‌توان حساب مقصد را از فهرست حساب‌های همان بانک دستی انتخاب کرد. توقف اجباری برنامه یا محدودیت باتری گوشی ممکن است دریافت پس‌زمینه را مختل کند.',
          style: TextStyle(color: Colors.white54, fontSize: 10, height: 1.7)),
      ]),
    ),
  );
  Widget _card(Map<String, dynamic> item) {
    final review = item['review'] == true, credit = item['credit'] == true, imported = item['imported'] == true;
    final rawReason = (item['reason'] ?? '').toString().trim();
    final reason = rawReason.isEmpty
        ? (imported ? 'ثبت پیامک تأیید شده است.' : 'علت ثبت‌نشدن مشخص نیست؛ بازخوانی را بزنید.')
        : rawReason;
    final body = _safeBody((item['body'] ?? '').toString());
    final ms = (item['receivedAt'] as num?)?.toInt() ?? 0;
    final date = DateTime.fromMillisecondsSinceEpoch(ms).toLocal().toString();
    final resolvedBank = (item['manualBank'] ?? item['bank'] ?? '').toString();
    final hasAccountNumber = BankSmsIdentityRepository.normalizeAccountNumber(
      (item['accountNumber'] ?? '').toString(),
    ).length >= 5;
    final matchingAccounts = _accounts.where(
      (account) => account['bank']?.toString() == resolvedBank,
    ).toList();
    return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14),
        border: Border.all(color: review ? Colors.orangeAccent.withOpacity(.45) : _gold.withOpacity(.25))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text((item['bank'] ?? 'بانک نامشخص').toString(), style: const TextStyle(fontWeight: FontWeight.bold))),
          Text(review ? 'نیازمند بررسی' : (imported ? 'ثبت در حساب' : 'شناسایی شد'), style: TextStyle(color: review ? Colors.orangeAccent : Colors.greenAccent, fontSize: 10)),
          IconButton(visualDensity: VisualDensity.compact, onPressed: () => _delete(item['id'].toString()), icon: const Icon(Icons.delete_outline, size: 19, color: Colors.white54)),
        ]),
        if (!review) ...[
          Text((credit ? 'واریز: ' : 'برداشت: ') + _money(item['amount']), style: TextStyle(color: credit ? Colors.greenAccent : Colors.redAccent, fontWeight: FontWeight.bold)),
          if (item['balance'] != null) Text('مانده پیامک: ' + _money(item['balance']), style: const TextStyle(color: Colors.white70, fontSize: 11)),
          if (item['section'] != null) Text('بخش: ' + item['section'].toString(), style: const TextStyle(color: _gold, fontSize: 11)),
        ] else ...[
          Text(reason, style: const TextStyle(color: Colors.orangeAccent, fontSize: 11)),
          const SizedBox(height: 9),
          DropdownButtonFormField<String>(
            value: null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'بانک این پیامک را انتخاب کن',
              labelStyle: const TextStyle(color: Colors.white70, fontSize: 11),
              filled: true,
              fillColor: Colors.black26,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            dropdownColor: _panel,
            style: const TextStyle(color: Colors.white, fontSize: 12),
            items: _bankNames
                .map((bankName) => DropdownMenuItem<String>(
                      value: bankName,
                      child: Text(bankName),
                    ))
                .toList(),
            onChanged: _busy ? null : (value) {
              if (value != null) _chooseBank(item, value);
            },
          ),
          if (!hasAccountNumber && resolvedBank.isNotEmpty) ...[
            const SizedBox(height: 8),
            if (matchingAccounts.isEmpty)
              const Text(
                'برای این بانک هنوز حسابی ثبت نشده است؛ ابتدا حساب را در بخش بانک‌ها و کارت‌ها اضافه کن.',
                style: TextStyle(color: Colors.white60, fontSize: 10),
              )
            else
              DropdownButtonFormField<String>(
                value: null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'حساب مقصد را برای این پیامک انتخاب کن',
                  labelStyle: const TextStyle(color: Colors.white70, fontSize: 11),
                  filled: true,
                  fillColor: Colors.black26,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                dropdownColor: _panel,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                items: matchingAccounts.map((account) {
                  final id = account['id'].toString();
                  final number = BankSmsIdentityRepository.normalizeAccountNumber(
                    (account['accountNumber'] ?? '').toString(),
                  );
                  final suffix = number.length >= 4 ? ' ••••${number.substring(number.length - 4)}' : '';
                  return DropdownMenuItem<String>(
                    value: id,
                    child: Text('${account['name'] ?? 'حساب بانکی'}$suffix'),
                  );
                }).toList(),
                onChanged: _busy ? null : (value) {
                  if (value != null) _chooseAccount(item, value);
                },
              ),
          ],
        ],
        const SizedBox(height: 5),
        Text(date.substring(0, 16), style: const TextStyle(color: Colors.white38, fontSize: 10)),
        _diagnostic(item),
        ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('نمایش متن پیامک', style: TextStyle(fontSize: 10, color: Colors.white70)),
          children: [Align(alignment: Alignment.centerRight, child: SelectableText(body, textDirection: TextDirection.rtl, textAlign: TextAlign.right, style: const TextStyle(fontSize: 10, color: Colors.white60, height: 1.7)))]),
      ]),
    );
  }
}
