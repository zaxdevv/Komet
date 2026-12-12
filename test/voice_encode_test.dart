import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/media/opus_ogg_encoder.dart';
import 'package:komet/core/media/opus_ogg_index.dart';

void main() {
  test(
    'background encoding preserves the duration of a mono PCM recording',
    () async {
      DynamicLibrary.open(File('windows/opus/opus.dll').absolute.path);
      final directory = await Directory.systemTemp.createTemp('komet-voice-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/voice.wav');
      const seconds = 12;
      const length = seconds * 48000 * 2;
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
      await file.writeAsBytes(bytes);
      final encoded = await OpusOggEncoder.encodeRecording(file.path);
      expect(encoded, isNotNull);
      expect(OpusOggIndex.parse(encoded!)?.duration, closeTo(seconds, 0.02));
      await file.writeAsBytes([0, 1, 2]);
      expect(await OpusOggEncoder.encodeRecording(file.path), isNull);
    },
    skip: !Platform.isWindows,
  );
}
