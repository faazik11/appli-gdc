import 'package:flutter/material.dart';

import '../models.dart';
import '../services/agenda.dart';
import '../services/errors.dart';
import '../services/workshop.dart';
import '../theme.dart';
import '../widgets/agenda_calendar.dart';
import '../widgets/event_widgets.dart';
import '../widgets/library_links.dart';
import '../widgets/prestation_history.dart';
import '../widgets/swipe_cards.dart';
import '../widgets/ui.dart';
import 'attendance_screen.dart';
import 'event_form_screen.dart';
import 'event_screen.dart';
import '../services/undo.dart';

class AgendaData {
  final List<ChoirEvent> events;
  final List<Profile> members;

  const AgendaData(this.events, this.members);

  /// Sans les événements qu'on vient de supprimer (« Annuler » possible).
  AgendaData get visible => AgendaData(Undo.visible(events, (e) => e.id), members);

  List<ChoirEvent> get upcoming => events.where((e) => e.isUpcoming).toList();
  List<ChoirEvent> get past => events.where((e) => !e.isUpcoming).toList().reversed.toList();

  static Future<AgendaData> load(AgendaBackend backend) async {
    final r = await Future.wait([backend.events(), backend.members()]);
    return AgendaData(r[0] as List<ChoirEvent>, r[1] as List<Profile>);
  }
}

/// Ouvre le détail d'un événement ; renvoie true si quelque chose a changé.
Future<bool> openEvent(BuildContext context, AgendaBackend backend, Profile profile, ChoirEvent e, AgendaData data,
    [LibraryLinks? links, WorkBackend? work]) async {
  final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => EventScreen(
      links: links,
      work: work,
      backend: backend,
      event: e,
      profile: profile,
      members: data.members,
      locations: knownLocations(data.events),
    ),
  ));
  return changed == true;
}

enum _View { upcoming, past, attendance }

/// Onglet Agenda : répétitions et prestations à venir, passées, et suivi des présences.
class AgendaPanel extends StatefulWidget {
  final Profile profile;
  final AgendaBackend backend;
  final LibraryLinks? links;
  final WorkBackend? work;

  const AgendaPanel({super.key, required this.profile, required this.backend, this.links, this.work});

  @override
  State<AgendaPanel> createState() => _AgendaPanelState();
}

class _AgendaPanelState extends State<AgendaPanel> with HidesDeleted {
  AgendaData? _data;
  String? _error;
  _View _view = _View.upcoming;
  EventKind? _pastKind;
  /// « À venir » : calendrier du mois (par défaut) ou liste.
  bool _calendar = true;

  bool get _canEdit => widget.profile.isEditor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await AgendaData.load(widget.backend);
      if (mounted) {
        setState(() {
          _data = d;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Impossible de charger l\'agenda : ${explain(e)}');
    }
  }

  Future<void> _respond(ChoirEvent e, EventResponse r) async {
    try {
      await widget.backend.setResponse(e.id, widget.profile.id, r);
      await _load();
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Réponse non enregistrée : $err')));
    }
  }

  Future<void> _push(Widget screen) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (saved == true) _load();
  }

  void _newSheet() {
    final data = _data!.visible;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        // Chaque choix est une carte encadrée avec une flèche, pour bien montrer qu'il faut toucher l'une d'elles.
        Widget tile(IconData icon, Color color, String title, String subtitle, Widget screen) => Card(
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              elevation: 0,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: color.withValues(alpha: 0.45), width: 1.5),
              ),
              color: color.withValues(alpha: 0.07),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: CircleAvatar(backgroundColor: color, foregroundColor: Colors.white, child: Icon(icon)),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(subtitle),
                trailing: Icon(Icons.chevron_right_rounded, color: color, size: 30),
                onTap: () {
                  Navigator.pop(sheet);
                  _push(screen);
                },
              ),
            );
        final locations = knownLocations(data.events);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                child: Text('Que veux-tu programmer ?', style: theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text('Touche une des 3 options ci-dessous.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
              tile(Icons.date_range_rounded, AppColors.anthracite, 'Programme de la semaine',
                  'Les répétitions habituelles, horaires et lieu à ajuster',
                  WeekPlannerScreen(backend: widget.backend, events: data.events)),
              tile(Icons.music_note_rounded, AppColors.anthraciteLight, 'Une répétition',
                  'Une répétition en plus, à la date de ton choix',
                  EventFormScreen(
                      backend: widget.backend, kind: EventKind.repetition, locations: locations, links: widget.links)),
              tile(Icons.star_rounded, const Color(0xFFB8860B), 'Une prestation', 'Mariage, Fête du Mawlid…',
                  EventFormScreen(
                      backend: widget.backend, kind: EventKind.prestation, locations: locations, links: widget.links)),
            ]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = _data?.visible;
    Widget body;
    if (_error != null) {
      body = EmptyState(
        icon: Icons.wifi_off_rounded,
        title: 'Connexion impossible',
        message: _error!,
        action: FilledButton(onPressed: _load, child: const Text('Réessayer')),
      );
    } else if (data == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.only(bottom: 100), children: [
          ContentWidth(
            maxWidth: 800,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                child: Text('Agenda', style: theme.textTheme.headlineLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Text('Répétitions et prestations du groupe',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SegmentedButton<_View>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(value: _View.upcoming, label: Text('À venir')),
                    const ButtonSegment(value: _View.past, label: Text('Passés')),
                    ButtonSegment(value: _View.attendance, label: Text(_canEdit ? 'Présences' : 'Mon suivi')),
                  ],
                  selected: {_view},
                  onSelectionChanged: (s) => setState(() => _view = s.first),
                ),
              ),
              const SizedBox(height: 14),
              ...switch (_view) {
                _View.upcoming => [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                      for (final (cal, label, icon) in [
                        (true, 'Calendrier', Icons.calendar_month_rounded),
                        (false, 'Liste', Icons.view_agenda_rounded),
                      ])
                        ChoiceChip(
                          avatar: Icon(icon, size: 18),
                          showCheckmark: false,
                          label: Text(label),
                          selected: _calendar == cal,
                          onSelected: (_) => setState(() => _calendar = cal),
                        ),
                    ]),
                  ),
                  if (_calendar)
                    AgendaCalendar(
                      events: data.events,
                      myId: widget.profile.id,
                      onOpen: (e) async {
                        if (await openEvent(context, widget.backend, widget.profile, e, data, widget.links, widget.work)) _load();
                      },
                      onRespond: _respond,
                    )
                  else
                    ..._eventList(data, data.upcoming, upcoming: true),
                ],
                _View.past => [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Wrap(spacing: 8, children: [
                      for (final (k, label) in [(null, 'Tout'), (EventKind.repetition, 'Répétitions'), (EventKind.prestation, 'Prestations')])
                        ChoiceChip(
                          label: Text(label),
                          selected: _pastKind == k,
                          onSelected: (_) => setState(() => _pastKind = k),
                        ),
                    ]),
                  ),
                  if (_pastKind == EventKind.prestation)
                    PrestationHistory(
                      events: data.past.where((e) => !e.isRehearsal).toList(),
                      links: widget.links,
                      myId: widget.profile.id,
                      onOpen: (e) async {
                        if (await openEvent(context, widget.backend, widget.profile, e, data, widget.links, widget.work)) _load();
                      },
                    )
                  else
                    ..._eventList(data, data.past.where((e) => _pastKind == null || e.kind == _pastKind).toList(), upcoming: false),
                ],
                _View.attendance => [
                  _canEdit
                      ? AttendanceOverview([for (final m in data.members) MemberStats.compute(m, data.events)])
                      : MemberStatsView(MemberStats.compute(widget.profile, data.events)),
                ],
              },
            ]),
          ),
        ]),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _canEdit && data != null
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add_rounded),
              label: const Text('Programmer'),
              onPressed: _newSheet,
            )
          : null,
      body: body,
    );
  }

  List<Widget> _eventList(AgendaData data, List<ChoirEvent> events, {required bool upcoming}) {
    if (events.isEmpty) {
      return [
        EmptyState(
          icon: upcoming ? Icons.event_available_rounded : Icons.history_rounded,
          title: upcoming ? 'Rien de prévu pour l\'instant' : 'Aucun événement passé',
          message: upcoming
              ? (_canEdit
                  ? 'Programme la semaine : les membres verront la prochaine répétition et pourront répondre.'
                  : 'Les prochaines répétitions et prestations apparaîtront ici.')
              : 'L\'historique des répétitions et prestations s\'affichera ici.',
          action: upcoming && _canEdit
              ? FilledButton.icon(
                  icon: const Icon(Icons.date_range_rounded),
                  label: const Text('Programmer la semaine'),
                  onPressed: () => _push(WeekPlannerScreen(backend: widget.backend, events: data.events)),
                )
              : null,
        ),
      ];
    }
    return [
      for (final e in events)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: EventCard(
            event: e,
            myId: widget.profile.id,
            onTap: () async {
              if (await openEvent(context, widget.backend, widget.profile, e, data, widget.links, widget.work)) _load();
            },
            onRespond: upcoming ? (r) => _respond(e, r) : null,
          ),
        ),
    ];
  }
}

/// Carte d'accueil : la prochaine répétition (et la prochaine prestation) avec réponse rapide.
class NextEventsSection extends StatefulWidget {
  final Profile profile;
  final AgendaBackend backend;
  final VoidCallback onOpenAgenda;
  final LibraryLinks? links;
  final WorkBackend? work;

  const NextEventsSection(
      {super.key, required this.profile, required this.backend, required this.onOpenAgenda, this.links, this.work});

  @override
  State<NextEventsSection> createState() => _NextEventsSectionState();
}

class _NextEventsSectionState extends State<NextEventsSection> with HidesDeleted {
  AgendaData? _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await AgendaData.load(widget.backend);
      if (mounted) setState(() => _data = d);
    } catch (_) {
      // L'accueil reste utilisable même si l'agenda ne charge pas.
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data?.visible;
    if (data == null) return const SizedBox.shrink();
    // Du plus proche au plus lointain : le premier est le prochain événement.
    final items = data.upcoming..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    // Rappel : les autres événements des 3 prochaines semaines sans réponse.
    final soon = DateTime.now().add(const Duration(days: 21));
    final waiting = items
        .skip(1)
        .where((e) => e.startsAt.isBefore(soon))
        .where((e) => e.participantOf(widget.profile.id)?.response == null)
        .length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader('À venir', actionLabel: 'Agenda', onAction: widget.onOpenAgenda),
      if (waiting > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Material(
            color: AppColors.gold.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: widget.onOpenAgenda,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  const Icon(Icons.notifications_active_rounded, color: Color(0xFFB8860B)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      waiting == 1
                          ? 'Un autre événement attend ta réponse'
                          : '$waiting autres événements attendent ta réponse',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
            ),
          ),
        ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Card(
            child: ListTile(
              leading: const Icon(Icons.event_busy_rounded),
              title: const Text('Aucune répétition programmée'),
              subtitle: Text(widget.profile.isEditor ? 'Programme la semaine depuis l\'agenda' : 'Elle apparaîtra ici dès qu\'elle sera fixée'),
              onTap: widget.onOpenAgenda,
            ),
          ),
        ),
      if (items.isNotEmpty)
        // Accueil allégé : une seule carte, on la fait glisser sur le côté pour voir les suivants.
        SwipeCards(
          count: items.length,
          itemBuilder: (context, i) {
            final e = items[i];
            return EventCard(
              event: e,
              myId: widget.profile.id,
              onTap: () async {
                if (await openEvent(context, widget.backend, widget.profile, e, data, widget.links, widget.work)) _load();
              },
              onRespond: (r) async {
                await widget.backend.setResponse(e.id, widget.profile.id, r);
                _load();
              },
            );
          },
        ),
    ]);
  }
}
