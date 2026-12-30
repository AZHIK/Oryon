/// Backend base URLs, centralized so they aren't duplicated (and drift)
/// across every Dio provider.
///
/// Debug builds default to the local Docker Compose services, so development
/// never touches the hosted APIs by accident:
///
/// ```sh
/// flutter run -d linux
/// ```
///
/// To test against the deployed Oryon Foods APIs, opt in explicitly:
///
/// ```sh
/// flutter run -d linux --dart-define=API_ENV=production
/// ```
///
/// Explicit service URL overrides win over both defaults. Release builds still
/// require all three URLs at build time and reject non-HTTPS values:
///
/// ```sh
/// flutter build apk \
///   --dart-define=IDENTITY_API_BASE_URL=https://auth.oryonfoods.com/api/v1 \
///   --dart-define=INVENTORY_API_BASE_URL=https://inventory.oryonfoods.com/api/v1 \
///   --dart-define=POS_API_BASE_URL=https://pos.oryonfoods.com/api/v1
/// ```
///
/// A release build without them fails immediately instead of silently
/// shipping `http://localhost` to real users (SEC-05).
library;

import 'package:flutter/foundation.dart';

abstract final class ApiConfig {
  static const _identityOverride = String.fromEnvironment(
    'IDENTITY_API_BASE_URL',
  );
  static const _inventoryOverride = String.fromEnvironment(
    'INVENTORY_API_BASE_URL',
  );
  static const _posOverride = String.fromEnvironment('POS_API_BASE_URL');

  /// `local` (default) or `production`. Explicit service URL defines always win.
  static const _apiEnvironment = String.fromEnvironment(
    'API_ENV',
    defaultValue: 'local',
  );

  static const _productionIdentity = 'https://auth.oryonfoods.com/api/v1';
  static const _productionInventory = 'https://inventory.oryonfoods.com/api/v1';
  static const _productionPos = 'https://pos.oryonfoods.com/api/v1';

  static const _localIdentity = 'http://localhost:8009/api/v1';
  static const _localInventory = 'http://localhost:8100/api/v1';
  static const _localPos = 'http://localhost:8200/api/v1';

  /// Tests must never reach the deployed APIs. `test/flutter_test_config.dart`
  /// turns this on before any test suite runs.
  @visibleForTesting
  static bool useLocalDefaultsForTests = false;

  static bool get _useLocalDefaults =>
      _apiEnvironment != 'production' || useLocalDefaultsForTests;

  static String get identityServiceBaseUrl => _resolve(
    name: 'IDENTITY_API_BASE_URL',
    override: _identityOverride,
    defaultBaseUrl: _useLocalDefaults ? _localIdentity : _productionIdentity,
  );

  static String get inventoryServiceBaseUrl => _resolve(
    name: 'INVENTORY_API_BASE_URL',
    override: _inventoryOverride,
    defaultBaseUrl: _useLocalDefaults ? _localInventory : _productionInventory,
  );

  static String get posServiceBaseUrl => _resolve(
    name: 'POS_API_BASE_URL',
    override: _posOverride,
    defaultBaseUrl: _useLocalDefaults ? _localPos : _productionPos,
  );

  /// Whether every backend service runs on this machine, so it stays reachable
  /// without any network connection. Never true in release builds.
  static bool get servicesAreOnThisDevice =>
      !kReleaseMode &&
      [
        identityServiceBaseUrl,
        inventoryServiceBaseUrl,
        posServiceBaseUrl,
      ].every(
        (url) => const {
          'localhost',
          '127.0.0.1',
          '::1',
        }.contains(Uri.parse(url).host),
      );

  static String _resolve({
    required String name,
    required String override,
    required String defaultBaseUrl,
  }) {
    if (override.isNotEmpty) {
      final uri = Uri.tryParse(override);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
        throw StateError('$name is not a valid absolute URL: $override');
      }
      if (kReleaseMode && uri.scheme != 'https') {
        throw StateError('$name must use https:// in release builds');
      }
      return override;
    }

    if (!kReleaseMode) {
      return defaultBaseUrl;
    }

    throw StateError(
      '$name is not set. Release builds must pass it with --dart-define.',
    );
  }
}
