import 'dart:math' show pi;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/reference_models.dart';

/// Riga della matrice: una persona (o una sua categoria) su un elicottero.
class MatrixRow {
  const MatrixRow({
    required this.name,
    required this.license,
    required this.licenseNumber,
    required this.goPrivilegeIds,
  });

  final String name;
  final String license;
  final String licenseNumber;
  final Set<int> goPrivilegeIds;
}

const _headerHeight = 160.0;
const _fontSize = 10.5;

/// Matrice privilegi in A4 orizzontale, un elicottero per pagina. Le colonne
/// privilegio sono flex e riempiono la larghezza; cella nera = GO.
/// Pura (niente dart:html): `ReportService` raccoglie i dati e salva.
pw.Document buildPrivilegeMatrixPdf({
  required List<PrivilegeType> privilegeTypes,
  required List<(String heliCode, List<MatrixRow> rows)> sections,
  String filterInfo = '',
}) {
  final pdf = pw.Document();
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      build: (context) {
        if (sections.isEmpty) {
          return [pw.Text('Nessun dato disponibile per i filtri selezionati.')];
        }
        return [
          for (var s = 0; s < sections.length; s++) ...[
            if (s > 0) pw.NewPage(),
            _sectionBar(sections[s].$1, filterInfo),
            pw.SizedBox(height: 6),
            _table(privilegeTypes, sections[s].$2),
          ],
        ];
      },
    ),
  );
  return pdf;
}

pw.Widget _sectionBar(String heliCode, String filterInfo) {
  const white = PdfColors.white;
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    color: PdfColors.blueGrey900,
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(
            'Matrice Privilegi CSL  ·  $heliCode',
            style: pw.TextStyle(
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
              color: white,
            ),
          ),
        ),
        if (filterInfo.isNotEmpty)
          pw.Text(
            'Filtri: $filterInfo',
            style: const pw.TextStyle(fontSize: 9, color: white),
          ),
      ],
    ),
  );
}

pw.Widget _table(List<PrivilegeType> privilegeTypes, List<MatrixRow> rows) {
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
    // Le celle privilegio non hanno contenuto: con l'allineamento di default
    // (top) resterebbero alte 0 e il nero del GO non si vedrebbe.
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
    columnWidths: {
      0: const pw.FixedColumnWidth(150),
      1: const pw.FixedColumnWidth(52),
      2: const pw.FixedColumnWidth(64),
      for (var i = 0; i < privilegeTypes.length; i++)
        i + 3: const pw.FlexColumnWidth(),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
        children: [
          _headerCell('Nome'),
          _headerCell('Lic.'),
          _headerCell('N° Lic.'),
          // Helvetica del PDF non ha il trattino lungo (esce un quadratino).
          for (final pt in privilegeTypes)
            _headerCell(pt.name.replaceAll('–', '-'), rotate: true),
        ],
      ),
      for (var r = 0; r < rows.length; r++)
        pw.TableRow(
          decoration: r.isOdd
              ? const pw.BoxDecoration(color: PdfColors.grey100)
              : null,
          children: [
            _dataCell(rows[r].name, align: pw.Alignment.centerLeft),
            _dataCell(rows[r].license),
            _dataCell(rows[r].licenseNumber),
            for (final pt in privilegeTypes)
              rows[r].goPrivilegeIds.contains(pt.id)
                  ? pw.Container(color: PdfColors.black)
                  : pw.SizedBox(),
          ],
        ),
    ],
  );
}

pw.Widget _headerCell(String text, {bool rotate = false}) {
  final style = pw.TextStyle(
    fontSize: rotate ? 9 : _fontSize,
    color: PdfColors.white,
    fontWeight: pw.FontWeight.bold,
  );
  return pw.Container(
    height: _headerHeight,
    alignment: pw.Alignment.center,
    padding: const pw.EdgeInsets.all(3),
    child: rotate
        ? pw.Transform.rotateBox(
            angle: pi / 2,
            // Dopo la rotazione la larghezza di a capo è l'altezza della
            // cella, non la colonna: senza unconstrained il SizedBox viene
            // ristretto alla colonna e le parole si spezzano.
            unconstrained: true,
            child: pw.SizedBox(
              width: _headerHeight - 6,
              child: pw.Text(
                text,
                style: style,
                textAlign: pw.TextAlign.center,
                maxLines: 4,
                overflow: pw.TextOverflow.clip,
              ),
            ),
          )
        : pw.Text(text, style: style, textAlign: pw.TextAlign.center),
  );
}

pw.Widget _dataCell(String text, {pw.Alignment align = pw.Alignment.center}) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
    alignment: align,
    child: pw.Text(
      text,
      style: const pw.TextStyle(fontSize: _fontSize),
      maxLines: 2,
      overflow: pw.TextOverflow.clip,
    ),
  );
}
