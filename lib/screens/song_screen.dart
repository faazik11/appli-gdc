import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../models.dart';
import '../services/file_store.dart';
import '../widgets/pdf_pages_view.dart';
import '../services/errors.dart';
import '../services/repository.dart';
import '../theme.dart';
import '../widgets/audio_player_bar.dart';
import '../widgets/song_note.dart';
import 'lyrics_edit_screen.dart';

/// Écran de répétition : vidéo YouTube ou audio en haut, paroles en dessous.
class SongScreen extends StatefulWidget {
  final Song song;
  final Category? category;
  final bool canEdit;
  final VoidCallback onEdit;
  final Future<String> Function(String bucket, String path)? signUrl;

  /// Appelé quand la note du chant a été enregistrée ou supprimée.
  final VoidCallback? onChanged;

  const SongScreen({
    super.key,
    required this.song,
    this.category,
    required this.canEdit,
    required this.onEdit,
    this.signUrl,
    this.onChanged,
  });

  @override
  State<SongScreen> createState() => _SongScreenState();
}

enum _Source { youtube, audio }

class _SongScreenState extends State<SongScreen> {
  final _repo = Repository.instance;
  YoutubePlayerController? _youtube;
  Future<String>? _audioUrl;
  bool _hasPdf = false;
  _Source? _source;
  bool _mediaVisible = true;
  // Mode « paroles seules » : choisi à la main, ou automatique en paysage sur téléphone.
  bool _focusRequested = false;
  bool _showControlsInLandscape = false;
  late String? _notePath = widget.song.noteAudioPath;
  late String? _pdfPath = widget.song.lyricsPdfPath;
  late bool _inRehearsal = widget.song.inRehearsal;

  Future<void> _toggleRehearsal() async {
    final on = !_inRehearsal;
    if (!await attempt(() => _repo.setInRehearsal(widget.song.id, on)) || !mounted) return;
    setState(() => _inRehearsal = on);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(on ? 'Ajouté à « En répète »' : 'Retiré de « En répète »')));
    widget.onChanged?.call();
  }

  Future<String> _sign(String bucket, String path) =>
      (widget.signUrl ?? _repo.signedUrl)(bucket, path);

  /// Audio gardé sur l'appareil (lisible hors connexion), sinon lien en ligne.
  Future<String> _audioSource(String path) async {
    if (widget.signUrl == null) {
      try {
        final bytes = await FileStore.instance.load(Repository.audioBucket, path);
        final local = await localUrl(bytes, audioContentType(path.split('.').last));
        if (local != null) return local;
      } catch (_) {}
    }
    return _sign(Repository.audioBucket, path);
  }

  @override
  void initState() {
    super.initState();
    // On lit les paroles en chantant : l'écran ne doit pas se mettre en veille.
    WakelockPlus.enable().catchError((_) {});
    final song = widget.song;
    final videoId =
        song.youtubeUrl == null ? null : YoutubePlayerController.convertUrlToId(song.youtubeUrl!);
    if (videoId != null) {
      _youtube = YoutubePlayerController.fromVideoId(
        videoId: videoId,
        params: const YoutubePlayerParams(showFullscreenButton: true),
      );
      _source = _Source.youtube;
    }
    if (song.audioPath != null) {
      _audioUrl = _audioSource(song.audioPath!);
      _source ??= _Source.audio;
    }
    if (song.lyricsPdfPath != null) {
      _hasPdf = true;
    }
  }

  @override
  void dispose() {
    _youtube?.close();
    WakelockPlus.disable().catchError((_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final theme = Theme.of(context);
    final style = CategoryStyle.of(widget.category?.name ?? '');
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 1000 && size.height >= 600;
    final phoneLandscape = size.width > size.height && size.height < 500;
    final focus = _focusRequested || (phoneLandscape && !_showControlsInLandscape);

    final header = Container(
      decoration: BoxDecoration(gradient: style.gradient),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconTheme(
              data: const IconThemeData(color: Colors.white),
              child: Row(children: [
                const BackButton(color: Colors.white),
                const Spacer(),
                if (_notePath != null || widget.canEdit)
                  IconButton(
                    tooltip: _notePath != null ? 'Note du chant' : 'Enregistrer la note',
                    icon: Icon(_notePath != null ? Icons.music_note_rounded : Icons.mic_none_rounded),
                    onPressed: () => showSongNote(
                      context,
                      songId: song.id,
                      songTitle: song.title,
                      notePath: _notePath,
                      canEdit: widget.canEdit,
                      onChanged: (path) {
                        if (mounted) setState(() => _notePath = path);
                        widget.onChanged?.call();
                      },
                    ),
                  ),
                if (widget.canEdit)
                  IconButton(
                    tooltip: _inRehearsal ? 'Retirer de « En répète »' : 'Ajouter à « En répète »',
                    icon: Icon(_inRehearsal ? Icons.playlist_add_check_rounded : Icons.playlist_add_rounded),
                    onPressed: _toggleRehearsal,
                  ),
                if (song.youtubeUrl != null)
                  IconButton(
                    tooltip: 'Ouvrir dans YouTube',
                    icon: const Icon(Icons.open_in_new_rounded),
                    onPressed: () => launchUrl(Uri.parse(song.youtubeUrl!), mode: LaunchMode.externalApplication),
                  ),
                if (_source != null && !wide)
                  IconButton(
                    tooltip: _mediaVisible ? 'Masquer le lecteur' : 'Afficher le lecteur',
                    icon: Icon(_mediaVisible ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                    onPressed: () => setState(() => _mediaVisible = !_mediaVisible),
                  ),
                if (_hasPdf)
                  IconButton(
                    tooltip: 'Paroles en plein écran',
                    icon: const Icon(Icons.fullscreen_rounded),
                    onPressed: () => setState(() {
                      _focusRequested = true;
                      _showControlsInLandscape = false;
                    }),
                  ),
                if (widget.canEdit)
                  IconButton(
                    tooltip: 'Modifier le chant',
                    icon: const Icon(Icons.edit_rounded),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onEdit();
                    },
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(14)),
                  child: Icon(style.icon, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(song.title,
                        style: const TextStyle(fontFamily: 'DMSerifDisplay', fontFamilyFallback: ['Amiri'], color: Colors.white, fontSize: 26, height: 1.15)),
                    if (widget.category != null || song.tags.isNotEmpty)
                      Text([if (widget.category != null) widget.category!.name, ...song.tags].join(' · '),
                          style: TextStyle(fontFamily: 'Poppins', color: Colors.white.withValues(alpha: 0.85), fontSize: 13)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );

    final media = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_youtube != null && _audioUrl != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SegmentedButton<_Source>(
            segments: const [
              ButtonSegment(value: _Source.youtube, label: Text('Vidéo'), icon: Icon(Icons.smart_display_rounded)),
              ButtonSegment(value: _Source.audio, label: Text('Audio'), icon: Icon(Icons.headphones_rounded)),
            ],
            selected: {_source!},
            onSelectionChanged: (s) {
              if (s.first == _Source.audio) _youtube?.pauseVideo();
              setState(() => _source = s.first);
            },
          ),
        ),
      // Le lecteur reste monté quand il est masqué, pour que le son continue.
      if (_youtube != null)
        Offstage(
          offstage: _source != _Source.youtube,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: wide ? 420 : 260),
              child: YoutubePlayer(controller: _youtube!),
            ),
          ),
        ),
      if (_audioUrl != null && _source == _Source.audio)
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: FutureBuilder<String>(
              future: _audioUrl,
              builder: (context, snap) => snap.hasData ? AudioPlayerBar(url: snap.data!) : const LinearProgressIndicator(),
            ),
          ),
        ),
      if (song.notes != null)
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.gold.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.sticky_note_2_rounded, size: 18, color: theme.colorScheme.tertiary),
            const SizedBox(width: 10),
            Expanded(child: Text(song.notes!, style: theme.textTheme.bodyMedium)),
          ]),
        ),
    ]);

    final lyrics = Card(
      clipBehavior: Clip.antiAlias,
      shape: focus ? const RoundedRectangleBorder() : null,
      margin: EdgeInsets.zero,
      child: !_hasPdf
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Pas encore de PDF de paroles pour ce chant.', textAlign: TextAlign.center),
              ),
            )
          : Stack(children: [
              Positioned.fill(
                child: PdfPagesView(key: ValueKey(_pdfPath), bucket: Repository.lyricsBucket, path: _pdfPath!),
              ),
              if (widget.canEdit && !focus)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: FloatingActionButton.extended(
                    heroTag: null,
                    onPressed: _editLyrics,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Modifier le texte'),
                  ),
                ),
            ]),
    );

    // En plein écran, le lecteur reste monté (caché) pour que la musique continue.
    final content = wide && _source != null && !focus
        ? Padding(
            padding: const EdgeInsets.all(20),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 5, child: SingleChildScrollView(child: media)),
              const SizedBox(width: 20),
              Expanded(flex: 6, child: lyrics),
            ]),
          )
        : Padding(
            padding: focus ? EdgeInsets.zero : const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_source != null || song.notes != null)
                Offstage(
                  offstage: !_mediaVisible || focus,
                  child: Padding(padding: const EdgeInsets.only(bottom: 14), child: media),
                ),
              Expanded(child: lyrics),
            ]),
          );

    return Scaffold(
      body: Column(children: [
        if (!focus) header,
        Expanded(
          child: Stack(children: [
            Positioned.fill(child: focus ? SafeArea(child: content) : content),
            if (focus)
              Positioned(
                top: 8,
                right: 8,
                child: SafeArea(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _focusButton(Icons.arrow_back_rounded, 'Retour', () => Navigator.pop(context)),
                    const SizedBox(width: 8),
                    if (_notePath != null) ...[
                      NoteButton(path: _notePath!, songTitle: song.title),
                      const SizedBox(width: 8),
                    ],
                    _focusButton(Icons.fullscreen_exit_rounded, 'Afficher le lecteur', () => setState(() {
                          _focusRequested = false;
                          _showControlsInLandscape = true;
                        })),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Future<void> _editLyrics() async {
    final path = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => LyricsEditScreen(song: widget.song.copyWithPdf(_pdfPath)),
    ));
    if (path == null || !mounted) return;
    setState(() => _pdfPath = path);
    widget.onChanged?.call();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Paroles corrigées.')));
  }

  Widget _focusButton(IconData icon, String tooltip, VoidCallback onPressed) => Material(
        color: AppColors.anthracite.withValues(alpha: 0.75),
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tooltip,
          icon: Icon(icon, color: Colors.white),
          onPressed: onPressed,
        ),
      );
}
