import 'package:appli_gdc/models.dart';
import 'package:appli_gdc/services/song_search.dart';
import 'package:flutter_test/flutter_test.dart';

Song _song(String id, String title, [String? lyrics]) => Song(id: id, title: title, categoryId: 1, lyricsText: lyrics);

void main() {
  test('normalise accents, harakat, alif et ponctuation', () {
    expect(SongSearch.normalize('Élève, à LÀ-bas !'), 'eleve a la bas');
    expect(SongSearch.normalize('إِلَهِي يَا رَحْمَـــنُ'), 'الهي يا رحمن');
    expect(SongSearch.normalize('صلاة'), 'صلاه');
  });

  test('le titre passe avant les paroles', () {
    final songs = [
      _song('1', 'Ô lumière', 'chantons ensemble'),
      _song('2', 'Autre chant', 'la lumière du matin'),
      _song('3', 'Rien', 'تَعَالَوْا'),
    ];
    final (title, lyrics) = SongSearch.run(songs, 'lumiere');
    expect(title.map((s) => s.id), ['1']);
    expect(lyrics.map((s) => s.id), ['2']);
    final (t2, l2) = SongSearch.run(songs, 'تعالوا');
    expect(t2, isEmpty);
    expect(l2.map((s) => s.id), ['3']);
    expect(SongSearch.run(songs, 'matin lumière').$2.map((s) => s.id), ['2']);
  });
}
