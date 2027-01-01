import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../services/concert_sync.dart';
import '../services/page_images.dart';
import '../services/repository.dart';
import '../widgets/linked_page.dart';
import '../theme.dart';
import '../widgets/pdf_pages_view.dart';
import '../widgets/song_note.dart';

/// Mode concert : le livret en plein écran, page par page, écran toujours allumé.
/// Toutes les pages sont préparées en images à l'avance (et gardées sur l'appareil)
/// pour qu'elles tournent instantanément, même sur un long livret.
class ConcertScreen extends StatefulWidget {
  final String title;
  final String bucket;
  final String path;

  /// Notes de départ des chants du livret, par titre (voir [bookletNotes]).
  final Map<String, String?> notes;

  const ConcertScreen({super.key, required this.title, required this.bucket, required this.path, this.notes = const {}});

  @override
  State<ConcertScreen> createState() => _ConcertScreenState();
}

class _ConcertScreenState extends State<ConcertScreen> {
  final _pageController = PageController();
  final _pdfController = PdfViewerController();
  PageImages? _images;
  int _page = 0;
  bool _controls = true;
  ConcertSync? _sync;

  /// Vrai pendant un saut de page demandé par le guide (pas un geste d'ici).
  bool _remoteJump = false;

  List<Uint8List?> get _pages => _images?.pages ?? const [];
  int get _ready => _images?.ready ?? 0;
  bool get _fallback => _images?.fallback ?? false;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    keepNotesOffline(widget.notes.values);
    _startSync();
  }

  Future<void> _startSync() async {
    String name = 'Quelqu\'un';
    try {
      final p = await Repository.instance.currentProfile();
      if (p != null && p.fullName.trim().isNotEmpty) name = p.fullName.trim();
    } catch (_) {}
    if (!mounted) return;
    _sync = ConcertSync(path: widget.path, name: name, onPage: _goFromLeader)
      ..addListener(_syncChanged)
      ..start();
  }

  void _syncChanged() {
    if (mounted) setState(() {});
  }

  /// Le guide a tourné la page : on la montre ici aussi, tout de suite.
  void _goFromLeader(int page) {
    if (!mounted || page == _page) return;
    _remoteJump = true;
    if (_fallback) {
      _pdfController.jumpToPage(page + 1);
    } else if (_pageController.hasClients && page < _pages.length) {
      _pageController.jumpToPage(page);
    }
    _remoteJump = false;
  }

  /// Une page a changé ici : le guide l'annonce, un suiveur qui tourne lui-même se détache.
  void _pageShown(int page) {
    final sync = _sync;
    if (sync == null) return;
    if (!_remoteJump && sync.otherLeader != null && sync.following && page != sync.leaderPage) sync.detach();
    sync.pageChanged(page);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_images == null) {
      final media = MediaQuery.of(context);
      _images = PageImages(
        bucket: widget.bucket,
        path: widget.path,
        width: PageImages.widthFor(media.size.width, media.size.height, media.devicePixelRatio),
      )..addListener(_changed);
      _images!.start();
    }
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _decodeAround(_page);
    // Le livret vient d'arriver : on se met sur la page du guide.
    final sync = _sync;
    final target = sync?.leaderPage;
    if (sync != null && target != null && sync.following && !sync.leading && sync.otherLeader != null && target != _page) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goFromLeader(target));
    }
  }

  @override
  void dispose() {
    _images?.dispose();
    _sync?.dispose();
    WakelockPlus.disable().catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Décode d'avance les pages voisines : le changement de page est immédiat.
  void _decodeAround(int page) {
    for (var k = page - 1; k <= page + 2; k++) {
      if (k >= 0 && k < _pages.length && _pages[k] != null) {
        precacheImage(MemoryImage(_pages[k]!), context);
      }
    }
  }

  /// Chant de la page affichée et sa note, s'il en a une.
  (String, String)? get _currentNote {
    final outline = _images?.outline ?? const [];
    final song = songAtPage(outline, widget.notes.keys.toSet(), _page);
    final path = song == null ? null : widget.notes[song];
    return path == null ? null : (song!, path);
  }

  void _turn(int delta) {
    if (_fallback) {
      delta > 0 ? _pdfController.nextPage() : _pdfController.previousPage();
      return;
    }
    final target = (_page + delta).clamp(0, max(0, _pages.length - 1)).toInt();
    // Changement instantané, même si on enchaîne les pages très vite.
    if (_pageController.hasClients) _pageController.jumpToPage(target);
  }

  Widget _viewer() {
    final error = _images?.error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Impossible d\'ouvrir le livret : $error',
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
        ),
      );
    }
    if (_fallback) {
      return SfPdfViewer.memory(
        _images!.pdf!,
        controller: _pdfController,
        pageLayoutMode: PdfPageLayoutMode.single,
        scrollDirection: PdfScrollDirection.horizontal,
        canShowScrollHead: false,
        canShowPaginationDialog: false,
        onTap: (_) => setState(() => _controls = !_controls),
        onPageChanged: (d) {
          setState(() => _page = d.newPageNumber - 1);
          _pageShown(_page);
        },
      );
    }
    if (_pages.isEmpty) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: AppColors.gold),
          SizedBox(height: 16),
          Text('Téléchargement du livret…', style: TextStyle(fontFamily: 'Poppins', color: Colors.white)),
        ]),
      );
    }
    return PageView.builder(
      controller: _pageController,
      itemCount: _pages.length,
      onPageChanged: (i) {
        setState(() => _page = i);
        _images?.focus = i;
        _decodeAround(i);
        _pageShown(i);
      },
      itemBuilder: (context, i) {
        final img = _pages[i];
        if (img == null) {
          return const Center(child: CircularProgressIndicator(color: AppColors.gold));
        }
        // Téléphone en paysage : la page prend toute la largeur et défile verticalement.
        final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
        // Les titres du sommaire mènent directement au chant.
        final page = LinkedPage(
          image: img,
          ratio: _images!.ratio,
          links: _images!.linksOf(i),
          onLink: (target) => _turn(target - _page),
        );
        return GestureDetector(
          onTap: () => setState(() => _controls = !_controls),
          child: InteractiveViewer(
            maxScale: 4,
            child: landscape
                ? SingleChildScrollView(child: page)
                : Center(child: page),
          ),
        );
      },
    );
  }

  /// Petit bandeau toujours visible : qui guide, ou « Revenir avec le guide ».
  Widget _syncPill(ConcertSync sync) {
    final other = sync.otherLeader;
    String? text;
    VoidCallback? onTap;
    var highlight = false;
    if (sync.leading) {
      final n = sync.followers;
      text = 'Tu guides les paroles · ${n == 0 ? 'aucune autre tablette' : n == 1 ? '1 tablette suit' : '$n tablettes suivent'}';
      onTap = _openSyncSheet;
    } else if (other != null && sync.following) {
      text = 'Guidé par ${other.name}';
      onTap = _openSyncSheet;
    } else if (other != null) {
      text = 'Revenir sur la page de ${other.name}';
      onTap = sync.follow;
      highlight = true;
    }
    if (text == null) return const SizedBox.shrink();
    if (!highlight && !_controls) {
      // Écran épuré : juste un point doré pour dire que la synchro marche.
      return IgnorePointer(
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: sync.connected ? AppColors.gold : Colors.redAccent, shape: BoxShape.circle),
        ),
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: highlight ? AppColors.gold : Colors.black.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(highlight ? Icons.sync_rounded : Icons.cast_connected_rounded,
              size: 16, color: highlight ? Colors.black : (sync.connected ? AppColors.goldLight : Colors.redAccent)),
          const SizedBox(width: 8),
          Text(sync.connected ? text : '$text · hors ligne',
              style: TextStyle(fontFamily: 'Poppins', fontSize: 13, color: highlight ? Colors.black : Colors.white)),
        ]),
      ),
    );
  }

  Future<void> _openSyncSheet() async {
    final sync = _sync;
    if (sync == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: sync,
        builder: (ctx, _) {
          final other = sync.otherLeader;
          final n = sync.followers;
          final others = n == 0 ? 'Aucune autre tablette n\'est ouverte sur ce livret pour l\'instant.' : n == 1 ? '1 autre tablette est ouverte sur ce livret.' : '$n autres tablettes sont ouvertes sur ce livret.';
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Synchroniser les tablettes', style: TextStyle(fontFamily: 'DMSerifDisplay', fontSize: 24)),
                const SizedBox(height: 8),
                if (!sync.connected)
                  const Text('Pas de connexion pour l\'instant : la synchro reprendra dès que le réseau revient.',
                      style: TextStyle(color: Colors.redAccent)),
                if (sync.leading) ...[
                  Text('Tu guides les paroles. Quand tu tournes une page, elle tourne aussi chez tout le monde. $others'),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Arrêter de guider'),
                    onPressed: () {
                      sync.stopLeading();
                      Navigator.pop(ctx);
                    },
                  ),
                ] else if (other != null) ...[
                  Text('${other.name} guide les paroles${sync.leaderPage == null ? '' : ' (page ${sync.leaderPage! + 1})'}.'),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Suivre ses pages'),
                    subtitle: const Text('Si tu tournes toi-même, tu arrêtes de suivre.'),
                    value: sync.following,
                    onChanged: (v) => v ? sync.follow() : sync.detach(),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.front_hand_rounded),
                    label: const Text('Prendre la main'),
                    onPressed: () {
                      sync.lead();
                      Navigator.pop(ctx);
                    },
                  ),
                ] else ...[
                  Text('Une seule personne tourne les pages, et elles tournent sur toutes les tablettes ouvertes sur ce livret en mode prestation. $others'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    icon: const Icon(Icons.cast_connected_rounded),
                    label: const Text('Je guide les paroles'),
                    onPressed: () {
                      sync.lead();
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ]),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _fallback ? null : _pages.length;
    final preparing = !_fallback && _pages.isNotEmpty && _ready < _pages.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _turn(1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => _turn(1),
          const SingleActivator(LogicalKeyboardKey.space): () => _turn(1),
          const SingleActivator(LogicalKeyboardKey.pageDown): () => _turn(1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _turn(-1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => _turn(-1),
          const SingleActivator(LogicalKeyboardKey.pageUp): () => _turn(-1),
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
        },
        child: Focus(
          autofocus: true,
          child: Stack(children: [
            Positioned.fill(child: _viewer()),
            // Zones de tapotement : gauche = page précédente, droite = page suivante.
            Positioned(left: 0, top: 80, bottom: 80, width: 70, child: GestureDetector(onTap: () => _turn(-1))),
            Positioned(right: 0, top: 80, bottom: 80, width: 70, child: GestureDetector(onTap: () => _turn(1))),
            if (_sync case final sync?) Positioned(left: 0, right: 0, bottom: 44, child: SafeArea(child: Center(child: _syncPill(sync)))),
            AnimatedOpacity(
              opacity: _controls ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !_controls,
                child: SafeArea(
                  child: Column(children: [
                    Container(
                      margin: const EdgeInsets.all(10),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(30)),
                      child: Row(children: [
                        IconButton(
                          tooltip: 'Quitter le mode prestation',
                          color: Colors.white,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Text(widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w600)),
                        ),
                        if (_currentNote case (final song, final path))
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: NoteButton(path: path, songTitle: song),
                          ),
                        if (_sync != null)
                          IconButton(
                            tooltip: 'Synchroniser les tablettes',
                            color: _sync!.leading || _sync!.otherLeader != null ? AppColors.goldLight : Colors.white,
                            icon: const Icon(Icons.cast_connected_rounded),
                            onPressed: _openSyncSheet,
                          ),
                        if (!_fallback && _pages.isNotEmpty)
                          IconButton(
                            tooltip: 'Sommaire',
                            color: Colors.white,
                            icon: const Icon(Icons.toc_rounded),
                            onPressed: () async {
                              final page = await showOutline(context, _images!);
                              if (page != null && _pageController.hasClients) _pageController.jumpToPage(page);
                            },
                          ),
                        if (total != null && total > 0)
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Text('${_page + 1} / $total',
                                style: const TextStyle(fontFamily: 'Poppins', color: AppColors.goldLight)),
                          ),
                      ]),
                    ),
                    if (preparing)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 24),
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(14)),
                        child: Column(children: [
                          Text('Préparation des pages : $_ready / ${_pages.length}',
                              style: const TextStyle(fontFamily: 'Poppins', fontSize: 12.5, color: Colors.white)),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: _ready / _pages.length,
                            color: AppColors.gold,
                            backgroundColor: Colors.white24,
                          ),
                        ]),
                      ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text('Glisse ou touche les bords pour tourner les pages · touche le centre pour masquer',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontFamily: 'Poppins', fontSize: 12, color: Colors.white.withValues(alpha: 0.7))),
                    ),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
