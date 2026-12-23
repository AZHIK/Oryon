import 'dart:math' as math;
import 'dart:typed_data';

import 'package:barcode/barcode.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'thermal_receipt.dart';

/// Generates an 80 mm thermal document and opens the native printer flow.
///
/// Connected USB, network and Bluetooth printers are supplied by the host
/// operating system, so this works across the app's supported platforms.
class ThermalPrinterService {
  const ThermalPrinterService({ThermalPrintDispatcher? dispatch})
    : _dispatch = dispatch ?? _systemDispatch;

  final ThermalPrintDispatcher _dispatch;

  Future<void> printDocument({
    required String jobName,
    required List<ThermalLine> lines,
  }) => _dispatch(jobName: jobName, onLayout: (_) => buildThermalPdf(lines));

  /// Public for testability: no physical printer is required to validate the
  /// document that will be printed.
  Future<Uint8List> buildThermalPdf(List<ThermalLine> lines) async {
    final document = pw.Document(compress: true);
    document.addPage(
      pw.Page(
        pageFormat: _pageFormatFor(lines),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [for (final line in lines) _pdfLine(line)],
        ),
      ),
    );
    return document.save();
  }

  static Future<void> _systemDispatch({
    required String jobName,
    required ThermalPdfLayout onLayout,
  }) => Printing.layoutPdf(name: jobName, onLayout: onLayout);

  static PdfPageFormat _pageFormatFor(List<ThermalLine> lines) {
    // Thermal rolls are continuous. Size the PDF to its content instead of
    // sending a receipt surrounded by an A4 page of blank paper.
    final contentHeightMm = lines.fold<double>(
      12,
      (height, line) =>
          height +
          switch (line.kind) {
            ThermalLineKind.blank => 3,
            ThermalLineKind.rule => 2.5,
            ThermalLineKind.qr => 38,
            ThermalLineKind.text => line.big ? 8 : 4.3,
          },
    );
    return PdfPageFormat(
      80 * PdfPageFormat.mm,
      math.max(55, contentHeightMm + 8) * PdfPageFormat.mm,
      marginLeft: 4 * PdfPageFormat.mm,
      marginRight: 4 * PdfPageFormat.mm,
      marginTop: 4 * PdfPageFormat.mm,
      marginBottom: 4 * PdfPageFormat.mm,
    );
  }

  static pw.Widget _pdfLine(ThermalLine line) {
    switch (line.kind) {
      case ThermalLineKind.blank:
        return pw.SizedBox(height: 2.5 * PdfPageFormat.mm);
      case ThermalLineKind.rule:
        return pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
          child: pw.Text('-' * ThermalReceipt.lineWidth, style: _textStyle()),
        );
      case ThermalLineKind.qr:
        return pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Center(
            child: pw.BarcodeWidget(
              barcode: Barcode.qrCode(),
              data: line.text,
              width: 32 * PdfPageFormat.mm,
              height: 32 * PdfPageFormat.mm,
            ),
          ),
        );
      case ThermalLineKind.text:
        return pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 1),
          child: pw.Align(
            alignment: switch (line.align) {
              ThermalAlign.left => pw.Alignment.centerLeft,
              ThermalAlign.center => pw.Alignment.center,
              ThermalAlign.right => pw.Alignment.centerRight,
            },
            child: pw.Text(
              line.text,
              textAlign: switch (line.align) {
                ThermalAlign.left => pw.TextAlign.left,
                ThermalAlign.center => pw.TextAlign.center,
                ThermalAlign.right => pw.TextAlign.right,
              },
              style: _textStyle(big: line.big, bold: line.bold),
            ),
          ),
        );
    }
  }

  static pw.TextStyle _textStyle({bool big = false, bool bold = false}) =>
      pw.TextStyle(
        font: bold ? pw.Font.courierBold() : pw.Font.courier(),
        fontSize: big ? 15 : 8.5,
        lineSpacing: big ? 1.5 : 0.5,
      );
}

typedef ThermalPdfLayout = Future<Uint8List> Function(PdfPageFormat format);

typedef ThermalPrintDispatcher =
    Future<void> Function({
      required String jobName,
      required ThermalPdfLayout onLayout,
    });
