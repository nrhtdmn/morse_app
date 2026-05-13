// lib/services/morse_service.dart

const Map<String, String> morseMap = {
  'A': '.-',    'B': '-...',  'C': '-.-.',  'D': '-..',
  'E': '.',     'F': '..-.',  'G': '--.',   'H': '....',
  'I': '..',    'J': '.---',  'K': '-.-',   'L': '.-..',
  'M': '--',    'N': '-.',    'O': '---',   'P': '.--.',
  'Q': '--.-',  'R': '.-.',   'S': '...',   'T': '-',
  'U': '..-',   'V': '...-',  'W': '.--',   'X': '-..-',
  'Y': '-.--',  'Z': '--..',

  '0': '-----', '1': '.----', '2': '..---', '3': '...--',
  '4': '....-', '5': '.....', '6': '-....', '7': '--...',
  '8': '---..', '9': '----.',

  '.': '.-.-.-', ',': '--..--', '?': '..--..', "'": '.----.',
  '!': '-.-.--', '/': '-..-.', '(': '-.--.',  ')': '-.--.-',
  '&': '.-...',  ':': '---...', ';': '-.-.-.', '=': '-...-',
  '+': '.-.-.',  '-': '-....-', '_': '..--.-', '"': '.-..-.',
  r'$': '...-..-','@': '.--.-.',
};

final Map<String, String> reverseMorseMap = {
  for (final e in morseMap.entries) e.value: e.key,
};

class MorseService {
  /// Metin → Mors kodu
  static String textToMorse(String text) {
    return text
        .toUpperCase()
        .split('')
        .map((ch) {
          if (ch == ' ') return '/';
          return morseMap[ch] ?? '?';
        })
        .join(' ');
  }

  /// Mors kodu → Metin (düzeltilmiş)
  static String morseToText(String morse) {
    return morse
        .trim()
        .split('/') // 👈 ARTIK DOĞRU
        .map((word) {
          return word
              .trim()
              .split(RegExp(r'\s+')) // 👈 boşlukları düzgün ayırır
              .where((c) => c.isNotEmpty) // 👈 boşları temizler
              .map((code) => reverseMorseMap[code] ?? '?')
              .join('');
        })
        .join(' ');
  }

  /// Mors kodunu zamanlamaya çevir (audio/animasyon için)
  static List<Map<String, dynamic>> morseToTimings(
    String morse, {
    int dotMs = 100,
  }) {
    final timings = <Map<String, dynamic>>[];

    final int dashMs = dotMs * 3;
    final int symbolGap = dotMs;
    final int charGap = dotMs * 3;
    final int wordGap = dotMs * 7;

    final words = morse.trim().split('/'); // 👈 düzeltildi

    for (int wi = 0; wi < words.length; wi++) {
      final chars = words[wi]
          .trim()
          .split(RegExp(r'\s+'))
          .where((c) => c.isNotEmpty);

      for (int ci = 0; ci < chars.length; ci++) {
        final symbols = chars.elementAt(ci).split('');

        for (int si = 0; si < symbols.length; si++) {
          final sym = symbols[si];

          if (sym == '.') {
            timings.add({'type': 'on', 'duration': dotMs});
          } else if (sym == '-') {
            timings.add({'type': 'on', 'duration': dashMs});
          }

          if (si < symbols.length - 1) {
            timings.add({'type': 'off', 'duration': symbolGap});
          }
        }

        if (ci < chars.length - 1) {
          timings.add({'type': 'off', 'duration': charGap});
        }
      }

      if (wi < words.length - 1) {
        timings.add({'type': 'off', 'duration': wordGap});
      }
    }

    return timings;
  }
}