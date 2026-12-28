import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

enum GitHubDiagnosticStatus {
  connected,
  missingToken,
  invalidToken,
  forbidden,
  rateLimited,
  unprocessable,
  repositoryNotFound,
  serverUnavailable,
  networkError,
  timeout,
  tlsError,
  unexpectedError,
}

class GitHubDiagnosticResult {
  const GitHubDiagnosticResult({
    required this.status,
    required this.message,
    this.username,
    this.httpStatus,
  });

  final GitHubDiagnosticStatus status;
  final String message;
  final String? username;
  final int? httpStatus;

  bool get isConnected => status == GitHubDiagnosticStatus.connected;
}

class GitHubDiagnostics {
  GitHubDiagnostics({
    http.Client? client,
    Duration timeout = const Duration(seconds: 15),
  })  : _client = client ?? http.Client(),
        _timeout = timeout;

  final http.Client _client;
  final Duration _timeout;

  Future<GitHubDiagnosticResult> check({
    required String token,
    String repository = 'sadilo2048-prog/sadi-finance',
  }) async {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) {
      return const GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.missingToken,
        message: 'توکن ذخیره نشده است؛ ابتدا توکن محدود GitHub را ذخیره کن.',
      );
    }

    final parts = repository.split('/');
    if (parts.length != 2 || parts.any((part) => part.trim().isEmpty)) {
      return const GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.unexpectedError,
        message: 'نشانی مخزن برای آزمایش اتصال معتبر نیست.',
      );
    }

    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'Sadi-Finance-Tools/0.1.1',
      'Authorization': 'Bearer $cleanToken',
      'X-GitHub-Api-Version': '2022-11-28',
    };

    try {
      final userResponse = await _client
          .get(Uri.https('api.github.com', '/user'), headers: headers)
          .timeout(_timeout);
      if (userResponse.statusCode != 200) {
        return _resultForResponse(userResponse);
      }

      final userData = _decodeObject(userResponse.body);
      final username = userData?['login']?.toString();
      if (username == null || username.isEmpty) {
        return const GitHubDiagnosticResult(
          status: GitHubDiagnosticStatus.unexpectedError,
          message: 'GitHub پاسخ هویت را برگرداند، اما نام حساب قابل خواندن نبود.',
        );
      }

      final repositoryPath = '/repos/$repository';
      final repoResponse = await _client
          .get(Uri.https('api.github.com', repositoryPath), headers: headers)
          .timeout(_timeout);
      if (repoResponse.statusCode != 200) {
        return _resultForResponse(repoResponse);
      }

      final issuesResponse = await _client
          .get(Uri.https('api.github.com', '$repositoryPath/issues', {'per_page': '1'}),
              headers: headers)
          .timeout(_timeout);
      if (issuesResponse.statusCode != 200) {
        return _resultForResponse(issuesResponse);
      }

      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.connected,
        username: username,
        message: 'توکن توسط GitHub پذیرفته شد. حساب: $username. پاسخ API مخزن و فهرست Issue دریافت شد؛ چون مخزن عمومی است، این آزمایش مجوز Issues write را ثابت نمی‌کند و آن مجوز فقط هنگام ارسال واقعی بازخورد بررسی می‌شود.',
      );
    } on TimeoutException catch (error) {
      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.timeout,
        message: describeException(error),
      );
    } on HandshakeException catch (error) {
      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.tlsError,
        message: describeException(error),
      );
    } on SocketException catch (error) {
      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.networkError,
        message: describeException(error),
      );
    } on http.ClientException catch (error) {
      final message = describeException(error);
      return GitHubDiagnosticResult(
        status: message.startsWith('خطای امن‌سازی TLS')
            ? GitHubDiagnosticStatus.tlsError
            : GitHubDiagnosticStatus.networkError,
        message: message,
      );
    } catch (error) {
      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.unexpectedError,
        message: 'خطای پیش‌بینی‌نشده در بررسی اتصال: ${error.runtimeType}. جزئیات حساس نمایش داده نشد.',
      );
    }
  }

  static GitHubDiagnosticResult _resultForResponse(http.Response response) {
    final status = response.statusCode;
    if (status == 401) {
      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.invalidToken,
        httpStatus: status,
        message: 'توکن نامعتبر، منقضی یا لغوشده است (HTTP 401). توکن را در GitHub بررسی و دوباره ذخیره کن.',
      );
    }
    if (status == 403) {
      final remaining = response.headers['x-ratelimit-remaining'];
      final rateLimited = remaining == '0' ||
          response.body.toLowerCase().contains('rate limit');
      return GitHubDiagnosticResult(
        status: rateLimited
            ? GitHubDiagnosticStatus.rateLimited
            : GitHubDiagnosticStatus.forbidden,
        httpStatus: status,
        message: rateLimited
            ? 'محدودیت درخواست GitHub فعال شده است (HTTP 403). کمی صبر کن و دوباره آزمایش کن.'
            : 'توکن پذیرفته شد، اما مجوز کافی برای این بخش از مخزن ندارد (HTTP 403). دسترسی Metadata و Issues را بررسی کن.',
      );
    }
    if (status == 429) {
      return const GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.rateLimited,
        httpStatus: 429,
        message: 'محدودیت درخواست GitHub فعال شده است (HTTP 429). کمی صبر کن و دوباره تلاش کن.',
      );
    }
    if (status == 422) {
      return const GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.unprocessable,
        httpStatus: 422,
        message: 'GitHub درخواست را از نظر اعتبارسنجی نپذیرفت (HTTP 422). عنوان تکراری یا محتوای گزارش را بررسی کن.',
      );
    }
    if (status == 404) {
      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.repositoryNotFound,
        httpStatus: status,
        message: 'مخزن پیدا نشد یا این توکن به آن دسترسی ندارد (HTTP 404). مالک و مخزن انتخاب‌شده را بررسی کن.',
      );
    }
    if (status >= 500) {
      return GitHubDiagnosticResult(
        status: GitHubDiagnosticStatus.serverUnavailable,
        httpStatus: status,
        message: 'سرویس GitHub موقتاً خطا داده است (HTTP $status). بعداً دوباره تلاش کن.',
      );
    }
    return GitHubDiagnosticResult(
      status: GitHubDiagnosticStatus.unexpectedError,
      httpStatus: status,
      message: 'پاسخ غیرمنتظره از GitHub دریافت شد (HTTP $status).',
    );
  }

  static String describeResponse(http.Response response) =>
      _resultForResponse(response).message;

  static String describeException(Object error) {
    if (error is TimeoutException) {
      return 'پاسخ GitHub در زمان تعیین‌شده نرسید؛ اتصال کند یا مسدود است. (Timeout)';
    }
    if (error is HandshakeException) {
      return 'خطای امن‌سازی TLS هنگام اتصال به GitHub رخ داد؛ تاریخ/ساعت دستگاه و گواهی شبکه را بررسی کن.';
    }
    if (error is SocketException) {
      final details = error.message.toLowerCase();
      if (details.contains('dns') ||
          details.contains('lookup') ||
          details.contains('address')) {
        return 'خطای DNS: نشانی api.github.com پیدا نشد. DNS یا اینترنت دستگاه را بررسی کن.';
      }
      return 'اتصال شبکه به GitHub برقرار نشد؛ اینترنت، VPN یا محدودیت شبکه را بررسی کن.';
    }
    if (error is http.ClientException) {
      final details = error.message.toLowerCase();
      if (details.contains('dns') || details.contains('lookup') || details.contains('address')) {
        return 'خطای DNS: نشانی api.github.com پیدا نشد. DNS یا اینترنت دستگاه را بررسی کن.';
      }
      if (details.contains('tls') || details.contains('handshake') || details.contains('certificate')) {
        return 'خطای امن‌سازی TLS هنگام اتصال به GitHub رخ داد؛ تاریخ/ساعت دستگاه و گواهی شبکه را بررسی کن.';
      }
      return 'ارتباط HTTP با GitHub قطع شد؛ اینترنت یا محدودیت شبکه را بررسی کن.';
    }
    return 'خطای ارتباطی پیش‌بینی‌نشده رخ داد (${error.runtimeType}). توکن نمایش داده نشده است.';
  }
}

Map<String, dynamic>? _decodeObject(String body) {
  try {
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}
