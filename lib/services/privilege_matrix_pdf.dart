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
const _muted = PdfColor.fromInt(0xFF5B6472);
const _headBg = PdfColor.fromInt(0xFFE8EDF4);
const _zebra = PdfColor.fromInt(0xFFF4F6F9);
const _line = PdfColor.fromInt(0xFFCFD6E0);
const _legendBg = PdfColor.fromInt(0xFFF8F9FB);

/// Certifying Staff List (matrice privilegi) in A4 orizzontale: una sezione (MultiPage) per
/// elicottero, così intestazione, legenda e piè di pagina si ripetono con
/// l'elicottero anche nelle pagine di continuazione. Colonne = codici
/// privilegio orizzontali, spiegati nella legenda di ogni foglio.
/// Font TTF incorporato: l'Helvetica standard non ha l'apostrofo tipografico
/// (DELL’AVERSANA) né il trattino lungo.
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
  final pdf = pw.Document(title: 'Certifying Staff List', theme: theme);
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
        footer: (context) =>
            _pageFooter(heliCode, filterInfo, privilegeTypes, medium, context),
        build: (_) => [_table(privilegeTypes, rows, medium)],
      ),
    );
  }
  return pdf;
}

pw.Widget _pageHeader(String heliCode, pw.ImageProvider? logo, pw.Font medium) {
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 10),
    padding: const pw.EdgeInsets.only(bottom: 7),
    decoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 1.5)),
    ),
    child: pw.Row(
      children: [
        if (logo != null) ...[
          pw.Image(logo, height: 38),
          pw.SizedBox(width: 10),
        ],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'AVIAZIONE DELL’ESERCITO',
                style: pw.TextStyle(
                  font: medium,
                  fontSize: 7.5,
                  color: _muted,
                  letterSpacing: 1,
                ),
              ),
              pw.SizedBox(height: 1),
              pw.Text(
                'CERTIFYING STAFF LIST',
                style: pw.TextStyle(
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(14, 4, 14, 5),
          decoration: pw.BoxDecoration(
            color: _headBg,
            border: pw.Border.all(color: _navy, width: 1.2),
            borderRadius: pw.BorderRadius.circular(3),
          ),
          child: pw.Column(
            children: [
              pw.Text(
                'AEROMOBILE',
                style: pw.TextStyle(
                  font: medium,
                  fontSize: 6.5,
                  color: _muted,
                  letterSpacing: 0.8,
                ),
              ),
              pw.Text(
                heliCode,
                style: pw.TextStyle(
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Legenda dei codici su ogni foglio (in 3 colonne) e riga di piè di pagina.
pw.Widget _pageFooter(
  String heliCode,
  String filterInfo,
  List<PrivilegeType> privilegeTypes,
  pw.Font medium,
  pw.Context context,
) {
  const small = pw.TextStyle(fontSize: 8, color: _muted);
  final perColumn = (privilegeTypes.length / 3).ceil();
  return pw.Column(
    children: [
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 8),
        padding: const pw.EdgeInsets.fromLTRB(8, 5, 8, 5),
        decoration: const pw.BoxDecoration(
          color: _legendBg,
          border: pw.Border(
            top: pw.BorderSide(color: _line, width: 0.7),
            bottom: pw.BorderSide(color: _line, width: 0.5),
          ),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < 3; c++) ...[
              if (c > 0) pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    for (final pt in privilegeTypes
                        .skip(c * perColumn)
                        .take(perColumn))
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(vertical: 1),
                        child: pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.SizedBox(
                              width: 26,
                              child: pw.Text(
                                pt.code,
                                style: pw.TextStyle(
                                  fontSize: 8,
                                  fontWeight: pw.FontWeight.bold,
                                  color: _navy,
                                ),
                              ),
                            ),
                            pw.Expanded(
                              child: pw.Text(
                                pt.name,
                                style: const pw.TextStyle(
                                  fontSize: 7.5,
                                  color: _ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      pw.SizedBox(height: 5),
      pw.Row(
        children: [
          _goMark(size: 8),
          pw.Text('  privilegio in corso di validità (GO)', style: small),
          if (filterInfo.isNotEmpty)
            pw.Text('     Filtri: $filterInfo', style: small),
          pw.Spacer(),
          pw.Text(
            '$heliCode  ·  Pagina ${context.pageNumber} di ${context.pagesCount}',
            style: pw.TextStyle(font: medium, fontSize: 8, color: _navy),
          ),
        ],
      ),
    ],
  );
}

/// Quadratino pieno (scelta dell'utente, bocciati spunta verde e pallino):
/// segno sobrio da lista di abilitazione, nero pieno anche in B/N.
pw.Widget _goMark({double size = 10}) => pw.Container(
      width: size,
      height: size,
      decoration: pw.BoxDecoration(
        color: _navy,
        borderRadius: pw.BorderRadius.circular(size / 10),
      ),
    );

pw.Widget _table(
  List<PrivilegeType> privilegeTypes,
  List<MatrixRow> rows,
  pw.Font medium,
) {
  const side = pw.BorderSide(color: _line, width: 0.5);
  const strong = pw.BorderSide(color: _navy, width: 1);
  return pw.Table(
    border: const pw.TableBorder(
      left: side,
      right: side,
      top: strong,
      bottom: strong,
      horizontalInside: side,
      verticalInside: side,
    ),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    columnWidths: {
      0: const pw.FixedColumnWidth(200),
      1: const pw.FixedColumnWidth(58),
      2: const pw.FixedColumnWidth(72),
      for (var i = 0; i < privilegeTypes.length; i++)
        i + 3: const pw.FlexColumnWidth(),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(
          color: _headBg,
          border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 1.5)),
        ),
        children: [
          _headerCell('Nome', align: pw.Alignment.centerLeft),
          _headerCell('Cat.'),
          _headerCell('N° Lic.'),
          for (final pt in privilegeTypes) _headerCell(pt.code),
        ],
      ),
      for (var r = 0; r < rows.length; r++)
        pw.TableRow(
          decoration: r.isOdd ? const pw.BoxDecoration(color: _zebra) : null,
          children: [
            _nameCell(rows[r].name),
            _dataCell(rows[r].license, font: medium),
            _dataCell(rows[r].licenseNumber, color: _muted),
            for (final pt in privilegeTypes)
              rows[r].goPrivilegeIds.contains(pt.id)
                  ? pw.Center(child: _goMark())
                  : pw.SizedBox(),
          ],
        ),
    ],
  );
}

pw.Widget _headerCell(
  String text, {
  pw.Alignment align = pw.Alignment.center,
}) {
  return pw.Container(
    alignment: align,
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 10,
        fontWeight: pw.FontWeight.bold,
        color: _navy,
      ),
    ),
  );
}

/// «COGNOME Nome»: le parole tutte maiuscole iniziali (il cognome) in
/// grassetto, il nome in tondo.
pw.Widget _nameCell(String name) {
  final words = name.split(' ');
  final n = words.takeWhile((w) => w == w.toUpperCase()).length;
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
    child: pw.RichText(
      maxLines: 2,
      overflow: pw.TextOverflow.clip,
      text: pw.TextSpan(
        style: const pw.TextStyle(fontSize: 10.5, color: _ink),
        children: [
          pw.TextSpan(
            text: words.take(n).join(' '),
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          if (n < words.length)
            pw.TextSpan(text: ' ${words.skip(n).join(' ')}'),
        ],
      ),
    ),
  );
}

pw.Widget _dataCell(String text, {PdfColor color = _ink, pw.Font? font}) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
    alignment: pw.Alignment.center,
    child: pw.Text(
      text,
      style: pw.TextStyle(font: font, fontSize: 10, color: color),
      maxLines: 2,
      overflow: pw.TextOverflow.clip,
    ),
  );
}
