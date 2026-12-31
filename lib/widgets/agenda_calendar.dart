import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models.dart';
import '../theme.dart';
import 'event_widgets.dart';

/// Vue calendrier de l'Agenda : une grille du mois (prestations en or, répétitions en gris).
/// On touche un jour pour voir ses événements ; flèches ou glissement pour changer de mois.
class AgendaCalendar extends StatefulWidget {
  final List<ChoirEvent> events;
  final String myId;
  final ValueChanged<ChoirEvent> onOpen;
  final void Function(ChoirEvent, EventResponse) onRespond;

  const AgendaCalendar(
      {super.key, required this.events, required this.myId, required this.onOpen, required this.onRespond});

  @override
  State<AgendaCalendar> createState() => _AgendaCalendarState();
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

class _AgendaCalendarState extends State<AgendaCalendar> {
  late DateTime _month;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    // Au départ : le jour du prochain événement (sinon aujourd'hui).
    final next = widget.events.where((e) => e.isUpcoming).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    _selected = _day(next.isNotEmpty ? next.first.startsAt : DateTime.now());
    _month = DateTime(_selected.year, _selected.month);
  }

  /// Glisser la carte du bas : jour d'événement suivant (+1) ou précédent (-1), le mois suit.
  void _step(List<DateTime> days, int dir) {
    final target = dir > 0
        ? days.where((d) => d.isAfter(_selected)).firstOrNull
        : days.where((d) => d.isBefore(_selected)).lastOrNull;
    if (target == null) return;
    setState(() {
      _dir = dir;
      _selected = target;
      _month = DateTime(target.year, target.month);
    });
  }

  int _dir = 1;

  void _shift(int months) => setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final dark = theme.brightness == Brightness.dark;
    final byDay = <DateTime, List<ChoirEvent>>{};
    for (final e in widget.events) {
      byDay.putIfAbsent(_day(e.startsAt), () => []).add(e);
    }
    for (final l in byDay.values) {
      l.sort((a, b) => a.startsAt.compareTo(b.startsAt));
    }
    final today = _day(DateTime.now());
    final first = DateTime(_month.year, _month.month);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = first.weekday - 1; // lundi en premier
    final title = DateFormat('MMMM y', 'fr_FR').format(first);
    final rehearsalBg = const Color(0xFF7F8794).withValues(alpha: dark ? 0.28 : 0.2);

    Widget cell(int n) {
      final d = DateTime(_month.year, _month.month, n);
      final list = byDay[d] ?? const [];
      final prestation = list.any((e) => !e.isRehearsal);
      final rehearsal = list.isNotEmpty && !prestation;
      final selected = d == _selected;
      final past = d.isBefore(today);
      Color? bg = prestation ? AppColors.gold : (rehearsal ? rehearsalBg : null);
      if (bg != null && past) bg = bg.withValues(alpha: bg.a * 0.55);
      return Material(
        color: bg ?? Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: selected
              ? BorderSide(color: theme.colorScheme.onSurface, width: 2)
              : (d == today ? BorderSide(color: theme.colorScheme.tertiary, width: 1.2) : BorderSide.none),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _selected = d),
          child: Center(
            child: Text('$n',
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 14,
                  fontWeight: list.isNotEmpty ? FontWeight.w600 : FontWeight.w400,
                  color: prestation ? AppColors.night : (past ? muted : theme.colorScheme.onSurface),
                )),
          ),
        ),
      );
    }

    final dayEvents = byDay[_selected] ?? const [];
    final days = byDay.keys.toList()..sort();
    Widget legend(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 5),
          Text(label, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Card(
          child: GestureDetector(
            // Glisser sur le côté change de mois.
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() > 200) _shift(v < 0 ? 1 : -1);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  IconButton(
                      tooltip: 'Mois précédent', onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
                  Expanded(
                    child: Text(title[0].toUpperCase() + title.substring(1),
                        textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                      tooltip: 'Mois suivant', onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right_rounded)),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  for (final l in ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
                    Expanded(
                      child: Text(l, textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                    ),
                ]),
                const SizedBox(height: 6),
                GridView.count(
                  crossAxisCount: 7,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 3,
                  crossAxisSpacing: 3,
                  childAspectRatio: 1.15,
                  children: [
                    for (var i = 0; i < lead; i++) const SizedBox.shrink(),
                    for (var n = 1; n <= daysInMonth; n++) cell(n),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(alignment: WrapAlignment.center, spacing: 16, children: [
                  legend(AppColors.gold, 'Prestation'),
                  legend(const Color(0xFF7F8794).withValues(alpha: 0.45), 'Répétition'),
                ]),
              ]),
            ),
          ),
        ),
      ),
      GestureDetector(
        // Glisser vers la gauche : événement suivant ; vers la droite : précédent.
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v.abs() > 150) _step(days, v < 0 ? 1 : -1);
        },
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, anim) {
            final incoming = child.key == ValueKey(_selected);
            final from = Offset((incoming ? 0.25 : -0.25) * _dir, 0);
            return FadeTransition(
              opacity: anim,
              child: SlideTransition(position: Tween(begin: from, end: Offset.zero).animate(anim), child: child),
            );
          },
          child: Column(
            key: ValueKey(_selected),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (dayEvents.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Rien de prévu ce jour.', style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                    ),
                  ),
                ),
              for (final e in dayEvents)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: EventCard(
                    event: e,
                    myId: widget.myId,
                    onTap: () => widget.onOpen(e),
                    onRespond: e.isUpcoming ? (r) => widget.onRespond(e, r) : null,
                  ),
                ),
              if (days.length > 1)
                Text('Glisse la carte sur le côté pour voir l\'événement suivant',
                    textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
            ],
          ),
        ),
      ),
    ]);
  }
}
