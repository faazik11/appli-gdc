import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Une tablette présente dans le mode prestation d'un livret.
class SyncPeer {
  final String device;
  final String name;

  /// Depuis quand elle guide les paroles (ms), ou null si elle suit.
  final int? leadSince;

  const SyncPeer({required this.device, required this.name, this.leadSince});

  factory SyncPeer.fromMap(Map<String, dynamic> m) => SyncPeer(
        device: m['device'] as String? ?? '',
        name: m['name'] as String? ?? '',
        leadSince: (m['lead'] as num?)?.toInt(),
      );
}

/// Le guide : la tablette qui a pris la main en dernier (une seule à la fois).
SyncPeer? leaderOf(Iterable<SyncPeer> peers) {
  SyncPeer? best;
  for (final p in peers) {
    if (p.leadSince == null) continue;
    if (best == null ||
        p.leadSince! > best.leadSince! ||
        (p.leadSince == best.leadSince && p.device.compareTo(best.device) > 0)) {
      best = p;
    }
  }
  return best;
}

/// Synchro du mode prestation : une personne guide, les pages tournent sur toutes
/// les tablettes ouvertes sur le même livret (Supabase Realtime, sans table).
///
/// La présence (qui est là, qui guide) ne change qu'à l'arrivée et quand on prend ou
/// rend la main : Supabase coupe le canal au-delà de 5 mises à jour de présence par
/// 30 s. Les pages passent uniquement par des messages « broadcast », et le guide
/// redit sa page toutes les [beat] : une tablette qui a raté un message se recale vite.
class ConcertSync extends ChangeNotifier {
  final String path;
  final String name;

  /// Appelé quand le guide change de page et que cette tablette le suit.
  final void Function(int page) onPage;

  ConcertSync({required this.path, required this.name, required this.onPage});

  final device = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
  static const beat = Duration(seconds: 2);
  RealtimeChannel? _channel;
  Timer? _beat;
  List<SyncPeer> peers = const [];
  bool connected = false;

  /// Cette tablette suit le guide (sinon elle feuillette librement).
  bool following = true;
  int? _leadSince;
  int _page = 0;

  /// Dernière page annoncée par le guide.
  int? leaderPage;

  bool get leading => _leadSince != null;
  SyncPeer? get leader => leaderOf(peers);

  /// Le guide, s'il s'agit d'une autre tablette.
  SyncPeer? get otherLeader {
    final l = leader;
    return l == null || l.device == device ? null : l;
  }

  int get followers => peers.where((p) => p.device != device && p.leadSince == null).length;

  /// Nom du canal : un par livret.
  static String topic(String path) => 'prestation-${path.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}';

  void start() {
    final ch = Supabase.instance.client.channel(topic(path), opts: RealtimeChannelConfig(key: device));
    _channel = ch;
    ch
        .onBroadcast(event: 'page', callback: (payload) {
          final from = payload['device'];
          final page = (payload['page'] as num?)?.toInt();
          if (page == null || from == device) return;
          final l = leader;
          // Le message peut arriver avant la présence du guide : on le garde quand même.
          if (l != null && from != l.device) return;
          _fromLeader(page);
        })
        // Une tablette arrive : le guide lui donne sa page tout de suite.
        .onBroadcast(event: 'hello', callback: (_) {
          if (leading) _sendPage();
        })
        .onPresenceSync((_) => _sync())
        .subscribe((status, _) {
          connected = status == RealtimeSubscribeStatus.subscribed;
          if (connected) {
            _track();
            ch.sendBroadcastMessage(event: 'hello', payload: {'device': device});
          }
          notifyListeners();
        });
  }

  void _sync() {
    final ch = _channel;
    if (ch == null) return;
    final list = <SyncPeer>[];
    for (final s in ch.presenceState()) {
      for (final p in s.presences) {
        list.add(SyncPeer.fromMap(Map<String, dynamic>.from(p.payload)));
      }
    }
    peers = list;
    final l = leader;
    if (leading && l != null && l.device != device) {
      // Quelqu'un d'autre a pris la main : on repasse en suiveur.
      _leadSince = null;
      _beat?.cancel();
      following = true;
      _track();
    }
    notifyListeners();
  }

  void _fromLeader(int page) {
    final changed = leaderPage != page;
    leaderPage = page;
    // Même page redite : on se recale quand même si on s'en était écarté sans le vouloir.
    if (following && !leading) onPage(page);
    if (changed) notifyListeners();
  }

  final _tracks = <DateTime>[];
  Timer? _trackLater;

  /// Met à jour la présence, au plus 4 fois par 30 s (Supabase coupe au-delà de 5).
  void _track() {
    final now = DateTime.now();
    _tracks.removeWhere((t) => now.difference(t) > const Duration(seconds: 30));
    if (_tracks.length >= 4) {
      _trackLater ??= Timer(const Duration(seconds: 30) - now.difference(_tracks.first), () {
        _trackLater = null;
        _track();
      });
      return;
    }
    _tracks.add(now);
    _channel?.track({'device': device, 'name': name, 'lead': _leadSince}).catchError((_) => ChannelResponse.error);
  }

  /// La page affichée ici a changé.
  void pageChanged(int page) {
    if (page == _page) return;
    _page = page;
    if (leading) _sendPage();
  }

  void _sendPage() {
    if (!connected) return;
    _channel?.sendBroadcastMessage(event: 'page', payload: {'device': device, 'page': _page}).catchError((_) => ChannelResponse.error);
  }

  /// Prend la main : les autres tablettes suivent cette page.
  void lead() {
    _leadSince = DateTime.now().millisecondsSinceEpoch;
    _track();
    _sendPage();
    _beat?.cancel();
    _beat = Timer.periodic(beat, (_) => leading ? _sendPage() : null);
    notifyListeners();
  }

  void stopLeading() {
    _leadSince = null;
    _beat?.cancel();
    _track();
    notifyListeners();
  }

  /// Suit de nouveau le guide et va à sa page.
  void follow() {
    following = true;
    final p = leaderPage;
    if (p != null) onPage(p);
    notifyListeners();
  }

  /// Feuillette librement sans suivre le guide.
  void detach() {
    if (!following) return;
    following = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _beat?.cancel();
    _trackLater?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      Supabase.instance.client.removeChannel(ch);
    }
    super.dispose();
  }
}
