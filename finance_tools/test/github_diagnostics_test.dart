import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:sadi_finance_tools/github_diagnostics.dart';

void main() {
  group('GitHubDiagnostics', () {
    test('confirms identity, repository and issue-list read access without writing', () async {
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path == '/user') {
          return http.Response('{"login":"test-user"}', 200);
        }
        if (request.url.path == '/repos/sadilo2048-prog/sadi-finance') {
          return http.Response('{"full_name":"sadilo2048-prog/sadi-finance"}', 200);
        }
        if (request.url.path == '/repos/sadilo2048-prog/sadi-finance/issues') {
          return http.Response('[]', 200);
        }
        return http.Response('not found', 404);
      });

      final result = await GitHubDiagnostics(client: client).check(token: 'test-token');

      expect(result.isConnected, isTrue);
      expect(result.username, 'test-user');
      expect(result.message, contains('مجوز Issues write'));
      expect(requests, ['/user', '/repos/sadilo2048-prog/sadi-finance',
        '/repos/sadilo2048-prog/sadi-finance/issues']);
    });

    test('classifies invalid token response', () async {
      final client = MockClient((_) async => http.Response('{"message":"Bad credentials"}', 401));
      final result = await GitHubDiagnostics(client: client).check(token: 'bad-token');
      expect(result.status, GitHubDiagnosticStatus.invalidToken);
      expect(result.httpStatus, 401);
    });

    test('classifies forbidden repository access', () async {
      final client = MockClient((request) async => request.url.path == '/user'
          ? http.Response('{"login":"test-user"}', 200)
          : http.Response('{"message":"Resource not accessible by personal access token"}', 403));
      final result = await GitHubDiagnostics(client: client).check(token: 'test-token');
      expect(result.status, GitHubDiagnosticStatus.forbidden);
    });

    test('distinguishes rate limiting from permission denial', () async {
      final client = MockClient((request) async => request.url.path == '/user'
          ? http.Response('{"login":"test-user"}', 200)
          : http.Response('{"message":"API rate limit exceeded"}', 403,
              headers: {'x-ratelimit-remaining': '0'}));
      final result = await GitHubDiagnostics(client: client).check(token: 'test-token');
      expect(result.status, GitHubDiagnosticStatus.rateLimited);
    });

    test('classifies missing repository access', () async {
      final client = MockClient((request) async => request.url.path == '/user'
          ? http.Response('{"login":"test-user"}', 200)
          : http.Response('{"message":"Not Found"}', 404));
      final result = await GitHubDiagnostics(client: client).check(token: 'test-token');
      expect(result.status, GitHubDiagnosticStatus.repositoryNotFound);
    });

    test('classifies GitHub server failures', () async {
      final client = MockClient((request) async => request.url.path == '/user'
          ? http.Response('{"login":"test-user"}', 200)
          : http.Response('{"message":"Server Error"}', 503));
      final result = await GitHubDiagnostics(client: client).check(token: 'test-token');
      expect(result.status, GitHubDiagnosticStatus.serverUnavailable);
    });

    test('classifies socket, TLS and timeout exceptions distinctly', () {
      expect(GitHubDiagnostics.describeException(const SocketException('DNS lookup failed')),
          contains('DNS'));
      expect(GitHubDiagnostics.describeException(HandshakeException('certificate failure')),
          contains('TLS'));
      expect(GitHubDiagnostics.describeException(http.ClientException('Failed host lookup: api.github.com')), contains('DNS'));
      expect(GitHubDiagnostics.describeException(http.ClientException('TLS handshake certificate failure')), contains('TLS'));
      expect(GitHubDiagnostics.describeException(TimeoutException('timed out')),
          contains('زمان'));
    });

    test('returns a network diagnostic when the HTTP client throws a socket error', () async {
      final client = MockClient((_) async => throw const SocketException('Failed host lookup'));
      final result = await GitHubDiagnostics(client: client).check(token: 'test-token');
      expect(result.status, GitHubDiagnosticStatus.networkError);
      expect(result.message, contains('DNS'));
    });

    test('returns a timeout diagnostic when GitHub does not respond in time', () async {
      final client = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return http.Response('{"login":"test-user"}', 200);
      });
      final result = await GitHubDiagnostics(
        client: client,
        timeout: const Duration(milliseconds: 1),
      ).check(token: 'test-token');
      expect(result.status, GitHubDiagnosticStatus.timeout);
    });

    test('rejects empty token without making a request', () async {
      var called = false;
      final client = MockClient((_) async {
        called = true;
        return http.Response('', 200);
      });
      final result = await GitHubDiagnostics(client: client).check(token: '  ');
      expect(result.status, GitHubDiagnosticStatus.missingToken);
      expect(called, isFalse);
    });
  });
}
