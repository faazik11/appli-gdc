import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models.dart';
import '../platform/device_files.dart';
import '../platform/install_info.dart';
import '../services/push_service.dart';
import '../theme.dart';
import 'install_card.dart';
import 'ui.dart';

/// Accueil des nouveaux membres : installer l'appli, activer les notifications, où trouver quoi.
/// Montré une fois par téléphone, le premier mois après l'inscription.
class WelcomeTour extends StatefulWidget {
  final Profile profile;

  const WelcomeTour({super.key, required this.profile});

  static String _key(Profile p) => 'accueil-vu/${p.id}';

  static Future<void> maybeShow(BuildContext context, Profile profile) async {
    if (!profile.isNew) return;
    final seen = await deviceGet(_key(profile));
    if (seen != null && seen.isNotEmpty) return;
    if (!context.mounted) return;
    await devicePut(_key(profile), Uint8List.fromList([1]));
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => WelcomeTour(profile: profile)));
  }

  @override
  State<WelcomeTour> createState() => _WelcomeTourState();
}

class _WelcomeTourState extends State<WelcomeTour> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  List<Widget> get _steps => [
        _welcome(),
        if (!isInstalledApp) _install(),
        _notifications(),
        _tour(),
      ];

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final last = _page >= steps.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Passer')),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _page = i),
              children: [for (final s in steps) ContentWidth(child: SingleChildScrollView(padding: const EdgeInsets.all(28), child: s))],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < steps.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.all(4),
                width: i == _page ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _page ? AppColors.gold : Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 16, 28, 24),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: last
                    ? () => Navigator.pop(context)
                    : () => _pages.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                child: Text(last ? 'C\'est parti' : 'Suivant'),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(text, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
      );

  Widget _welcome() {
    final firstName = widget.profile.fullName.trim().split(' ').first;
    return Column(children: [
      const SizedBox(height: 24),
      const AppLogo(size: 88),
      const SizedBox(height: 24),
      _title(firstName.isEmpty ? 'Bienvenue au GDC !' : 'Bienvenue $firstName !'),
      const Text(
        'Ici tu trouves les paroles et les audios des chants, l\'agenda des répétitions et des prestations, '
        'et les enregistrements des répètes. Trois écrans pour bien démarrer.',
        textAlign: TextAlign.center,
      ),
    ]);
  }

  Widget _install() => Column(children: [
        const SizedBox(height: 24),
        const Icon(Icons.install_mobile_rounded, size: 72, color: AppColors.gold),
        const SizedBox(height: 16),
        _title('Mets l\'appli sur ton téléphone'),
        Text(
          isIos
              ? 'Sur iPhone, c\'est indispensable pour recevoir les notifications : ajoute l\'appli à l\'écran d\'accueil, puis ouvre-la depuis l\'icône GDC.'
              : 'Une icône GDC sur ton écran d\'accueil : l\'appli s\'ouvre en plein écran, même sans internet.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => showInstallHowTo(context),
          icon: const Icon(Icons.help_outline_rounded),
          label: const Text('Comment faire ?'),
        ),
      ]);

  Widget _notifications() => Column(children: [
        const SizedBox(height: 24),
        const Icon(Icons.notifications_active_rounded, size: 72, color: AppColors.gold),
        const SizedBox(height: 16),
        _title('Active les notifications'),
        const Text(
          'Tu seras prévenu des nouvelles répétitions et prestations, la veille et une heure avant, '
          'des annonces et des nouveaux chants. Touche une notification pour ouvrir directement ce dont elle parle.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        ValueListenableBuilder<PushState>(
          valueListenable: PushService.state,
          builder: (context, state, _) => switch (state) {
            PushState.on => const Chip(avatar: Icon(Icons.check_rounded), label: Text('Notifications activées')),
            PushState.blocked => const Text('Les notifications sont bloquées : autorise-les pour GDC dans les réglages du téléphone.',
                textAlign: TextAlign.center),
            PushState.unsupported => Text(
                isIos && !isInstalledApp
                    ? 'Installe d\'abord l\'appli sur l\'écran d\'accueil, puis active-les depuis le rond avec tes initiales.'
                    : 'Ce navigateur ne gère pas les notifications.',
                textAlign: TextAlign.center),
            PushState.off => FilledButton.tonalIcon(
                // Appelé pendant le toucher : nécessaire pour que l'iPhone pose la question.
                onPressed: () => PushService.enable().catchError((_) => PushState.off),
                icon: const Icon(Icons.notifications_rounded),
                label: const Text('Activer les notifications'),
              ),
          },
        ),
      ]);

  Widget _tour() {
    Widget row(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
              backgroundColor: AppColors.anthracite,
              foregroundColor: AppColors.goldLight,
              child: Icon(icon, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                Text(text),
              ]),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      Center(child: _title('Où trouver quoi')),
      row(Icons.home_rounded, 'Accueil', 'L\'annonce du moment et la prochaine répétition. Réponds Présent, Peut-être ou Absent directement sur la carte.'),
      row(Icons.library_music_rounded, 'Chants',
          '« En répète » regroupe les chants travaillés en ce moment. La recherche trouve un chant par son titre ou par ses paroles. Tourne le téléphone pour lire les paroles en grand.'),
      row(Icons.event_rounded, 'Agenda', 'Toutes les répétitions et prestations, qui vient, et ton suivi de présence.'),
      row(Icons.video_library_rounded, 'Enreg.', 'Les enregistrements des répètes pour retravailler chez toi, et les vidéos des prestations.'),
      row(Icons.account_circle_rounded, 'Le rond avec tes initiales', 'Notifications, mode sombre, mot de passe.'),
    ]);
  }
}
