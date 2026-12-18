import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/core/logging/logging.dart';

/// Case-sensitive Autofill-with-Google hint that suppresses the legacy
/// autofill save dialog while keeping fill suggestions active when saving
/// credentials explicitly via Android Credential Manager.
const String androidSaveSuppressionCredentialHint = 'saveSuppressionCredential';

/// Returns [hints] with [androidSaveSuppressionCredentialHint] appended on
/// Android so Autofill with Google does not display a duplicate save prompt
/// alongside Credential Manager.
List<String> credentialAutofillHints(List<String> hints) {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return [...hints, androidSaveSuppressionCredentialHint];
  }
  return hints;
}

enum PasswordSaveResult {
  saved,
  cancelled,
  noProvider,
  unsupported,
  error,
}

typedef PasswordSaveLogger = void Function(
  String message, {
  bool isWarning,
});

abstract class PasswordSaveService {
  const PasswordSaveService();

  /// Resolves the registered [PasswordSaveService] from [getIt], falling back
  /// to [MethodChannelPasswordSaveService] when not registered.
  static PasswordSaveService resolve() {
    if (getIt.isRegistered<PasswordSaveService>()) {
      return getIt<PasswordSaveService>();
    }
    return const MethodChannelPasswordSaveService();
  }

  Future<PasswordSaveResult> savePassword({
    required String username,
    required String password,
  });
}

class MethodChannelPasswordSaveService extends PasswordSaveService {
  const MethodChannelPasswordSaveService({
    MethodChannel channel = defaultChannel,
    PasswordSaveLogger? logger,
  }) : _channel = channel,
       _logger = logger;

  static const defaultChannel = MethodChannel('net.givtapp/credentials');

  final MethodChannel _channel;
  final PasswordSaveLogger? _logger;

  void _log(String message, {bool isWarning = false}) {
    if (_logger != null) {
      _logger(message, isWarning: isWarning);
      return;
    }
    if (isWarning) {
      LoggingInfo.instance.warning(
        message,
        methodName: 'MethodChannelPasswordSaveService.savePassword',
      );
    } else {
      LoggingInfo.instance.info(
        message,
        methodName: 'MethodChannelPasswordSaveService.savePassword',
      );
    }
  }

  @override
  Future<PasswordSaveResult> savePassword({
    required String username,
    required String password,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return PasswordSaveResult.unsupported;
    }

    final trimmedUsername = username.trim();
    if (trimmedUsername.isEmpty || password.isEmpty) {
      return PasswordSaveResult.error;
    }

    try {
      final status = await _channel.invokeMethod<String>(
        'savePassword',
        <String, String>{
          'username': trimmedUsername,
          'password': password,
        },
      );

      final result = switch (status) {
        'saved' => PasswordSaveResult.saved,
        'cancelled' => PasswordSaveResult.cancelled,
        'no_provider' => PasswordSaveResult.noProvider,
        _ => PasswordSaveResult.error,
      };

      _log('Android Credential Manager savePassword result: ${result.name}');
      return result;
    } on MissingPluginException {
      _log(
        'Android Credential Manager channel not registered '
        '(MissingPluginException)',
        isWarning: true,
      );
      return PasswordSaveResult.unsupported;
    } on PlatformException catch (e) {
      _log(
        'Android Credential Manager savePassword failed (${e.code})',
        isWarning: true,
      );
      return PasswordSaveResult.error;
    } on Object {
      _log(
        'Android Credential Manager savePassword unexpected error',
        isWarning: true,
      );
      return PasswordSaveResult.error;
    }
  }
}
