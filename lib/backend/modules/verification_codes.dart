import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../api.dart';
import 'links.dart';
import 'webapp.dart';

abstract final class VerificationCodes {
  static const botLink = 'https://max.ru/verificationcodes_bot';
  static const _maxResponseBytes = 256 * 1024;

  static bool _secure(Uri uri) =>
      uri.scheme == 'https' && uri.port == 443 && uri.userInfo.isEmpty;

  static bool trustedOrigin(Uri uri) =>
      _secure(uri) &&
      (uri.host == 'max.ru' ||
          uri.host.endsWith('.max.ru') ||
          uri.host == 'oneme.ru' ||
          uri.host.endsWith('.oneme.ru'));

  static bool matchesBot(ResolvedLink? resolved, int botId, int accountId) {
    if (botId <= 0 || accountId <= 0 || botId == accountId) return false;
    return switch (resolved) {
      ResolvedUser(:final contact) => contact['id'] == botId,
      ResolvedChat(:final chat) =>
        chat['type'] == 'DIALOG' && chat['id'] == (accountId ^ botId),
      _ => false,
    };
  }

  static Future<bool> isLaunch(
    Api api,
    WebAppLaunch launch,
    int accountId,
  ) async {
    final uri = Uri.tryParse(launch.url);
    if (uri == null || !trustedOrigin(uri)) return false;
    try {
      final resolved = await LinkModule.resolve(
        api,
        botLink,
      ).timeout(const Duration(seconds: 5));
      return matchesBot(resolved, launch.botId, accountId);
    } catch (_) {
      return false;
    }
  }

  static bool permitsVerification(Uri uri) =>
      _secure(uri) &&
      !uri.hasFragment &&
      (trustedOrigin(uri) || uri.host == 'idgw.mobileid.mts.ru');

  static Future<Map<String, dynamic>?> verify(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !permitsVerification(uri)) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      return await _read(client, uri).timeout(const Duration(seconds: 15));
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, dynamic>?> _read(HttpClient client, Uri uri) async {
    for (var hop = 0; hop <= 3; hop++) {
      if (!permitsVerification(uri)) return null;
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close();
      if (response.isRedirect) {
        final next = response.headers.value(HttpHeaders.locationHeader);
        if (next == null) return null;
        uri = uri.resolve(next);
        continue;
      }
      if (response.contentLength > _maxResponseBytes) return null;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > _maxResponseBytes) return null;
        bytes.add(chunk);
      }
      final contentType = response.headers.contentType;
      return {
        'statusCode': response.statusCode,
        'headers': {
          if (contentType != null) 'content-type': contentType.toString(),
        },
        'data': base64Encode(bytes.takeBytes()),
      };
    }
    return null;
  }
}
