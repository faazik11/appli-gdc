/// Version de l'appli, fixée au moment de la mise en ligne (date et heure de Paris + code du changement).
/// Sert à vérifier qu'un membre qui signale un souci a bien la dernière version.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
