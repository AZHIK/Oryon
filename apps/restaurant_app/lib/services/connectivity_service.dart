/// Monitors device connectivity and triggers sync when online.
///
/// `ConnectivityService` wraps `connectivity_plus`'s stream to detect
/// offline→online transitions and trigger `SyncService.syncNow()`.
library;

import 'package:connectivity_plus/connectivity_plus.dart';

import '../config/api_config.dart';

/// Enum for device connectivity states.
enum ConnectivityStatus {
  online,
  offline,
}

/// Monitors and reports connectivity changes.
///
/// "Online" means the backend can be reached. Services running on this machine
/// need no network, so they always count as online.
class ConnectivityService {
  final Connectivity _connectivity;
  final bool _servicesAreOnThisDevice;

  ConnectivityService({
    Connectivity? connectivity,
    bool? servicesAreOnThisDevice,
  }) : _connectivity = connectivity ?? Connectivity(),
       _servicesAreOnThisDevice =
           servicesAreOnThisDevice ?? ApiConfig.servicesAreOnThisDevice;

  /// Stream of connectivity changes: true = online, false = offline.
  Stream<bool> get isOnlineStream =>
      _connectivity.onConnectivityChanged.map(_canReachServices);

  /// Returns whether the device is currently online (cached state).
  Future<bool> isOnline() async =>
      _canReachServices(await _connectivity.checkConnectivity());

  bool _canReachServices(List<ConnectivityResult> result) =>
      _servicesAreOnThisDevice ||
      result.contains(ConnectivityResult.mobile) ||
      result.contains(ConnectivityResult.wifi) ||
      result.contains(ConnectivityResult.ethernet);
}
