// lib/services/mic_morse_service.dart
//
// Mikrofon sinyalini analiz ederek mors kodunu çözer.
// Algoritma:
//  1. flutter_sound ile PCM stream al
//  2. Her chunk'ın RMS değerini hesapla
//  3. Eşik değeri üzerindeyse "ses var", altındaysa "sessizlik"
//  4. Ses/sessizlik sürelerini ölç
//  5. dot/dash/charGap/wordGap olarak sınıflandır
//  6. Mors sembollerini biriktir → metne çevir

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_sound/flutter_sound.dart';
import 'package:permission_handler/permission_handler.dart';

import 'morse_service.dart';

enum MicState { idle, listening, processing }

class MicMorseService {
  final FlutterSoundRecorder _recorder = FlutterSoundRecorder();
  bool _recorderOpen = false;

  MicState state = MicState.idle;

  // Callback'ler
  void Function(String morse)? onMorseUpdate;
  void Function(String text)? onTextUpdate;
  void Function(String status)? onStatusUpdate;

  // Zamanlama parametreleri (ms) — kullanıcı ayarlayabilir
  int thresholdRms = 1500; // Ses/sessizlik eşiği (0-32767)
  int dotMaxMs = 200; // dot üst sınırı
  int dashMinMs = 200; // dash alt sınırı
  int charGapMs = 400; // karakter arası sessizlik
  int wordGapMs = 900; // kelime arası sessizlik

  // İç durum
  bool _isOn = false;
  DateTime? _onStart;
  DateTime? _offStart;
  String _currentMorse = '';
  String _currentChar = '';

  StreamController<Uint8List>? _streamCtrl;
  StreamSubscription<Uint8List>? _sub;

  // ────────────────────────────────────────────────────────────────────────────

  Future<bool> requestPermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  Future<void> start() async {
    if (state == MicState.listening) return;

    if (!_recorderOpen) {
      await _recorder.openRecorder();
      _recorderOpen = true;
    }

    _currentMorse = '';
    _currentChar = '';
    _isOn = false;
    _onStart = null;
    _offStart = DateTime.now();
    state = MicState.listening;
    onStatusUpdate?.call('Dinleniyor...');

    _streamCtrl = StreamController<Uint8List>();
    _sub = _streamCtrl!.stream.listen(_onAudioChunk);

    await _recorder.startRecorder(
      toStream: _streamCtrl!.sink,
      codec: Codec.pcm16,
      numChannels: 1,
      sampleRate: 8000,
    );
  }

  Future<void> stop() async {
    if (state != MicState.listening) return;
    state = MicState.processing;
    onStatusUpdate?.call('İşleniyor...');

    await _recorder.stopRecorder();
    await _sub?.cancel();
    await _streamCtrl?.close();

    // Kalan sembolü kapat
    _flushCurrent();

    state = MicState.idle;
    onStatusUpdate?.call('Tamamlandı');
    onMorseUpdate?.call(_currentMorse.trim());
    onTextUpdate?.call(MorseService.morseToText(_currentMorse.trim()));
  }

  void _onAudioChunk(Uint8List data) {
    if (data.isEmpty) return;

    // Int16 list olarak parse et
    final samples = Int16List.view(data.buffer);
    final rms = _rms(samples);
    final now = DateTime.now();

    if (rms > thresholdRms) {
      // Ses var
      if (!_isOn) {
        // Sessizlik sona erdi → sessizlik süresini ölç
        if (_offStart != null) {
          final silenceMs = now.difference(_offStart!).inMilliseconds;
          _processSilence(silenceMs);
        }
        _isOn = true;
        _onStart = now;
      }
    } else {
      // Sessizlik
      if (_isOn) {
        // Ses sona erdi → ses süresini ölç
        if (_onStart != null) {
          final soundMs = now.difference(_onStart!).inMilliseconds;
          _processSound(soundMs);
        }
        _isOn = false;
        _offStart = now;
      }
    }
  }

  double _rms(Int16List samples) {
    if (samples.isEmpty) return 0;
    double sum = 0;
    for (final s in samples) {
      sum += s * s;
    }
    return sqrt(sum / samples.length);
  }

  void _processSound(int ms) {
    if (ms < 30) return; // gürültüyü filtrele
    if (ms <= dotMaxMs) {
      _currentChar += '.';
    } else {
      _currentChar += '-';
    }
    onMorseUpdate?.call('$_currentMorse $_currentChar'.trim());
  }

  void _processSilence(int ms) {
    if (ms >= wordGapMs) {
      _flushCurrent();
      _currentMorse += ' / ';
      onMorseUpdate?.call(_currentMorse.trim());
    } else if (ms >= charGapMs) {
      _flushCurrent();
    }
  }

  void _flushCurrent() {
    if (_currentChar.isNotEmpty) {
      _currentMorse += ' $_currentChar';
      _currentChar = '';
      onMorseUpdate?.call(_currentMorse.trim());
      onTextUpdate?.call(MorseService.morseToText(_currentMorse.trim()));
    }
  }

  Future<void> dispose() async {
    await stop();
    if (_recorderOpen) {
      await _recorder.closeRecorder();
      _recorderOpen = false;
    }
  }
}
