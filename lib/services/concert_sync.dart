import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Une tablette présente dans le mode prestation d'un livret.
class SyncPeer {
  final String device;
  final String name;

  /// Depuis quand elle guide les paroles (ms), ou null si elle suit.
  final int? leadSince;
  final int page;

  const SyncPeer({required this.device, required this.name, this.leadSince, this.page = 0});

  factory SyncPeer.fromMap(Map<String, dynamic> m) => SyncPeer(
        device: m['device'] as String? ?? '',
        name: m['name'] as String? ?? '',
        leadSince: (m['lead'] as num?)?.toInt(),
        page: (m['page'] as num?)?.toInt() ?? 0,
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
class ConcertSync extends ChangeNotifier {
  final String path;
  final String name;

  /// Appelé quand le guide change de page et que cette tablette le suit.
  final void Function(int page) onPage;

  ConcertSync({required this.path, required this.name, required this.onPage});

  final device = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
  RealtimeChannel? _channel;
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
          if (page == null || from == device || from != leader?.device) return;
          _fromLeader(page);
        })
        .onPresenceSync((_) => _sync())
        .subscribe((status, _) {
          connected = status == RealtimeSubscribeStatus.subscribed;
          if (connected) _track();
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
      following = true;
      _track();
    }
    if (l != null && l.device != device) _fromLeader(l.page);
    notifyListeners();
  }

  void _fromLeader(int page) {
    if (leaderPage == page) return;
    leaderPage = page;
    if (following && !leading) onPage(page);
    notifyListeners();
  }

  Future<void> _track() async {
    try {
      await _channel?.track({'device': device, 'name': name, 'lead': _leadSince, 'page': _page});
    } catch (_) {}
  }

  /// La page affichée ici a changé.
  void pageChanged(int page) {
    if (page == _page) return;
    _page = page;
    if (!leading) return;
    _channel?.sendBroadcastMessage(event: 'page', payload: {'device': device, 'page': page});
    _track();
  }

  /// Prend la main : les autres tablettes suivent cette page.
  void lead() {
    _leadSince = DateTime.now().millisecondsSinceEpoch;
    _track();
    _channel?.sendBroadcastMessage(event: 'page', payload: {'device': device, 'page': _page});
    notifyListeners();
  }

  void stopLeading() {
    _leadSince = null;
    _track();
    notifyListeners();
  }

  /// Suit de nouveau le guide et va à sa page.
  void follow() {
    following = true;
    final p = otherLeader?.page ?? leaderPage;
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
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      Supabase.instance.client.removeChannel(ch);
    }
    super.dispose();
  }
}
