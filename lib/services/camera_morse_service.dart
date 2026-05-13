// lib/services/camera_morse_service.dart
//
// Kamera önizlemesindeki parlaklık değişimini analiz ederek
// mors kodu algılar.
// Algoritma:
//  1. camera paketi ile CameraImage stream'i al
//  2. Her frame'in Y (luma) ortalamasını hesapla
//  3. Ortalama > eşik → "ışık açık", altı → "ışık kapalı"
//  4. Ses servisindeki mantığın aynısı ile dot/dash çöz

import 'dart:async';

import 'package:camera/camera.dart';

import 'morse_service.dart';

class CameraMorseService {
  CameraController? controller;
  bool _isRunning = false;

  // Ayarlar
  double brightnessThreshold = 100.0; // 0-255
  int dotMaxMs = 200;
  int dashMinMs = 200;
  int charGapMs = 400;
  int wordGapMs = 900;

  // Callback'ler
  void Function(String morse)? onMorseUpdate;
  void Function(String text)? onTextUpdate;
  void Function(double brightness)? onBrightnessUpdate;

  // İç durum
  bool _isOn = false;
  DateTime? _onStart;
  DateTime? _offStart;
  String _currentMorse = '';
  String _currentChar = '';

  bool get isRunning => _isRunning;

  Future<void> initialize(List<CameraDescription> cameras) async {
    // Arka kamerayı bul
    final back = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    controller = CameraController(
      back,
      ResolutionPreset.low, // Performans için düşük
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    await controller!.initialize();
  }

  Future<void> start() async {
    if (_isRunning || controller == null) return;
    _isRunning = true;
    _currentMorse = '';
    _currentChar = '';
    _isOn = false;
    _offStart = DateTime.now();

    await controller!.startImageStream(_processFrame);
  }

  Future<void> stop() async {
    if (!_isRunning || controller == null) return;
    _isRunning = false;
    await controller!.stopImageStream();

    _flushCurrent();
    onMorseUpdate?.call(_currentMorse.trim());
    onTextUpdate?.call(MorseService.morseToText(_currentMorse.trim()));
  }

  void _processFrame(CameraImage image) {
    final brightness = _averageBrightness(image);
    onBrightnessUpdate?.call(brightness);

    final now = DateTime.now();
    final isLight = brightness > brightnessThreshold;

    if (isLight && !_isOn) {
      if (_offStart != null) {
        final silenceMs = now.difference(_offStart!).inMilliseconds;
        _processSilence(silenceMs);
      }
      _isOn = true;
      _onStart = now;
    } else if (!isLight && _isOn) {
      if (_onStart != null) {
        final lightMs = now.difference(_onStart!).inMilliseconds;
        _processLight(lightMs);
      }
      _isOn = false;
      _offStart = now;
    }
  }

  double _averageBrightness(CameraImage image) {
    // YUV420 formatında Y düzlemi luma değerlerini içerir
    final yPlane = image.planes[0];
    final bytes = yPlane.bytes;
    if (bytes.isEmpty) return 0;

    // Performans için her 10. pikseli örnekle
    double sum = 0;
    int count = 0;
    for (int i = 0; i < bytes.length; i += 10) {
      sum += bytes[i];
      count++;
    }
    return count > 0 ? sum / count : 0;
  }

  void _processLight(int ms) {
    if (ms < 30) return;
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
    } else if (ms >= charGapMs) {
      _flushCurrent();
    }
    onMorseUpdate?.call(_currentMorse.trim());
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
    await controller?.dispose();
    controller = null;
  }
}
