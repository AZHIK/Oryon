import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:restaurant_pos/models/order.dart';
import 'package:restaurant_pos/printing/thermal_printer_service.dart';
import 'package:restaurant_pos/printing/thermal_receipt.dart';

List<ThermalLine> _receipt({int items = 3}) => buildThermalReceipt(
  order: Order(
    id: 'ORD-0042',
    placedAt: DateTime(2026, 8, 6, 14, 15),
    paymentType: PaymentType.cash,
    status: OrderStatus.paid,
    taxRate: 0.18,
    serverName: 'Ava',
    tableLabel: 'Table 12',
    amountTendered: 5000000,
    lines: [
      for (var i = 0; i < items; i++)
        OrderLine(
          itemId: '$i',
          name: 'Pilau ya Nyama na Kachumbari $i',
          emoji: '',
          unitPrice: 14800,
          quantity: 2,
        ),
    ],
  ),
  storeName: 'Mama Ntilie Kitchen',
  receiptNumber: 'INV-0042',
  phone: '+255 700 000 000',
  email: 'hello@example.com',
  addressLines: const ['Sam Nujoma Rd, Dar es Salaam'],
);

const _mm = PdfPageFormat.mm;

/// Page sizes in points, read from an uncompressed page dictionary.
List<(double, double)> _pages(List<int> bytes) => [
  for (final m in RegExp(
    r'/MediaBox\s*\[\s*0 0 ([\d.]+) ([\d.]+)\s*\]',
  ).allMatches(String.fromCharCodes(bytes)))
    (double.parse(m[1]!), double.parse(m[2]!)),
];

/// Runs a print job against a printer that reports [paper].
Future<(PdfPageFormat, List<int>)> _print(
  List<ThermalLine> lines,
  PdfPageFormat Function(PdfPageFormat asked) paper,
) async {
  late PdfPageFormat asked;
  late List<int> bytes;
  await ThermalPrinterService(
    dispatch:
        ({required jobName, required format, required onLayout}) async {
          asked = format;
          bytes = await onLayout(paper(format));
        },
  ).printDocument(jobName: 'x', lines: lines);
  return (asked, bytes);
}

void main() {
  test('asks for paper as wide as the print head and as long as the receipt',
      () async {
    final (short, bytes) = await _print(_receipt(items: 1), (f) => f);
    final (long, _) = await _print(_receipt(items: 12), (f) => f);

    expect(short.width, closeTo(72 * _mm, 0.1));
    expect(long.height, greaterThan(short.height + 60 * _mm));
    final page = _pages(bytes).single;
    expect(page.$1, closeTo(short.width, 0.1));
    expect(page.$2, closeTo(short.height, 0.1));
  });

  test('continues on a second page when the paper is too short', () async {
    final (_, bytes) = await _print(
      _receipt(),
      (_) => const PdfPageFormat(72 * _mm, 100 * _mm),
    );
    expect(_pages(bytes).length, greaterThan(1));
  });

  test('narrows the receipt on a 58mm roll', () async {
    final (_, bytes) = await _print(
      _receipt(),
      (_) => const PdfPageFormat(58 * _mm, 297 * _mm),
    );
    expect(_pages(bytes).single.$1, closeTo(48 * _mm, 0.1));
  });

  test('builds a valid PDF thermal print payload', () async {
    final bytes = await const ThermalPrinterService().buildThermalPdf(const [
      ThermalLine.text('Oryon Foods', align: ThermalAlign.center, bold: true),
      ThermalLine.rule(),
      ThermalLine.text('Pilau Beef x2'),
    ]);

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('dispatches the named thermal print job', () async {
    var printedJobName = '';
    final printer = ThermalPrinterService(
      dispatch: ({required jobName, required format, required onLayout}) async {
        printedJobName = jobName;
        final bytes = await onLayout(PdfPageFormat.a4);
        expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      },
    );

    await printer.printDocument(
      jobName: 'Receipt INV-42',
      lines: const [ThermalLine.text('Receipt')],
    );

    expect(printedJobName, 'Receipt INV-42');
  });
}
