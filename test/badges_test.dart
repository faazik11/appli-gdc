import 'package:flutter_test/flutter_test.dart';
import 'package:appli_gdc/models.dart';
import 'package:appli_gdc/services/badges.dart';
import 'package:appli_gdc/services/offline.dart';

void main() {
  test('pastille Agenda : événements à venir sans réponse', () {
    Offline.userId = 'moi';
    final soon = DateTime.now().add(const Duration(days: 2));
    final past = DateTime.now().subtract(const Duration(days: 2));
    Badges.updateAgenda([
      ChoirEvent(id: '1', kind: EventKind.repetition, startsAt: soon),
      ChoirEvent(id: '2', kind: EventKind.prestation, startsAt: soon, participants: const [
        Participant(profileId: 'autre', response: EventResponse.present),
      ]),
      ChoirEvent(id: '3', kind: EventKind.repetition, startsAt: soon, participants: const [
        Participant(profileId: 'moi', response: EventResponse.absent),
      ]),
      ChoirEvent(id: '4', kind: EventKind.repetition, startsAt: past),
    ]);
    expect(Badges.agenda.value, 2);
  });
}
