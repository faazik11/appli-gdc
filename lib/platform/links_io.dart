/// Hors navigateur : pas de lien de notification ni d'état réseau à suivre.
class DeviceLinks {
  static String? take() => null;
  static void listen(void Function(String target) onTarget) {}
  static bool get online => true;
  static void listenNetwork(void Function(bool online) onChange) {}
}
