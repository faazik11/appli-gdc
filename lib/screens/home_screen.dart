import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models.dart';
import '../platform/links.dart';
import '../platform/pick_file.dart';
import '../services/agenda.dart';
import '../services/appearance.dart';
import '../services/badges.dart';
import '../services/errors.dart';
import '../services/file_store.dart';
import '../services/app_version.dart';
import '../services/offline.dart';
import '../services/offline_files.dart';
import '../services/page_images.dart';
import '../services/push_service.dart';
import '../services/repository.dart';
import '../services/song_search.dart';
import '../services/tasks.dart';
import '../services/undo.dart';
import '../services/workshop.dart';
import '../theme.dart';
import '../widgets/announcements.dart';
import '../widgets/install_card.dart';
import '../widgets/library_links.dart';
import '../widgets/notifications_card.dart';
import '../widgets/song_note.dart';
import '../widgets/tasks_section.dart';
import '../widgets/ui.dart';
import '../widgets/welcome_tour.dart';
import 'agenda_screen.dart';
import 'booklet_editor_screen.dart';
import 'concert_screen.dart';
import 'media_screen.dart';
import 'members_screen.dart';
import 'new_password_screen.dart';
import 'inventory_screen.dart';
import 'pdf_view_screen.dart';
import 'song_form_screen.dart';
import 'song_screen.dart';
import 'tasks_screen.dart';

class LibraryData {
  final List<Category> categories;
  final List<Song> songs;
  final List<Booklet> booklets;

  const LibraryData(this.categories, this.songs, this.booklets);
}

typedef LibraryLoader = Future<LibraryData> Function();

Future<LibraryData> _loadFromSupabase() async {
  final repo = Repository.instance;
  final r = await Future.wait([repo.categories(), repo.songs(), repo.booklets()]);
  return LibraryData(r[0] as List<Category>, r[1] as List<Song>, r[2] as List<Booklet>);
}

/// Filtre spécial : la case « En répète » (pas une vraie catégorie).
const _rehearsalFilter = -1;

enum _Tab { home, songs, agenda, recordings, booklets, inventory }

class HomeScreen extends StatefulWidget {
  final Profile profile;
  final LibraryLoader load;
  final MembersPanel? membersPanel;
  final AgendaBackend? agenda;
  final WorkBackend? work;
  final TasksBackend? tasks;
  final int initialTab;


  const HomeScreen({
    super.key,
    required this.profile,
    this.load = _loadFromSupabase,
    this.membersPanel,
    this.agenda,
    this.work,
    this.tasks,
    this.initialTab = 0,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with HidesDeleted {
  final _repo = Repository.instance;
  late final AgendaBackend _agenda = widget.agenda ?? SupabaseAgenda();
  late final WorkBackend _work = widget.work ?? SupabaseWork();
  late final TasksBackend _tasks = widget.tasks ?? SupabaseTasks();
  LibraryData _raw = const LibraryData([], [], []);

  /// Chants et livrets, sans ceux qu'on vient de supprimer (« Annuler » possible).
  LibraryData get _data {
    final hidden = Undo.hidden.value;
    if (!identical(hidden, _filteredFor) || !identical(_raw, _filteredFrom)) {
      _filteredFor = hidden;
      _filteredFrom = _raw;
      _filtered = LibraryData(_raw.categories, Undo.visible(_raw.songs, (s) => s.id), Undo.visible(_raw.booklets, (b) => b.id));
    }
    return _filtered;
  }

  LibraryData _filtered = const LibraryData([], [], []);
  Set<String>? _filteredFor;
  LibraryData? _filteredFrom;
  bool _loading = true;
  String? _error;
  _Tab _tab = _Tab.home;
  int? _categoryFilter;
  String _query = '';
  final _search = TextEditingController();

  /// Dernière visite de l'onglet Chants sur ce téléphone (pour la pastille) et chants marqués « Nouveau ».
  DateTime? _songsSeenAt;
  final Set<String> _newSongIds = {};

  @override
  void initState() {
    super.initState();
    _tab = _tabs[widget.initialTab.clamp(0, _tabs.length - 1)];
    Badges.agenda.addListener(_badgesChanged);
    Badges.songsSeenAt().then((at) {
      if (!mounted) return;
      setState(() => _songsSeenAt = at);
      if (_inSongs) _markSongsSeen();
    });
    Offline.watchNetwork();
    Offline.backOnline.addListener(_load);
    DeviceLinks.listen(_openTarget);
    _load().then((_) {
      final target = DeviceLinks.take();
      if (target != null) {
        _openTarget(target);
      } else if (mounted) {
        WelcomeTour.maybeShow(context, widget.profile);
      }
    });
    PushService.refresh();
  }

  @override
  void dispose() {
    Badges.agenda.removeListener(_badgesChanged);
    Offline.backOnline.removeListener(_load);
    _search.dispose();
    super.dispose();
  }

  void _badgesChanged() {
    if (mounted) setState(() {});
  }

  bool get _inSongs => _tab == _Tab.songs || _tab == _Tab.booklets;

  int get _newSongsCount {
    final seen = _songsSeenAt;
    if (seen == null) return 0;
    return _data.songs.where((s) => s.createdAt != null && s.createdAt!.isAfter(seen)).length;
  }

  /// Onglet Chants ouvert : les nouveaux chants gardent leur mention « Nouveau » et la pastille s'efface.
  void _markSongsSeen() {
    final seen = _songsSeenAt;
    if (seen == null || _newSongsCount == 0) return;
    setState(() {
      _newSongIds.addAll(_data.songs.where((s) => s.createdAt != null && s.createdAt!.isAfter(seen)).map((s) => s.id));
      _songsSeenAt = DateTime.now().toUtc();
    });
    Badges.markSongsSeen(_data.songs).then((at) {
      if (mounted) _songsSeenAt = at;
    });
  }

  Future<void> _load() async {
    // Lire l'agenda met à jour la pastille des réponses manquantes.
    _agenda.events().then((_) {}, onError: (_) {});
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() {
        _raw = data;
        _loading = false;
        _error = null;
      });
      if (_inSongs) _markSongsSeen();
      if (!Offline.isOffline.value) OfflineFiles.sync(data.songs, data.booklets).ignore();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Impossible de charger les chants : ${explain(e)}';
      });
    }
  }

  bool get _canEdit => widget.profile.isEditor;
  List<Category> get _songCategories => _data.categories.where((c) => !c.isBooklets).toList();
  /// Ordre des cases voulu par Rayan : Arabe, Français / Mariage, International / Dou^a.
  static const _gridOrder = ['Chants Arabe', 'Chants Français', 'Chants Mariage', 'Chants International', 'دعاء Dou^a'];
  List<Category> get _gridCategories {
    int rank(Category c) {
      final i = _gridOrder.indexOf(c.name);
      return i < 0 ? _gridOrder.length : i;
    }

    return _songCategories..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  Category? _categoryOf(Song s) => _data.categories.where((c) => c.id == s.categoryId).firstOrNull;
  List<_Tab> get _tabs => [
        _Tab.home,
        _Tab.songs,
        _Tab.agenda,
        _Tab.recordings,
        _Tab.inventory,
      ];
  // Membres (admins) : dans le menu du compte, pour garder 5 onglets au plus.

  // ---------- Navigation vers les autres écrans ----------

  /// Notification touchée : ouvre l'événement, la tâche ou le chant dont elle parle.
  Future<void> _openTarget(String target) async {
    final m = RegExp(r'^(event|1h|veille|relance|tache-etat|tache-msg|tache|chant|annonce)-([0-9a-fA-F-]{36})')
        .firstMatch(target);
    if (m == null || !mounted) return;
    final kind = m[1]!;
    final id = m[2]!;
    Navigator.of(context).popUntil((r) => r.isFirst);
    try {
      switch (kind) {
        case 'annonce':
          setState(() => _tab = _Tab.home);
        case 'chant':
          var song = _data.songs.where((s) => s.id == id).firstOrNull;
          if (song == null) {
            await _load();
            song = _data.songs.where((s) => s.id == id).firstOrNull;
          }
          if (song != null && mounted) await _openSong(song);
        case 'tache' || 'tache-etat' || 'tache-msg':
          final r = await Future.wait<dynamic>([_tasks.tasks(), _agenda.members()]);
          final task = (r[0] as List<ChoirTask>).where((t) => t.id == id).firstOrNull;
          if (task == null || !mounted) return;
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TaskScreen(
                profile: widget.profile, backend: _tasks, agenda: _agenda, task: task, members: r[1] as List<Profile>),
          ));
        default:
          final data = await AgendaData.load(_agenda);
          final event = data.events.where((e) => e.id == id).firstOrNull;
          if (event == null || !mounted) return;
          await openEvent(context, _agenda, widget.profile, event, data, _links, _work);
      }
    } catch (_) {
      // Sans réseau ou élément supprimé : l'appli reste sur l'accueil.
    }
  }

  Future<void> _openSong(Song song) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SongScreen(
        song: song,
        category: _categoryOf(song),
        canEdit: _canEdit,
        onEdit: () => _openSongForm(song: song),
        onChanged: _load,
      ),
    ));
  }

  /// Ajoute ou retire un chant de la playlist « En répète » (appui long sur la ligne).
  Future<void> _toggleRehearsal(Song song) async {
    final on = !song.inRehearsal;
    final ok = await attempt(() => _repo.setInRehearsal(song.id, on));
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(on ? '« ${song.title} » ajouté à En répète' : '« ${song.title} » retiré de En répète')));
    _load();
  }

  Future<void> _clearRehearsal() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Vider « En répète » ?'),
        content: const Text('Les chants restent dans la bibliothèque, seule la liste est vidée.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Vider')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (await attempt(_repo.clearRehearsal)) _load();
  }

  Future<void> _openSongForm({Song? song, int? categoryId}) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SongFormScreen(categories: _songCategories, song: song, initialCategoryId: categoryId),
    ));
    if (saved == true) _load();
  }

  Future<void> _openBookletEditor({Booklet? booklet}) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => BookletEditorScreen(categories: _songCategories, songs: _data.songs, booklet: booklet),
    ));
    if (saved == true) _load();
  }


  void _openConcert(Booklet b) {
    if (b.pdfPath == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ConcertScreen(
          title: b.title, bucket: Repository.bookletsBucket, path: b.pdfPath!, notes: bookletNotes(b, _data.songs)),
    ));
  }

  LibraryLinks get _links => LibraryLinks(
        songs: _data.songs,
        categories: _data.categories,
        booklets: _data.booklets,
        openSong: _openSong,
        openBooklet: _openBooklet,
        openConcert: _openConcert,
      );

  void _openBooklet(Booklet b) {
    if (b.pdfPath == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PdfViewScreen(
          title: b.title, bucket: Repository.bookletsBucket, path: b.pdfPath!, notes: bookletNotes(b, _data.songs)),
    ));
  }

  Future<void> _importBooklet() async {
    final file = await pickOneFile(type: FileType.custom, extensions: ['pdf']);
    if (file == null || !mounted) return;
    final title = await _askText(context, 'Titre du livret', initial: file.name.replaceAll('.pdf', ''));
    if (title == null || title.isEmpty) return;
    final bytes = await file.readAsBytes();
    final path = await _repo.upload(Repository.bookletsBucket, file.name, bytes, 'application/pdf');
    await _repo.saveBooklet(title: title, parts: const [], pdfPath: path);
    _load();
  }

  void _newBookletSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: CategoryIcon(CategoryStyle.of('Livrets'), size: 40),
              title: const Text('Créer un livret'),
              subtitle: const Text('Choisis les chants, les parties, et le PDF se fait tout seul'),
              onTap: () {
                Navigator.pop(sheet);
                _openBookletEditor();
              },
            ),
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.upload_file_rounded)),
              title: const Text('Importer un livret PDF'),
              subtitle: const Text('Un livret que tu as déjà'),
              onTap: () {
                Navigator.pop(sheet);
                _importBooklet();
              },
            ),
          ]),
        ),
      ),
    );
  }

  /// Télécharge livrets, paroles et audios pour qu'ils s'ouvrent sans attendre, même hors connexion.
  Future<void> _downloadAll() async {
    final files = [
      for (final b in _data.booklets)
        if (b.pdfPath != null) (Repository.bookletsBucket, b.pdfPath!),
      for (final s in _data.songs)
        if (s.lyricsPdfPath != null) (Repository.lyricsBucket, s.lyricsPdfPath!),
      for (final s in _data.songs)
        if (s.audioPath != null) (Repository.audioBucket, s.audioPath!),
    ];
    // Les livrets sont aussi préparés page par page pour le mode concert.
    final booklets = _data.booklets.where((b) => b.pdfPath != null).toList();
    final total = files.length + booklets.length;
    final media = MediaQuery.of(context);
    final width = PageImages.widthFor(media.size.width, media.size.height, media.devicePixelRatio);
    final progress = ValueNotifier(0);
    final step = ValueNotifier('Téléchargement des fichiers');
    var failed = 0;
    var cancelled = false;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Téléchargement'),
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, n, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: total == 0 ? 1 : n / total),
            const SizedBox(height: 12),
            Text('${step.value} · $n / $total'),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.pop(ctx);
            },
            child: const Text('Arrêter'),
          ),
        ],
      ),
    );
    for (final (bucket, path) in files) {
      if (cancelled) return;
      try {
        await FileStore.instance.load(bucket, path);
      } catch (_) {
        failed++;
      }
      progress.value++;
    }
    step.value = 'Préparation des livrets';
    for (final b in booklets) {
      if (cancelled) return;
      final pages = PageImages(bucket: Repository.bookletsBucket, path: b.pdfPath!, width: width);
      await pages.start();
      pages.dispose();
      progress.value++;
    }
    if (!mounted || cancelled) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(failed == 0
          ? 'Tout est gardé sur cet appareil : ${files.length} fichiers, livrets prêts pour le mode prestation.'
          : '${files.length - failed} fichiers gardés, $failed n\'ont pas pu être téléchargés.'),
    ));
  }

  // ---------- Mise en page ----------

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900;
    // Téléphone couché : barre sur le côté pour garder toute la hauteur au contenu.
    final phoneLandscape = size.width > size.height && size.height < 500;
    final body = _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
            ? EmptyState(
                icon: Icons.wifi_off_rounded,
                title: 'Connexion impossible',
                message: _error!,
                action: FilledButton(onPressed: _load, child: const Text('Réessayer')),
              )
            : switch (_tab) {
                _Tab.home => _homeTab(wide),
                _Tab.songs => _songsTab(),
                _Tab.agenda => AgendaPanel(profile: widget.profile, backend: _agenda, links: _links, work: _work),
                _Tab.booklets => _bookletsTab(wide),
                _Tab.recordings => MediaScreen(backend: _work, agenda: _agenda, canEdit: _canEdit),
                _Tab.inventory => InventoryScreen(backend: _work, canEdit: _canEdit),
              };

    final destinations = [
      for (final t in _tabs)
        switch (t) {
          _Tab.home => (Icons.home_outlined, Icons.home_rounded, 'Accueil', t),
          _Tab.songs => (Icons.library_music_outlined, Icons.library_music_rounded, 'Chants', t),
          _Tab.agenda => (Icons.event_outlined, Icons.event_rounded, 'Agenda', t),
          _Tab.booklets => (Icons.menu_book_outlined, Icons.menu_book_rounded, 'Livrets', t), // dans l'onglet Chants
          _Tab.recordings => (Icons.video_library_outlined, Icons.video_library_rounded, wide ? 'Enregistrements' : 'Enreg.', t),
          _Tab.inventory => (Icons.inventory_2_outlined, Icons.inventory_2_rounded, 'Inventaire', t),
        },
    ];
    // Les livrets sont dans l'onglet Chants.
    final index = _tabs.indexOf(_tab == _Tab.booklets ? _Tab.songs : _tab);
    void select(int i) {
      setState(() {
        _tab = _tabs[i];
        if (_tab == _Tab.songs && i != index) _backToCategories();
      });
      if (_inSongs) _markSongsSeen();
    }

    // Pastille rouge avec un chiffre, cachée quand il n'y a rien.
    int badgeOf(_Tab t) => switch (t) {
          _Tab.songs => _inSongs ? 0 : _newSongsCount,
          _Tab.agenda => Badges.agenda.value,
          _ => 0,
        };
    Widget icon(_Tab t, IconData data) {
      final n = badgeOf(t);
      return Badge.count(
        count: n,
        isLabelVisible: n > 0,
        backgroundColor: AppColors.badgeRed,
        textColor: Colors.white,
        child: Icon(data),
      );
    }

    final fab = _fab();
    final page = Column(children: [
      ValueListenableBuilder<bool>(
        valueListenable: Offline.isOffline,
        builder: (context, offline, _) => !offline
            ? const SizedBox.shrink()
            : Material(
                color: AppColors.anthracite,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(children: [
                      const Icon(Icons.cloud_off_rounded, color: AppColors.goldLight, size: 18),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text('Hors connexion : tu vois les dernières données enregistrées',
                            style: TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 12.5)),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppColors.goldLight),
                        onPressed: _load,
                        child: const Text('Réessayer'),
                      ),
                    ]),
                  ),
                ),
              ),
      ),
      Expanded(child: body),
    ]);
    if (wide || phoneLandscape) {
      return Scaffold(
        floatingActionButton: fab,
        body: Row(children: [
          SafeArea(
            right: false,
            child: NavigationRail(
            extended: size.width >= 1200,
            labelType: phoneLandscape ? NavigationRailLabelType.selected : null,
            groupAlignment: phoneLandscape ? 0 : null,
            selectedIndex: index,
            onDestinationSelected: select,
            leading: phoneLandscape
                ? null
                : const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: AppLogo(size: 48)),
            destinations: [
              for (final d in destinations)
                NavigationRailDestination(icon: icon(d.$4, d.$1), selectedIcon: icon(d.$4, d.$2), label: Text(d.$3)),
            ],
          )),
          const VerticalDivider(width: 1),
          Expanded(child: SafeArea(child: page)),
        ]),
      );
    }
    return Scaffold(
      floatingActionButton: fab,
      body: SafeArea(bottom: false, child: page),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: select,
        destinations: [
          for (final d in destinations)
            NavigationDestination(icon: icon(d.$4, d.$1), selectedIcon: icon(d.$4, d.$2), label: d.$3),
        ],
      ),
    );
  }

  Widget? _fab() {
    if (!_canEdit || _loading) return null;
    return switch (_tab) {
      _Tab.songs => FloatingActionButton.extended(
          icon: const Icon(Icons.add_rounded),
          label: const Text('Nouveau chant'),
          onPressed: () => _openSongForm(categoryId: _categoryFilter),
        ),
      _Tab.booklets => FloatingActionButton.extended(
          icon: const Icon(Icons.auto_stories_rounded),
          label: const Text('Nouveau livret'),
          onPressed: _newBookletSheet,
        ),
      _ => null,
    };
  }

  // ---------- Accueil ----------

  Widget _homeTab(bool wide) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        _hero(),
        ContentWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AnnouncementsSection(profile: widget.profile, backend: _agenda),
            TasksSection(profile: widget.profile, backend: _tasks, agenda: _agenda),
            NextEventsSection(
              profile: widget.profile,
              backend: _agenda,
              onOpenAgenda: () => setState(() => _tab = _Tab.agenda),
              links: _links,
              work: _work,
            ),
            const SizedBox(height: 8),
            const NotificationsCard(),
            const InstallCard(),
          ]),
        ),
      ]),
    );
  }

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _enableNotifications() async {
    if (PushService.state.value == PushState.blocked) {
      _snack('Les notifications sont bloquées : autorise-les pour l\'appli GDC dans les réglages du téléphone.');
      return;
    }
    try {
      final result = await PushService.enable();
      _snack(result == PushState.on ? 'Notifications activées.' : 'Notifications pas activées.');
    } catch (e) {
      _snack('Impossible d\'activer les notifications : ${explain(e)}');
    }
  }

  /// Bandeau compact : logo, bonjour et date, compte.
  Widget _hero() {
    final firstName = widget.profile.fullName.trim().split(' ').first;
    final today = DateFormat('EEEE d MMMM', 'fr_FR').format(DateTime.now());
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Stack(children: [
        Positioned(
          right: 70,
          top: -24,
          child: Icon(Icons.music_note_rounded, size: 110, color: Colors.white.withValues(alpha: 0.06)),
        ),
        ContentWidth(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 14),
              child: Row(children: [
                const AppLogo(size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(firstName.isEmpty ? 'Bonjour !' : 'Bonjour $firstName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'DMSerifDisplay', color: Colors.white, fontSize: 22, height: 1.15)),
                    Text(_capitalize(today),
                        style: TextStyle(fontFamily: 'Poppins', color: AppColors.goldLight.withValues(alpha: 0.95), fontSize: 12.5)),
                  ]),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Mon compte',
                  onSelected: (v) async {
                    if (v == 'password') {
                      Navigator.of(context).push(MaterialPageRoute(
                          builder: (ctx) => NewPasswordScreen(onDone: () => Navigator.of(ctx).pop())));
                    }
                    if (v == 'appearance') Appearance.choose(context);
                    if (v == 'members') {
                      Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => Scaffold(
                              appBar: AppBar(), body: SafeArea(child: widget.membersPanel ?? const MembersPanel()))));
                    }
                    if (v == 'logout') {
                      await PushService.disable();
                      Supabase.instance.client.auth.signOut();
                    }
                    if (v == 'notifs-off') {
                      await PushService.disable();
                      _snack('Notifications coupées sur ce téléphone.');
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(enabled: false, child: Text('${widget.profile.fullName} · ${roleLabel(widget.profile.role)}')),
                    if (PushService.state.value == PushState.on)
                      const PopupMenuItem(value: 'notifs-off', child: Text('Couper les notifications'))
                    else if (PushService.state.value != PushState.unsupported)
                      // onTap : appelé pendant le toucher, nécessaire pour que l'iPhone pose la question.
                      PopupMenuItem(onTap: _enableNotifications, child: const Text('Activer les notifications')),
                    if (widget.profile.isAdmin)
                      const PopupMenuItem(value: 'members', child: Text('Membres, sauvegarde, stockage')),
                    const PopupMenuItem(value: 'appearance', child: Text('Apparence : clair / sombre')),
                    const PopupMenuItem(value: 'password', child: Text('Changer mon mot de passe')),
                    const PopupMenuItem(value: 'logout', child: Text('Se déconnecter')),
                    const PopupMenuItem(
                        enabled: false, height: 32, child: Text('Version $appVersion', style: TextStyle(fontSize: 12))),
                  ],
                  child: Avatar(widget.profile.fullName, radius: 18),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  // ---------- Chants ----------

  /// Haut de l'onglet Chants : bascule entre les chants et les livrets.
  Widget _libraryHeader() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: SegmentedButton<_Tab>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _Tab.songs, icon: Icon(Icons.library_music_rounded), label: Text('Chants')),
            ButtonSegment(value: _Tab.booklets, icon: Icon(Icons.menu_book_rounded), label: Text('Livrets')),
          ],
          selected: {_tab},
          onSelectionChanged: (v) => setState(() => _tab = v.first),
        ),
      );

  /// Chants du prochain événement qui en a (programme ou chants à travailler), pour les retrouver vite.
  late Future<ChoirEvent?> _nextWithSongs = _findNextWithSongs();

  Future<ChoirEvent?> _findNextWithSongs() async {
    try {
      final now = DateTime.now().subtract(const Duration(hours: 3));
      final events = await _agenda.events();
      return events.where((e) => e.startsAt.isAfter(now) && e.songIds.isNotEmpty).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Widget _songsTab() {
    final theme = Theme.of(context);
    final rehearsal = _data.songs.where((s) => s.inRehearsal).toList()
      ..sort((a, b) => b.inRehearsalSince!.compareTo(a.inRehearsalSince!)); // dernier ajouté en premier
    final inRehearsalView = _categoryFilter == _rehearsalFilter;
    final category = inRehearsalView
        ? Category(id: _rehearsalFilter, name: 'En répète')
        : _songCategories.where((c) => c.id == _categoryFilter).firstOrNull;
    final searching = _query.isNotEmpty;
    // Titre en premier, puis les chants dont les paroles contiennent les mots cherchés.
    final (songs, inLyrics) = SongSearch.run(
        (inRehearsalView ? rehearsal : _data.songs)
            .where((s) => _categoryFilter == null || inRehearsalView || s.categoryId == _categoryFilter),
        _query);
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900 ? 4 : 2;

    Widget rows(List<Song> list) => Column(children: [
          for (final s in list)
            SongRow(
              song: s,
              category: _categoryOf(s),
              isNew: _newSongIds.contains(s.id),
              onTap: () => _openSong(s),
              onLongPress: _canEdit ? () => _toggleRehearsal(s) : null,
            ),
        ]);

    final inList = category != null || searching;

    final searchField = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: TextField(
        controller: _search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          hintText: category == null ? 'Rechercher un chant' : 'Rechercher dans ${category.name}',
          suffixIcon: searching
              ? IconButton(
                  tooltip: 'Effacer',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() {
                    _search.clear();
                    _query = '';
                  }),
                )
              : null,
        ),
        onChanged: (v) => setState(() => _query = v.trim()),
      ),
    );

    // Dans une catégorie ou une recherche : retour aux cases, toujours visible en haut.
    final backBar = Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 20, 4),
      child: Row(children: [
        IconButton(
          tooltip: 'Toutes les catégories',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => setState(_backToCategories),
        ),
        if (category != null) ...[
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: CategoryStyle.of(category.name).color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(child: Text(category?.name ?? 'Recherche', style: theme.textTheme.titleLarge)),
        if (inRehearsalView && _canEdit && rehearsal.isNotEmpty && !searching)
          TextButton(onPressed: _clearRehearsal, child: const Text('Vider'))
        else
          Text('${songs.length + inLyrics.length}',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ]),
    );

    final list = RefreshIndicator(
      onRefresh: () async {
        setState(() => _nextWithSongs = _findNextWithSongs());
        await _load();
      },
      child: ListView(padding: const EdgeInsets.only(bottom: 100), children: [
        ContentWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!inList) ...[
              if (rehearsal.isNotEmpty || _canEdit)
                // « En répète » sur toute la largeur, les catégories en dessous.
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: SizedBox(
                    height: 96,
                    child: CategoryCard(
                      name: 'En répète',
                      count: rehearsal.length,
                      countLabel: 'chants',
                      onTap: () => setState(() => _categoryFilter = _rehearsalFilter),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Builder(builder: (context) {
                  final cats = _gridCategories;
                  Widget card(Category c) => CategoryCard(
                        name: c.name,
                        count: _data.songs.where((s) => s.categoryId == c.id).length,
                        countLabel: c.name.contains('Dou^a') ? 'dou^a' : 'chants',
                        onTap: () => setState(() => _categoryFilter = c.id),
                      );
                  // Case seule sur la dernière ligne : elle prend toute la largeur.
                  final lone = cats.length % columns == 1 && columns > 1 ? cats.removeLast() : null;
                  return Column(children: [
                    GridView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 116),
                      children: [for (final c in cats) card(c)],
                    ),
                    if (lone != null) Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: SizedBox(height: 96, child: card(lone)),
                    ),
                  ]);
                }),
              ),
              if (_newSongIds.isNotEmpty) ...[
                SectionHeader(_newSongIds.length == 1 ? 'Nouveau chant' : 'Nouveaux chants'),
                rows(_data.songs.where((s) => _newSongIds.contains(s.id)).toList()),
              ],
              FutureBuilder<ChoirEvent?>(
                future: _nextWithSongs,
                builder: (context, snap) {
                  final e = snap.data;
                  final list = e == null
                      ? const <Song>[]
                      : [for (final id in e.songIds) ..._data.songs.where((s) => s.id == id)];
                  if (list.isEmpty) return const SizedBox.shrink(); // rien à montrer : section cachée
                  final when = DateFormat('EEE d MMM', 'fr_FR').format(e!.startsAt);
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SectionHeader(e.isRehearsal ? 'Répétition du $when' : 'Prestation du $when'),
                    rows(list),
                  ]);
                },
              ),
            ],
            if (inList) ...[
              const SizedBox(height: 6),
              if (songs.isEmpty && inLyrics.isEmpty)
                EmptyState(
                  icon: inRehearsalView && !searching ? Icons.playlist_play_rounded : Icons.search_off_rounded,
                  title: inRehearsalView && !searching ? 'Aucun chant en répète' : 'Aucun chant trouvé',
                  message: searching
                      ? 'Essaie un autre mot.'
                      : inRehearsalView
                          ? 'Ouvre un chant et touche l\'icône liste en haut, ou fais un appui long sur sa ligne.'
                          : 'Cette catégorie est encore vide.',
                )
              else ...[
                rows(songs),
                if (inLyrics.isNotEmpty) ...[
                  const SectionHeader('Dans les paroles'),
                  rows(inLyrics),
                ],
              ],
            ],
          ]),
        ),
      ]),
    );

    // Haut fixe (ne défile pas) ; la recherche garde sa place pour ne pas fermer le clavier.
    // Retour du téléphone (Android) ou geste : revient aux catégories au lieu de quitter.
    return PopScope(
      canPop: !inList,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_backToCategories);
      },
      child: Column(children: [
        ContentWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!inList) _libraryHeader() else const SizedBox(height: 12),
            KeyedSubtree(key: const ValueKey('recherche'), child: searchField),
            if (inList) backBar,
          ]),
        ),
        Expanded(child: list),
      ]),
    );
  }

  void _backToCategories() {
    _categoryFilter = null;
    _search.clear();
    _query = '';
  }

  // ---------- Livrets ----------

  Widget _bookletsTab(bool wide) {
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 100), children: [
        ContentWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _libraryHeader(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Les programmes de vos prestations',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ),
            if (_data.booklets.any((b) => b.pdfPath != null) || _data.songs.any((s) => s.hasPdf))
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const _OfflineFilesStatus(),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.download_for_offline_rounded),
                    label: const Text('Garder aussi les audios'),
                    onPressed: _downloadAll,
                  ),
                ]),
              ),
            if (_data.booklets.isEmpty)
              EmptyState(
                icon: Icons.auto_stories_rounded,
                title: 'Aucun livret',
                message: _canEdit
                    ? 'Crée un livret en choisissant les chants : sommaire et parties sont générés automatiquement.'
                    : 'Les livrets des prochaines prestations apparaîtront ici.',
                action: _canEdit
                    ? FilledButton.icon(
                        icon: const Icon(Icons.auto_stories_rounded),
                        label: const Text('Créer un livret'),
                        onPressed: () => _openBookletEditor())
                    : null,
              )
            else
              Column(children: [
                for (final b in _data.booklets)
                  BookletRow(booklet: b, onTap: () => _openBooklet(b), menu: _canEdit ? _bookletMenu(b) : null),
              ]),
          ]),
        ),
      ]),
    );
  }

  Widget _bookletMenu(Booklet b) => PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert_rounded),
        onSelected: (action) async {
          if (action == 'edit') _openBookletEditor(booklet: b);
          if (action == 'delete' && await _confirm(context, 'Supprimer « ${b.title} » ?')) {
            if (await Undo.delete(id: b.id, message: '« ${b.title} » supprimé', delete: () => _repo.deleteBooklet(b))) _load();
          }
        },
        itemBuilder: (_) => [
          if (b.parts.isNotEmpty) const PopupMenuItem(value: 'edit', child: Text('Modifier')),
          const PopupMenuItem(value: 'delete', child: Text('Supprimer')),
        ],
      );
}

String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

Future<String?> _askText(BuildContext context, String label, {String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(label),
      content: TextField(controller: controller, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext context, String message) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
      ],
    ),
  );
  return ok ?? false;
}


/// « Disponibles sans internet » : où en est la copie des paroles et livrets sur l'appareil.
class _OfflineFilesStatus extends StatelessWidget {
  const _OfflineFilesStatus();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([OfflineFiles.ready, OfflineFiles.total]),
      builder: (_, __) {
        final total = OfflineFiles.total.value;
        if (total == 0) return const SizedBox.shrink();
        final ready = OfflineFiles.ready.value;
        final done = ready >= total;
        return Row(children: [
          Icon(done ? Icons.offline_pin_rounded : Icons.downloading_rounded,
              size: 20, color: done ? Colors.green : theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              done
                  ? 'Paroles, notes et livrets disponibles sans internet'
                  : 'Copie pour consulter sans internet : $ready / $total',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ]);
      },
    );
  }
}
