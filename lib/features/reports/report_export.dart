import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/files/file_providers.dart';
import '../../data/export/report_csv.dart';
import '../../data/export/report_pdf.dart';
import '../../data/export/report_xlsx.dart';
import '../../domain/models/report.dart';

/// Formatos de exportação dos relatórios.
enum ExportFormat {
  pdf('PDF', 'pdf', 'application/pdf', Icons.picture_as_pdf_outlined),
  xlsx('Excel', 'xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', Icons.grid_on_rounded),
  csv('CSV', 'csv', 'text/csv;charset=utf-8', Icons.description_outlined);

  const ExportFormat(this.label, this.extension, this.mimeType, this.icon);
  final String label;
  final String extension;
  final String mimeType;
  final IconData icon;
}

PdfFonts? _fonts;

/// Inter embutida no app, carregada uma vez para os PDFs.
Future<PdfFonts> loadPdfFonts() async => _fonts ??= PdfFonts(
      regular: pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-400.ttf')),
      bold: pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-600.ttf')),
    );

/// Gera o arquivo do relatório no formato [format] e entrega para salvar.
/// Devolve o nome do arquivo.
Future<String> exportReport(FileSaver save, Report report, ExportFormat format) async {
  final Uint8List bytes = switch (format) {
    ExportFormat.csv => reportToCsv(report),
    ExportFormat.xlsx => reportToXlsx(report),
    ExportFormat.pdf => await reportToPdf(report, fonts: await loadPdfFonts()),
  };
  final name = report.fileName(format.extension);
  await save(bytes, fileName: name, mimeType: format.mimeType);
  return name;
}
