// lib/services/audio_service.dart

import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'morse_service.dart';

class AudioService {
  bool _isPlaying = false;
  bool _shouldStop = false;

  bool get isPlaying => _isPlaying;

  // ─── SIN (approx) ─────────────────────────────────────────────
  double _sin(double x) {
    x = x % (2 * 3.14159265358979);
    double result = x;
    double term = x;
    for (int i = 1; i <= 10; i++) {
      term *= -x * x / ((2 * i) * (2 * i + 1));
      result += term;
    }
    return result;
  }

  // ─── WAV HEADER ───────────────────────────────────────────────
  Uint8List _addWavHeader(Uint8List pcmData, int sampleRate) {
    final byteData = ByteData(44 + pcmData.length);
    final totalSize = 36 + pcmData.length;

    // RIFF
    byteData.setUint8(0, 0x52);
    byteData.setUint8(1, 0x49);
    byteData.setUint8(2, 0x46);
    byteData.setUint8(3, 0x46);
    byteData.setUint32(4, totalSize, Endian.little);
    byteData.setUint8(8, 0x57);
    byteData.setUint8(9, 0x41);
    byteData.setUint8(10, 0x56);
    byteData.setUint8(11, 0x45);

    // fmt
    byteData.setUint8(12, 0x66);
    byteData.setUint8(13, 0x6D);
    byteData.setUint8(14, 0x74);
    byteData.setUint8(15, 0x20);
    byteData.setUint32(16, 16, Endian.little);
    byteData.setUint16(20, 1, Endian.little);
    byteData.setUint16(22, 1, Endian.little);
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little);
    byteData.setUint16(32, 2, Endian.little);
    byteData.setUint16(34, 16, Endian.little);

    // data
    byteData.setUint8(36, 0x64);
    byteData.setUint8(37, 0x61);
    byteData.setUint8(38, 0x74);
    byteData.setUint8(39, 0x61);
    byteData.setUint32(40, pcmData.length, Endian.little);

    for (int i = 0; i < pcmData.length; i++) {
      byteData.setUint8(44 + i, pcmData[i]);
    }

    return byteData.buffer.asUint8List();
  }

  // ─── ANA FONKSİYON ────────────────────────────────────────────
  Future<File?> generateMorseWav(String morseCode,
      {int dotMs = 100}) async {
    _shouldStop = false;
    _isPlaying = true;

    const int sampleRate = 44100;
    const double freq = 700.0;

    final timings =
        MorseService.morseToTimings(morseCode, dotMs: dotMs);

    final List<int> allSamples = [];

    for (final timing in timings) {
      // 🔴 STOP KONTROLÜ
      if (_shouldStop) {
        _isPlaying = false;
        return null;
      }

      final ms = (timing['duration'] as int);
      final sampleCount = (sampleRate * ms / 1000).round();

      if (timing['type'] == 'on') {
        for (int i = 0; i < sampleCount; i++) {
          if (_shouldStop) {
            _isPlaying = false;
            return null;
          }

          final t = i / sampleRate;
          final val =
              (0.5 * 32767 * _sin(2 * 3.14159265358979 * freq * t))
                  .round();

          allSamples.add(val & 0xFF);
          allSamples.add((val >> 8) & 0xFF);
        }
      } else {
        for (int i = 0; i < sampleCount; i++) {
          if (_shouldStop) {
            _isPlaying = false;
            return null;
          }

          allSamples.add(0);
          allSamples.add(0);
        }
      }
    }

    final pcm = Uint8List.fromList(allSamples);
    final wav = _addWavHeader(pcm, sampleRate);

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/morse_output.wav');

    await file.writeAsBytes(wav);

    _isPlaying = false;
    return file;
  }

  // ─── KONTROLLER ───────────────────────────────────────────────
  void stop() {
    _shouldStop = true;
    _isPlaying = false;
  }

  void reset() {
    _shouldStop = false;
  }
}