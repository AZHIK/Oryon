import '../constants/app_limits.dart';
import '../models/order.dart';

const _prefix = 'ORD-';

final _numbered = RegExp(r'^ORD-(?:([A-Z]+)-)?(\d{1,9})$');

/// Names a sale whose order number was never sent to the server: the start of
/// its permanent id, as in "ORD-3F9A2C". The same on every device.
String shortOrderCode(String clientSaleId) {
  final code = clientSaleId.replaceAll('-', '').toUpperCase();
  return '$_prefix${code.length > 6 ? code.substring(0, 6) : code}';
}

/// The number the next sale gets: "ORD-A-0042" on the device with letter A,
/// or "ORD-0042" on one that has not been given a letter yet.
///
/// Continues from this device's own sales and from the ones made before
/// letters existed. Other devices count separately, and short codes are
/// skipped because they can look like a number ("ORD-482913").
///
/// Top-level so the POS panel can preview the next ticket number without
/// re-deriving the rule and risking a mismatch with the sale it creates.
String nextOrderId(List<Order> orders, {String? letter}) {
  var highest = 0;
  for (final order in orders) {
    final clientSaleId = order.clientSaleId;
    if (clientSaleId != null && order.id == shortOrderCode(clientSaleId)) {
      continue;
    }
    final match = _numbered.firstMatch(order.id);
    if (match == null) continue;
    if (match[1] != null && match[1] != letter) continue;
    final n = int.parse(match[2]!);
    if (n > highest) highest = n;
  }
  final number = '${highest + 1}'.padLeft(AppLimits.orderNumberWidth, '0');
  return letter == null ? '$_prefix$number' : '$_prefix$letter-$number';
}
