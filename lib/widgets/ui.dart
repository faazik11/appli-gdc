import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../models.dart';
import '../theme.dart';

/// Limite la largeur du contenu sur grand écran.
class ContentWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ContentWidth({super.key, required this.child, this.maxWidth = 1100});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHeader(this.title, {super.key, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 12, 12),
      child: Row(children: [
        Container(width: 4, height: 22, decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 10),
        Expanded(child: Text(title, style: Theme.of(context).textTheme.headlineSmall)),
        if (actionLabel != null) TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ]),
    );
  }
}

/// Pastille de couleur avec l'icône d'une catégorie.
class CategoryIcon extends StatelessWidget {
  final CategoryStyle style;
  final double size;

  const CategoryIcon(this.style, {super.key, this.size = 48});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: style.color,
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        child: Icon(style.icon, color: Colors.white, size: size * 0.5),
      );
}

/// Petites icônes indiquant ce qui est disponible pour un chant.
class MediaBadges extends StatelessWidget {
  final Song song;

  const MediaBadges(this.song, {super.key});

  @override
  Widget build(BuildContext context) {
    Widget badge(IconData icon, Color color, String tooltip) => Tooltip(
          message: tooltip,
          child: Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 16, color: color),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (song.hasPdf) badge(Icons.description_rounded, const Color(0xFF5B6B8C), 'Paroles PDF'),
      if (song.hasYoutube) badge(Icons.smart_display_rounded, const Color(0xFFD93025), 'Vidéo YouTube'),
      if (song.hasAudio) badge(Icons.headphones_rounded, const Color(0xFF0E8A6E), 'Audio'),
    ]);
  }
}

class SongCard extends StatelessWidget {
  final Song song;
  final Category? category;
  final VoidCallback onTap;

  const SongCard({super.key, required this.song, required this.category, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = CategoryStyle.of(category?.name ?? '');
    final subtitle = [
      if (category != null) category!.name,
      ...song.tags.take(3),
    ].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            CategoryIcon(style, size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ]),
            ),
            MediaBadges(song),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// Ligne fine d'un chant : pastille de catégorie, titre, ce qui est disponible.
class SongRow extends StatelessWidget {
  final Song song;
  final Category? category;
  final VoidCallback onTap;

  /// Appui long (éditeurs : ajouter/retirer de « En répète »).
  final VoidCallback? onLongPress;

  /// Ajouté depuis la dernière visite de l'onglet Chants.
  final bool isNew;

  const SongRow(
      {super.key, required this.song, required this.category, required this.onTap, this.onLongPress, this.isNew = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final dot = CategoryStyle.of(category?.name ?? '').color;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)))),
        child: Row(children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
                // Tons très foncés : éclaircis en mode sombre pour rester visibles.
                color: theme.brightness == Brightness.dark ? Color.lerp(dot, Colors.white, 0.4) : dot,
                shape: BoxShape.circle),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(song.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge)),
          if (isNew)
            Container(
              margin: const EdgeInsets.only(left: 10),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: AppColors.badgeRed, borderRadius: BorderRadius.circular(10)),
              child: const Text('Nouveau',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
            ),
          if (song.hasYoutube)
            const Padding(
                padding: EdgeInsets.only(left: 10),
                child: Tooltip(message: 'Vidéo YouTube', child: FaIcon(FontAwesomeIcons.youtube, size: 18, color: Color(0xFFFF0000)))),
          if (song.hasAudio)
            Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Tooltip(message: 'Audio MP3', child: Icon(Icons.headphones_rounded, size: 19, color: muted))),
        ]),
      ),
    );
  }
}

/// Ligne fine d'un livret : petite icône de livre, titre, date ou nombre de chants.
class BookletRow extends StatelessWidget {
  final Booklet booklet;
  final VoidCallback? onTap;
  final Widget? menu;

  const BookletRow({super.key, required this.booklet, this.onTap, this.menu});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = [
      if (booklet.eventDate != null) DateFormat.yMMMMd('fr_FR').format(booklet.eventDate!),
      booklet.songCount > 0 ? '${booklet.songCount} chants' : 'PDF importé',
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)))),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark ? const Color(0xFF2C3138) : AppColors.anthracite,
                borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.menu_book_rounded, color: AppColors.goldLight, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(booklet.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
              Text(info, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ),
          if (menu != null) IconTheme(data: IconThemeData(color: theme.colorScheme.onSurfaceVariant), child: menu!),
        ]),
      ),
    );
  }
}

/// Case de catégorie (couleur unie), avec le nombre de chants.
class CategoryCard extends StatelessWidget {
  final String name;
  final int count;
  final String countLabel;
  final VoidCallback onTap;

  const CategoryCard({super.key, required this.name, required this.count, required this.countLabel, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final style = CategoryStyle.of(name);
    return Material(
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(color: style.color),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(style.icon, color: AppColors.goldLight, size: 22),
              const Spacer(),
              Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15, height: 1.2)),
              const SizedBox(height: 2),
              Text('$count $countLabel',
                  style: TextStyle(fontFamily: 'Poppins', color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5)),
            ]),
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: AppColors.gold.withValues(alpha: 0.15), shape: BoxShape.circle),
          child: Icon(icon, size: 40, color: theme.colorScheme.tertiary),
        ),
        const SizedBox(height: 18),
        Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ]),
    );
  }
}

/// Logo de l'appli : note de musique dorée dans un cercle.
class AppLogo extends StatelessWidget {
  final double size;

  const AppLogo({super.key, this.size = 72});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.gold,
          boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.4), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Icon(Icons.music_note_rounded, color: AppColors.anthracite, size: size * 0.55),
      );
}

/// Pastille dorée avec l'icône de la fonction du membre (chant, percussion, responsable, sono).
class FunctionAvatar extends StatelessWidget {
  final MemberFunction? function;
  final double radius;

  const FunctionAvatar(this.function, {super.key, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final size = radius * 1.1;
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.gold,
      foregroundColor: AppColors.anthracite,
      child: switch (function) {
        MemberFunction.percussion => FaIcon(FontAwesomeIcons.drum, size: size * 0.9, color: AppColors.anthracite),
        MemberFunction.responsable => Icon(Icons.star_rounded, size: size),
        MemberFunction.sono => Icon(Icons.speaker_rounded, size: size),
        MemberFunction.chant => Icon(Icons.mic_rounded, size: size),
        null => Icon(Icons.person_rounded, size: size),
      },
    );
  }
}

class Avatar extends StatelessWidget {
  final String name;
  final double radius;

  const Avatar(this.name, {super.key, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.gold,
      foregroundColor: AppColors.anthracite,
      child: Text(initials.isEmpty ? '?' : initials,
          style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600, fontSize: radius * 0.75)),
    );
  }
}
