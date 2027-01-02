/// The letter that keeps this device's order numbers apart from other devices'.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import 'auth_provider.dart';
import 'database_providers.dart';
import 'permissions_provider.dart';
import 'pos_api_provider.dart';

/// This device's order letter, or null while it has none.
///
/// Asked for once, then kept on the device so numbering works offline. Until
/// the first successful request orders are numbered without a letter; it is
/// asked for again on sign-in and whenever the internet comes back.
final tillLetterProvider = FutureProvider<String?>((ref) async {
  final businessId = ref.watch(currentBusinessIdProvider);
  final signedIn = ref.watch(authProvider.select((s) => s.accessToken != null));
  if (businessId == null) return null;

  final repo = ref.watch(localProfileRepositoryProvider);
  final api = ref.watch(posApiServiceProvider);
  final device = await repo.currentDevice() as DeviceConfigData?;
  if (device == null || device.businessId != businessId) return null;
  if (device.orderLetter != null) return device.orderLetter;
  if (!signedIn) return null;

  // Saved before asking, so a lost reply does not use up a second letter.
  final tillId = device.tillId ?? const Uuid().v4();
  if (device.tillId == null) await repo.saveTill(tillId: tillId);
  try {
    final letter = await api.registerTill(
      businessId: businessId,
      deviceId: tillId,
    );
    await repo.saveTill(tillId: tillId, orderLetter: letter);
    return letter;
  } catch (_) {
    // Offline, or a server without this feature yet.
    return null;
  }
});
