import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Temporary, local-only diagnostics for Sadi Finance test builds.
/// No financial records, account identifiers, passwords, or auth tokens are read.
class SadiDiagnostics {
  static const bool enabled = bool.fromEnvironment(
    'SADI_DIAGNOSTICS',
    defaultValue: false,
  );
  static const String _storageKey = 'sf_diagnostic_events_v1';
  static const int _maxEvents = 180;
  static Future<void> _writeQueue = Future<void>.value();

  static Timer? _tapWatchdog;
  static Offset? _lastTapPosition;

  /// After every tap, inspect the rendered tree in diagnostic builds.
  /// A nearly empty tree is recorded as a suspected blank-screen defect.
  static void observeTap(PointerEvent event) {
    if (!enabled || event is! PointerUpEvent) return;
    _lastTapPosition = event.position;
    _tapWatchdog?.cancel();
    _tapWatchdog = Timer(const Duration(milliseconds: 900), () {
      try {
        var visualNodes = 0;
        void inspect(RenderObject node) {
          if (node is RenderParagraph ||
              node is RenderImage ||
              node is RenderCustomPaint) {
            visualNodes++;
          }
          node.visitChildren(inspect);
        }

        inspect(RendererBinding.instance.renderView);
        if (visualNodes <= 1) {
          unawaited(record(
            'error.ui.blank_after_tap_suspected',
            details: 'No meaningful visible content detected after tap; '
                'visual_nodes=$visualNodes; '
                'tap_x=${_lastTapPosition?.dx.toStringAsFixed(1)}; '
                'tap_y=${_lastTapPosition?.dy.toStringAsFixed(1)}',
          ));
        }
      } catch (error, stack) {
        unawaited(recordError('ui.blank_screen_watchdog', error, stack));
      }
    });
  }

  static Future<void> initialize() async {
    if (!enabled) return;

    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      unawaited(recordError(
        'flutter.framework',
        details.exception,
        details.stack ?? StackTrace.current,
      ));
      if (previousFlutterHandler != null) {
        previousFlutterHandler(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    final previousPlatformHandler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(recordError('platform.uncaught', error, stack));
      return previousPlatformHandler?.call(error, stack) ?? false;
    };

    await record('app.started', details: 'diagnostics enabled');
  }

  static String _sanitize(String value) {
    return value
        .replaceAll(
          RegExp(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', caseSensitive: false),
          '[email]',
        )
        .replaceAll(
          RegExp(r'Bearer\s+[^\s]+', caseSensitive: false),
          'Bearer [redacted]',
        )
        .replaceAll(
          RegExp(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+'),
          '[token]',
        )
        .replaceAll(
          RegExp(r'(access_token|refresh_token|id_token)=([^&\s]+)', caseSensitive: false),
          r'$1=[redacted]',
        );
  }

  static Future<List<Map<String, dynamic>>> readEvents() async {
    if (!enabled) return <Map<String, dynamic>>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
          .reversed
          .toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  static Future<void> record(String event, {String? details}) {
    if (!enabled) return Future<void>.value();

    final sanitizedDetails = details == null ? null : _sanitize(details);
    final boundedDetails = sanitizedDetails == null
        ? null
        : sanitizedDetails.substring(
            0,
            sanitizedDetails.length > 5000 ? 5000 : sanitizedDetails.length,
          );

    // Serialize writes so simultaneous framework, sync, and save events cannot
    // overwrite one another in SharedPreferences.
    final write = _writeQueue.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_storageKey);
        final decoded = raw == null ? <dynamic>[] : jsonDecode(raw);
        final events = decoded is List ? List<dynamic>.from(decoded) : <dynamic>[];
        events.add(<String, dynamic>{
          'at': DateTime.now().toIso8601String(),
          'event': event,
          if (boundedDetails != null && boundedDetails.isNotEmpty)
            'details': boundedDetails,
        });
        if (events.length > _maxEvents) {
          events.removeRange(0, events.length - _maxEvents);
        }
        await prefs.setString(_storageKey, jsonEncode(events));
      } catch (_) {
        // Diagnostics must never interrupt the finance app.
      }
    });
    _writeQueue = write;
    return write;
  }

  static Future<void> recordError(
    String source,
    Object error,
    StackTrace stack,
  ) async {
    final message = _sanitize(error.toString());
    final trace = _sanitize(stack.toString());
    await record(
      'error.$source',
      details: '${error.runtimeType}: $message\n$trace',
    );
  }

  static Future<T> track<T>(
    String operation,
    Future<T> Function() action,
  ) async {
    if (!enabled) return action();
    final watch = Stopwatch()..start();

    // Logging is deliberately fire-and-forget: saving a finance record must
    // not wait for diagnostic I/O or add latency to the user's save action.
    unawaited(record('$operation.started'));
    try {
      final result = await action();
      watch.stop();
      unawaited(record(
        '$operation.succeeded',
        details: 'duration_ms=${watch.elapsedMilliseconds}',
      ));
      return result;
    } catch (error, stack) {
      watch.stop();
      unawaited(recordError('$operation.failed', error, stack));
      unawaited(record(
        '$operation.duration',
        details: 'duration_ms=${watch.elapsedMilliseconds}',
      ));
      rethrow;
    }
  }

  static Future<String> buildReport() async {
    final events = await readEvents();
    final buffer = StringBuffer()
      ..writeln('Sadi Finance - Diagnostic report')
      ..writeln('Build: ${const String.fromEnvironment('APP_VERSION', defaultValue: 'unknown')}')
      ..writeln('Platform: ${defaultTargetPlatform.name}')
      ..writeln('Generated: ${DateTime.now().toIso8601String()}')
      ..writeln('Events: ${events.length}')
      ..writeln('---');
    for (final event in events) {
      buffer.writeln(
        '[${event['at'] ?? ''}] ${event['event'] ?? 'event'}'
        '${event['details'] == null ? '' : '\n${event['details']}'}',
      );
      buffer.writeln('---');
    }
    return buffer.toString();
  }

  static Future<void> clear() async {
    if (!enabled) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await record('diagnostics.cleared');
  }
}

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  final TextEditingController _feedback = TextEditingController();
  List<Map<String, dynamic>> _events = <Map<String, dynamic>>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
    unawaited(SadiDiagnostics.record('diagnostics.screen_opened'));
  }

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final events = await SadiDiagnostics.readEvents();
    if (!mounted) return;
    setState(() {
      _events = events;
      _loading = false;
    });
  }

  Future<void> _copyReport() async {
    final report = await SadiDiagnostics.buildReport();
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('گزارش عیب‌یابی کپی شد؛ آن را اینجا برای بررسی ارسال کن.')),
    );
  }

  Future<void> _saveFeedback() async {
    final text = _feedback.text.trim();
    if (text.isEmpty) return;
    await SadiDiagnostics.record('user.feedback', details: text);
    _feedback.clear();
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('توضیحت به گزارش عیب‌یابی اضافه شد.')),
    );
  }

  Future<void> _clearLogs() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('پاک‌کردن گزارش‌ها'),
        content: const Text('همه رویدادهای عیب‌یابی پاک شوند؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('پاک کن'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await SadiDiagnostics.clear();
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFD6AD55);
    const panel = Color(0xFF1B1B1B);
    return Scaffold(
      backgroundColor: const Color(0xFF101010),
      appBar: AppBar(
        backgroundColor: panel,
        title: const Text('عیب‌یاب موقت برنامه'),
        actions: [
          IconButton(
            tooltip: 'پاک‌کردن گزارش‌ها',
            onPressed: _clearLogs,
            icon: const Icon(Icons.delete_outline),
          ),
          IconButton(
            tooltip: 'به‌روزرسانی',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: gold))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: gold.withOpacity(.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: gold.withOpacity(.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.bug_report_outlined, color: gold),
                          SizedBox(width: 8),
                          Text('ثبت محلی خطاها و رویدادها',
                              style: TextStyle(
                                  color: gold, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('تعداد رویدادهای ثبت‌شده: ${_events.length}'),
                      const SizedBox(height: 6),
                      const Text(
                        'گزارش فقط روی گوشی ذخیره می‌شود و خودکار به سرور ارسال نمی‌شود. '
                        'محتوای بدهی‌ها، اقساط و مبالغ مالی عمداً ثبت نمی‌شود.',
                        style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.7),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    'در توضیحت نام افراد، شماره حساب، رمز، مبلغ یا اطلاعات خصوصی ننویس.',
                    style: TextStyle(color: Colors.orangeAccent, fontSize: 10),
                  ),
                ),
                TextField(
                  controller: _feedback,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'شرح مشکلی که دیدی',
                    hintText: 'مثلاً هنگام ذخیره قسط صفحه سیاه شد...',
                    filled: true,
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _saveFeedback,
                  icon: const Icon(Icons.note_add_outlined),
                  label: const Text('ثبت توضیح در گزارش'),
                  style: FilledButton.styleFrom(
                      backgroundColor: gold, foregroundColor: Colors.black),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _copyReport,
                  icon: const Icon(Icons.copy_all_outlined),
                  label: const Text('کپی گزارش کامل برای ارسال'),
                ),
                const SizedBox(height: 18),
                const Text('رویدادهای اخیر',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 8),
                if (_events.isEmpty)
                  const Text('هنوز رویدادی ثبت نشده است.',
                      style: TextStyle(color: Colors.white60))
                else
                  ..._events.map((event) {
                    final name = (event['event'] ?? 'event').toString();
                    final isError = name.startsWith('error.');
                    return Card(
                      color: panel,
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          isError ? Icons.error_outline : Icons.article_outlined,
                          color: isError ? Colors.redAccent : gold,
                        ),
                        title: Text(name,
                            style: TextStyle(
                                color: isError ? Colors.redAccent : Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${event['at'] ?? ''}'
                          '${event['details'] == null ? '' : '\n${event['details']}'}',
                          maxLines: isError ? 8 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, color: Colors.white60),
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
