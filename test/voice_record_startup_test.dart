import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/media/voice_audio_controller.dart';
import 'package:komet/core/utils/haptics.dart';
import 'package:komet/core/utils/media_cache.dart';
import 'package:komet/frontend/screens/chats/chat/voice_record_controller.dart';
import 'package:record/record.dart';

class _Recorder extends Fake implements RecordPlatform {
  final started = Completer<void>();
  final ready = Completer<void>();
  String? path;
  bool cancelled = false;

  @override
  Future<void> create(String recorderId) async {}

  @override
  Future<void> dispose(String recorderId) async {}

  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;

  @override
  Future<bool> isEncoderSupported(
    String recorderId,
    AudioEncoder encoder,
  ) async => encoder == AudioEncoder.opus;

  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();

  @override
  Future<void> start(
    String recorderId,
    RecordConfig config, {
    required String path,
  }) async {
    this.path = path;
    expect(await File(path).exists(), isFalse);
    started.complete();
    await ready.future;
  }

  @override
  Future<void> cancel(String recorderId) async {
    cancelled = true;
  }

  @override
  Future<bool> isRecording(String recorderId) async => true;

  @override
  Future<Amplitude> getAmplitude(String recorderId) async =>
      Amplitude(current: -22, max: -15);

  @override
  Future<String?> stop(String recorderId) async {
    await File(path!).writeAsBytes([1, 4, 9]);
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Recorder recorder;
  late VoiceRecordController controller;
  late Directory temp;
  late List<File> sent;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('synthetic_voice_');
    final platform = RecordPlatform.instance;
    final haptics = Haptics.enabled;
    recorder = _Recorder();
    RecordPlatform.instance = recorder;
    Haptics.enabled = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => temp.path);
    MediaCache.resetForTesting();
    sent = [];
    controller = VoiceRecordController(
      contextOf: () => throw StateError('unexpected recording error'),
      isMounted: () => true,
      myId: () => 7,
      onRecorded: (file, _, _) async => sent.add(file),
    );
    addTearDown(() async {
      controller.dispose();
      await Future<void>.delayed(Duration.zero);
      RecordPlatform.instance = platform;
      Haptics.enabled = haptics;
      MediaCache.resetForTesting();
      messenger.setMockMethodCallHandler(channel, null);
      await temp.delete(recursive: true);
    });
  });

  test(
    'release before the microphone is ready cancels the recording',
    () async {
      final starting = controller.start();
      await recorder.started.future.timeout(const Duration(seconds: 3));
      controller.handleEnd();
      recorder.ready.complete();
      await starting;
      expect(recorder.cancelled, isTrue);
      expect(controller.busy, isFalse);
      expect(sent, isEmpty);
    },
  );

  test(
    'a fresh locked recording cancels pending voice playback and sends only its own file',
    () async {
      final old = await File(
        '${temp.path}/voice_1.ogg',
      ).writeAsBytes([8, 8, 8]);
      final waiting = Completer<void>();
      final reply = Completer<String?>();
      final audio = VoiceAudioController(
        cacheName: 'voice_7_2_1_0.ogg',
        fallbackDuration: const Duration(seconds: 4),
        resolveUrl: () {
          waiting.complete();
          return reply.future;
        },
      );
      addTearDown(audio.dispose);
      final playing = audio.play();
      await waiting.future.timeout(const Duration(seconds: 3));
      final starting = controller.start();
      await recorder.started.future.timeout(const Duration(seconds: 3));
      controller.handleDrag(const Offset(0, -120));
      controller.handleEnd();
      recorder.ready.complete();
      await starting;
      expect(controller.locked.value, isTrue);
      reply.complete(null);
      await playing;
      expect(audio.failure.value, VoiceAudioFailure.none);
      expect(audio.playing.value, isFalse);
      await Future<void>.delayed(
        const Duration(milliseconds: VoiceRecordController.minMs + 50),
      );
      await controller.stop(cancel: false);
      expect(sent.single.path, recorder.path);
      expect(await sent.single.readAsBytes(), [1, 4, 9]);
      expect(await old.readAsBytes(), [8, 8, 8]);
    },
  );
}
