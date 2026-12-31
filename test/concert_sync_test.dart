import 'package:appli_gdc/services/concert_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('le guide est celui qui a pris la main en dernier', () {
    final peers = [
      SyncPeer.fromMap({'device': 'a', 'name': 'Rayan', 'lead': 100, 'page': 3}),
      SyncPeer.fromMap({'device': 'b', 'name': 'Sara', 'lead': null}),
      SyncPeer.fromMap({'device': 'c', 'name': 'Yanis', 'lead': 200, 'page': 7}),
    ];
    expect(leaderOf(peers)!.name, 'Yanis');
    expect(leaderOf(peers)!.page, 7);
  });

  test('pas de guide quand personne ne guide', () {
    expect(leaderOf([SyncPeer.fromMap({'device': 'a', 'name': 'x'})]), isNull);
  });

  test('un canal par livret, sans caractères spéciaux', () {
    expect(ConcertSync.topic('livrets/12 Mawlid é.pdf'), 'prestation-livrets_12_Mawlid___pdf');
  });
}
