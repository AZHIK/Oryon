import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/models/order.dart';
import 'package:restaurant_pos/printing/receipt_header.dart';
import 'package:restaurant_pos/printing/thermal_receipt.dart';

Order _sampleOrder() {
  return Order(
    id: 'ORD-0042',
    placedAt: DateTime(2026, 8, 6, 14, 15),
    paymentType: PaymentType.cash,
    status: OrderStatus.paid,
    taxRate: 0.0825,
    orderType: OrderType.dineIn,
    discountRate: 0.10,
    tableLabel: 'Table 12',
    serverName: 'Ava',
    amountTendered: 15000,
    lines: const [
      OrderLine(
        itemId: '1',
        name: 'Pilau Beef',
        emoji: '🍚',
        unitPrice: 4800,
        quantity: 2,
      ),
      OrderLine(
        itemId: '2',
        name: 'Chips Mayai',
        emoji: '🍟',
        unitPrice: 4000,
        quantity: 1,
      ),
    ],
  );
}

void main() {
  group('thermal receipt', () {
    test('carries store, order + receipt numbers, totals and payment', () {
      final text = renderThermalText(
        buildThermalReceipt(
          order: _sampleOrder(),
          storeName: 'Mama Ntilie Kitchen',
          receiptNumber: 'INV-0042',
          phone: '+255 700 000 000',
          addressLines: const ['Sam Nujoma Rd, Dar es Salaam'],
        ),
      );

      expect(
        text.replaceAll(RegExp(r'\s+'), ' '),
        contains('Mama Ntilie Kitchen'),
      );
      expect(text, contains('+255 700 000 000'));
      expect(text, matches(RegExp(r'Order No +ORD-0042')));
      expect(text, matches(RegExp(r'Receipt +INV-0042')));
      expect(text, contains('Pilau Beef x2'));
      expect(text, contains('TOTAL'));
      expect(text, matches(RegExp(r'Paid by +Cash')));
      expect(text, contains('Tendered'));
      expect(text, contains('Change'));
      expect(text, contains('Thank you, welcome again!'));
      expect(text, contains('{QR:'));
    });

    test('every text line fits the paper width', () {
      for (final width in [ThermalReceipt.lineWidth, ThermalReceipt.narrowLineWidth]) {
        final lines = buildThermalReceipt(
          order: _sampleOrder(),
          storeName: 'A Very Long Store Name That Must Wrap Nicely',
          receiptNumber: 'INV-0042',
          lineWidth: width,
        );
        final text = renderThermalText(lines, lineWidth: width);
        for (final line in text.split('\n')) {
          if (line.isEmpty || line.startsWith('{QR:')) continue;
          expect(line.length, lessThanOrEqualTo(width));
        }
      }
    });

    String qrOf(Order order) => buildThermalReceipt(
      order: order,
      storeName: 'Mama Ntilie & Sons',
      locationName: 'Posta',
      receiptNumber: 'INV-0042',
      phone: '+255 700 000 000',
      addressLines: const ['Samora Avenue', 'Dar es Salaam'],
    ).singleWhere((l) => l.kind == ThermalLineKind.qr).text;

    test('QR is a link that carries the whole receipt', () {
      final link = qrOf(_sampleOrder());
      expect(link, startsWith('https://oryonfoods.com/r/#1~'));

      final fields = [
        for (final f in Uri.parse(link).fragment.split('~'))
          Uri.decodeQueryComponent(f),
      ];
      final order = _sampleOrder();
      expect(fields.sublist(1, 9), [
        'Mama Ntilie & Sons',
        'Posta',
        'Samora Avenue, Dar es Salaam',
        '+255 700 000 000',
        'INV-0042',
        'ORD-0042',
        '202608061415',
        'Cash',
      ]);
      expect(double.parse(fields[13]), closeTo(order.total, 0.5));
      expect(fields[14], '15000');
      expect(fields[15], '3');
      expect(fields.sublist(16), [
        'Pilau Beef', '2', '4800', //
        'Chips Mayai', '1', '4000',
      ]);
    });

    test('a very long order keeps the QR scannable by dropping its items', () {
      final link = qrOf(
        _sampleOrder().copyWith(
          lines: [
            for (var i = 0; i < 60; i++)
              OrderLine(
                itemId: '$i',
                name: 'Pilau ya Nyama $i',
                emoji: '',
                unitPrice: 4800,
                quantity: 1,
              ),
          ],
        ),
      );
      expect(link.length, lessThan(600));
      expect(link.split('~').last, '60');
    });

    test('address never repeats itself', () {
      expect(receiptAddressLines('Street', 'Street'), ['Street']);
      expect(
        receiptAddressLines('Samora Avenue, Dar es Salaam', 'dar es salaam'),
        ['Samora Avenue, Dar es Salaam'],
      );
      expect(receiptAddressLines('Samora Avenue', 'Dar es Salaam'), [
        'Samora Avenue',
        'Dar es Salaam',
      ]);
      expect(receiptAddressLines(null, null), isEmpty);
    });

    test('branch name prints only when it says something', () {
      expect(receiptLocationName('Main Location', 'Olive'), isNull);
      expect(receiptLocationName(' olive ', 'Olive'), isNull);
      expect(receiptLocationName('Posta', 'Olive'), 'Posta');
    });

    test('exact cash still prints Tendered and Change', () {
      final sample = _sampleOrder();
      final text = renderThermalText(
        buildThermalReceipt(
          order: sample.copyWith(amountTendered: sample.total),
          storeName: 'Kiosk',
          receiptNumber: 'INV-0042',
        ),
      );
      expect(text, contains('Tendered'));
      expect(text, contains('Change'));
    });

    test('skips empty optional blocks without breaking layout', () {
      final takeaway = Order(
        id: 'ORD-0043',
        placedAt: DateTime(2026, 8, 6, 18, 5),
        paymentType: PaymentType.card,
        status: OrderStatus.paid,
        taxRate: 0.0825,
        orderType: OrderType.takeaway,
        serverName: 'House',
        lines: const [
          OrderLine(
            itemId: '1',
            name: 'Samosa',
            emoji: '🥟',
            unitPrice: 1500,
            quantity: 3,
          ),
        ],
      );
      final text = renderThermalText(
        buildThermalReceipt(
          order: takeaway,
          storeName: 'Kiosk',
          receiptNumber: 'INV-0043',
        ),
      );
      expect(text, isNot(contains('Table')));
      expect(text, isNot(contains('Tendered')));
      expect(text, matches(RegExp(r'Order No +ORD-0043')));
      expect(text, matches(RegExp(r'Paid by +Card')));
    });
  });
}
