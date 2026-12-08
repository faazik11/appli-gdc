import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models.dart';
import '../platform/device_files.dart';
import 'offline.dart';

/// Pastilles rouges du menu du bas (comme WhatsApp) : nombre de choses à voir.
class Badges {
  /// Événements à venir auxquels le membre n'a pas encore répondu.
  static final agenda = ValueNotifier(0);

  static String? get _userId {
    try {
      return Supabase.instance.client.auth.currentUser?.id ?? Offline.userId;
    } catch (_) {
      return Offline.userId; // Supabase pas encore prêt (tests)
    }
  }

  /// Recompte les réponses manquantes ; appelé à chaque lecture de l'agenda.
  static void updateAgenda(List<ChoirEvent> events) {
    final me = _userId;
    if (me == null) return;
    agenda.value = events.where((e) => e.isUpcoming && e.participantOf(me)?.response == null).length;
  }

  // ---------- Nouveaux chants (retenu sur ce téléphone) ----------

  static String get _songsKey => 'pastilles/${_userId ?? 'anonyme'}/chants-vus';

  /// Date à laquelle le membre a ouvert l'onglet Chants pour la dernière fois.
  /// Première fois sur ce téléphone : les chants de la dernière semaine comptent comme nouveaux.
  static Future<DateTime> songsSeenAt() async {
    final saved = await deviceGet(_songsKey);
    final parsed = saved == null || saved.isEmpty ? null : DateTime.tryParse(utf8.decode(saved));
    if (parsed != null) return parsed;
    final start = DateTime.now().toUtc().subtract(const Duration(days: 7));
    await _saveSongsSeen(start);
    return start;
  }

  /// Retient que tous les chants de [songs] ont été vus.
  /// Prend aussi la date du plus récent chant, au cas où l'heure du téléphone serait en retard.
  static Future<DateTime> markSongsSeen(List<Song> songs) async {
    var at = DateTime.now().toUtc();
    for (final s in songs) {
      final c = s.createdAt?.toUtc();
      if (c != null && c.isAfter(at)) at = c;
    }
    await _saveSongsSeen(at);
    return at;
  }

  static Future<void> _saveSongsSeen(DateTime at) =>
      devicePut(_songsKey, Uint8List.fromList(utf8.encode(at.toUtc().toIso8601String())));
}
