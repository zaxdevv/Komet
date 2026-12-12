import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:komet/backend/modules/links.dart';
import 'package:komet/backend/modules/verification_codes.dart';
import 'package:komet/core/storage/token_storage.dart';
import 'package:komet/frontend/screens/webapp/web_app_bridge.dart';
import 'package:komet/frontend/screens/webapp/web_app_origin_policy.dart';
import 'package:komet/models/attachment.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const bot = 17;
  const account = 51;
  const method = 'WebAppVerifyMobileId';
  const request = '{"requestId":"sample","url":"https://operator.test/check"}';
  final origin = Uri.parse('https://mini.example/app');

  test(
    'only the resolved bot or its direct chat matches the active account',
    () {
      bool matches(ResolvedLink? resolved) =>
          VerificationCodes.matchesBot(resolved, bot, account);
      expect(matches(const ResolvedUser({'id': bot})), isTrue);
      expect(
        matches(const ResolvedUser({'id': 42, 'name': 'sample'})),
        isFalse,
      );
      expect(
        matches(
          const ResolvedChat({'id': bot ^ account, 'type': 'DIALOG'}, null),
        ),
        isTrue,
      );
      expect(
        matches(
          const ResolvedChat({'id': bot ^ account, 'type': 'CHAT'}, null),
        ),
        isFalse,
      );
      expect(matches(null), isFalse);
    },
  );

  test(
    'rejects unknown domains, user info and nonstandard ports before I/O',
    () async {
      final host = Uri.parse(VerificationCodes.botLink).host;
      expect(
        VerificationCodes.trustedOrigin(Uri.https('synthetic.$host', '/')),
        isTrue,
      );
      for (final url in [
        'http://synthetic.$host/path',
        'https://$host.example/path',
        'https://evil$host/path',
        'https://name@$host/path',
        'https://$host:8443/path',
        'https://127.0.0.1/path',
        'file:///path',
      ]) {
        expect(VerificationCodes.permitsVerification(Uri.parse(url)), isFalse);
        expect(await VerificationCodes.verify(url), isNull);
      }
    },
  );

  test('whitespace payload does not erase the launch parameter', () {
    const button = InlineKeyboardButton(
      type: 'OPEN_APP',
      text: 'sample',
      payload: '  ',
      webApp: 'https://mini.example/app?startapp=synthetic%2Btest',
    );
    expect(button.startParam, 'synthetic+test');
  });

  late WebAppBridge bridge;
  late List<(String, Map<String, dynamic>, bool)> replies;
  late Completer<bool> consent;
  late Completer<void> prompt;
  late int requests;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TokenStorage.setActiveAccount(account);
    consent = Completer<bool>();
    prompt = Completer<void>();
    replies = [];
    requests = 0;
    bridge = WebAppBridge(
      botId: bot,
      accountId: account,
      entryPoint: WebAppEntryPoint.inlineButton,
      contextResolver: () => null,
      viewportResolver: () => const Size(350, 600),
      onClose: () => fail('unrelated private event'),
      onRestart: () {},
      originPolicy: WebAppOriginPolicy(origin.toString()),
      confirmMobileId: () {
        prompt.complete();
        return consent.future;
      },
      mobileIdVerifier: (url) async {
        requests++;
        return {'statusCode': 200, 'data': 'c2FtcGxl'};
      },
      emitter: (name, data, private) => replies.add((
        name,
        jsonDecode(data) as Map<String, dynamic>,
        private,
      )),
    )..documentStarted(origin);
  });
  tearDown(() => bridge.dispose());

  test(
    'private verification needs consent and no other private method is enabled',
    () async {
      await bridge.handleEvent('WebAppClose', '{}', true);
      final job = bridge.handleEvent(method, request, true);
      await prompt.future;
      expect(requests, 0);
      await bridge.handleEvent(method, request, true);
      expect(replies.single.$2['error']['code'], endsWith('.busy'));
      consent.complete(true);
      await job;
      expect(requests, 1);
      expect(replies.last.$1, method);
      expect(replies.last.$2['statusCode'], 200);
      expect(replies.last.$3, isTrue);
    },
  );

  test('cancellation never makes a request', () async {
    consent.complete(false);
    await bridge.handleEvent(method, request, false);
    expect(requests, 0);
    expect(replies.single.$2['error']['code'], endsWith('.cancelled'));
  });

  for (final change in ['account', 'reload', 'dispose']) {
    test('a pending dialog cannot authorize after $change', () async {
      final job = bridge.handleEvent(method, request, true);
      await prompt.future;
      switch (change) {
        case 'account':
          await TokenStorage.setActiveAccount(account + 1);
        case 'reload':
          bridge.documentStarted(origin);
        case 'dispose':
          bridge.dispose();
      }
      consent.complete(true);
      await job;
      expect(requests, 0);
      expect(replies, isEmpty);
    });
  }
}
