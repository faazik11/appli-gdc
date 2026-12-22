import 'dart:js_interop';

extension type _GdcLinks(JSObject _) implements JSObject {
  external JSString? take();
  external void listen(JSFunction cb);
}

extension type _GdcNet(JSObject _) implements JSObject {
  external bool online();
  external void listen(JSFunction cb);
}

@JS('gdcLinks')
external _GdcLinks? get _links;

@JS('gdcNet')
external _GdcNet? get _net;

/// Notification touchée (écran à ouvrir) et réseau coupé / revenu, côté navigateur.
class DeviceLinks {
  /// Écran demandé par la notification qui a ouvert l'appli (une seule fois).
  static String? take() => _links?.take()?.toDart;

  /// Notification touchée alors que l'appli était déjà ouverte.
  static void listen(void Function(String target) onTarget) =>
      _links?.listen(((JSString t) => onTarget(t.toDart)).toJS);

  static bool get online => _net?.online() ?? true;

  static void listenNetwork(void Function(bool online) onChange) =>
      _net?.listen(((JSBoolean on) => onChange(on.toDart)).toJS);
}
