import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/calls/audio_devices.dart';
import '../../../../core/config/app_microphone.dart';
import '../../../../core/media/opus_ogg_encoder.dart';
import '../../../../core/media/voice_audio_controller.dart';
import '../../../../core/storage/token_storage.dart';
import '../../../../core/utils/haptics.dart';
import '../../../../core/utils/screen_wake.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/custom_notification.dart';

class VoiceRecordController {
  VoiceRecordController({
    required this.contextOf,
    required this.isMounted,
    required this.myId,
    required this.onRecorded,
  });

  final BuildContext Function() contextOf;
  final bool Function() isMounted;
  final int Function() myId;
  final Future<void> Function(File file, int durationMs, List<double> amps)
  onRecorded;

  static const int minMs = 800;
  static const double cancelThreshold = 110;
  static const double _lockThreshold = 90;

  AudioRecorder? _recorder;
  final ValueNotifier<bool> _isRecording = ValueNotifier(false);
  final ValueNotifier<int> _elapsedMs = ValueNotifier(0);
  final ValueNotifier<double> _cancelDrag = ValueNotifier(0);
  final ValueNotifier<double> _amplitude = ValueNotifier(0);
  final ValueNotifier<int> _waveRev = ValueNotifier(0);
  final ValueNotifier<bool> _locked = ValueNotifier(false);
  final ValueNotifier<double> _lockDrag = ValueNotifier(0);
  final Stopwatch _stopwatch = Stopwatch();
  final List<double> _amps = [];
  Timer? _timer;
  StreamSubscription<Amplitude>? _ampSub;
  bool _cancelled = false;
  bool _stopRequested = false;
  bool _starting = false;
  bool _pendingLock = false;
  bool _stopping = false;
  bool _disposed = false;

  bool get busy => _starting || _stopping || _isRecording.value;
  bool _transcode = false;
  String? _recordingPath;
  int? _recordingAccount;
  int? _recordingEpoch;
  static Future<AndroidAudioSource>? _source;

  static void warmUp() {
    if (!Platform.isAndroid) return;
    _source ??= _audioSource();
    unawaited(OpusOggEncoder.ensureAvailable());
  }

  bool get _sameAccount =>
      _recordingAccount == myId() &&
      _recordingEpoch == TokenStorage.accountEpoch;

  ValueListenable<bool> get isRecording => _isRecording;
  ValueListenable<int> get elapsedMs => _elapsedMs;
  ValueListenable<double> get cancelDrag => _cancelDrag;
  ValueListenable<double> get amplitude => _amplitude;
  ValueListenable<int> get waveRev => _waveRev;
  ValueListenable<bool> get locked => _locked;
  ValueListenable<double> get lockDrag => _lockDrag;
  List<double> get amps => _amps;

  static Future<InputDevice?> _preferredInput(AudioRecorder rec) async {
    final id = AppMicrophone.deviceId;
    if (id == null) return null;
    try {
      final mics = await AudioDevices.microphones();
      final label = mics
          .where((m) => m.id == id)
          .map((m) => m.label.toLowerCase())
          .firstOrNull;
      final inputs = await rec.listInputDevices();
      return inputs.where((d) => d.id == id).firstOrNull ??
          (label == null || label.isEmpty
              ? null
              : inputs.where((d) {
                  final other = d.label.toLowerCase();
                  if (other.isEmpty) return false;
                  return other == label ||
                      other.contains(label) ||
                      label.contains(other);
                }).firstOrNull);
    } catch (_) {
      return null;
    }
  }

  static Future<AndroidAudioSource> _audioSource() async {
    if (!Platform.isAndroid) return AndroidAudioSource.defaultSource;
    try {
      const channel = MethodChannel('ru.komet.app/voice_input');
      if (await channel.invokeMethod<bool>('supportsUnprocessed') == true) {
        return AndroidAudioSource.unprocessed;
      }
    } on PlatformException {
      return AndroidAudioSource.voiceRecognition;
    } on MissingPluginException {
      return AndroidAudioSource.voiceRecognition;
    }
    return AndroidAudioSource.voiceRecognition;
  }

  Future<void> start() async {
    if (_disposed || busy) return;
    _starting = true;
    _pendingLock = false;
    _cancelled = false;
    try {
      await _start();
    } finally {
      _starting = false;
      _pendingLock = false;
    }
  }

  Future<void> _start() async {
    if (_isRecording.value || myId() == 0) return;
    _recordingAccount = myId();
    _recordingEpoch = TokenStorage.accountEpoch;
    _stopRequested = false;
    final rec = _recorder ??= AudioRecorder();
    try {
      final AudioEncoder encoder;
      final String ext;
      // Предпочитаем собственный кодер (libopus → Ogg/Opus): его формат сервер
      // гарантированно принимает. Нативный Opus от record (напр. на Android)
      // CDN не дообрабатывает — остаётся attachment.not.ready.
      if (await OpusOggEncoder.ensureAvailable() &&
          await rec.isEncoderSupported(AudioEncoder.wav)) {
        encoder = AudioEncoder.wav;
        ext = 'wav';
        _transcode = true;
      } else if (await rec.isEncoderSupported(AudioEncoder.opus)) {
        encoder = AudioEncoder.opus;
        ext = 'ogg';
        _transcode = false;
      } else {
        _notify((l10n) => l10n.voiceRecordUnsupported);
        return;
      }
      if (!await rec.hasPermission()) {
        _notify((l10n) => l10n.voiceRecordNoMicAccess);
        return;
      }
      final (dir, device, source) = await (
        getTemporaryDirectory(),
        _preferredInput(rec),
        _source ??= _audioSource(),
      ).wait;
      if (_stopRequested || _disposed || !_sameAccount) return;
      final nonce = Random.secure().nextInt(1 << 32);
      final path = p.join(
        dir.path,
        'voice_${DateTime.now().microsecondsSinceEpoch}_$nonce.$ext',
      );
      _amps.clear();
      VoiceAudioController.pauseActive();
      _recordingPath = path;
      await rec.start(
        RecordConfig(
          encoder: encoder,
          numChannels: 1,
          sampleRate: 48000,
          device: device,
          androidConfig: AndroidRecordConfig(
            audioSource: source,
            manageBluetooth: device != null,
          ),
        ),
        path: path,
      );
      if (_disposed || !isMounted() || !_sameAccount || _stopRequested) {
        _recordingPath = null;
        try {
          await rec.cancel();
        } catch (_) {}
        return;
      }
      _stopwatch
        ..reset()
        ..start();
      _elapsedMs.value = 0;
      _cancelDrag.value = 0;
      _locked.value = _pendingLock;
      _lockDrag.value = 0;
      _isRecording.value = true;
      unawaited(ScreenWake.instance.acquire(this));
      FocusManager.instance.primaryFocus?.unfocus();
      Haptics.send();
      _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        _elapsedMs.value = _stopwatch.elapsedMilliseconds;
      });
      _ampSub = rec.onAmplitudeChanged(const Duration(milliseconds: 70)).listen(
        (amp) {
          final norm = ((amp.current + 45) / 45).clamp(0.0, 1.0);
          _amps.add(norm);
          _amplitude.value = norm;
          _waveRev.value++;
        },
      );
    } catch (_) {
      if (_recordingPath != null) {
        _recordingPath = null;
        _timer?.cancel();
        try {
          await rec.cancel();
        } catch (_) {}
      }
      if (_disposed) return;
      _isRecording.value = false;
      unawaited(ScreenWake.instance.release(this));
      _notify((l10n) => l10n.voiceRecordStartFailed);
    }
  }

  void handleDrag(Offset offsetFromOrigin) {
    if (_disposed || _stopping || _locked.value) return;
    if (!_isRecording.value) {
      if (_starting &&
          !_stopRequested &&
          offsetFromOrigin.dy <= -_lockThreshold) {
        _pendingLock = true;
      }
      return;
    }

    final lock = (-offsetFromOrigin.dy / _lockThreshold).clamp(0.0, 1.0);
    _lockDrag.value = lock;
    if (lock >= 1.0) {
      _locked.value = true;
      _lockDrag.value = 0;
      _cancelDrag.value = 0;
      Haptics.send();
      return;
    }

    final drag = (-offsetFromOrigin.dx / cancelThreshold).clamp(0.0, 1.0);
    _cancelDrag.value = drag;
    if (drag >= 1.0 && !_cancelled) {
      _cancelled = true;
      Haptics.error();
      stop(cancel: true);
    }
  }

  void handleEnd() {
    if (_disposed || _locked.value || _pendingLock) return;
    stop(cancel: false);
  }

  Future<void> stop({required bool cancel}) async {
    if (_disposed || _stopping) return;
    if (!_isRecording.value) {
      if (_starting) {
        _stopRequested = true;
        _cancelled |= cancel;
      }
      return;
    }
    _stopping = true;
    try {
      await _finish(cancel);
    } finally {
      _stopping = false;
    }
  }

  Future<void> _finish(bool cancel) async {
    final rec = _recorder;
    if (rec == null) {
      _isRecording.value = false;
      unawaited(ScreenWake.instance.release(this));
      return;
    }

    _timer?.cancel();
    _timer = null;
    await _ampSub?.cancel();
    _ampSub = null;
    if (_disposed) return;
    _stopwatch.stop();
    final elapsed = _stopwatch.elapsedMilliseconds;
    _isRecording.value = false;
    unawaited(ScreenWake.instance.release(this));
    _cancelDrag.value = 0;
    _amplitude.value = 0;
    _locked.value = false;
    _lockDrag.value = 0;

    String? path;
    try {
      path = await rec.stop();
    } catch (_) {}
    final amps = List<double>.from(_amps);
    _amps.clear();

    final shouldCancel =
        _disposed || !_sameAccount || cancel || _cancelled || elapsed < minMs;
    final expected = _recordingPath;
    _recordingPath = null;
    if (shouldCancel ||
        expected == null ||
        path == null ||
        !p.equals(expected, path)) {
      if (expected != null) {
        try {
          await File(expected).delete();
        } catch (_) {}
      }
      if (!shouldCancel) _notify((l10n) => l10n.voiceRecordEncodeFailed);
      return;
    }

    var file = File(expected);
    var durationMs = elapsed;
    if (_transcode) {
      final ogg = await _transcodeWavToOgg(file);
      if (ogg == null) {
        _notify((l10n) => l10n.voiceRecordEncodeFailed);
        return;
      }
      file = ogg.file;
      durationMs = ogg.durationMs;
    }
    if (_disposed || !isMounted() || !_sameAccount) {
      try {
        await file.delete();
      } catch (_) {}
      return;
    }
    await onRecorded(file, durationMs, amps);
  }

  void _notify(String Function(AppLocalizations l10n) message) {
    if (!isMounted()) return;
    final context = contextOf();
    showCustomNotification(context, message(AppLocalizations.of(context)!));
  }

  Future<({File file, int durationMs})?> _transcodeWavToOgg(File wav) async {
    try {
      final ogg = await OpusOggEncoder.encodeRecording(wav.path);
      if (ogg == null) return null;
      final oggPath = '${wav.path.substring(0, wav.path.length - 3)}ogg';
      final out = File(oggPath);
      await out.writeAsBytes(ogg.bytes, flush: true);
      return (file: out, durationMs: ogg.durationMs);
    } catch (_) {
      return null;
    } finally {
      try {
        await wav.delete();
      } catch (_) {}
    }
  }

  void dispose() {
    _disposed = true;
    unawaited(ScreenWake.instance.release(this));
    _timer?.cancel();
    _ampSub?.cancel();
    _recorder?.dispose();
    _isRecording.dispose();
    _elapsedMs.dispose();
    _cancelDrag.dispose();
    _amplitude.dispose();
    _waveRev.dispose();
    _locked.dispose();
    _lockDrag.dispose();
  }
}
