import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kolibri/kolibri.dart';
import 'package:komet/backend/api.dart';
import 'package:komet/backend/modules/upload_service.dart';
import 'package:komet/core/storage/token_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Connection extends Fake implements KolibriSession {}

class _Api extends Fake implements Api {
  @override
  int connectionGeneration = 1;
  @override
  int sessionEpoch = 0;
  @override
  KolibriSession? session;
  @override
  SessionState state = SessionState.connecting;
  final login = Completer<void>();
  @override
  Future<void> waitForMediaSession() => login.future;
  void finishLogin() {
    session = _Connection();
    sessionEpoch++;
    state = SessionState.online;
    login.complete();
  }
}

void main() {
  late _Api api;
  late UploadSession upload;
  late Completer<void> cancel;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TokenStorage.setActiveAccount(7);
    api = _Api();
    upload = UploadSession(api, 7);
    cancel = Completer<void>();
  });

  test(
    'an upload made during startup binds to the first ready session',
    () async {
      final ready = upload.prepare(cancel);
      expect(upload.ensureCurrent, throwsA(isA<UploadFailure>()));
      api.finishLogin();
      await ready;
      upload.ensureCurrent();
      api.sessionEpoch++;
      expect(upload.ensureCurrent, throwsA(isA<UploadFailure>()));
    },
  );

  test('a different connection cannot inherit a pending upload', () async {
    final ready = upload.prepare(cancel);
    api.connectionGeneration++;
    api.finishLogin();
    await expectLater(ready, throwsA(isA<UploadFailure>()));
  });

  test('switching away and back invalidates a pending upload', () async {
    final ready = upload.prepare(cancel);
    await TokenStorage.setActiveAccount(8);
    await TokenStorage.setActiveAccount(7);
    api.finishLogin();
    await expectLater(ready, throwsA(isA<UploadFailure>()));
  });

  test('cancellation wins without waiting for login', () async {
    final ready = upload.prepare(cancel);
    cancel.complete();
    await expectLater(ready, throwsA(isA<UploadCancelled>()));
    api.finishLogin();
    expect(upload.ensureCurrent, throwsA(isA<UploadFailure>()));
  });

  test('login failure never authorizes an upload', () async {
    final ready = upload.prepare(cancel);
    api.login.completeError(StateError('offline'));
    await expectLater(ready, throwsStateError);
    expect(upload.ensureCurrent, throwsA(isA<UploadFailure>()));
  });
}
