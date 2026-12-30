import 'dart:async';

import 'package:restaurant_pos/config/api_config.dart';

/// Keep the widget/unit suite hermetic: tests must always use the local
/// service defaults, even when run with `API_ENV=production`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ApiConfig.useLocalDefaultsForTests = true;
  await testMain();
}
