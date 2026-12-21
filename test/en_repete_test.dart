import 'package:appli_gdc/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('« En répète » lu depuis la base', () {
    final base = {'id': 'a', 'title': 'T', 'category_id': 1};
    expect(Song.fromMap(base).inRehearsal, isFalse);
    final s = Song.fromMap({...base, 'en_repete_depuis': '2026-12-21T09:00:00Z'});
    expect(s.inRehearsal, isTrue);
    expect(s.copyWithPdf('x.pdf').inRehearsal, isTrue);
  });
}
