// lib/screens/import_audio_screen.dart
//
// Kullanıcı daha önce kaydedilmiş morse WAV/MP3 dosyasını seçer.
// Dosya flutter_sound ile oynatılır, aynı zamanda
// MicMorseService benzeri bir mantıkla decode edilir.
// Not: Gerçek audio-file decode için flutter_sound'un
// readDataFromFile + PCM analizi kullanılır.

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:share_plus/share_plus.dart';

import '../services/morse_service.dart';

class ImportAudioScreen extends StatefulWidget {
  const ImportAudioScreen({super.key});

  @override
  State<ImportAudioScreen> createState() => _ImportAudioScreenState();
}

class _ImportAudioScreenState extends State<ImportAudioScreen> {
  String? _filePath;
  String _fileName = '';
  bool _processing = false;
  bool _playing = false;
  String _morse = '';
  String _decodedText = '';
  String _status = 'Dosya seçilmedi';

  final FlutterSoundPlayer _player = FlutterSoundPlayer();
  bool _playerOpen = false;

  @override
  void initState() {
    super.initState();
    _player.openPlayer().then((_) => _playerOpen = true);
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['wav', 'mp3', 'm4a', 'aac'],
    );

    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;

    setState(() {
      _filePath = file.path;
      _fileName = file.name;
      _morse = '';
      _decodedText = '';
      _status = 'Dosya seçildi: ${file.name}';
    });
  }

  Future<void> _analyzeFile() async {
    if (_filePath == null) return;
    setState(() {
      _processing = true;
      _status = 'Analiz ediliyor...';
      _morse = '';
      _decodedText = '';
    });

    try {
      final file = File(_filePath!);
      final bytes = await file.readAsBytes();

      // WAV formatını parse et
      if (_fileName.toLowerCase().endsWith('.wav')) {
        await _analyzeWav(bytes);
      } else {
        // MP3 vb. için not
        setState(() {
          _status = 'MP3 dosyaları için önce WAV\'a dönüştürün veya '
              'uygulamada kaydedilen WAV dosyalarını kullanın.';
          _processing = false;
        });
        return;
      }
    } catch (e) {
      setState(() {
        _status = 'Hata: $e';
        _processing = false;
      });
    }
  }

  Future<void> _analyzeWav(Uint8List bytes) async {
    // WAV header kontrolü
    if (bytes.length < 44) {
      setState(() { _status = 'Geçersiz WAV dosyası'; _processing = false; });
      return;
    }

    final header = ByteData.view(bytes.buffer, 0, 44);
    final sampleRate = header.getUint32(24, Endian.little);
    final channels = header.getUint16(22, Endian.little);
    final bitsPerSample = header.getUint16(34, Endian.little);

    if (bitsPerSample != 16) {
      setState(() { _status = '16-bit PCM WAV gerekli'; _processing = false; });
      return;
    }

    // PCM örneklerini al
    final pcmBytes = bytes.sublist(44);
    final samples = Int16List.view(pcmBytes.buffer);

    setState(() => _status = 'PCM analiz ediliyor... (${samples.length} örnek)');

    // Chunk bazlı analiz — 10ms'lik pencereler
    final chunkSize = (sampleRate * 0.010).round(); // 10ms
    final List<bool> isOnList = [];

    double maxRms = 0;
    for (int i = 0; i < samples.length; i += chunkSize * channels) {
      final end = (i + chunkSize * channels).clamp(0, samples.length);
      final chunk = samples.sublist(i, end);
      final rms = _rms(chunk);
      if (rms > maxRms) maxRms = rms;
    }
    final threshold = maxRms * 0.15; // Maksimumun %15'i

    for (int i = 0; i < samples.length; i += chunkSize * channels) {
      final end = (i + chunkSize * channels).clamp(0, samples.length);
      final chunk = samples.sublist(i, end);
      isOnList.add(_rms(chunk) > threshold);
    }

    // Çalışma zamanı segmentleri
    final morse = _decodeSegments(isOnList, chunkMs: 10);

    setState(() {
      _morse = morse;
      _decodedText = MorseService.morseToText(morse);
      _status = 'Analiz tamamlandı — ${samples.length} örnek işlendi';
      _processing = false;
    });
  }

  double _rms(Int16List samples) {
    if (samples.isEmpty) return 0;
    double s = 0;
    for (final v in samples) s += v * v;
    return (s / samples.length) < 0 ? 0 : (s / samples.length) > 0 ? s / samples.length : 0;
  }

  String _decodeSegments(List<bool> isOnList, {int chunkMs = 10}) {
    // dot/dash eşikleri (ms)
    const int dotMaxMs = 250;
    const int charGapMs = 400;
    const int wordGapMs = 900;

    String morse = '';
    String currentChar = '';
    bool lastOn = false;
    int runCount = 0;

    void flush(bool wasOn, int count) {
      final ms = count * chunkMs;
      if (wasOn) {
        if (ms <= dotMaxMs) {
          currentChar += '.';
        } else {
          currentChar += '-';
        }
      } else {
        if (ms >= wordGapMs) {
          if (currentChar.isNotEmpty) {
            morse += ' $currentChar';
            currentChar = '';
          }
          morse += ' /';
        } else if (ms >= charGapMs) {
          if (currentChar.isNotEmpty) {
            morse += ' $currentChar';
            currentChar = '';
          }
        }
      }
    }

    for (final on in isOnList) {
      if (on == lastOn) {
        runCount++;
      } else {
        if (runCount > 0) flush(lastOn, runCount);
        lastOn = on;
        runCount = 1;
      }
    }
    if (runCount > 0) flush(lastOn, runCount);
    if (currentChar.isNotEmpty) morse += ' $currentChar';

    return morse.trim();
  }

  Future<void> _playFile() async {
    if (_filePath == null) return;
    if (_playing) {
      await _player.stopPlayer();
      setState(() => _playing = false);
      return;
    }
    setState(() => _playing = true);
    await _player.startPlayer(
      fromURI: _filePath!,
      whenFinished: () => setState(() => _playing = false),
    );
  }

  Future<void> _shareResult() async {
    if (_decodedText.isEmpty) return;
    await Share.share(
      'Mors Kodu: $_morse\n\nÇözülen Metin: $_decodedText',
      subject: 'Mors Kodu Çözümü',
    );
  }

  @override
  void dispose() {
    if (_playerOpen) _player.closePlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MP3/WAV İçe Aktar')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Dosya seçim alanı
          InkWell(
            onTap: _pickFile,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 140,
              decoration: BoxDecoration(
                border: Border.all(
                  color: _filePath != null
                      ? Theme.of(context).colorScheme.primary
                      : Colors.grey.shade400,
                  width: 2,
                  style: BorderStyle.solid,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _filePath != null ? Icons.audio_file : Icons.upload_file,
                      size: 48,
                      color: _filePath != null
                          ? Theme.of(context).colorScheme.primary
                          : Colors.grey,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _filePath != null ? _fileName : 'WAV dosyası seç',
                      style: TextStyle(
                        color: _filePath != null
                            ? Theme.of(context).colorScheme.primary
                            : Colors.grey,
                        fontWeight: _filePath != null ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    if (_filePath == null)
                      const Text('.wav, .mp3, .m4a desteklenir',
                          style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Durum
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  if (_processing)
                    const SizedBox(
                      width: 16, height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    const Icon(Icons.info_outline, size: 16, color: Colors.grey),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_status,
                        style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Oynat & Analiz et butonları
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _filePath == null ? null : _playFile,
                  icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
                  label: Text(_playing ? 'Durdur' : 'Oynat'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: (_filePath == null || _processing) ? null : _analyzeFile,
                  icon: _processing
                      ? const SizedBox(
                          width: 16, height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.search),
                  label: Text(_processing ? 'Analiz...' : 'Analiz Et'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.secondary,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Sonuçlar
          if (_morse.isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ALGILANAN MORS KODU',
                        style: TextStyle(fontSize: 11, letterSpacing: 2, color: Colors.grey)),
                    const SizedBox(height: 8),
                    SelectableText(
                      _morse,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 16,
                        letterSpacing: 2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ÇÖZÜLEN METİN',
                        style: TextStyle(fontSize: 11, letterSpacing: 2, color: Colors.grey)),
                    const SizedBox(height: 8),
                    SelectableText(
                      _decodedText.isEmpty ? '(çözülemedi)' : _decodedText,
                      style: TextStyle(
                        fontSize: 22,
                        color: _decodedText.isEmpty ? Colors.grey : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _decodedText.isEmpty ? null : _shareResult,
              icon: const Icon(Icons.share),
              label: const Text('Sonucu Paylaş'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
