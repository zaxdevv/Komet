import 'dart:io';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/cache/cache_janitor.dart';
import 'package:komet/core/config/app_cache_limit.dart';
import 'package:komet/core/media/voice_audio_controller.dart';
import 'package:komet/core/utils/media_cache.dart';
import 'package:komet/core/utils/media_cache_names.dart';
import 'package:komet/models/attachment.dart';

void main() {
  test(
    'audio links survive persistence and invalid ids do not share files',
    () {
      final audio = AudioAttachment.fromMap({
        'audioId': '12',
        'fileUrl': 'https://media.example/voice',
        'token': 'sample',
        'wave': [4, 6, 8],
      });
      final cached = AudioAttachment.fromMap(audio.toMap());
      expect(cached.playbackUrl, 'https://media.example/voice');
      expect(cached.audioId, 12);
      expect(cached.audioToken, audio.audioToken);
      expect(cached.waveform, audio.waveform);
      expect(
        const AudioAttachment(
          fileUrl: ' ',
          baseUrl: 'https://media.example/file',
        ).playbackUrl,
        'https://media.example/file',
      );
      String key(int account, int chat, String message, int? id) =>
          voiceCacheName(
            accountId: account,
            chatId: chat,
            messageId: message,
            audioId: id,
          );
      expect(key(1, 2, '37', 0), key(1, 2, '37', null));
      expect({
        key(1, 2, '37', null),
        key(1, 2, '40', 37),
        key(1, 2, '41', 37),
        key(1, 3, '41', 37),
        key(2, 3, '41', 37),
        key(2, 3, '41', 38),
      }, hasLength(6));
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late HttpServer server;
  HttpOverrides? originalOverrides;
  Completer<void>? slowStarted;
  Completer<void>? releaseSlow;
  setUp(() async {
    originalOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    temp = await Directory.systemTemp.createTemp('komet-cache-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => temp.path,
        );
    MediaCache.resetForTesting();
    AppCacheLimit.current.value = 8;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/slow') {
        slowStarted!.complete();
        await releaseSlow!.future;
      }
      final size = request.uri.path == '/large' ? 16 : 4;
      request.response.contentLength = size;
      request.response.add(List.filled(size, 7));
      await request.response.close();
    });
  });
  tearDown(() async {
    HttpOverrides.global = originalOverrides;
    await server.close(force: true);
    MediaCache.resetForTesting();
    CacheJanitor.instance.resetForTesting();
    AppCacheLimit.current.value = AppCacheLimit.defaultValue;
    await temp.delete(recursive: true);
  });
  test(
    'immediate playback waits for local storage instead of the CDN',
    () async {
      final source = await File('${temp.path}/note').writeAsBytes([1, 2, 3]);
      final write = MediaCache.storeRecording('84.ogg', source);
      final ready = await MediaCache.existing('84.ogg');
      expect(await ready!.readAsBytes(), [1, 2, 3]);
      expect(ready.path, (await write)!.path);
    },
  );
  test('a cancelled play request cannot show a late download error', () async {
    final started = Completer<void>();
    final resolved = Completer<String?>();
    final audio = VoiceAudioController(
      cacheName: '56.ogg',
      fallbackDuration: const Duration(seconds: 1),
      resolveUrl: () {
        started.complete();
        return resolved.future;
      },
    );
    addTearDown(audio.dispose);
    final job = audio.play();
    await started.future;
    audio.pause();
    resolved.complete(null);
    await job;
    expect(audio.failure.value, VoiceAudioFailure.none);
    expect(audio.playing.value, isFalse);
  });
  test(
    'starting recording cancels playback still waiting for its file',
    () async {
      final started = Completer<void>();
      final resolved = Completer<String?>();
      final audio = VoiceAudioController(
        cacheName: 'voice_1_2_3_0.ogg',
        fallbackDuration: const Duration(seconds: 4),
        resolveUrl: () {
          started.complete();
          return resolved.future;
        },
      );
      addTearDown(audio.dispose);
      final job = audio.play();
      await started.future;
      VoiceAudioController.pauseActive();
      resolved.complete(null);
      await job;
      expect(audio.failure.value, VoiceAudioFailure.none);
      expect(audio.playing.value, isFalse);
    },
  );

  test(
    'a bound voice download waits for the session and sees a local send',
    () async {
      final waiting = Completer<void>();
      final agent = Completer<String?>();
      const name = 'voice_1_2_4_0.ogg';
      final audio = VoiceAudioController(
        cacheName: name,
        fallbackDuration: const Duration(seconds: 2),
        resolveUrl: () async =>
            'http://127.0.0.1:${server.port}/voice?srcAg=test',
        userAgentProvider: () {
          waiting.complete();
          return agent.future;
        },
      );
      addTearDown(audio.dispose);
      final prefetch = audio.prefetch();
      await waiting.future.timeout(const Duration(seconds: 3));
      expect(await MediaCache.existing(name), isNull);
      final source = await File('${temp.path}/pending').writeAsBytes([1, 2, 3]);
      await MediaCache.storeRecording(name, source);
      await prefetch.timeout(const Duration(seconds: 3));
      agent.complete('Synthetic/1 (Android)');
      expect(await (await MediaCache.existing(name))!.readAsBytes(), [1, 2, 3]);
      expect(audio.failure.value, VoiceAudioFailure.none);
    },
  );

  test('sent recording survives source cleanup and respects quota', () async {
    final source = File('${temp.path}/note');
    await source.writeAsBytes([1, 2, 3]);
    await MediaCache.storeRecording('42.ogg', source);
    await source.delete();
    expect(await (await MediaCache.existing('42.ogg'))!.readAsBytes(), [
      1,
      2,
      3,
    ]);
    expect(MediaCache.presence('42.ogg').value, isTrue);
    await source.writeAsBytes(List.filled(12, 0));
    expect(await MediaCache.storeRecording('video_42.mp4', source), isNull);
    expect(await MediaCache.existing('video_42.mp4'), isNull);
  });
  test(
    'rejects a file larger than the cache quota without a dangling path',
    () async {
      final file = await MediaCache.getOrDownload(
        'oversize',
        'http://127.0.0.1:${server.port}/large',
      );
      expect(file, isNull);
      expect(await MediaCache.existing('oversize'), isNull);
    },
  );
  test('a late download cannot overwrite the recording just sent', () async {
    slowStarted = Completer<void>();
    releaseSlow = Completer<void>();
    final job = MediaCache.getOrDownload(
      '34.ogg',
      'http://127.0.0.1:${server.port}/slow',
    );
    await slowStarted!.future;
    final source = await File('${temp.path}/note').writeAsBytes([1, 2, 3]);
    await MediaCache.storeRecording('34.ogg', source);
    releaseSlow!.complete();
    expect(await (await job)!.readAsBytes(), [1, 2, 3]);
  });

  test('cache clear prevents a pending download from reappearing', () async {
    slowStarted = Completer<void>();
    releaseSlow = Completer<void>();
    final job = MediaCache.getOrDownload(
      'pending',
      'http://127.0.0.1:${server.port}/slow',
    );
    await slowStarted!.future;
    await MediaCache.clear();
    releaseSlow!.complete();
    expect(await job, isNull);
    expect(await MediaCache.existing('pending'), isNull);
  });

  test(
    'returns the new file when pinned files already exceed the quota',
    () async {
      final pinned = await MediaCache.fileFor(MediaCache.keptName('synthetic'));
      await pinned.writeAsBytes(List.filled(16, 1));
      final file = await MediaCache.getOrDownload(
        'new',
        'http://127.0.0.1:${server.port}/small',
      );
      expect(file, isNotNull);
      expect(await file!.readAsBytes(), [7, 7, 7, 7]);
      expect(await pinned.exists(), isTrue);
    },
  );
}
