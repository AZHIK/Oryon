import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:restaurant_pos/printing/thermal_printer_service.dart';
import 'package:restaurant_pos/printing/thermal_receipt.dart';

void main() {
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
      dispatch: ({required jobName, required onLayout}) async {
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
