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

const _navy = PdfColor.fromInt(0xFF1F3A5F);
const _ink = PdfColor.fromInt(0xFF1F2937);
const _muted = PdfColor.fromInt(0xFF6B7280);
const _headBg = PdfColor.fromInt(0xFFE9EEF4);
const _zebra = PdfColor.fromInt(0xFFF5F7FA);
const _line = PdfColor.fromInt(0xFFC9D1DC);

const _headerHeight = 150.0;

/// Matrice privilegi in A4 orizzontale: una sezione (MultiPage) per
/// elicottero, così intestazione e piè di pagina ripetono l'elicottero anche
/// nelle pagine di continuazione. Font TTF incorporato: l'Helvetica standard
/// non ha l'apostrofo tipografico (DELL’AVERSANA) né il trattino lungo.
/// Pura (niente dart:html): `ReportService` carica font e stemma e salva.
pw.Document buildPrivilegeMatrixPdf({
  required List<PrivilegeType> privilegeTypes,
  required List<(String heliCode, List<MatrixRow> rows)> sections,
  required pw.Font regular,
  required pw.Font medium,
  required pw.Font bold,
  pw.ImageProvider? logo,
  String filterInfo = '',
}) {
  final theme = pw.ThemeData.withFont(base: regular, bold: bold);
  final pdf = pw.Document(title: 'Matrice Privilegi CSL', theme: theme);
  final page = pw.PageTheme(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 18),
    theme: theme,
  );
  if (sections.isEmpty) {
    pdf.addPage(
      pw.Page(
        pageTheme: page,
        build: (_) => pw.Center(
          child: pw.Text('Nessun dato disponibile per i filtri selezionati.'),
        ),
      ),
    );
    return pdf;
  }
  for (final (heliCode, rows) in sections) {
    pdf.addPage(
      pw.MultiPage(
        pageTheme: page,
        header: (_) => _pageHeader(heliCode, logo, medium),
        footer: (context) => _pageFooter(heliCode, filterInfo, context),
        build: (_) => [_table(privilegeTypes, rows, medium)],
      ),
    );
  }
  return pdf;
}

pw.Widget _pageHeader(String heliCode, pw.ImageProvider? logo, pw.Font medium) {
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 10),
    padding: const pw.EdgeInsets.only(bottom: 8),
    decoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 1.5)),
    ),
    child: pw.Row(
      children: [
        if (logo != null) ...[
          pw.Image(logo, height: 40),
          pw.SizedBox(width: 10),
        ],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'MATRICE PRIVILEGI CSL',
                style: pw.TextStyle(
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                  letterSpacing: 0.6,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Privilegi di manutenzione in corso di validità',
                style: pw.TextStyle(font: medium, fontSize: 9.5, color: _muted),
              ),
            ],
          ),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: pw.BoxDecoration(
            color: _navy,
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Text(
            heliCode,
            style: pw.TextStyle(
              fontSize: 18,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ],
    ),
  );
}

pw.Widget _pageFooter(String heliCode, String filterInfo, pw.Context context) {
  const style = pw.TextStyle(fontSize: 8.5, color: _muted);
  return pw.Padding(
    padding: const pw.EdgeInsets.only(top: 6),
    child: pw.Row(
      children: [
        _goMark(width: 14, height: 9),
        pw.SizedBox(width: 5),
        pw.Text('privilegio in corso di validità (GO)', style: style),
        if (filterInfo.isNotEmpty)
          pw.Text('    Filtri: $filterInfo', style: style),
        pw.Spacer(),
        pw.Text(
          '$heliCode  ·  Pagina ${context.pageNumber} di ${context.pagesCount}',
          style: style,
        ),
      ],
    ),
  );
}

pw.Widget _goMark({double? width, double? height, double margin = 0}) =>
    pw.Container(
      width: width,
      height: height,
      margin: pw.EdgeInsets.all(margin),
      decoration: pw.BoxDecoration(
        color: _navy,
        borderRadius: pw.BorderRadius.circular(1.5),
      ),
    );

pw.Widget _table(
  List<PrivilegeType> privilegeTypes,
  List<MatrixRow> rows,
  pw.Font medium,
) {
  const side = pw.BorderSide(color: _line, width: 0.5);
  return pw.Table(
    border: const pw.TableBorder(
      left: side,
      right: side,
      top: side,
      bottom: side,
      horizontalInside: side,
      verticalInside: side,
    ),
    // Le celle privilegio non hanno contenuto proprio: con l'allineamento di
    // default (top) resterebbero alte 0 e la marcatura GO non si vedrebbe.
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
    columnWidths: {
      0: const pw.FixedColumnWidth(168),
      1: const pw.FixedColumnWidth(52),
      2: const pw.FixedColumnWidth(66),
      for (var i = 0; i < privilegeTypes.length; i++)
        i + 3: const pw.FlexColumnWidth(),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: _headBg),
        children: [
          _headerCell('Nome', medium, align: pw.Alignment.bottomLeft),
          _headerCell('Cat.', medium),
          _headerCell('N° Lic.', medium),
          for (final pt in privilegeTypes) _rotatedHeaderCell(pt.name, medium),
        ],
      ),
      for (var r = 0; r < rows.length; r++)
        pw.TableRow(
          decoration: r.isOdd ? const pw.BoxDecoration(color: _zebra) : null,
          children: [
            _dataCell(rows[r].name, align: pw.Alignment.centerLeft),
            _dataCell(rows[r].license),
            _dataCell(rows[r].licenseNumber, color: _muted, size: 9.5),
            for (final pt in privilegeTypes)
              rows[r].goPrivilegeIds.contains(pt.id)
                  ? _goMark(margin: 3)
                  : pw.SizedBox(),
          ],
        ),
    ],
  );
}

pw.Widget _headerCell(
  String text,
  pw.Font medium, {
  pw.Alignment align = pw.Alignment.bottomCenter,
}) {
  return pw.Container(
    height: _headerHeight,
    alignment: align,
    padding: const pw.EdgeInsets.fromLTRB(6, 4, 6, 7),
    child: pw.Text(
      text,
      style: pw.TextStyle(font: medium, fontSize: 10, color: _ink),
    ),
  );
}

/// Etichetta ruotata che parte dal fondo della cella: tutte le etichette
/// iniziano alla stessa altezza. La larghezza di a capo è l'altezza della
/// cella: senza `unconstrained` il SizedBox verrebbe ristretto alla colonna.
pw.Widget _rotatedHeaderCell(String text, pw.Font medium) {
  return pw.Container(
    height: _headerHeight,
    alignment: pw.Alignment.bottomCenter,
    padding: const pw.EdgeInsets.fromLTRB(2, 6, 2, 7),
    child: pw.Transform.rotateBox(
      angle: pi / 2,
      unconstrained: true,
      child: pw.SizedBox(
        width: _headerHeight - 13,
        child: pw.Text(
          text,
          style: pw.TextStyle(font: medium, fontSize: 8.5, color: _ink),
          maxLines: 4,
          overflow: pw.TextOverflow.clip,
        ),
      ),
    ),
  );
}

pw.Widget _dataCell(
  String text, {
  pw.Alignment align = pw.Alignment.center,
  PdfColor color = _ink,
  double size = 10,
}) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
    alignment: align,
    child: pw.Text(
      text,
      style: pw.TextStyle(fontSize: size, color: color),
      maxLines: 2,
      overflow: pw.TextOverflow.clip,
    ),
  );
}
