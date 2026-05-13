// lib/screens/text_to_morse_screen.dart

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:torch_light/torch_light.dart';

import '../services/morse_service.dart';

class TextToMorseScreen extends StatefulWidget {
  const TextToMorseScreen({super.key});

  @override
  State<TextToMorseScreen> createState() => _TextToMorseScreenState();
}

class _TextToMorseScreenState extends State<TextToMorseScreen> {
  final _textCtrl = TextEditingController();
  String _morseCode = '';
  bool _isPlaying = false;
  bool _isLedOn = false;
  bool _isSaving = false;
  double _speedValue = 100; // dot süresi ms

  // Flutter Sound player
  final FlutterSoundPlayer _player = FlutterSoundPlayer();
  bool _playerOpen = false;

  @override
  void initState() {
    super.initState();
    _initPlayer();
    _textCtrl.addListener(_onTextChanged);
  }

  Future<void> _initPlayer() async {
    await _player.openPlayer();
    _playerOpen = true;
  }

  void _onTextChanged() {
    final morse = MorseService.textToMorse(_textCtrl.text);
    setState(() => _morseCode = morse);
  }

  // ─── LED flaş ile mors ───────────────────────────────────────────────────

  Future<void> _playWithLed() async {
    if (_morseCode.isEmpty || _isPlaying) return;

    bool torchAvailable = false;
    try {
      torchAvailable = await TorchLight.isTorchAvailable();
    } catch (_) {}

    setState(() => _isPlaying = true);

    final timings = MorseService.morseToTimings(
      _morseCode,
      dotMs: _speedValue.round(),
    );

    for (final t in timings) {
      if (!_isPlaying) break;
      final ms = t['duration'] as int;
      if (t['type'] == 'on') {
        if (torchAvailable) {
          try {
            await TorchLight.enableTorch();
          } catch (_) {}
        }
        setState(() => _isLedOn = true);
      } else {
        if (torchAvailable) {
          try {
            await TorchLight.disableTorch();
          } catch (_) {}
        }
        setState(() => _isLedOn = false);
      }
      await Future.delayed(Duration(milliseconds: ms));
    }

    if (torchAvailable) {
      try {
        await TorchLight.disableTorch();
      } catch (_) {}
    }
    setState(() {
      _isPlaying = false;
      _isLedOn = false;
    });
  }

  void _stopLed() async {
    setState(() {
      _isPlaying = false;
      _isLedOn = false;
    });
    try {
      await TorchLight.disableTorch();
    } catch (_) {}
  }

  // ─── Ses üretimi ─────────────────────────────────────────────────────────

  Future<void> _playSound() async {
    if (_morseCode.isEmpty || _isPlaying) return;
    setState(() => _isPlaying = true);

    final timings = MorseService.morseToTimings(
      _morseCode,
      dotMs: _speedValue.round(),
    );

    // WAV dosyasını üret ve çal
    try {
      final file = await _buildWavFile(timings);
      await _player.startPlayer(
        fromURI: file.path,
        codec: Codec.pcm16WAV,
        whenFinished: () => setState(() => _isPlaying = false),
      );
    } catch (e) {
      setState(() => _isPlaying = false);
      _showSnack('Ses hatası: $e');
    }
  }

  Future<void> _stopSound() async {
    await _player.stopPlayer();
    setState(() => _isPlaying = false);
  }

  Future<File> _buildWavFile(List<Map<String, dynamic>> timings) async {
    const sampleRate = 44100;
    const freq = 700.0;
    const amp = 0.5;

    final List<int> bytes = [];

    for (final t in timings) {
      final ms = t['duration'] as int;
      final samples = (sampleRate * ms / 1000).round();
      if (t['type'] == 'on') {
        for (int i = 0; i < samples; i++) {
          final val = (amp *
                  32767 *
                  _sinApprox(2 * 3.14159265358979 * freq * i / sampleRate))
              .round()
              .clamp(-32768, 32767);
          bytes.add(val & 0xFF);
          bytes.add((val >> 8) & 0xFF);
        }
      } else {
        for (int i = 0; i < samples; i++) {
          bytes.add(0);
          bytes.add(0);
        }
      }
    }

    return _writeWav(bytes, sampleRate);
  }

  double _sinApprox(double x) {
    x = x % (2 * 3.14159265358979);
    if (x > 3.14159265358979) x -= 2 * 3.14159265358979;
    double r = x, t = x;
    for (int i = 1; i <= 8; i++) {
      t *= -x * x / ((2 * i) * (2 * i + 1));
      r += t;
    }
    return r.clamp(-1.0, 1.0);
  }

  Future<File> _writeWav(List<int> pcm, int sampleRate) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/morse_preview.wav';

    final header = ByteData(44);
    final total = 36 + pcm.length;
    // RIFF
    [0x52, 0x49, 0x46, 0x46].asMap().forEach((i, v) => header.setUint8(i, v));
    header.setUint32(4, total, Endian.little);
    [0x57, 0x41, 0x56, 0x45, 0x66, 0x6D, 0x74, 0x20]
        .asMap()
        .forEach((i, v) => header.setUint8(8 + i, v));
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    [0x64, 0x61, 0x74, 0x61]
        .asMap()
        .forEach((i, v) => header.setUint8(36 + i, v));
    header.setUint32(40, pcm.length, Endian.little);

    final all = [...header.buffer.asUint8List(), ...pcm];
    final file = File(path);
    await file.writeAsBytes(all);
    return file;
  }

  // ─── MP3 kaydet ve paylaş ─────────────────────────────────────────────────

  Future<void> _saveAndShare() async {
    if (_morseCode.isEmpty) return;
    setState(() => _isSaving = true);

    try {
      final timings = MorseService.morseToTimings(
        _morseCode,
        dotMs: _speedValue.round(),
      );
      final file = await _buildWavFile(timings);

      // Daha uygun bir isimle Documents'e kopyala
      final docDir = await getApplicationDocumentsDirectory();
      final savePath =
          '${docDir.path}/morse_${DateTime.now().millisecondsSinceEpoch}.wav';
      final saved = await file.copy(savePath);

      setState(() => _isSaving = false);

      // Paylaş
      await Share.shareXFiles(
        [XFile(saved.path)],
        text: 'Mors kodu: $_morseCode',
        subject: 'Mors Kodu Sesi',
      );
    } catch (e) {
      setState(() => _isSaving = false);
      _showSnack('Hata: $e');
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    if (_playerOpen) _player.closePlayer();
    super.dispose();
  }

  // ─── UI ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Metin → Mors')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Metin girişi
          TextField(
            controller: _textCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Metin girin',
              hintText: 'Türkçe veya İngilizce...',
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 16),

          // Mors kodu gösterimi
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('MORS KODU',
                      style: TextStyle(
                          fontSize: 11, letterSpacing: 2, color: Colors.grey)),
                  const SizedBox(height: 8),
                  _morseCode.isEmpty
                      ? const Text('—', style: TextStyle(color: Colors.grey))
                      : SelectableText(
                          _morseCode,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 18,
                            letterSpacing: 3,
                          ),
                        ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // LED göstergesi
          AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            height: 60,
            decoration: BoxDecoration(
              color: _isLedOn ? Colors.yellow.shade300 : Colors.grey.shade900,
              borderRadius: BorderRadius.circular(12),
              boxShadow: _isLedOn
                  ? [
                      BoxShadow(
                          color: Colors.yellow.shade200,
                          blurRadius: 30,
                          spreadRadius: 5)
                    ]
                  : [],
            ),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isLedOn ? Icons.flashlight_on : Icons.flashlight_off,
                    color: _isLedOn ? Colors.orange : Colors.grey,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _isLedOn ? 'LED AÇIK' : 'LED KAPALI',
                    style: TextStyle(
                      color: _isLedOn ? Colors.orange : Colors.grey,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Hız ayarı
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Text('Hız:', style: TextStyle(fontSize: 13)),
                  Expanded(
                    child: Slider(
                      value: _speedValue,
                      min: 50,
                      max: 300,
                      divisions: 25,
                      onChanged: (v) => setState(() => _speedValue = v),
                    ),
                  ),
                  Text('${_speedValue.round()} ms',
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 13)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Butonlar
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              // LED ile çal
              ElevatedButton.icon(
                onPressed: _morseCode.isEmpty
                    ? null
                    : (_isPlaying ? _stopLed : _playWithLed),
                icon: Icon(_isPlaying ? Icons.stop : Icons.flashlight_on),
                label: Text(_isPlaying ? 'Durdur' : 'LED ile Çal'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber,
                  foregroundColor: Colors.black,
                ),
              ),

              // Ses ile çal
              ElevatedButton.icon(
                onPressed: _morseCode.isEmpty
                    ? null
                    : (_isPlaying ? _stopSound : _playSound),
                icon: Icon(_isPlaying ? Icons.stop : Icons.volume_up),
                label: Text(_isPlaying ? 'Durdur' : 'Sesli Çal'),
              ),

              // Kaydet & Paylaş
              ElevatedButton.icon(
                onPressed:
                    (_morseCode.isEmpty || _isSaving) ? null : _saveAndShare,
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.share),
                label: Text(_isSaving ? 'Kaydediliyor...' : 'Kaydet & Paylaş'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),

          // Mors tablosu
          const SizedBox(height: 24),
          const Text('MORS ALFABESİ',
              style: TextStyle(
                  fontSize: 11, letterSpacing: 2, color: Colors.grey)),
          const SizedBox(height: 8),
          _buildMorseTable(),
        ],
      ),
    );
  }

  Widget _buildMorseTable() {
    final entries = morseMap.entries.toList();
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        childAspectRatio: 2.2,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemCount: entries.length,
      itemBuilder: (ctx, i) {
        final e = entries[i];
        return Container(
          decoration: BoxDecoration(
            color: Theme.of(ctx).colorScheme.surface,
            border: Border.all(color: Theme.of(ctx).dividerColor),
            borderRadius: BorderRadius.circular(4),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(e.key,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14)),
              Text(e.value,
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: Theme.of(ctx).colorScheme.primary)),
            ],
          ),
        );
      },
    );
  }
}
