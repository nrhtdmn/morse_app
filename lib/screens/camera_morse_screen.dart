// lib/screens/camera_morse_screen.dart

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/camera_morse_service.dart';

class CameraMorseScreen extends StatefulWidget {
  final List<CameraDescription> cameras;
  const CameraMorseScreen({super.key, required this.cameras});

  @override
  State<CameraMorseScreen> createState() => _CameraMorseScreenState();
}

class _CameraMorseScreenState extends State<CameraMorseScreen> {
  final CameraMorseService _svc = CameraMorseService();
  bool _initialized = false;
  bool _running = false;
  bool _hasPermission = false;
  String _morse = '';
  String _text = '';
  double _brightness = 0;
  double _threshold = 100;

  @override
  void initState() {
    super.initState();
    _checkPermission();
    _svc.onMorseUpdate = (m) => setState(() => _morse = m);
    _svc.onTextUpdate = (t) => setState(() => _text = t);
    _svc.onBrightnessUpdate = (b) => setState(() => _brightness = b);
  }

  Future<void> _checkPermission() async {
    final granted = await Permission.camera.isGranted;
    setState(() => _hasPermission = granted);
    if (granted) _initCamera();
  }

  Future<void> _requestPermission() async {
    final status = await Permission.camera.request();
    setState(() => _hasPermission = status.isGranted);
    if (status.isGranted) _initCamera();
  }

  Future<void> _initCamera() async {
    if (widget.cameras.isEmpty) return;
    try {
      await _svc.initialize(widget.cameras);
      setState(() => _initialized = true);
    } catch (e) {
      _showSnack('Kamera başlatma hatası: $e');
    }
  }

  Future<void> _toggle() async {
    if (!_hasPermission) { await _requestPermission(); return; }
    if (!_initialized) { await _initCamera(); return; }

    if (_running) {
      await _svc.stop();
      setState(() => _running = false);
    } else {
      _svc.brightnessThreshold = _threshold;
      _svc.dotMaxMs = 200;
      _svc.charGapMs = 400;
      _svc.wordGapMs = 900;
      await _svc.start();
      setState(() {
        _running = true;
        _morse = '';
        _text = '';
      });
    }
  }

  void _clear() => setState(() { _morse = ''; _text = ''; });

  void _showSnack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  void dispose() {
    _svc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fener ile Mors Algıla')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Kamera önizleme
          if (_initialized && _svc.controller != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: _svc.controller!.value.aspectRatio,
                child: CameraPreview(_svc.controller!),
              ),
            )
          else
            Container(
              height: 200,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.camera_alt, size: 48, color: Colors.grey),
                    const SizedBox(height: 12),
                    if (!_hasPermission)
                      ElevatedButton(
                        onPressed: _requestPermission,
                        child: const Text('Kamera İzni Ver'),
                      )
                    else
                      const CircularProgressIndicator(),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),

          // Parlaklık göstergesi
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('PARLAKLIK',
                          style: TextStyle(fontSize: 11, letterSpacing: 2, color: Colors.grey)),
                      Text(
                        _brightness.toStringAsFixed(0),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                          color: _brightness > _threshold ? Colors.amber : Colors.grey,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Stack(
                    children: [
                      LinearProgressIndicator(
                        value: _brightness / 255,
                        minHeight: 12,
                        backgroundColor: Colors.grey.shade200,
                        valueColor: AlwaysStoppedAnimation(
                          _brightness > _threshold ? Colors.amber : Colors.blue,
                        ),
                      ),
                      // Eşik işareti
                      Positioned(
                        left: (_threshold / 255) *
                            (MediaQuery.of(context).size.width - 64),
                        top: 0,
                        child: Container(
                          width: 2,
                          height: 12,
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _brightness > _threshold ? '● IŞIK AÇIK' : '○ IŞIK KAPALI',
                    style: TextStyle(
                      fontSize: 12,
                      color: _brightness > _threshold ? Colors.amber : Colors.grey,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Eşik ayarı
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Text('Eşik:', style: TextStyle(fontSize: 13)),
                  Expanded(
                    child: Slider(
                      value: _threshold,
                      min: 20,
                      max: 230,
                      onChanged: (v) {
                        setState(() => _threshold = v);
                        _svc.brightnessThreshold = v;
                      },
                    ),
                  ),
                  Text(_threshold.round().toString(),
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Başlat/Durdur butonu
          ElevatedButton.icon(
            onPressed: _initialized || !_hasPermission ? _toggle : null,
            icon: Icon(_running ? Icons.stop : Icons.camera),
            label: Text(_running ? 'Algılamayı Durdur' : 'Algılamayı Başlat'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _running ? Colors.red : null,
              foregroundColor: _running ? Colors.white : null,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 16),

          // Mors çıktısı
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ALGILANAN MORS KODU',
                      style: TextStyle(fontSize: 11, letterSpacing: 2, color: Colors.grey)),
                  const SizedBox(height: 8),
                  _morse.isEmpty
                      ? const Text('Kameraya fener ile mors gönderin...',
                          style: TextStyle(color: Colors.grey, fontSize: 13))
                      : SelectableText(
                          _morse,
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
                  _text.isEmpty
                      ? const Text('—', style: TextStyle(color: Colors.grey))
                      : SelectableText(
                          _text,
                          style: const TextStyle(fontSize: 22),
                        ),
                ],
              ),
            ),
          ),

          if (_morse.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton.icon(
                onPressed: _clear,
                icon: const Icon(Icons.clear_all),
                label: const Text('Temizle'),
              ),
            ),

          const SizedBox(height: 24),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('KULLANIM KILAVUZU',
                      style: TextStyle(fontSize: 11, letterSpacing: 2, color: Colors.grey)),
                  SizedBox(height: 8),
                  Text(
                    '1. Kamerayı fener/el feneri kaynağına yöneltin\n'
                    '2. "Algılamayı Başlat" butonuna basın\n'
                    '3. Eşik değerini ışık koşuluna göre ayarlayın\n'
                    '4. Mors kodu sinyal göndermeye başlayın\n'
                    '5. "Durdur" ile sonucu görüntüleyin',
                    style: TextStyle(fontSize: 13, height: 1.6),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
