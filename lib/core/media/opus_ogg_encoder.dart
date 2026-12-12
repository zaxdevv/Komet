import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:opus_dart/opus_dart.dart';

import '../utils/logger.dart';
import 'ogg_page_writer.dart';

// #***! WAV в ogg/opus, в этом формате сервер берёт голосовые
/// Кодирует PCM в Ogg/Opus через libopus (FFI) на платформах, где у системы нет
/// своего Opus-энкодера (Windows). Сырые Opus-пакеты выдаёт [opus_dart], а
/// Ogg-контейнер (страницы, лейсинг, CRC32, OpusHead/OpusTags) собирается здесь.
///
/// Формат совпадает с тем, что шлёт оригинальный клиент: моно, 48000 Hz,
/// pre-skip 312, vendor «libopus unknown».
class OpusOggEncoder {
  static const int _sampleRate = 48000;
  static const int _channels = 1;
  // #***! preSkip 312 это задержка кодека, плеер обязан её знать
  static const int _preSkip = 312;
  // #***! кадр 20 мс при 48 кГц
  static const int _frameSamples = 960; // 20 мс @ 48 кГц
  // #***! serial произвольный, взяли Komt
  static const int _serial = 0x4b6f6d74; // 'Komt'
  static const String _vendor = 'libopus unknown';

  static bool _initialized = false;
  static bool _available = false;

  // #***! нативного кодека может не быть, тогда голосовые не пишутся
  /// Лениво загружает libopus и инициализирует opus_dart: на Windows —
  /// вендоренную `opus.dll` рядом с exe, на Android — через
  /// `opus_flutter_android`, на iOS/macOS — статически слинкованную
  /// `ogg_opus_player` (см. `-force_load` в ios/Podfile).
  /// Возвращает `false`, если кодек недоступен.
  static Future<bool> ensureAvailable() async {
    if (_initialized) return _available;
    _initialized = true;
    try {
      final DynamicLibrary lib;
      if (Platform.isIOS || Platform.isMacOS) {
        lib = DynamicLibrary.process();
      } else if (Platform.isWindows) {
        lib = DynamicLibrary.open('opus.dll');
      } else if (Platform.isAndroid) {
        lib = DynamicLibrary.open('libopus.so');
      } else {
        return false;
      }
      initOpus(lib as dynamic);
      _available = true;
    } catch (e) {
      logger.w('OpusOggEncoder: libopus недоступна: $e');
      _available = false;
    }
    return _available;
  }

  // #***! весь путь, WAV в PCM в пакеты опуса в Ogg
  /// Парсит WAV (16-bit PCM моно 48 кГц) и кодирует его в Ogg/Opus.
  /// Возвращает `null`, если кодек недоступен или WAV не распознан.
  static Future<({Uint8List bytes, int durationMs})?> wavToOggOpus(
    Uint8List wav,
  ) async {
    if (!await ensureAvailable()) return null;
    final pcm = _pcmFromWav(wav);
    if (pcm == null || pcm.isEmpty) return null;
    try {
      return (
        bytes: _encodePcm(pcm),
        durationMs: (pcm.length * 1000 / _sampleRate).round(),
      );
    } catch (e) {
      logger.w('OpusOggEncoder: ошибка кодирования: $e');
      return null;
    }
  }

  static Future<({Uint8List bytes, int durationMs})?> encodeRecording(
    String path,
  ) => Isolate.run(() async => wavToOggOpus(await File(path).readAsBytes()));

  static Uint8List _encodePcm(Int16List pcm) {
    final out = BytesBuilder(copy: false);
    var seq = 0;

    out.add(
      _page(
        headerType: 0x02,
        granulePos: 0,
        seq: seq++,
        packets: [_opusHead()],
      ),
    );
    out.add(
      _page(
        headerType: 0x00,
        granulePos: 0,
        seq: seq++,
        packets: [_opusTags()],
      ),
    );

    final encoder = BufferedOpusEncoder(
      sampleRate: _sampleRate,
      channels: _channels,
      application: Application.audio,
      maxInputBufferSizeBytes: _frameSamples * 2,
    );
    try {
      final frame = Int16List.view(encoder.inputBuffer.buffer);
      encoder.inputBufferIndex = frame.lengthInBytes;
      final packets = <Uint8List>[];
      var segments = 0;
      final end = pcm.length + _preSkip;
      for (var offset = 0; offset < end; offset += _frameSamples) {
        final count = (pcm.length - offset).clamp(0, _frameSamples);
        if (count > 0) frame.setRange(0, count, pcm, offset);
        if (count < _frameSamples) frame.fillRange(count, _frameSamples, 0);
        final packet = Uint8List.fromList(encoder.encode());
        final packetSegments = OggPageWriter.segmentsFor(packet.length);
        if (packets.length >= _sampleRate ~/ _frameSamples ||
            segments + packetSegments > OggPageWriter.maxSegmentsPerPage) {
          out.add(
            _page(
              headerType: 0,
              granulePos: offset,
              seq: seq++,
              packets: packets,
            ),
          );
          packets.clear();
          segments = 0;
        }
        packets.add(packet);
        segments += packetSegments;
      }
      out.add(
        _page(
          headerType: OggPageWriter.endOfStream,
          granulePos: end,
          seq: seq,
          packets: packets,
        ),
      );
      return out.takeBytes();
    } finally {
      encoder.destroy();
    }
  }

  // #***! заголовок с частотой каналами и preSkip
  static Uint8List _opusHead() {
    final b = BytesBuilder();
    b.add(_ascii('OpusHead'));
    final d = ByteData(11);
    d.setUint8(0, 1); // version
    d.setUint8(1, _channels);
    d.setUint16(2, _preSkip, Endian.little);
    d.setUint32(4, _sampleRate, Endian.little);
    d.setUint16(8, 0, Endian.little); // output gain
    d.setUint8(10, 0); // channel mapping family
    b.add(d.buffer.asUint8List());
    return b.toBytes();
  }

  static Uint8List _opusTags() {
    final vendor = _ascii(_vendor);
    final b = BytesBuilder();
    b.add(_ascii('OpusTags'));
    final len = ByteData(4)..setUint32(0, vendor.length, Endian.little);
    b.add(len.buffer.asUint8List());
    b.add(vendor);
    final count = ByteData(4)..setUint32(0, 0, Endian.little);
    b.add(count.buffer.asUint8List());
    return b.toBytes();
  }

  static Uint8List _page({
    required int headerType,
    required int granulePos,
    required int seq,
    required List<Uint8List> packets,
  }) => OggPageWriter.page(
    headerType: headerType,
    granulePos: granulePos,
    serial: _serial,
    sequence: seq,
    packets: packets,
  );

  static Uint8List _ascii(String s) => Uint8List.fromList(s.codeUnits);

  // #***! из WAV берём только PCM, остальные чанки мимо
  static Int16List? _pcmFromWav(Uint8List bytes) {
    if (bytes.length < 12) return null;
    if (String.fromCharCodes(bytes, 0, 4) != 'RIFF' ||
        String.fromCharCodes(bytes, 8, 12) != 'WAVE') {
      return null;
    }
    final bd = ByteData.sublistView(bytes);
    var off = 12;
    var hasFormat = false;
    while (off + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes, off, off + 4);
      final size = bd.getUint32(off + 4, Endian.little);
      final body = off + 8;
      if (body + size > bytes.length) return null;
      if (id == 'fmt ') {
        if (size < 16 ||
            bd.getUint16(body, Endian.little) != 1 ||
            bd.getUint16(body + 2, Endian.little) != _channels ||
            bd.getUint32(body + 4, Endian.little) != _sampleRate ||
            bd.getUint16(body + 12, Endian.little) != 2 ||
            bd.getUint16(body + 14, Endian.little) != 16) {
          return null;
        }
        hasFormat = true;
      }
      if (id == 'data') {
        if (!hasFormat || size.isOdd) return null;
        final n = size ~/ 2;
        if (Endian.host == Endian.little &&
            (bytes.offsetInBytes + body).isEven) {
          return Int16List.sublistView(bytes, body, body + n * 2);
        }
        final pcm = Int16List(n);
        for (var i = 0; i < n; i++) {
          pcm[i] = bd.getInt16(body + i * 2, Endian.little);
        }
        return pcm;
      }
      off = body + size + (size & 1);
    }
    return null;
  }
}
