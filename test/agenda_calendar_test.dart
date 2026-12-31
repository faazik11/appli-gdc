import 'package:appli_gdc/models.dart';
import 'package:appli_gdc/theme.dart';
import 'package:appli_gdc/widgets/agenda_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  testWidgets('le calendrier montre le jour du prochain événement et change de jour', (tester) async {
    final now = DateTime.now();
    // Le 10 et le 20 du mois prochain : toujours dans le même mois, toujours à venir.
    final a = DateTime(now.year, now.month + 1, 10, 18);
    final b = DateTime(now.year, now.month + 1, 20, 20);
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final responses = <EventResponse>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          child: AgendaCalendar(
            events: [
              ChoirEvent(id: '1', kind: EventKind.prestation, title: 'Mariage', startsAt: a),
              ChoirEvent(id: '2', kind: EventKind.repetition, startsAt: b),
            ],
            myId: 'moi',
            onOpen: (_) {},
            onRespond: (_, r) => responses.add(r),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Mariage'), findsOneWidget);
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    expect(find.text('Rien de prévu ce jour.'), findsOneWidget);
    await tester.tap(find.byTooltip('Mois suivant'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mois précédent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    expect(find.text('Mariage'), findsNothing);
    // Glisser la carte vers la droite ramène à l'événement précédent (le Mariage).
    await tester.fling(find.text('Répétition').last, const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Mariage'), findsOneWidget);
    // Et vers la gauche, à la répétition suivante.
    await tester.fling(find.text('Mariage'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Mariage'), findsNothing);
  });
}
