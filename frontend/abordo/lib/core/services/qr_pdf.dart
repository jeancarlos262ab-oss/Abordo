import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../features/owner/domain/owner_models.dart';
import '../utils/money.dart';
import '../theme/app_fonts.dart';
import '../widgets/logo.dart' show logoAsset, logoTint;

/// Arma el PDF con el QR de una unidad (hoja carta, listo para imprimir y pegar) y abre el
/// diálogo del sistema para imprimirlo, guardarlo o compartirlo.
///
/// Mismo diseño que la app: toda la hoja en rosa Inter Miami, tarjetas blancas, tinta negra y
/// tipografía DM Sans / Nunito, incluidas en assets/fonts/ (funciona sin internet).
///
/// Requiere en pubspec.yaml: `pdf` y `printing`.
abstract final class QrPdf {
  static const _ink = PdfColor.fromInt(0xFF161314);
  static const _graphite = PdfColor.fromInt(0xFF3A3536);
  static const _rose = PdfColor.fromInt(0xFFF7B5CD);
  static const _edge = PdfColor.fromInt(0x52161314); // tinta al 32 %, como los bordes de la app

  /// El PNG del logo teñido de rosa oscuro (mismo filtro que en la app), listo para el PDF.
  static Future<Uint8List> _tintedLogoPng() async {
    final data = await rootBundle.load(logoAsset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final img = (await codec.getNextFrame()).image;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImage(img, ui.Offset.zero, ui.Paint()..colorFilter = const ui.ColorFilter.mode(logoTint, ui.BlendMode.srcIn));
    final out = await recorder.endRecording().toImage(img.width, img.height);
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  static Future<void> printOrSave(OwnerUnit unit) async {
    // Se arma con el tamaño de hoja que elija quien imprime (carta, A4…).
    await Printing.layoutPdf(name: 'QR ${unit.label}.pdf', onLayout: (format) => build(unit, format: format));
  }

  static Future<Uint8List> build(OwnerUnit unit, {PdfPageFormat format = PdfPageFormat.letter}) async {
    final doc = pw.Document(title: 'QR ${unit.label}', author: 'ABORDO');

    // Tipografías de la app (DM Sans y Nunito) leídas de los assets; si faltan se usan las del PDF (sin acentos).
    Future<pw.Font> font(String file) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$file'));
    pw.Font? regular, bold, extra, logo;
    try {
      regular = await font('${AppFonts.body}-Medium.ttf');
      bold = await font('${AppFonts.body}-Bold.ttf');
      extra = await font('${AppFonts.display}-ExtraBold.ttf');
      logo = await font('${AppFonts.display}-Black.ttf');
    } catch (_) {
      regular = bold = extra = logo = null;
    }
    // Logo de la app (PNG); si no está, se escribe ABORDO.
    pw.MemoryImage? logoImage;
    try {
      logoImage = pw.MemoryImage(await _tintedLogoPng());
    } catch (_) {
      logoImage = null;
    }
    final accents = regular != null;
    String t(String s) => accents
        ? s
        : s
            .replaceAll('á', 'a')
            .replaceAll('é', 'e')
            .replaceAll('í', 'i')
            .replaceAll('ó', 'o')
            .replaceAll('ú', 'u')
            .replaceAll('Ú', 'U')
            .replaceAll('ñ', 'n');

    // Todo se mide con [z]: el diseño crece o se encoge según la hoja y el espacio sobrante se reparte.
    final k = (format.width / 612) < (format.height / 800) ? format.width / 612 : format.height / 800;
    double z(double v) => v * k;

    pw.TextStyle style(double size, {pw.Font? font, PdfColor color = _ink, double spacing = 0, bool isBold = false}) => pw.TextStyle(
          font: font ?? (isBold ? (bold ?? pw.Font.helveticaBold()) : (regular ?? pw.Font.helvetica())),
          fontSize: z(size),
          color: color,
          letterSpacing: z(spacing),
        );

    pw.Widget card({required pw.Widget child, pw.EdgeInsets? padding, double radius = 24, PdfColor color = PdfColors.white}) => pw.Container(
          padding: padding ?? pw.EdgeInsets.all(z(18)),
          decoration: pw.BoxDecoration(color: color, borderRadius: pw.BorderRadius.circular(z(radius)), border: pw.Border.all(color: _edge, width: 1)),
          child: child,
        );

    // Margen lateral de los bloques; el número de la unidad va de borde a borde, sin él.
    pw.Widget side(pw.Widget child) => pw.Padding(padding: pw.EdgeInsets.symmetric(horizontal: z(44)), child: child);

    pw.Widget step(String n, String label) => pw.Expanded(
          child: card(
            radius: 20,
            padding: pw.EdgeInsets.symmetric(horizontal: z(10), vertical: z(14)),
            child: pw.Column(children: [
              pw.Container(
                width: z(34),
                height: z(34),
                alignment: pw.Alignment.center,
                decoration: const pw.BoxDecoration(color: _ink, shape: pw.BoxShape.circle),
                child: pw.Text(n, style: style(16, color: PdfColors.white, font: extra ?? pw.Font.helveticaBold())),
              ),
              pw.SizedBox(height: z(8)),
              pw.Text(t(label), style: style(16, isBold: true)),
            ]),
          ),
        );

    doc.addPage(
      pw.Page(
        pageTheme: pw.PageTheme(
          pageFormat: format,
          margin: pw.EdgeInsets.zero,
          // Fondo rosa en toda la hoja, sea del tamaño que sea (sin franjas blancas).
          buildBackground: (_) => pw.FullPage(ignoreMargins: true, child: pw.Container(color: _rose)),
        ),
        build: (_) => pw.Container(
          width: double.infinity,
          height: double.infinity,
          padding: pw.EdgeInsets.symmetric(vertical: z(40)),
          // spaceBetween: la marca arriba, el pie abajo y el resto repartido con el mismo aire entre bloques.
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              // 1. Marca y mensaje.
              side(pw.Column(children: [
                logoImage != null
                    ? pw.Image(logoImage, height: z(40), fit: pw.BoxFit.contain)
                    : pw.Text('ABORDO', style: style(24, font: logo ?? pw.Font.helveticaBold(), spacing: 7)),
                pw.SizedBox(height: z(14)),
                pw.Text(t('Paga tu pasaje con CoDi'), style: style(36, font: extra ?? pw.Font.helveticaBold(), spacing: -0.5)),
                pw.SizedBox(height: z(4)),
                pw.Text(t('Sin cambio, sin comisión, en segundos'), style: style(16, color: _graphite)),
              ])),
              // 2. QR en tarjeta blanca (negro sobre blanco: lo que mejor leen las cámaras).
              side(pw.Center(
                child: card(
                  radius: 28,
                  padding: pw.EdgeInsets.all(z(22)),
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: unit.qrContent,
                    width: z(230),
                    height: z(230),
                    color: _ink,
                  ),
                ),
              )),
              // 3. Unidad y precio.
              side(pw.Column(children: [
                pw.Text(t(unit.label), style: style(30, font: extra ?? pw.Font.helveticaBold())),
                pw.SizedBox(height: z(2)),
                pw.RichText(
                  text: pw.TextSpan(children: [
                    pw.TextSpan(text: 'Pasaje  ', style: style(22, color: _graphite, isBold: true)),
                    pw.TextSpan(text: Money.format(unit.fareCents), style: style(48, font: extra ?? pw.Font.helveticaBold())),
                  ]),
                ),
              ])),
              // 4. Número para quien no pueda escanear.
              pw.Container(
                width: double.infinity,
                color: PdfColors.white,
                padding: pw.EdgeInsets.symmetric(vertical: z(14)),
                child: pw.Column(children: [
                  pw.Text(t('NÚMERO DE LA UNIDAD'), style: style(11, color: _graphite, isBold: true, spacing: 2)),
                  pw.SizedBox(height: z(2)),
                  pw.Text(unit.spacedCode, style: style(34, font: extra ?? pw.Font.helveticaBold(), spacing: 5)),
                ]),
              ),
              // 5. Pasos.
              side(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                step('1', 'Escanea'),
                pw.SizedBox(width: z(12)),
                step('2', 'Confirma'),
                pw.SizedBox(width: z(12)),
                step('3', 'Paga'),
              ])),
              // 6. Pie: solo texto, sin fondo.
              side(pw.Text(t('Abre la cámara en la app y apunta al código'), textAlign: pw.TextAlign.center, style: style(16, isBold: true))),
            ],
          ),
        ),
      ),
    );
    return doc.save();
  }
}
