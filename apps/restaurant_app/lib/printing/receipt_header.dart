/// Who and where a receipt or coupon comes from, as printed at its top.
class ReceiptHeader {
  const ReceiptHeader({
    required this.businessName,
    this.locationName,
    this.addressLines = const [],
    this.phone,
    this.email,
    this.taxId,
  });

  final String businessName;

  /// The branch, when it has a name of its own.
  final String? locationName;
  final List<String> addressLines;
  final String? phone;
  final String? email;
  final String? taxId;
}

/// The name the backend gives a business's first location until it is renamed.
/// It tells a customer nothing, so it is never printed.
const _unnamedLocation = 'main location';

/// The branch name worth printing under [businessName], or null.
String? receiptLocationName(String? name, String businessName) {
  final trimmed = name?.trim() ?? '';
  final lower = trimmed.toLowerCase();
  if (trimmed.isEmpty ||
      lower == _unnamedLocation ||
      lower == businessName.trim().toLowerCase()) {
    return null;
  }
  return trimmed;
}

/// Street lines followed by the city, never saying the same thing twice: the
/// city is often already part of the typed address.
List<String> receiptAddressLines(String? address, String? city) {
  final lines = [
    for (final line in (address ?? '').split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  final place = city?.trim() ?? '';
  final repeated = lines.join(' ').toLowerCase().contains(place.toLowerCase());
  return [...lines, if (place.isNotEmpty && !repeated) place];
}
