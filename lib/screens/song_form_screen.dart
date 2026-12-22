import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../models.dart';
import '../platform/pick_file.dart';
import '../services/lyrics_corrections.dart';
import '../services/lyrics_layout.dart';
import '../services/errors.dart';
import '../services/repository.dart';
import '../services/workshop.dart';
import '../services/undo.dart';

/// Ajout ou modification d'un chant (réservé aux chefs de chœur et admins).
class SongFormScreen extends StatefulWidget {
  final List<Category> categories;
  final Song? song;
  final int? initialCategoryId;

  const SongFormScreen({super.key, required this.categories, this.song, this.initialCategoryId});

  @override
  State<SongFormScreen> createState() => _SongFormScreenState();
}

class _SongFormScreenState extends State<SongFormScreen> {
  final _repo = Repository.instance;
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.song?.title);
  late final _youtube = TextEditingController(text: widget.song?.youtubeUrl);
  late final _tags = TextEditingController(text: widget.song?.tags.join(', '));
  late final _notes = TextEditingController(text: widget.song?.notes);
  late int _categoryId =
      widget.song?.categoryId ?? widget.initialCategoryId ?? widget.categories.first.id;
  PlatformFile? _pdf;
  PlatformFile? _audio;
  late bool _keepPdf = widget.song?.lyricsPdfPath != null;
  late bool _keepAudio = widget.song?.audioPath != null;
  bool _saving = false;
  bool _notify = false;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final old = widget.song;
      var pdfPath = _keepPdf ? old?.lyricsPdfPath : null;
      var audioPath = _keepAudio ? old?.audioPath : null;
      String? lyricsText;
      if (_pdf != null) {
        final bytes = await _pdf!.readAsBytes();
        pdfPath = await _repo.upload(Repository.lyricsBucket, _pdf!.name, bytes, 'application/pdf');
        lyricsText = lyricsTextOf(bytes);
      }
      if (_audio != null) {
        audioPath = await _repo.upload(Repository.audioBucket, _audio!.name,
            await _audio!.readAsBytes(), audioTypeOf(_audio!.name));
      }
      await _repo.saveSong(
        id: old?.id,
        title: _title.text.trim(),
        categoryId: _categoryId,
        youtubeUrl: _youtube.text,
        notes: _notes.text,
        tags: _tags.text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList(),
        lyricsPdfPath: pdfPath,
        audioPath: audioPath,
        lyricsText: lyricsText,
        notifyMembers: old == null && _notify,
      );
      // Nouveau PDF déposé à la main : les corrections faites dans l'appli ne s'y appliquent plus.
      if (old != null && pdfPath != old.lyricsPdfPath) await LyricsCorrections.forget(old.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Enregistrement impossible : ${explain(e)}')));
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text('Supprimer « ${widget.song!.title} » ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final song = widget.song!;
    Navigator.pop(context, true);
    Undo.delete(id: song.id, message: '« ${song.title} » supprimé', delete: () => _repo.deleteSong(song));
  }

  Widget _fileRow({
    required IconData icon,
    required String label,
    required String? pickedName,
    required bool hasExisting,
    required VoidCallback onPick,
    required VoidCallback onClear,
  }) {
    final status = pickedName ?? (hasExisting ? 'Fichier enregistré' : 'Aucun fichier');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      subtitle: Text(status),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (pickedName != null || hasExisting)
          IconButton(tooltip: 'Retirer', icon: const Icon(Icons.close_rounded), onPressed: onClear),
        OutlinedButton(onPressed: onPick, child: const Text('Choisir')),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.song == null ? 'Nouveau chant' : 'Modifier le chant'),
        actions: [
          if (widget.song != null)
            IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_rounded), onPressed: _delete),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Titre'),
              validator: (v) => (v?.trim().isEmpty ?? true) ? 'Titre obligatoire' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: 'Catégorie'),
              items: [
                for (final c in widget.categories) DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v!),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _youtube,
              decoration: const InputDecoration(
                labelText: 'Lien YouTube (facultatif)',
                hintText: 'https://www.youtube.com/watch?v=…',
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                return YoutubePlayerController.convertUrlToId(v.trim()) == null
                    ? 'Lien YouTube non reconnu'
                    : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _tags,
              decoration: const InputDecoration(
                labelText: 'Mots-clés (séparés par des virgules)',
                hintText: 'Ramadan, Mawlid…',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Notes pour les choristes'),
            ),
            const SizedBox(height: 16),
            _fileRow(
              icon: Icons.description_rounded,
              label: 'Paroles (PDF)',
              pickedName: _pdf?.name,
              hasExisting: _keepPdf,
              onPick: () async {
                final f = await pickOneFile(type: FileType.custom, extensions: ['pdf']);
                if (f != null) setState(() => _pdf = f);
              },
              onClear: () => setState(() {
                _pdf = null;
                _keepPdf = false;
              }),
            ),
            _fileRow(
              icon: Icons.audiotrack_rounded,
              label: 'Audio (MP3, M4A, WAV…)',
              pickedName: _audio?.name,
              hasExisting: _keepAudio,
              onPick: () async {
                // Sans filtre « audio/* » : selon le téléphone, il grise ou cache des fichiers audio.
                final f = await pickOneFile();
                if (f == null) return;
                final dot = f.name.lastIndexOf('.');
                final type = dot < 0 ? null : audioTypes[f.name.substring(dot + 1).toLowerCase()];
                if (type == null || type == 'audio/webm') {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Format non reconnu. Choisis un fichier audio (mp3, m4a, wav, aac, ogg ou flac).')));
                  }
                  return;
                }
                setState(() => _audio = f);
              },
              onClear: () => setState(() {
                _audio = null;
                _keepAudio = false;
              }),
            ),
            if (widget.song == null) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.notifications_active_rounded),
                title: const Text('Prévenir les membres'),
                subtitle: const Text('Une notification pour qu\'ils commencent à travailler ce chant'),
                value: _notify,
                onChanged: (v) => setState(() => _notify = v),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_rounded),
              label: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }
}
