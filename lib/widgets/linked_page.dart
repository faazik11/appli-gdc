import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/file_store.dart';

/// Image d'une page de PDF avec ses liens internes cliquables
/// (titres du sommaire d'un livret qui mènent à la page du chant).
class LinkedPage extends StatelessWidget {
  final Uint8List image;

  /// Hauteur / largeur de la page.
  final double ratio;
  final List<PageLink> links;
  final ValueChanged<int> onLink;
  final Color? background;

  const LinkedPage({
    super.key,
    required this.image,
    required this.ratio,
    required this.links,
    required this.onLink,
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    final picture = Image.memory(image, width: double.infinity, fit: BoxFit.contain, gaplessPlayback: true);
    final page = background == null ? picture : ColoredBox(color: background!, child: picture);
    if (links.isEmpty) return page;
    // Les plus petites zones par-dessus : c'est le lien le plus précis qui gagne.
    final sorted = [...links]..sort((a, b) => (b.w * b.h).compareTo(a.w * a.h));
    return Center(
      child: AspectRatio(
        aspectRatio: 1 / ratio,
        child: LayoutBuilder(
          builder: (context, box) => Stack(children: [
            Positioned.fill(child: page),
            for (final l in sorted)
              Positioned(
                left: l.x * box.maxWidth,
                top: l.y * box.maxHeight,
                width: l.w * box.maxWidth,
                height: l.h * box.maxHeight,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onLink(l.target)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
