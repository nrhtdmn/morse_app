// lib/screens/mic_listen_screen.dart

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/mic_morse_service.dart';

class MicListenScreen extends StatefulWidget {
  const MicListenScreen({super.key});

  @override
  State<MicListenScreen> createState() => _MicListenScreenState();
}

class _MicListenScreenState extends State<MicListenScreen>
    with SingleTickerProviderStateMixin {
  final MicMorseService _svc = MicMorseService();
  bool _listening = false;
  String _morse = '';
  String _text = '';
  String _status = 'Hazır';
  bool _hasPermission = false;

  // Animasyon için
  late AnimationController _pulseCtrl;

  // Ayarlar
  double _dotMaxMs = 200;
  double _charGapMs = 400;
  double _wordGapMs = 900;
  double _threshold = 1500;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _checkPermission();
    _svc.onMorseUpdate = (m) => setState(() => _morse = m);
    _svc.onTextUpdate = (t) => setState(() => _text = t);
    _svc.onStatusUpdate = (s) => setState(() => _status = s);
  }

  Future<void> _checkPermission() async {
    final granted = await Permission.microphone.isGranted;
    setState(() => _hasPermission = granted);
  }

  Future<void> _requestPermission() async {
    final granted = await _svc.requestPermission();
    setState(() => _hasPermission = granted);
    if (!granted) {
      _showSnack('Mikrofon izni gerekli');
    }
  }

  Future<void> _toggle() async {
    if (!_hasPermission) {
      await _requestPermission();
      return;
    }

    if (_listening) {
      await _svc.stop();
      _pulseCtrl.stop();
      setState(() => _listening = false);
    } else {
      _svc.dotMaxMs = _dotMaxMs.round();
      _svc.charGapMs = _charGapMs.round();
      _svc.wordGapMs = _wordGapMs.round();
      _svc.thresholdRms = _threshold.round();
      await _svc.start();
      _pulseCtrl.repeat(reverse: true);
      setState(() {
        _listening = true;
        _morse = '';
        _text = '';
      });
    }
  }

  void _clear() {
    setState(() {
      _morse = '';
      _text = '';
    });
  }

  void _showSnack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _svc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ses ile Mors Dinle')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Durum kartı
          Card(
            color: _listening
                ? Theme.of(context).colorScheme.primaryContainer
                : null,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  AnimatedBuilder(
                    animation: _pulseCtrl,
                    builder: (ctx, _) => Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _listening
                            ? Colors.red
                                .withOpacity(0.5 + _pulseCtrl.value * 0.5)
                            : Colors.grey,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(_status,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Büyük mikrofon butonu
          Center(
            child: GestureDetector(
              onTap: _toggle,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _listening
                      ? Colors.red
                      : Theme.of(context).colorScheme.primary,
                  boxShadow: _listening
                      ? [
                          BoxShadow(
                              color: Colors.red.withOpacity(0.4),
                              blurRadius: 20,
                              spreadRadius: 5)
                        ]
                      : [],
                ),
                child: Icon(
                  _listening ? Icons.stop : Icons.mic,
                  size: 48,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              _listening ? 'Dokunarak durdur' : 'Dokunarak başlat',
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ),
          const SizedBox(height: 24),

          // Mors çıktısı
          _buildOutputCard(
            label: 'ALGILANAN MORS KODU',
            content: _morse,
            fontFamily: 'monospace',
            fontSize: 18,
            letterSpacing: 3,
            emptyHint: 'Henüz sinyal algılanmadı...',
          ),
          const SizedBox(height: 12),

          // Metin çıktısı
          _buildOutputCard(
            label: 'ÇÖZÜLEN METİN',
            content: _text,
            fontSize: 22,
            emptyHint: 'Çevrilmiş metin burada görünecek...',
          ),
          const SizedBox(height: 16),

          // Temizle
          if (_morse.isNotEmpty || _text.isNotEmpty)
            TextButton.icon(
              onPressed: _clear,
              icon: const Icon(Icons.clear_all),
              label: const Text('Temizle'),
            ),

          const Divider(height: 32),

          // Gelişmiş ayarlar
          ExpansionTile(
            title: const Text('Zamanlama Ayarları',
                style: TextStyle(fontSize: 14)),
            children: [
              _buildSlider(
                label: 'Dot üst sınırı',
                value: _dotMaxMs,
                min: 50,
                max: 500,
                onChanged: (v) => setState(() => _dotMaxMs = v),
                unit: 'ms',
              ),
              _buildSlider(
                label: 'Karakter boşluğu',
                value: _charGapMs,
                min: 100,
                max: 1000,
                onChanged: (v) => setState(() => _charGapMs = v),
                unit: 'ms',
              ),
              _buildSlider(
                label: 'Kelime boşluğu',
                value: _wordGapMs,
                min: 300,
                max: 2000,
                onChanged: (v) => setState(() => _wordGapMs = v),
                unit: 'ms',
              ),
              _buildSlider(
                label: 'Ses eşiği (RMS)',
                value: _threshold,
                min: 200,
                max: 10000,
                onChanged: (v) => setState(() => _threshold = v),
                unit: '',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOutputCard({
    required String label,
    required String content,
    String? fontFamily,
    double fontSize = 16,
    double letterSpacing = 1,
    required String emptyHint,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 11, letterSpacing: 2, color: Colors.grey)),
            const SizedBox(height: 8),
            content.isEmpty
                ? Text(emptyHint,
                    style: const TextStyle(color: Colors.grey, fontSize: 13))
                : SelectableText(
                    content,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontSize: fontSize,
                      letterSpacing: letterSpacing,
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
    required String unit,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: const TextStyle(fontSize: 12)),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 60,
            child: Text('${value.round()}$unit',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
