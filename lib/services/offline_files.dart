import 'package:flutter/foundation.dart';

import '../models.dart';
import 'file_store.dart';
import 'offline.dart';
import 'repository.dart';

/// Garde en arrière-plan les paroles et notes de départ de tous les chants et tous les livrets sur l'appareil,
/// pour qu'ils s'ouvrent même sans internet (sans avoir à les ouvrir une première fois).
class OfflineFiles {
  /// Fichiers déjà sur l'appareil / fichiers à garder.
  static final ready = ValueNotifier(0);
  static final total = ValueNotifier(0);
  static bool _running = false;
  static (List<Song>, List<Booklet>)? _next;

  static Future<void> sync(List<Song> songs, List<Booklet> booklets) async {
    final files = [
      for (final b in booklets)
        if (b.pdfPath != null) (Repository.bookletsBucket, b.pdfPath!),
      for (final s in songs)
        if (s.lyricsPdfPath != null) (Repository.lyricsBucket, s.lyricsPdfPath!),
      // Notes de départ : petits fichiers, utiles en prestation.
      for (final s in songs)
        if (s.noteAudioPath != null) (Repository.notesBucket, s.noteAudioPath!),
    ];
    if (_running) {
      _next = (songs, booklets);
      return;
    }
    _running = true;
    try {
      total.value = files.length;
      var n = 0;
      final missing = <(String, String)>[];
      for (final (bucket, path) in files) {
        if (await FileStore.instance.has(bucket, path)) {
          n++;
        } else {
          missing.add((bucket, path));
        }
      }
      ready.value = n;
      for (final (bucket, path) in missing) {
        if (Offline.isOffline.value) break;
        try {
          await FileStore.instance.load(bucket, path);
          ready.value = ++n;
        } catch (_) {
          // Réessayé au prochain chargement.
        }
      }
    } finally {
      _running = false;
    }
    final next = _next;
    if (next != null) {
      _next = null;
      await sync(next.$1, next.$2);
    }
  }
}
