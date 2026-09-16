import '../providers/l10n_provider.dart';

/// Maps a `speech_to_text` `SpeechRecognitionError.errorMsg` code to a localized, actionable
/// message — shared by every mic button that surfaces this feedback (the dental-chart AI assist
/// sheet and the general AI Assistant screen) instead of duplicating the same mapping in each.
///
/// `error_network`/`error_network_timeout` get their own message rather than falling into the
/// generic case: Android's speech recognizer is cloud-based, so on a clinic network with no real
/// internet access (the exact situation this app is otherwise built to tolerate — see
/// `RealtimeService`'s doc comment) this is the single most likely failure, and "try again"
/// alone would send the user in circles without telling them why.
String speechErrorMessage(L10nProvider l10n, String errorCode) {
  switch (errorCode) {
    case 'error_no_match':
    case 'error_speech_timeout':
      return l10n.translate('speech_error_no_match');
    case 'error_network':
    case 'error_network_timeout':
      return l10n.translate('speech_error_network');
    case 'error_insufficient_permissions':
      return l10n.translate('speech_error_permission');
    default:
      return l10n.translate('speech_error_generic');
  }
}
