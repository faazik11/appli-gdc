import '../models.dart';
import 'arabic_forms.dart';

/// Recherche des chants : d'abord par le titre (ou un mot-clé), puis dans les paroles.
class SongSearch {
  SongSearch._();

  static final _lyricsKey = Expando<String>();
  static final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static const _latin = {
    'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'ç': 'c', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
    'î': 'i', 'ï': 'i', 'í': 'i', 'ô': 'o', 'ö': 'o', 'ó': 'o', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u', //
    'ÿ': 'y', 'ñ': 'n', 'œ': 'oe', 'æ': 'ae',
  };

  static const _arabic = {
    'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ة': 'ه', 'ى': 'ي', 'ؤ': 'و', 'ئ': 'ي', //
    'ۀ': 'ه', 'ھ': 'ه', 'ہ': 'ه', 'ی': 'ي', 'ک': 'ك',
  };

  /// Texte comparable : minuscules, sans accents ni harakat, alif/ta marbouta unifiés,
  /// ponctuation remplacée par des espaces.
  static String normalize(String s) {
    final b = StringBuffer();
    var space = true;
    for (final r in s.toLowerCase().runes) {
      // Harakat, chadda, tatweel, marques coraniques, caractères invisibles.
      if ((r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640 || (r >= 0x06D6 && r <= 0x06ED)) continue;
      if (r == 0x200B || r == 0x200C || r == 0x200D || r == 0x200E || r == 0x200F) continue;
      var c = arabicForms[r] ?? String.fromCharCode(r);
      c = c.split('').map((ch) => _arabic[ch] ?? _latin[ch] ?? ch).join();
      final letter = _letter.hasMatch(c);
      if (letter) {
        b.write(c);
        space = false;
      } else if (!space) {
        b.write(' ');
        space = true;
      }
    }
    return b.toString().trim();
  }

  static String _lyrics(Song s) => _lyricsKey[s] ??= normalize(s.lyricsText ?? '');

  static bool _all(String text, List<String> words) => words.every(text.contains);

  /// (chants trouvés par le titre, chants trouvés seulement dans les paroles).
  static (List<Song>, List<Song>) run(Iterable<Song> songs, String query) {
    final words = normalize(query).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return (songs.toList(), const []);
    final byTitle = <Song>[];
    final byLyrics = <Song>[];
    for (final s in songs) {
      if (_all(normalize([s.title, ...s.tags].join(' ')), words)) {
        byTitle.add(s);
      } else if (_all(_lyrics(s), words)) {
        byLyrics.add(s);
      }
    }
    return (byTitle, byLyrics);
  }
}
