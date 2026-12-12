import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/media/opus_ogg_encoder.dart';
import 'package:komet/core/media/opus_ogg_index.dart';
import 'package:opus_dart/opus_dart.dart';

Uint8List _wave(int samples) {
  final length = samples * 2;
  final bytes = Uint8List(44 + length)
    ..setAll(0, 'RIFF'.codeUnits)
    ..setAll(8, 'WAVEfmt '.codeUnits)
    ..setAll(36, 'data'.codeUnits);
  ByteData.sublistView(bytes)
    ..setUint32(4, length + 36, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, 48000, Endian.little)
    ..setUint32(28, 96000, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(40, length, Endian.little);
  return bytes;
}

void main() {
  setUpAll(() {
    if (Platform.isWindows) {
      DynamicLibrary.open(File('windows/opus/opus.dll').absolute.path);
    }
  });
  test(
    'short low-frequency bursts survive encoding through the last sample',
    () async {
      const rate = 48000;
      const length = rate * 2;
      final wave = _wave(length);
      final input = Int16List.sublistView(wave, 44);
      for (var i = 0; i < length; i++) {
        if (i < rate - 2400 || (i > rate + 2400 && i < length - 3840)) continue;
        final phase = 2 * math.pi * i / rate;
        input[i] =
            (12500 * math.sin(120 * phase) + 3900 * math.sin(610 * phase))
                .round();
      }
      final encoded = (await OpusOggEncoder.wavToOggOpus(wave))!.bytes;
      final data = ByteData.sublistView(encoded);
      final decoder = SimpleOpusDecoder(sampleRate: rate, channels: 1);
      addTearDown(decoder.destroy);
      final decoded = <int>[];
      var skip = 0;
      var end = 0;
      var offset = 0;
      var page = 0;
      while (offset < encoded.length) {
        final count = encoded[offset + 26];
        var cursor = offset + 27 + count;
        var start = cursor;
        for (var i = 0; i < count; i++) {
          final size = encoded[offset + 27 + i];
          cursor += size;
          if (size == 255) continue;
          if (page == 0) skip = data.getUint16(start + 10, Endian.little);
          if (page >= 2) {
            decoded.addAll(
              decoder.decode(
                input: Uint8List.sublistView(encoded, start, cursor),
              ),
            );
          }
          start = cursor;
        }
        end = data.getInt64(offset + 6, Endian.little);
        if (cursor < encoded.length) expect(end, decoded.length);
        offset = cursor;
        page++;
      }
      expect(end - skip, length);
      expect(decoded.length, greaterThanOrEqualTo(end));
      for (final (start, stop) in [
        (rate - 2400, rate + 2400),
        (length - 312, length),
      ]) {
        var energy = 0.0;
        var error = 0.0;
        for (var i = start; i < stop; i++) {
          final delta = input[i] - decoded[i + skip];
          energy += input[i] * input[i];
          error += delta * delta;
        }
        expect(error / energy, lessThan(0.08));
      }
    },
    skip: !Platform.isWindows,
  );

  test(
    'rejects incompatible PCM instead of playing it at the wrong speed',
    () async {
      for (final (offset, value) in [(20, 3), (22, 2), (24, 44100), (34, 8)]) {
        final bytes = _wave(960);
        ByteData.sublistView(bytes).setUint16(offset, value, Endian.little);
        expect(await OpusOggEncoder.wavToOggOpus(bytes), isNull);
      }
    },
    skip: !Platform.isWindows,
  );

  test(
    'background encoding preserves the duration of a mono PCM recording',
    () async {
      final directory = await Directory.systemTemp.createTemp('komet-voice-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/voice.wav');
      const seconds = 12;
      final bytes = _wave(seconds * 48000);
      await file.writeAsBytes(bytes);
      final encoded = await OpusOggEncoder.encodeRecording(file.path);
      expect(encoded, isNotNull);
      expect(encoded!.durationMs, seconds * 1000);
      expect(OpusOggIndex.parse(encoded.bytes)?.duration, seconds.toDouble());
      await file.writeAsBytes([0, 1, 2]);
      expect(await OpusOggEncoder.encodeRecording(file.path), isNull);
    },
    skip: !Platform.isWindows,
  );
}
