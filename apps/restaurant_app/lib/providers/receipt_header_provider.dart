import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/store_location.dart';
import '../printing/receipt_header.dart';
import 'permissions_provider.dart';
import 'settings_provider.dart';
import 'store_locations_provider.dart';

/// The header every receipt and coupon prints: the business, plus the branch
/// this device sells from.
final receiptHeaderProvider = Provider<ReceiptHeader>((ref) {
  final profile = ref.watch(businessProfileProvider);
  final businessName = ref.watch(storeNameProvider);

  final storeId = ref.watch(currentStoreIdProvider);
  StoreLocation? store;
  for (final location in ref.watch(storeLocationsProvider)) {
    if (location.id == storeId) store = location;
  }
  store ??= ref.watch(currentStoreProvider);

  // A branch with its own street prints that; otherwise the business address.
  final branchHasAddress = store?.address?.trim().isNotEmpty ?? false;
  final address = branchHasAddress ? store!.address : profile?.address;
  final city = branchHasAddress
      ? store!.city ?? profile?.city
      : profile?.city ?? store?.city;

  return ReceiptHeader(
    businessName: businessName,
    locationName: receiptLocationName(store?.name, businessName),
    addressLines: receiptAddressLines(address, city),
    phone: profile?.phone,
    email: profile?.email,
    taxId: profile?.taxId,
  );
});
