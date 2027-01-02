import 'dart:math' as math;
import 'dart:typed_data';

import 'package:barcode/barcode.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'thermal_receipt.dart';

/// Generates a thermal roll document and opens the native printer flow.
///
/// Connected USB, network and Bluetooth printers are supplied by the host
/// operating system, so this works across the app's supported platforms.
class ThermalPrinterService {
  const ThermalPrinterService({ThermalPrintDispatcher? dispatch})
    : _dispatch = dispatch ?? _systemDispatch;

  final ThermalPrintDispatcher _dispatch;

  static const _mm = PdfPageFormat.mm;

  /// An 80mm roll is only printable across 72mm (576 dots). Anything laid out
  /// wider is cut off at the right edge.
  static const double _rollWidth = 72 * _mm;

  /// The same limit on a 58mm roll.
  static const double _narrowRollWidth = 48 * _mm;

  /// One dot of a 203dpi thermal head.
  static const double _dot = 72 / 203;

  Future<void> printDocument({
    required String jobName,
    required List<ThermalLine> lines,
  }) async {
    final roll = await _roll(lines, _rollWidth, 0);
    final bytes = roll.bytes;
    await _dispatch(
      jobName: jobName,
      format: roll.format,
      onLayout: (paper) async {
        final width = _contentWidthFor(paper);
        if (width == _rollWidth &&
            paper.marginLeft < _mm &&
            paper.height + _mm >= roll.format.height) {
          return bytes;
        }
        return _buildFor(lines, paper, width);
      },
    );
  }

  /// Public for testability: no physical printer is required to validate the
  /// document that will be printed.
  Future<Uint8List> buildThermalPdf(List<ThermalLine> lines) async =>
      (await _roll(lines, _rollWidth, 0)).bytes;

  static double _contentWidthFor(PdfPageFormat paper) => paper.width < 62 * _mm
      ? math.min(paper.width, _narrowRollWidth)
      : _rollWidth;

  /// Lays the lines out for the paper the printer really has. When that paper
  /// is shorter than the receipt, it continues on the next page instead of
  /// losing its end.
  static Future<Uint8List> _buildFor(
    List<ThermalLine> lines,
    PdfPageFormat paper,
    double width,
  ) async {
    final roll = await _roll(lines, width, paper.marginLeft);
    if (paper.height + _mm >= roll.format.height) return roll.bytes;

    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        maxPages: 100,
        pageFormat: PdfPageFormat(
          paper.marginLeft + width,
          paper.height,
          marginLeft: paper.marginLeft + _side,
          marginRight: _side,
          marginTop: math.max(paper.marginTop, _top),
          marginBottom: math.max(paper.marginBottom, _top),
        ),
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        build: (_) => [for (final line in lines) _pdfLine(line, width)],
      ),
    );
    return document.save();
  }

  static const double _side = 2 * _mm;
  static const double _top = 3 * _mm;

  /// One page exactly as long as its content. The length is measured, never
  /// estimated: an estimate that falls short cuts off the QR code at the end.
  static Future<({Uint8List bytes, PdfPageFormat format})> _roll(
    List<ThermalLine> lines,
    double width,
    double left,
  ) async {
    pw.Document build(double height) => pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: PdfPageFormat(
            left + width,
            height,
            marginLeft: left + _side,
            marginRight: _side,
            marginTop: _top,
            marginBottom: _top,
          ),
          build: (_) => pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [for (final line in lines) _pdfLine(line, width)],
          ),
        ),
      );

    // The page only learns its real height while it is being saved.
    final measured = build(double.infinity);
    final bytes = await measured.save();
    final content = measured.document.pdfPageList.pages.single.pageFormat.height;
    // Never wider than tall: Windows would turn the page to landscape.
    final height = math.max(content, left + width + _mm);
    return (
      bytes: height == content ? bytes : await build(height).save(),
      format: PdfPageFormat(left + width, height),
    );
  }

  static pw.Widget _pdfLine(ThermalLine line, double width) {
    switch (line.kind) {
      case ThermalLineKind.blank:
        return pw.SizedBox(height: 2.5 * _mm);
      case ThermalLineKind.rule:
        return pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 4),
          child: pw.Container(height: 2 * _dot, color: PdfColors.black),
        );
      case ThermalLineKind.qr:
        final barcode = Barcode.qrCode(
          errorCorrectLevel: BarcodeQRCorrectionLevel.medium,
        );
        final size = _qrSize(barcode, line.text, width - 2 * _side);
        return pw.Padding(
          // Centred to the nearest whole dot, which keeps the edges sharp.
          padding: pw.EdgeInsets.only(
            left: ((width - size) / 2 / _dot).round() * _dot - _side,
            top: 3,
            bottom: 3,
          ),
          child: pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.BarcodeWidget(
              barcode: barcode,
              data: line.text,
              width: size,
              height: size,
            ),
          ),
        );
      case ThermalLineKind.text:
        final style = _textStyle(big: line.big, bold: line.bold);
        return pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 2),
          child: line.right != null
              ? pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(child: pw.Text(line.left!, style: style)),
                    pw.SizedBox(width: 6),
                    pw.ConstrainedBox(
                      constraints: pw.BoxConstraints(maxWidth: width * 0.65),
                      child: pw.Text(
                        line.right!,
                        textAlign: pw.TextAlign.right,
                        style: style,
                      ),
                    ),
                  ],
                )
              : pw.SizedBox(
                  width: double.infinity,
                  child: pw.Text(
                    line.text,
                    textAlign: switch (line.align) {
                      ThermalAlign.left => pw.TextAlign.left,
                      ThermalAlign.center => pw.TextAlign.center,
                      ThermalAlign.right => pw.TextAlign.right,
                    },
                    style: style,
                  ),
                ),
        );
    }
  }

  /// Gives every QR square a whole number of printer dots. At fractional
  /// sizes the head drops or merges rows and the code prints with gaps.
  static double _qrSize(Barcode barcode, String data, double available) {
    final bar = barcode
        .make(data, width: 1, height: 1)
        .whereType<BarcodeBar>()
        .first;
    final squares = (1 / bar.height).round();
    final preferred = (math.min(available, 50 * _mm) / _dot / squares).floor();
    final most = (available / _dot / squares).floor();
    final dots = math.min(math.max(preferred, 5), most);
    return dots < 1 ? available : math.min(dots, 6) * squares * _dot;
  }

  /// Ordinary rows use the regular face, whose strokes are still over two dots
  /// wide at this size: solid, but not heavy. Much thinner prints grey, and
  /// bold everywhere prints as a block of black, so bold is only for the rows
  /// that should stand out.
  static pw.TextStyle _textStyle({bool big = false, bool bold = false}) =>
      pw.TextStyle(
        font: big || bold ? pw.Font.helveticaBold() : pw.Font.helvetica(),
        color: PdfColors.black,
        fontSize: big
            ? 15
            : bold
            ? 11
            : 10,
      );

  static Future<void> _systemDispatch({
    required String jobName,
    required PdfPageFormat format,
    required ThermalPdfLayout onLayout,
  }) => Printing.layoutPdf(name: jobName, format: format, onLayout: onLayout);
}

typedef ThermalPdfLayout = Future<Uint8List> Function(PdfPageFormat format);

typedef ThermalPrintDispatcher =
    Future<void> Function({
      required String jobName,
      required PdfPageFormat format,
      required ThermalPdfLayout onLayout,
    });
