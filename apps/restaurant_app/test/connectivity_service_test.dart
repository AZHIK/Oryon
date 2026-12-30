import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/config/api_config.dart';
import 'package:restaurant_pos/services/connectivity_service.dart';

class _NoNetwork implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [
    ConnectivityResult.none,
  ];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      Stream.value([ConnectivityResult.none]);
}

void main() {
  test('default services are on this device', () {
    expect(ApiConfig.servicesAreOnThisDevice, isTrue);
  });

  for (final local in [true, false]) {
    test('without a network, local services=$local means online=$local', () async {
      final service = ConnectivityService(
        connectivity: _NoNetwork(),
        servicesAreOnThisDevice: local,
      );
      expect(await service.isOnline(), local);
      expect(await service.isOnlineStream.first, local);
    });
  }
}
