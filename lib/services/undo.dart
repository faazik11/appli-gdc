import 'package:flutter/material.dart';

import 'errors.dart';

/// Suppression avec « Annuler » : l'élément disparaît tout de suite des listes,
/// mais n'est vraiment supprimé qu'après quelques secondes, si on n'a pas touché « Annuler ».
class Undo {
  Undo._();

  /// Identifiants cachés des listes (en attente de suppression, ou supprimés).
  static final hidden = ValueNotifier<Set<String>>(const {});

  static bool hides(String id) => hidden.value.contains(id);

  /// Retire [items] dont l'identifiant (donné par [id]) est caché.
  static List<T> visible<T>(Iterable<T> items, String Function(T) id) =>
      items.where((x) => !hides(id(x))).toList();

  static void _show(String id, bool on) =>
      hidden.value = on ? {...hidden.value, id} : ({...hidden.value}..remove(id));

  /// Cache [id], propose « Annuler » pendant 5 s, puis lance [delete]. Renvoie true si c'est supprimé.
  static Future<bool> delete({required String id, required String message, required Future<void> Function() delete}) async {
    final m = messenger.currentState;
    _show(id, true);
    if (m != null) {
      m.hideCurrentSnackBar();
      final reason = await m
          .showSnackBar(SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 5),
            persist: false,
            action: SnackBarAction(label: 'Annuler', onPressed: () {}),
          ))
          .closed;
      if (reason == SnackBarClosedReason.action) {
        _show(id, false);
        return false;
      }
    }
    final ok = await attempt(delete, what: 'Suppression impossible');
    // Supprimé : reste caché (la liste se recharge) ; raté : réapparaît.
    if (!ok) _show(id, false);
    return ok;
  }
}

/// Pour un écran avec une liste : se redessine quand un élément est caché ou revient (« Annuler »).
mixin HidesDeleted<T extends StatefulWidget> on State<T> {
  void _hiddenChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    Undo.hidden.addListener(_hiddenChanged);
  }

  @override
  void dispose() {
    Undo.hidden.removeListener(_hiddenChanged);
    super.dispose();
  }
}
