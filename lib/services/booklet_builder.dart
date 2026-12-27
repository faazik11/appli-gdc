import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart' show rootBundle;
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../models.dart';

/// Assemble un livret PDF dans le style « programme » : pages de programme
/// vert profond et or (une par partie), page d'ouverture de chaque partie,
/// puis les paroles de chaque chant posées sur un papier crème encadré d'or.
/// Pas de page de couverture : chacun fait la sienne selon le thème.
class BookletBuilder {
  static const _a4 = Size(595, 842);

  /// Réduction des pages de paroles pour laisser la place au cadre doré.
  static const _songScale = 0.92;

  static final _goldText = PdfColor(226, 190, 132);
  static final _goldTextDeep = PdfColor(176, 132, 72);
  static final _goldLine = PdfColor(205, 165, 105);
  static final _goldFrame = PdfColor(181, 142, 78);
  static final _cream = PdfColor(251, 243, 226);

  /// Charge le PDF de paroles d'un chant à partir de son chemin de stockage.
  /// Titre tel qu'il est dessiné : sans les marques de direction invisibles (U+200E, U+200F…)
  /// que la police Amiri affiche comme un petit trait fléché. Le sommaire du PDF garde le
  /// titre exact, car le mode concert s'en sert pour retrouver la note du chant.
  static String _shown(String title) => title.replaceAll(RegExp('[\u200E\u200F\u202A-\u202E\u2066-\u2069]'), '').trim();

  final Future<Uint8List> Function(String path) loadLyricsPdf;
  BookletBuilder(this.loadLyricsPdf);

  Future<List<int>> build({
    required String title,
    DateTime? eventDate,
    required List<BookletPart> parts,
    required Map<String, Song> songsById,
    void Function(String step)? onProgress,
  }) async {
    Future<Uint8List> asset(String name) async => (await rootBundle.load(name)).buffer.asUint8List();
    final amiri = await asset('assets/fonts/Amiri-Regular.ttf');
    final amiriBold = await asset('assets/fonts/Amiri-Bold.ttf');
    final serif = await asset('assets/fonts/DMSerifDisplay-Regular.ttf');
    final background = PdfBitmap(await asset('assets/images/fond_livret.jpg'));
    PdfFont font(double size, {bool bold = true}) => PdfTrueTypeFont(bold ? amiriBold : amiri, size);
    PdfFont display(double size) => PdfTrueTypeFont(serif, size);

    final doc = PdfDocument();
    doc.pageSettings.margins.all = 0;
    doc.pageSettings.size = _a4;
    doc.documentInformation.title = title;

    PdfPage newPage(Size size) {
      final section = doc.sections!.add();
      section.pageSettings.size = size;
      section.pageSettings.margins.all = 0;
      return section.pages.add();
    }

    // Parties gardées (au moins un chant connu), avec leur libellé.
    final kept = [
      for (final p in parts)
        if (p.songIds.any(songsById.containsKey)) p,
    ];
    final numbered = kept.length > 1;
    final sections = [
      for (var i = 0; i < kept.length; i++)
        _Section(
          label: numbered ? '${_ordinal(i + 1)} Partie' : 'Programme',
          bigLabel: numbered ? [_ordinal(i + 1).toUpperCase(), 'PARTIE'] : const [],
          name: _customName(kept[i].name),
          songs: [for (final id in kept[i].songIds) if (songsById[id] != null) songsById[id]!],
        ),
    ];

    // Pages de programme (remplies une fois les pages des chants connues).
    final programPages = <(PdfPage, _Section, List<Song>, bool)>[];
    for (final s in sections) {
      final chunks = <List<Song>>[];
      for (var i = 0; i < s.songs.length; i += _maxPerProgramPage) {
        chunks.add(s.songs.sublist(i, min(i + _maxPerProgramPage, s.songs.length)));
      }
      for (var c = 0; c < chunks.length; c++) {
        final page = newPage(_a4);
        page.graphics.drawImage(background, Rect.fromLTWH(0, 0, _a4.width, _a4.height));
        programPages.add((page, s, chunks[c], c > 0));
      }
    }

    // Contenu : ouverture de partie puis pages de paroles.
    final songPages = <Song, PdfPage>{};
    final numberedPages = <PdfPage>[];
    for (final s in sections) {
      if (s.bigLabel.isNotEmpty) {
        final page = newPage(_a4);
        final g = page.graphics;
        g.drawImage(background, Rect.fromLTWH(0, 0, _a4.width, _a4.height));
        final big = display(84);
        _text(page, s.bigLabel[0], big, _a4.height / 2 - 150, _goldText, shadow: true);
        _text(page, s.bigLabel[1], big, _a4.height / 2 - 50, _goldText, shadow: true);
        if (s.name != null) {
          _separator(page, _a4.height / 2 + 72);
          _text(page, s.name!, font(30), _a4.height / 2 + 92, _goldText, shadow: true);
        }
        _flourish(page, _a4.height - 70);
        s.page = page;
      }
      for (final song in s.songs) {
        onProgress?.call(song.title);
        if (song.lyricsPdfPath == null) {
          // Pas de PDF : page avec le titre seul, pour garder la place dans le livret.
          final page = newPage(_a4);
          _paper(page);
          _text(page, _shown(song.title), font(26), 90, PdfColor(170, 20, 30));
          _text(page, '(paroles à ajouter)', font(15, bold: false), 140, _goldTextDeep);
          songPages[song] = page;
          numberedPages.add(page);
          continue;
        }
        final source = PdfDocument(inputBytes: await loadLyricsPdf(song.lyricsPdfPath!));
        for (var i = 0; i < source.pages.count; i++) {
          final sourcePage = source.pages[i];
          final size = sourcePage.size;
          final page = newPage(size);
          final g = page.graphics;
          g.drawPdfTemplate(
            sourcePage.createTemplate(),
            Offset(size.width * (1 - _songScale) / 2, size.height * (1 - _songScale) / 2),
            Size(size.width * _songScale, size.height * _songScale),
          );
          // Voile crème en « produit » par-dessus : le blanc devient crème,
          // le texte garde sa couleur (même si le PDF d'origine a un fond blanc).
          g.save();
          g.setTransparency(1, mode: PdfBlendMode.multiply);
          g.drawRectangle(brush: PdfSolidBrush(_cream), bounds: Rect.fromLTWH(0, 0, size.width, size.height));
          g.restore();
          _frame(page);
          if (i == 0) songPages[song] = page;
          numberedPages.add(page);
        }
        source.dispose();
      }
    }

    // Numéros de page dans un petit losange sur le bas du cadre.
    final numberFont = font(10);
    for (final page in numberedPages) {
      _pageNumber(page, doc.pages.indexOf(page) + 1, numberFont);
    }

    // Programme : cartouche, titres séparés par des losanges, liens vers les chants.
    for (final (page, s, songs, isContinuation) in programPages) {
      final g = page.graphics;
      final w = _a4.width;
      // Lustre suspendu au-dessus du cartouche
      g.drawLine(PdfPen(_goldLine, width: 1), Offset(w / 2, 0), Offset(w / 2, 20));
      _lamp(page, Offset(w / 2, 22));
      final labelFont = font(24);
      final label = isContinuation ? '${s.label} (suite)' : s.label;
      final labelWidth = labelFont.measureString(label).width + 48;
      _cartouche(page, Rect.fromLTWH((w - labelWidth) / 2, 40, labelWidth, 44));
      _text(page, label, labelFont, 46, _goldText);
      if (s.page != null) {
        page.annotations.add(PdfDocumentLinkAnnotation(
          Rect.fromLTWH((w - labelWidth) / 2, 40, labelWidth, 44),
          PdfDestination(s.page!),
        )..border = PdfAnnotationBorder(0));
      }
      var top = 104.0;
      if (s.name != null && !isContinuation) {
        _text(page, s.name!, font(17, bold: false), 92, _goldText);
        top = 128;
      }
      final bottom = _a4.height - 100;
      final row = min(100.0, (bottom - top) / songs.length);
      // Peu de chants : le bloc est centré dans la page.
      top += ((bottom - top) - row * songs.length) / 2;
      final size = row >= 70 ? 28.0 : 23.0;
      for (var k = 0; k < songs.length; k++) {
        final y = top + k * row;
        final titleFont = _fitting(_shown(songs[k].title), w - 110, size, (s) => font(s));
        final h = titleFont.height;
        final ty = y + (row - 22 - h) / 2;
        _text(page, _shown(songs[k].title), titleFont, ty, _goldText, shadow: true);
        if (k < songs.length - 1) _separator(page, y + row - 10);
        final target = songPages[songs[k]];
        if (target != null) {
          page.annotations.add(PdfDocumentLinkAnnotation(
            Rect.fromLTWH(50, ty - 4, w - 100, h + 8),
            PdfDestination(target),
          )..border = PdfAnnotationBorder(0));
        }
      }
      _flourish(page, _a4.height - 60);
    }

    // Signets (navigation dans les lecteurs PDF et suivi du chant en mode concert)
    for (final s in sections) {
      PdfBookmark? parent;
      if (s.page != null) {
        parent = doc.bookmarks.add(s.name ?? s.label)..destination = PdfDestination(s.page!);
      }
      for (final song in s.songs) {
        final target = songPages[song];
        if (target == null) continue;
        final bookmark = parent == null ? doc.bookmarks.add(song.title) : parent.add(song.title);
        bookmark.destination = PdfDestination(target);
      }
    }

    final out = await doc.save();
    doc.dispose();
    return out;
  }

  static const _maxPerProgramPage = 9;

  static String _ordinal(int n) => n == 1 ? '1ère' : '$nème';

  /// Nom donné à la partie, sauf s'il est vide ou du type « Partie 2 ».
  static String? _customName(String name) {
    final n = name.trim();
    if (n.isEmpty || RegExp(r'^partie\s*\d*$', caseSensitive: false).hasMatch(n)) return null;
    return n;
  }

  static bool _isRtl(String text) => RegExp(r'[֐-ࣿ]').hasMatch(text);

  /// Plus grande taille (jusqu'à [size]) pour que le texte tienne sur une ligne.
  static PdfFont _fitting(String text, double width, double size, PdfFont Function(double) make) {
    var s = size;
    var f = make(s);
    while (s > 12 && f.measureString(text).width > width) {
      s -= 1;
      f = make(s);
    }
    return f;
  }

  static void _text(PdfPage page, String text, PdfFont font, double y, PdfColor color, {bool shadow = false}) {
    final rtl = _isRtl(text);
    final format = PdfStringFormat(
      alignment: PdfTextAlignment.center,
      textDirection: rtl ? PdfTextDirection.rightToLeft : PdfTextDirection.none,
      wordWrap: PdfWordWrapType.none,
    );
    final w = page.size.width;
    if (shadow) {
      // Légère ombre portée, comme un titre embossé.
      page.graphics.drawString(text, font,
          brush: PdfSolidBrush(PdfColor(0, 0, 0, 150)),
          bounds: Rect.fromLTWH(31.5, y + 1.5, w - 60, font.height * 1.4),
          format: format);
    }
    page.graphics.drawString(text, font,
        brush: PdfSolidBrush(color), bounds: Rect.fromLTWH(30, y, w - 60, font.height * 1.4), format: format);
  }

  static PdfPath _diamond(Offset c, double rx, double ry) => PdfPath()
    ..addPolygon([Offset(c.dx, c.dy - ry), Offset(c.dx + rx, c.dy), Offset(c.dx, c.dy + ry), Offset(c.dx - rx, c.dy)]);

  /// Filet doré avec un losange fleuri au centre.
  static void _separator(PdfPage page, double y) {
    final g = page.graphics;
    final cx = page.size.width / 2;
    final pen = PdfPen(_goldLine, width: 1.1);
    final brush = PdfSolidBrush(_goldLine);
    g.drawLine(pen, Offset(cx - 150, y), Offset(cx - 22, y));
    g.drawLine(pen, Offset(cx + 22, y), Offset(cx + 150, y));
    for (final dx in [-24.0, 24.0]) {
      g.drawPath(_diamond(Offset(cx + dx, y), 4, 2.6), brush: brush);
    }
    // Quatre petits losanges en croix
    for (final o in [const Offset(0, -6), const Offset(6, 0), const Offset(0, 6), const Offset(-6, 0)]) {
      g.drawPath(_diamond(Offset(cx + o.dx, y + o.dy), 4.2, 4.2), brush: brush);
    }
    g.drawEllipse(Rect.fromCircle(center: Offset(cx - 150, y), radius: 1.6), brush: brush);
    g.drawEllipse(Rect.fromCircle(center: Offset(cx + 150, y), radius: 1.6), brush: brush);
  }

  /// Fleuron de bas de page : filets, volutes et fleur centrale.
  static void _flourish(PdfPage page, double y) {
    final g = page.graphics;
    final cx = page.size.width / 2;
    final pen = PdfPen(_goldLine, width: 1);
    final brush = PdfSolidBrush(_goldLine);
    g.drawLine(PdfPen(_goldLine, width: 0.8), Offset(cx - 115, y), Offset(cx - 34, y));
    g.drawLine(PdfPen(_goldLine, width: 0.8), Offset(cx + 34, y), Offset(cx + 115, y));
    for (final side in [-1.0, 1.0]) {
      // Volute
      final p = PdfPath()
        ..addBezier(Offset(cx + side * 34, y), Offset(cx + side * 26, y - 9), Offset(cx + side * 14, y - 6),
            Offset(cx + side * 16, y))
        ..addBezier(Offset(cx + side * 16, y), Offset(cx + side * 18, y + 5), Offset(cx + side * 24, y + 4),
            Offset(cx + side * 23, y));
      g.drawPath(p, pen: pen);
      g.drawEllipse(Rect.fromCircle(center: Offset(cx + side * 42, y), radius: 2.4), pen: pen);
      g.drawEllipse(Rect.fromCircle(center: Offset(cx + side * 115, y), radius: 1.5), brush: brush);
      // Pétale latéral
      final leaf = PdfPath()
        ..addBezier(Offset(cx, y + 2), Offset(cx + side * 4, y - 4), Offset(cx + side * 9, y - 8),
            Offset(cx + side * 12, y - 12))
        ..addBezier(Offset(cx + side * 12, y - 12), Offset(cx + side * 10, y - 4), Offset(cx + side * 6, y),
            Offset(cx, y + 2));
      g.drawPath(leaf, brush: brush);
    }
    // Pétale central
    final bud = PdfPath()
      ..addBezier(Offset(cx, y + 3), Offset(cx - 5, y - 4), Offset(cx - 3, y - 10), Offset(cx, y - 17))
      ..addBezier(Offset(cx, y - 17), Offset(cx + 3, y - 10), Offset(cx + 5, y - 4), Offset(cx, y + 3));
    g.drawPath(bud, brush: brush);
    g.drawEllipse(Rect.fromCircle(center: Offset(cx, y + 6), radius: 1.6), brush: brush);
  }

  /// Petit lustre : boule, coupole et pointe.
  static void _lamp(PdfPage page, Offset top) {
    final g = page.graphics;
    final brush = PdfSolidBrush(_goldLine);
    g.drawEllipse(Rect.fromCircle(center: top, radius: 2.2), brush: brush);
    final dome = PdfPath()
      ..addBezier(Offset(top.dx - 7, top.dy + 16), Offset(top.dx - 7, top.dy + 8), Offset(top.dx - 2, top.dy + 6),
          Offset(top.dx, top.dy + 3))
      ..addBezier(Offset(top.dx, top.dy + 3), Offset(top.dx + 2, top.dy + 6), Offset(top.dx + 7, top.dy + 8),
          Offset(top.dx + 7, top.dy + 16))
      ..closeFigure();
    g.drawPath(dome, brush: brush);
  }

  /// Cartouche arrondi à double filet.
  static void _cartouche(PdfPage page, Rect r) {
    final g = page.graphics;
    PdfPath pill(Rect r) {
      final d = r.height;
      return PdfPath()
        ..addArc(Rect.fromLTWH(r.left, r.top, d, d), 90, 180)
        ..addLine(Offset(r.left + d / 2, r.top), Offset(r.right - d / 2, r.top))
        ..addArc(Rect.fromLTWH(r.right - d, r.top, d, d), 270, 180)
        ..addLine(Offset(r.right - d / 2, r.bottom), Offset(r.left + d / 2, r.bottom))
        ..closeFigure();
    }

    g.drawPath(pill(r), pen: PdfPen(_goldLine, width: 1.6), brush: PdfSolidBrush(PdfColor(6, 36, 25, 140)));
    g.drawPath(pill(r.deflate(4)), pen: PdfPen(_goldLine, width: 0.6));
    for (final x in [r.left - 6, r.right + 6]) {
      g.drawPath(_diamond(Offset(x, r.center.dy), 3, 3), brush: PdfSolidBrush(_goldLine));
    }
  }

  /// Papier crème encadré d'or (page sans PDF).
  static void _paper(PdfPage page) {
    page.graphics.drawRectangle(
        brush: PdfSolidBrush(_cream), bounds: Rect.fromLTWH(0, 0, page.size.width, page.size.height));
    _frame(page);
  }

  /// Double cadre doré, rosaces dans les coins et fleuron en haut.
  static void _frame(PdfPage page) {
    final g = page.graphics;
    final w = page.size.width, h = page.size.height;
    const outer = 14.0, inner = 19.0;
    g.drawRectangle(pen: PdfPen(_goldFrame, width: 1.4), bounds: Rect.fromLTWH(outer, outer, w - 2 * outer, h - 2 * outer));
    g.drawRectangle(pen: PdfPen(_goldFrame, width: 0.5), bounds: Rect.fromLTWH(inner, inner, w - 2 * inner, h - 2 * inner));
    for (final c in [Offset(inner + 15, inner + 15), Offset(w - inner - 15, inner + 15), Offset(inner + 15, h - inner - 15),
      Offset(w - inner - 15, h - inner - 15)]) {
      _rosette(page, c, 13);
    }
    // Fleuron en haut, posé sur le cadre
    final cx = w / 2;
    g.drawRectangle(brush: PdfSolidBrush(_cream), bounds: Rect.fromLTWH(cx - 10, outer - 2, 20, inner - outer + 4));
    g.drawPath(_diamond(Offset(cx, (outer + inner) / 2), 6, 7), pen: PdfPen(_goldFrame, width: 0.8));
    g.drawPath(_diamond(Offset(cx, (outer + inner) / 2), 2.5, 3), brush: PdfSolidBrush(_goldFrame));
    g.drawLine(PdfPen(_goldFrame, width: 0.8), Offset(cx, 4), Offset(cx, outer - 2));
    g.drawLine(PdfPen(_goldFrame, width: 0.8), Offset(cx, inner + 3), Offset(cx, inner + 9));
    g.drawEllipse(Rect.fromCircle(center: Offset(cx, inner + 11), radius: 1.5), brush: PdfSolidBrush(_goldFrame));
  }

  /// Rosace à huit pointes (deux carrés croisés) dans un cercle.
  static void _rosette(PdfPage page, Offset c, double r) {
    final g = page.graphics;
    final pen = PdfPen(_goldFrame, width: 0.8);
    List<Offset> square(double radius, double angle) => [
          for (var k = 0; k < 4; k++)
            Offset(c.dx + radius * cos(angle + k * pi / 2), c.dy + radius * sin(angle + k * pi / 2)),
        ];
    g.drawEllipse(Rect.fromCircle(center: c, radius: r + 3), brush: PdfSolidBrush(_cream));
    g.drawEllipse(Rect.fromCircle(center: c, radius: r + 3), pen: pen);
    g.drawPolygon(square(r, 0), pen: pen);
    g.drawPolygon(square(r, pi / 4), pen: pen);
    g.drawPolygon(square(r * 0.55, pi / 8), pen: pen);
    g.drawPolygon(square(r * 0.55, pi / 8 + pi / 4), pen: pen);
    g.drawEllipse(Rect.fromCircle(center: c, radius: r * 0.18), brush: PdfSolidBrush(_goldFrame));
  }

  /// Numéro de page dans un losange posé sur le bas du cadre.
  static void _pageNumber(PdfPage page, int number, PdfFont font) {
    final g = page.graphics;
    final w = page.size.width, h = page.size.height;
    final c = Offset(w / 2, h - 16.5);
    final d = _diamond(c, 13, 11);
    g.drawPath(d, pen: PdfPen(_goldFrame, width: 0.9), brush: PdfSolidBrush(_cream));
    g.drawString('$number', font,
        brush: PdfSolidBrush(_goldTextDeep),
        bounds: Rect.fromLTWH(c.dx - 13, c.dy - font.height / 2, 26, font.height),
        format: PdfStringFormat(alignment: PdfTextAlignment.center));
  }
}

class _Section {
  final String label;
  final List<String> bigLabel;
  final String? name;
  final List<Song> songs;
  PdfPage? page;

  _Section({required this.label, required this.bigLabel, required this.name, required this.songs});
}
