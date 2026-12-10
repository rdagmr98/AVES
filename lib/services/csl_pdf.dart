import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/reference_models.dart';
import '../models/user_models.dart';
import 'currency_rules.dart';
import 'timbro.dart';

/// Riga della Certifying Staff List: una persona su un elicottero in una
/// categoria, con i privilegi in corso di validità (GO).
class CslRow {
  const CslRow({
    required this.number,
    required this.name,
    required this.category,
    required this.licenseNumber,
    required this.helicopter,
    required this.goPrivilegeIds,
    required this.expiry,
    this.stamps = const [],
  });

  /// Numero progressivo della persona nella sezione (ripetuto sulle sue righe).
  final int number;
  final String name;
  final String category;
  final String licenseNumber;
  final String helicopter;
  final Set<int> goPrivilegeIds;

  /// Prima scadenza della currency manutentiva fra i privilegi GO della riga.
  final DateTime expiry;

  /// Timbro personale (uno per persona, `timbro.dart`), uguale su ogni riga.
  final List<int> stamps;
}

typedef CslSection = (String title, List<CslRow> rows);

/// Sezioni della CSL dai dati grezzi del DB (`users` già decifrati), come
/// l'Annesso 1 del MdQ: Ufficiali Tecnici (licenza C), poi le U.O. in ordine,
/// in fondo chi non ha U.O. Righe = persona × elicottero × categoria con
/// almeno un privilegio GO (currency come `CurrencyService.getPerPrivilegeCurrency`).
/// Con [p66] il GO è quello della AER(EP).P-66 66.A.20(b)2 (`p66Days`): la
/// persona ha i 6 mesi in 2 anni e NAM e MHF, il privilegio ha esperienza sul
/// tipo e la categoria nella finestra; scadenza = quella della persona.
/// Pura: la usano `ReportService` e `tool/csl.dart`, così i PDF coincidono.
List<CslSection> buildCslSections({
  required Map<String, dynamic> reference,
  required List<Map<String, dynamic>> users,
  required List<Map<String, dynamic>> licenses,
  required List<Map<String, dynamic>> privileges,
  required List<Map<String, dynamic>> maintenanceActs,
  required int periodDays,
  required DateTime now,
  int? orgUnitId,
  List<int>? helicopterTypeIds,
  int? licenseTypeId,
  bool p66 = false,
  List<Map<String, dynamic>> usefulActs = const [],
  List<Map<String, dynamic>> seminars = const [],
}) {
  final semExpiry = p66
      ? seminarExpiries(seminars)
      : const <String, DateTime>{};
  Map<int, Map<String, dynamic>> byId(String key) => {
    for (final r in reference[key] as List? ?? const [])
      (r as Map<String, dynamic>)['id'] as int: r,
  };
  final helis = byId('helicopterTypes');
  final licenseTypes = byId('licenseTypes');
  final units = byId('orgUnits');
  String code(int? cat) => licenseTypes[cat]?['code'] as String? ?? '';
  String catLabel(int? cat) =>
      code(cat) == 'C' ? 'Ufficiale Tecnico' : code(cat);
  bool heliOk(Object? h) =>
      helicopterTypeIds == null ||
      helicopterTypeIds.isEmpty ||
      helicopterTypeIds.contains(h);

  final people =
      [
            for (final u in users)
              if (u['role'] == 'user' && u['is_active'] != false)
                UserProfile.fromJson(u),
          ]
          .where(
            (u) =>
                u.isApprovedMaint &&
                (orgUnitId == null || u.orgUnitId == orgUnitId),
          )
          .toList()
        ..sort(
          (a, b) =>
              '${a.cognome}|${a.nome}'.compareTo('${b.cognome}|${b.nome}'),
        );

  // Chiave di sezione: -1 = Ufficiali Tecnici, id U.O., 1 << 30 = senza U.O.
  const noUnit = 1 << 30;
  final grouped = <int, List<(UserProfile, List<CslRow>)>>{};
  for (final user in people) {
    final lics = licenses
        .where((l) => l['user_id'] == user.id && l['active'] != false)
        .toList();
    if (licenseTypeId != null &&
        !lics.any((l) => l['license_type_id'] == licenseTypeId)) {
      continue;
    }
    final privs = privileges
        .where(
          (p) =>
              p['user_id'] == user.id &&
              p['active'] != false &&
              p['privilege_type_id'] != null &&
              heliOk(p['helicopter_type_id']),
        )
        .toList();
    // Scadenza dei privilegi GO (assenti = NO GO), come _computeStatus.
    final goExpiry = <Map<String, dynamic>, DateTime>{};
    final p66Until = p66
        ? p66Expiry(
            p66Days(
              user.id,
              maintenanceActs,
              usefulActs,
              now,
              seminars: seminars,
            ),
            semExpiry[user.id],
            now,
          )
        : null;
    for (final p in privs) {
      if (p66) {
        if (p66Until != null &&
            p66TypeExperience(
              maintenanceActs,
              user.id,
              p['helicopter_type_id'],
              p['license_type_id'],
              now,
            )) {
          goExpiry[p] = p66Until;
        }
        continue;
      }
      final last = lastValidatedMaintenance(
        maintenanceActs,
        user.id,
        p['helicopter_type_id'] as int,
        p['privilege_type_id'] as int,
        licenseTypeId: p['license_type_id'] as int?,
      );
      if (last == null) continue;
      final expiry = maintenanceExpiry(last, periodDays);
      if (expiry.difference(now).inDays >= 0) goExpiry[p] = expiry;
    }
    final heliIds = {
      for (final p in privs) p['helicopter_type_id'] as int,
    }.toList()..sort();
    final rows = <CslRow>[];
    for (final heli in heliIds) {
      final ps = privs.where((p) => p['helicopter_type_id'] == heli);
      final heliLicCats = [
        for (final l in lics)
          if (l['helicopter_type_id'] == heli) l['license_type_id'] as int?,
      ]..sort((a, b) => compareLicenseCode(code(a), code(b)));
      // Privilegi per categoria (B1.3, B2): una riga per categoria, come
      // nell'Annesso; altrimenti una riga sola con le licenze unite.
      final cats = ps.any((p) => p['license_type_id'] != null)
          ? (({
                ...heliLicCats,
                for (final p in ps) p['license_type_id'] as int?,
              }..remove(null)).toList()
              ..sort((a, b) => compareLicenseCode(code(a), code(b))))
          : <int?>[null];
      for (final cat in cats) {
        final go = [
          for (final p in ps)
            if (goExpiry.containsKey(p) && catCovers(p['license_type_id'], cat))
              p,
        ];
        if (go.isEmpty) continue;
        final category = cat != null
            ? catLabel(cat)
            : {for (final c in heliLicCats) catLabel(c)}.join(', ');
        rows.add(
          CslRow(
            number: 0,
            name: user.fullName,
            category: category,
            licenseNumber: user.numeroLicenza ?? '',
            stamps: user.timbri,
            helicopter:
                _mds[helis[heli]?['code']] ??
                helis[heli]?['name'] as String? ??
                '?',
            goPrivilegeIds: {for (final p in go) p['privilege_type_id'] as int},
            expiry: go
                .map((p) => goExpiry[p]!)
                .reduce((a, b) => a.isBefore(b) ? a : b),
          ),
        );
      }
    }
    if (rows.isEmpty) continue;
    final key = lics.any((l) => code(l['license_type_id'] as int?) == 'C')
        ? -1
        : user.orgUnitId ?? noUnit;
    (grouped[key] ??= []).add((user, rows));
  }

  return [
    for (final key in grouped.keys.toList()..sort())
      (
        switch (key) {
          -1 => 'Ufficiali Tecnici',
          noUnit => 'Altro personale tecnico',
          _ => units[key]?['name'] as String? ?? 'U.O. $key',
        },
        [
          for (final (i, (_, rows)) in grouped[key]!.indexed)
            for (final r in rows)
              CslRow(
                number: i + 1,
                name: r.name,
                category: r.category,
                licenseNumber: r.licenseNumber,
                stamps: r.stamps,
                helicopter: r.helicopter,
                goPrivilegeIds: r.goPrivilegeIds,
                expiry: r.expiry,
              ),
        ],
      ),
  ];
}

const _navy = PdfColor.fromInt(0xFF1F3A5F);
const _ink = PdfColor.fromInt(0xFF1F2937);
const _muted = PdfColor.fromInt(0xFF5B6472);
const _headBg = PdfColor.fromInt(0xFFE8EDF4);
const _zebra = PdfColor.fromInt(0xFFF4F6F9);
const _line = PdfColor.fromInt(0xFFCFD6E0);
const _legendBg = PdfColor.fromInt(0xFFF8F9FB);
const _band = PdfColor.fromInt(0xFFDCE4EF);

/// Designazione MDS dell'Annesso 1 per codice tipo (`helicopterTypes.code`);
/// i tipi assenti usano il nome dell'app.
// ponytail: mappa fissa, campo `mds` in reference.json se i tipi cambiano.
const _mds = {'AB206': 'RH-206C', 'UH205': 'UH-205A'};

const _months = [
  'gen',
  'feb',
  'mar',
  'apr',
  'mag',
  'giu',
  'lug',
  'ago',
  'set',
  'ott',
  'nov',
  'dic',
];

/// Data come nell'Annesso 1: 3-feb-2027.
String _expiryText(DateTime d) => '${d.day}-${_months[d.month - 1]}-${d.year}';

String _two(int n) => n.toString().padLeft(2, '0');

/// Certifying Staff List = Annesso 1 al MdQ, in A4 orizzontale: un solo
/// documento con intestazione (stemma, titolo, data, «Pag. x di y» sul
/// totale), intestazione delle colonne e legenda ripetute su ogni foglio,
/// sezioni come fasce nella tabella, firma del Responsabile unico in fondo.
/// GO = quadratino blu pieno. Le righe di una persona sono un blocco unico
/// (la fascia di sezione sta con la prima persona, la firma con l'ultima):
/// niente titoli orfani in fondo al foglio.
/// Font TTF incorporato: l'Helvetica standard non ha l'apostrofo tipografico
/// (DELL’AVERSANA) né il trattino lungo.
/// Pura (niente dart:html): `ReportService` carica font e stemma e salva.
pw.Document buildCslPdf({
  required List<PrivilegeType> privilegeTypes,
  required List<CslSection> sections,
  required DateTime updatedAt,
  required pw.Font regular,
  required pw.Font medium,
  required pw.Font bold,
  pw.ImageProvider? logo,
  String filterInfo = '',
  // ponytail: solo per la versione timbri del MdQ (tool/csl.dart --timbri);
  // diventa fisso quando la modifica dei timbri entra in vigore.
  bool timbri = false,
  bool p66 = false,
}) {
  final theme = pw.ThemeData.withFont(base: regular, bold: bold);
  final pdf = pw.Document(title: 'Certifying Staff List', theme: theme);
  final date =
      '${_two(updatedAt.day)}/${_two(updatedAt.month)}/${updatedAt.year}';
  final blocks = <pw.Widget>[
    for (final (title, rows) in sections)
      for (final (i, person) in _byPerson(rows).indexed)
        _keep([
          if (i == 0) _sectionBand(title),
          _table(privilegeTypes, person, medium, timbri: timbri),
        ]),
  ];
  pdf.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 18),
        theme: theme,
      ),
      header: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _pageHeader(context, logo, date, medium),
          if (context.pageNumber == 1)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Text(
                'Personale autorizzato a certificare, per tipo di aeromobile '
                'e privilegio (procedura P4-04). Aggiornata al $date: ogni '
                'variazione passa da un modulo C-P4-01. Le categorie sono '
                'quelle della Licenza di Manutentore Aeronautico Militare '
                '(AER(EP).P-66). '
                '${p66 ? 'Currency secondo AER(EP).P-66 66.A.20(b)2: 6 mesi di esperienza ($p66RequiredDays giornate utili, AER(EP).DT-2019-024) negli ultimi 2 anni, sul tipo e nella categoria, con seminari NAM e MHF validi; la scadenza è quella del requisito.' : 'La scadenza è la prima scadenza della currency manutentiva.'}'
                '${timbri ? ' Timbro: numero di autorizzazione e forma della categoria (procedura P4-04).' : ''}',
                style: const pw.TextStyle(fontSize: 10, color: _ink),
              ),
            ),
          _table(privilegeTypes, const [], medium, head: true, timbri: timbri),
        ],
      ),
      footer: (_) => _pageFooter(filterInfo, privilegeTypes),
      build: (_) => [
        if (blocks.isEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 30),
            child: pw.Center(
              child: pw.Text(
                'Nessun dato disponibile per i filtri selezionati.',
              ),
            ),
          )
        else
          ...blocks.take(blocks.length - 1),
        _keep([?blocks.lastOrNull, _signature()]),
      ],
    ),
  );
  return pdf;
}

/// Blocco che non si spezza fra due fogli (Column da sola invece si spezza).
pw.Widget _keep(List<pw.Widget> children) => pw.Inseparable(
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: children,
  ),
);

/// Righe consecutive della stessa persona (stesso numero).
List<List<CslRow>> _byPerson(List<CslRow> rows) {
  final groups = <List<CslRow>>[];
  for (final r in rows) {
    if (groups.isEmpty || groups.last.first.number != r.number) {
      groups.add([r]);
    } else {
      groups.last.add(r);
    }
  }
  return groups;
}

/// Fascia di sezione a tutta larghezza (Ufficiali Tecnici, U.O.).
pw.Widget _sectionBand(String title) => pw.Container(
  padding: const pw.EdgeInsets.fromLTRB(7, 5, 7, 4),
  decoration: const pw.BoxDecoration(
    color: _band,
    border: pw.Border(
      left: pw.BorderSide(color: _line, width: 0.5),
      right: pw.BorderSide(color: _line, width: 0.5),
      bottom: pw.BorderSide(color: _navy, width: 0.8),
    ),
  ),
  child: pw.Text(
    title.toUpperCase(),
    style: pw.TextStyle(
      fontSize: 10.5,
      fontWeight: pw.FontWeight.bold,
      color: _navy,
      letterSpacing: 0.8,
    ),
  ),
);

/// Intestazione a riquadri come quella del MdQ: stemma, ente e titolo,
/// data di aggiornamento e pagina sul totale del documento.
pw.Widget _pageHeader(
  pw.Context context,
  pw.ImageProvider? logo,
  String date,
  pw.Font medium, {
  String title = 'Certifying Staff List',
  String annex = 'Annesso 1',
}) {
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 8),
    child: pw.Table(
      border: pw.TableBorder.all(color: _navy, width: 1),
      columnWidths: const {
        0: pw.FixedColumnWidth(58),
        1: pw.FlexColumnWidth(),
        2: pw.FixedColumnWidth(118),
      },
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: [
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.all(5),
              child: logo == null
                  ? pw.SizedBox(height: 40)
                  : pw.Image(logo, height: 40),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(10, 5, 8, 6),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'CENTRO ADDESTRATIVO AVIAZIONE DELL’ESERCITO',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: _ink,
                      letterSpacing: 0.4,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.RichText(
                    text: pw.TextSpan(
                      children: [
                        pw.TextSpan(
                          text: title,
                          style: pw.TextStyle(
                            fontSize: 14,
                            fontWeight: pw.FontWeight.bold,
                            color: _navy,
                          ),
                        ),
                        pw.TextSpan(
                          text:
                              '  —  $annex al Manuale della Qualità per il '
                              'mantenimento dell’aeronavigabilità',
                          style: pw.TextStyle(
                            font: medium,
                            fontSize: 10,
                            color: _muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 5),
              child: pw.Column(
                children: [
                  pw.Text(
                    'Aggiornata al',
                    style: const pw.TextStyle(fontSize: 8, color: _muted),
                  ),
                  pw.Text(
                    date,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: _ink,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Pag. ${context.pageNumber} di ${context.pagesCount}',
                    style: pw.TextStyle(
                      font: medium,
                      fontSize: 10,
                      color: _navy,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Legenda dei codici su ogni foglio (in 3 colonne) e chiave del GO.
pw.Widget _pageFooter(String filterInfo, List<PrivilegeType> privilegeTypes) {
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
                    for (final pt
                        in privilegeTypes.skip(c * perColumn).take(perColumn))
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
      pw.SizedBox(height: 4),
      pw.Row(
        children: [
          _goMark(size: 8),
          pw.Text('  privilegio in corso di validità (GO)', style: small),
          if (filterInfo.isNotEmpty)
            pw.Text('     Filtri: $filterInfo', style: small),
        ],
      ),
    ],
  );
}

/// Riquadro di firma in fondo al documento.
pw.Widget _signature() {
  return pw.Container(
    margin: const pw.EdgeInsets.only(top: 14),
    child: pw.Table(
      border: pw.TableBorder.all(color: _navy, width: 0.8),
      columnWidths: const {
        0: pw.FixedColumnWidth(240),
        1: pw.FlexColumnWidth(),
      },
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: [
        pw.TableRow(
          children: [
            pw.Container(
              height: 60, // la firma digitale col timestamp intero è alta 53 pt
              color: _headBg,
              alignment: pw.Alignment.center,
              child: pw.Text(
                'Il Responsabile unico',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                ),
              ),
            ),
            pw.SizedBox(height: 60),
          ],
        ),
      ],
    ),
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

/// Una persona per tabella (blocco non spezzabile), stesse colonne per
/// tutte: allineate fra loro e con l'intestazione colonne ([head]) che sta
/// nell'header di pagina. La linea sopra è quella del blocco precedente.
pw.Widget _table(
  List<PrivilegeType> privilegeTypes,
  List<CslRow> rows,
  pw.Font medium, {
  bool head = false,
  bool timbri = false,
}) {
  const side = pw.BorderSide(color: _line, width: 0.5);
  final n = privilegeTypes.length;
  final t = timbri ? 1 : 0;
  return pw.Table(
    border: pw.TableBorder(
      left: side,
      right: side,
      top: head ? const pw.BorderSide(color: _navy) : pw.BorderSide.none,
      bottom: side,
      horizontalInside: side,
      verticalInside: side,
    ),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    columnWidths: {
      0: const pw.FixedColumnWidth(24),
      1: pw.FixedColumnWidth(timbri ? 160 : 202),
      2: const pw.FixedColumnWidth(88),
      3: const pw.FixedColumnWidth(56),
      if (timbri) 4: const pw.FixedColumnWidth(52),
      t + 4: const pw.FixedColumnWidth(50),
      for (var i = 0; i < n; i++) i + t + 5: const pw.FlexColumnWidth(),
      n + t + 5: const pw.FixedColumnWidth(68),
    },
    children: [
      if (head)
        pw.TableRow(
          decoration: const pw.BoxDecoration(
            color: _headBg,
            border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 1.5)),
          ),
          children: [
            _headerCell('N.'),
            _headerCell('Nominativo', align: pw.Alignment.centerLeft),
            _headerCell('Categoria'),
            _headerCell('Licenza'),
            if (timbri) _headerCell('Timbro'),
            _headerCell('Tipo'),
            for (final pt in privilegeTypes) _headerCell(pt.code),
            _headerCell('Scadenza'),
          ],
        ),
      for (var r = 0; r < rows.length; r++)
        pw.TableRow(
          decoration: rows[r].number.isEven
              ? const pw.BoxDecoration(color: _zebra)
              : null,
          children: [
            _dataCell('${rows[r].number}', color: _muted),
            _nameCell(rows[r].name),
            _dataCell(rows[r].category, font: medium),
            _dataCell(rows[r].licenseNumber, color: _muted),
            if (timbri) _stampCell(rows[r].stamps, medium),
            _dataCell(rows[r].helicopter, font: medium),
            for (final pt in privilegeTypes)
              rows[r].goPrivilegeIds.contains(pt.id)
                  ? pw.Center(child: _goMark())
                  : pw.SizedBox(),
            _dataCell(_expiryText(rows[r].expiry), font: medium),
          ],
        ),
    ],
  );
}

/// Contorno del timbro (forma della categoria) in un quadrato 10 x 10.
String _stampSvg(StampShape s, {double w = 0.9, String color = '#1F2937'}) {
  final r = 5 - w / 2;
  String poly(int n, double start) {
    final q = s == StampShape.square ? r * math.sqrt2 : r;
    return [
      for (var i = 0; i < n; i++)
        '${5 + q * math.cos(start + i * 2 * math.pi / n)},'
            '${5 - q * math.sin(start + i * 2 * math.pi / n)}',
    ].join(' ');
  }

  final shape = switch (s) {
    StampShape.circle => '<circle cx="5" cy="5" r="$r"',
    StampShape.hexagon => '<polygon points="${poly(6, 0)}"',
    StampShape.square => '<polygon points="${poly(4, math.pi / 4)}"',
  };
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
      '$shape fill="none" stroke="$color" stroke-width="$w"/></svg>';
}

/// Timbro disegnato come l'impronta vera (`StampMark` nell'app): forma,
/// «CAAE» e numero, inchiostro blu del MdQ.
pw.Widget _stampMark(int n, pw.Font bold, {double size = 40}) {
  const ink = PdfColor.fromInt(0xFF1A3A8F);
  final k = size / 10;
  final shape = stampKind(n).$2;
  final hex = shape == StampShape.hexagon;
  // Roboto: altezza delle maiuscole circa 0,71 del corpo.
  pw.Widget line(String s, double cap, double width, double spacing) =>
      pw.SizedBox(
        width: width * k,
        child: pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          child: pw.Text(
            s,
            style: pw.TextStyle(
              font: bold,
              fontSize: cap * k / 0.71,
              letterSpacing: spacing * k,
              color: ink,
            ),
          ),
        ),
      );
  return pw.SizedBox(
    width: size,
    height: size,
    child: pw.Stack(
      alignment: pw.Alignment.center,
      children: [
        pw.SvgImage(
          svg: _stampSvg(shape, w: 0.45, color: '#1A3A8F'),
          width: size,
          height: size,
        ),
        pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            line('CAAE', hex ? 1.25 : 1.35, hex ? 4.6 : 5.6, 0.22),
            line(stampLabel(n), hex ? 2.9 : 3.4, hex ? 5.6 : 7.2, 0.10),
          ],
        ),
      ],
    ),
  );
}

/// Forma (contorno, come il timbro vero) e numero di ogni timbro della riga.
pw.Widget _stampCell(List<int> stamps, pw.Font medium) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
    child: pw.Column(
      children: [
        for (final n in stamps)
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.SvgImage(svg: _stampSvg(stampKind(n).$2), width: 9, height: 9),
              pw.SizedBox(width: 3),
              pw.Text(
                stampLabel(n),
                style: pw.TextStyle(font: medium, fontSize: 9, color: _ink),
              ),
            ],
          ),
      ],
    ),
  );
}

pw.Widget _headerCell(String text, {pw.Alignment align = pw.Alignment.center}) {
  return pw.Container(
    alignment: align,
    // Colonne dei codici strette (~25 pt): «MTM» a 9 pt ci sta con 1 pt.
    padding: pw.EdgeInsets.fromLTRB(
      align == pw.Alignment.centerLeft ? 6 : 1,
      6,
      1,
      6,
    ),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: _navy,
      ),
    ),
  );
}

/// «Nome COGNOME»: il nome in tondo, le parole tutte maiuscole finali (il
/// cognome) in grassetto.
pw.Widget _nameCell(String name) {
  final words = name.split(' ');
  final n =
      words.length -
      words.reversed.takeWhile((w) => w == w.toUpperCase()).length;
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
    child: pw.RichText(
      maxLines: 2,
      overflow: pw.TextOverflow.clip,
      text: pw.TextSpan(
        style: const pw.TextStyle(fontSize: 10.5, color: _ink),
        children: [
          if (n > 0) pw.TextSpan(text: '${words.take(n).join(' ')} '),
          pw.TextSpan(
            text: words.skip(n).join(' '),
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    ),
  );
}

pw.Widget _dataCell(String text, {PdfColor color = _ink, pw.Font? font}) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4.5),
    alignment: pw.Alignment.center,
    child: pw.Text(
      text,
      style: pw.TextStyle(font: font, fontSize: 10, color: color),
      textAlign: pw.TextAlign.center,
      maxLines: 2,
      overflow: pw.TextOverflow.clip,
    ),
  );
}

/// Registro dei timbri personali (Annesso 5, P4-04) dal registro dell'app
/// (`stamp_register.dart`): una riga per consegna, titolari passati compresi.
/// Impronta e firma restano da apporre a mano alla consegna.
pw.Document buildStampRegisterPdf({
  required List<Map<String, dynamic>> entries,
  required String Function(String userId) nameOf,
  required DateTime updatedAt,
  required pw.Font regular,
  required pw.Font medium,
  required pw.Font bold,
  pw.ImageProvider? logo,
}) {
  final theme = pw.ThemeData.withFont(base: regular, bold: bold);
  final pdf = pw.Document(title: 'Registro dei timbri personali', theme: theme);
  String d(Object? iso) {
    if (iso == null) return '';
    final t = DateTime.parse(iso as String);
    return '${_two(t.day)}/${_two(t.month)}/${t.year}';
  }

  final rows = [...entries]
    ..sort((a, b) {
      final c = (a['numero'] as int).compareTo(b['numero'] as int);
      return c != 0 ? c : '${a['dal']}'.compareTo('${b['dal']}');
    });
  const head = [
    'Timbro',
    'Nominativo',
    'Consegnato il',
    'Impronta e firma per ricevuta',
    'Restituito il',
    'Note',
  ];
  pw.Widget cell(String t) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    child: pw.Text(t, style: const pw.TextStyle(fontSize: 9, color: _ink)),
  );
  final date =
      '${_two(updatedAt.day)}/${_two(updatedAt.month)}/${updatedAt.year}';
  pdf.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 18),
        theme: theme,
      ),
      header: (context) => _pageHeader(
        context,
        logo,
        date,
        medium,
        title: 'Registro dei timbri personali',
        annex: 'Annesso 5',
      ),
      build: (_) => [
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Text(
            'Procedura P4-04. Alla consegna il titolare appone impronta e '
            'firma. Il timbro restituito torna in scorta e si riassegna: il '
            'nuovo titolare è una riga nuova. Un numero annullato per '
            'smarrimento o furto non si riassegna.',
            style: const pw.TextStyle(fontSize: 10, color: _ink),
          ),
        ),
        pw.Table(
          border: pw.TableBorder.all(color: _line, width: 0.6),
          columnWidths: const {
            0: pw.FixedColumnWidth(70),
            1: pw.FlexColumnWidth(3),
            2: pw.FixedColumnWidth(70),
            3: pw.FlexColumnWidth(3),
            4: pw.FixedColumnWidth(70),
            5: pw.FlexColumnWidth(2),
          },
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(color: _headBg),
              children: [for (final h in head) _headerCell(h)],
            ),
            for (final e in rows)
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: pw.Center(
                      child: _stampMark(e['numero'] as int, bold),
                    ),
                  ),
                  cell(nameOf(e['user_id'] as String)),
                  cell(e['dal'] == null ? 'da consegnare' : d(e['dal'])),
                  pw.SizedBox(height: 34),
                  cell(d(e['al'])),
                  cell(
                    e['annullato'] == true
                        ? 'Annullato: smarrito o rubato'
                        : '',
                  ),
                ],
              ),
          ],
        ),
      ],
    ),
  );
  return pdf;
}
