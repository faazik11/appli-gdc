import 'dart:js_interop';
import 'dart:typed_data';

import 'device_files_io.dart' show OutlineEntry, PageLink;

export 'device_files_io.dart' show OutlineEntry, PageLink;

extension type _GdcFiles(JSObject _) implements JSObject {
  external JSPromise<JSUint8Array?> get(String key);
  external JSPromise<JSBoolean> put(String key, JSUint8Array bytes);
  external JSPromise<JSNumber> open(JSUint8Array bytes);
  external int pageCount(int id);
  external JSPromise<_Info> info(int id);
  external JSPromise<JSUint8Array> render(int id, int index, int width);
  external JSPromise<JSArray<JSArray<JSNumber>>> links(int id);
  external void close(int id);
  external String objectUrl(JSUint8Array bytes, String type);
  external JSPromise<JSBoolean> remove(String key);
  external JSPromise<JSUint8Array> shrinkImage(JSUint8Array bytes, int maxSide);
  external JSPromise<JSString> saveFile(JSUint8Array bytes, String name, String type);
}

extension type _Info(JSObject _) implements JSObject {
  external double get ratio;
  external JSArray<JSArray<JSAny>> get outline;
}

@JS('gdcFiles')
external _GdcFiles? get _files;

/// Fichiers gardés dans le navigateur du téléphone (Cache Storage).
Future<Uint8List?> deviceGet(String key) async {
  final files = _files;
  if (files == null) return null;
  try {
    return (await files.get(key).toDart)?.toDart;
  } catch (_) {
    return null;
  }
}

Future<void> devicePut(String key, Uint8List bytes) async {
  final files = _files;
  if (files == null) return;
  try {
    await files.put(key, bytes.toJS).toDart;
  } catch (_) {}
}

Future<void> deviceDelete(String key) async {
  try {
    await _files?.remove(key).toDart;
  } catch (_) {}
}

/// Réduit une photo avant de l'envoyer (plus léger, plus rapide à afficher).
Future<Uint8List> shrinkImage(Uint8List bytes, int maxSide) async {
  final files = _files;
  if (files == null) return bytes;
  try {
    return (await files.shrinkImage(bytes.toJS, maxSide).toDart).toDart;
  } catch (_) {
    return bytes;
  }
}

/// Enregistre un fichier sur l'appareil (téléchargement, ou « Enregistrer dans Fichiers » sur téléphone).
/// Renvoie false si la personne a annulé.
Future<bool> saveToDevice(Uint8List bytes, String name, String mimeType) async {
  final files = _files;
  if (files == null) return false;
  return (await files.saveFile(bytes.toJS, name, mimeType).toDart).toDart != 'annule';
}

/// Adresse locale pour lire des octets (audio) sans les retélécharger.
Future<String?> localUrl(Uint8List bytes, String mimeType) async => _files?.objectUrl(bytes.toJS, mimeType);

/// Rend les pages d'un PDF en images avec PDF.js.
Future<PageRenderer?> openPageRenderer(Uint8List pdf) async {
  final files = _files;
  if (files == null) return null;
  final id = (await files.open(pdf.toJS).toDart).toDartInt;
  return PageRenderer._(files, id);
}

class PageRenderer {
  final _GdcFiles _f;
  final int _id;

  PageRenderer._(this._f, this._id);

  int get pageCount => _f.pageCount(_id);

  /// Hauteur / largeur de la première page, et signets (titre, page, niveau).
  Future<(double, List<OutlineEntry>)> info() async {
    final i = await _f.info(_id).toDart;
    return (
      i.ratio,
      [
        for (final e in i.outline.toDart)
          (
            title: (e.toDart[0] as JSString).toDart,
            page: (e.toDart[1] as JSNumber).toDartInt,
            depth: (e.toDart[2] as JSNumber).toDartInt,
          ),
      ],
    );
  }

  Future<Uint8List> render(int index, int width) async => (await _f.render(_id, index, width).toDart).toDart;

  /// Liens internes (sommaire cliquable). Vide si la version de gdc_files.js en cache est ancienne.
  Future<List<PageLink>> links() async {
    try {
      return [
        for (final l in (await _f.links(_id).toDart).toDart)
          if (l.toDart case [final p, final x, final y, final w, final h, final t])
            (page: p.toDartInt, x: x.toDartDouble, y: y.toDartDouble, w: w.toDartDouble, h: h.toDartDouble, target: t.toDartInt),
      ];
    } catch (_) {
      return const [];
    }
  }

  void close() => _f.close(_id);
}
