// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter

import 'dart:html' as html;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/activity_models.dart';
import '../models/reference_models.dart';
import '../models/user_models.dart';
import 'activity_service.dart';
import 'csl_pdf.dart';
import 'currency_service.dart';
import 'gh_db_service.dart';
import 'p66_service.dart';
import 'useful_days.dart';
import 'user_service.dart';

class ReportService {
  final _currencyService = CurrencyService();
  final _p66Service = P66Service();
  final _userService = UserService();
  final _activityService = ActivityService();

  String _qualificationLabel(UserProfile user) {
    final quals = <String>[];
    if (user.isTi == true) quals.add('TI');
    if (user.isEtp == true) quals.add('ETP');
    return quals.isEmpty ? '-' : quals.join(', ');
  }

  Future<void> downloadCrewReport() async {
    final users = await _userService.getAllUsers();
    final rows = <List<String>>[];

    for (final user in users.where((item) => item.isApprovedCrew)) {
      final assignments = await _userService.getUserCrewAssignments(user.id);
      if (assignments.isEmpty) {
        continue;
      }
      final tobCapabilities = await _userService.getUserTobCapabilities(
        user.id,
      );
      final qualifications = _qualificationLabel(user);
      // 3 h a semestre per T, TOB e MTB, come la dashboard.
      final flightStatus = await _currencyService.getFlightCurrency(user.id);
      final mtbStatus = assignments.any((item) => item.crewType == 'MTB')
          ? await _currencyService.getMtbCurrency(
              user.id,
              assignments,
              user.isTi,
            )
          : null;

      for (final assignment in assignments) {
        List<String> row(String requisito, CurrencyStatus? status) => [
          user.nome,
          user.cognome,
          user.numeroLicenza ?? '-',
          user.orgUnitName,
          qualifications,
          assignment.crewType,
          assignment.helicopterCode,
          assignment.fascia ?? '-',
          requisito,
          _formatDate(status?.lastActivityDate),
          status?.statusText ?? 'NESSUN DATO',
        ];
        rows.add(row('3 h a semestre', flightStatus));
        if (assignment.crewType == 'T') continue;
        if (assignment.crewType == 'MTB') {
          rows.add(row('Poligono', mtbStatus));
          continue;
        }

        // TOB: base (fascia) e capacità sull'elicottero, come la dashboard.
        rows.add(
          row(
            'Base TOB',
            await _currencyService.getTobBaseCurrency(
              user.id,
              assignment.fascia,
            ),
          ),
        );
        for (final capability in tobCapabilities.where(
          (c) => c.helicopterTypeId == assignment.helicopterTypeId,
        )) {
          rows.add(
            row(
              capability.capabilityName,
              await _currencyService.getTobCapabilityCurrencyStatus(
                user.id,
                capability.helicopterTypeId,
                capability.tobCapabilityId,
                capability.capabilityName,
                fascia: assignment.fascia,
              ),
            ),
          );
        }
      }
    }

    await _downloadPdf(
      title: 'Report equipaggi AVES',
      headers: const [
        'Nome',
        'Cognome',
        'N. Licenza',
        'U.O.',
        'Qualifiche',
        'Tipo Eq.',
        'Elicottero',
        'Fascia',
        'Requisito',
        'Ultima Att.',
        'Stato',
      ],
      rows: rows,
      fileName:
          'report_volo_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
    );
  }

  Future<void> downloadP66Report() async {
    final rows = await _p66Service.getAllP66Data();
    await _downloadPdf(
      title: 'Report P-66 AVES',
      headers: const [
        'Nome',
        'Cognome',
        'Tipo Licenza',
        'N. Licenza',
        'Mesi su 24 (min. 6)',
        'Seminari',
        'Stato P-66',
        'Dettaglio',
        'Mesi coperti',
      ],
      rows: rows
          .map(
            (row) => [
              row.user.nome,
              row.user.cognome,
              row.licenseTypes,
              row.licenseNumber,
              '${row.monthCount}',
              row.seminarStatusText,
              row.statusText,
              row.statusReason,
              row.coveredMonths.join(', '),
            ],
          )
          .toList(growable: false),
      fileName:
          'report_p66_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
    );
  }

  /// Certifying Staff List (Annesso 1 al MdQ): sezioni e layout puri in
  /// `csl_pdf.dart`, gli stessi di `tool/csl.dart`.
  Future<void> downloadPrivilegeMatrix({
    int? orgUnitId,
    List<int>? helicopterTypeIds,
    int? licenseTypeId,
  }) async {
    final db = GhDbService();
    final privilegeTypes = await _userService.getPrivilegeTypes()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final now = DateTime.now();
    Future<pw.Font> font(String name) async =>
        pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-$name.ttf'));
    final pdf = buildCslPdf(
      privilegeTypes: privilegeTypes,
      sections: buildCslSections(
        reference: db.referenceData,
        users: db.users,
        licenses: db.licenses,
        privileges: db.privileges,
        maintenanceActs: db.maintenanceActs,
        periodDays:
            (await _currencyService.getMaintenanceCriteria())?.periodDays ??
            180,
        now: now,
        orgUnitId: orgUnitId,
        helicopterTypeIds: helicopterTypeIds,
        licenseTypeId: licenseTypeId,
      ),
      updatedAt: now,
      regular: await font('Regular'),
      medium: await font('Medium'),
      bold: await font('Bold'),
      logo: pw.MemoryImage(
        (await rootBundle.load(
          'assets/images/aves_logo_pdf.png',
        )).buffer.asUint8List(),
      ),
      filterInfo: [
        if (orgUnitId != null) 'U.O. filtrato',
        if (licenseTypeId != null) 'Tipo licenza filtrato',
      ].join(', '),
    );
    await _save(
      pdf,
      'certifying_staff_list_${DateFormat('yyyyMMdd').format(now)}.pdf',
    );
  }

  /// Registro dei timbri personali (Annesso 5), compilato dal registro.
  Future<void> downloadStampRegister() async {
    final db = GhDbService();
    final names = {
      for (final u in db.users)
        u['id']:
            '${u['nome'] ?? ''} ${(u['cognome'] as String? ?? '').toUpperCase()}'
                .trim(),
    };
    Future<pw.Font> font(String name) async =>
        pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-$name.ttf'));
    final now = DateTime.now();
    final pdf = buildStampRegisterPdf(
      entries: db.stampRegister,
      nameOf: (id) => names[id] ?? '',
      updatedAt: now,
      regular: await font('Regular'),
      medium: await font('Medium'),
      bold: await font('Bold'),
      logo: pw.MemoryImage(
        (await rootBundle.load(
          'assets/images/aves_logo_pdf.png',
        )).buffer.asUint8List(),
      ),
    );
    await _save(
      pdf,
      'registro_timbri_${DateFormat('yyyyMMdd').format(now)}.pdf',
    );
  }

  /// Modulo D-P3-02 del MdQ: registro delle giornate utili per tecnico,
  /// precompilato con le attività validate, stesse colonne del modulo IETP.
  /// Niente firma per riga: le firme sono in fondo.
  Future<void> downloadUsefulDaysRegister({
    required DateTime from,
    required DateTime to,
    OrgUnit? unit,
  }) async {
    final users = await _userService.getAllUsers();
    final acts = <MaintenanceActivity>[];
    final useful = <UsefulActivity>[];
    for (final u in users.where(
      (u) => unit == null || u.orgUnitId == unit.id,
    )) {
      acts.addAll(await _activityService.getUserMaintenanceActivities(u.id));
      useful.addAll(await _activityService.getUserUsefulActivities(u.id));
    }
    final rows = usefulDayRows(acts, from, to, usefulActivities: useful);
    // Riepilogo: l'ultima riga di ogni tecnico porta il suo totale.
    final totals = [
      for (var i = 0; i < rows.length; i++)
        if (i == rows.length - 1 || rows[i + 1].userId != rows[i].userId)
          rows[i],
    ];
    final df = DateFormat('dd/MM/yyyy');
    pw.Widget sign(String title) => pw.Column(
      children: [
        pw.Text(
          title,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 30),
        pw.Container(width: 200, height: 0.6, color: PdfColors.black),
      ],
    );
    pw.Widget table(
      List<String> headers,
      List<List<String>> data,
      List<double> flex,
      Set<int> centered,
    ) => pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      headerStyle: pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
      cellStyle: const pw.TextStyle(fontSize: 8.5),
      cellHeight: 22,
      cellAlignment: pw.Alignment.centerLeft,
      cellAlignments: {for (final c in centered) c: pw.Alignment.center},
      columnWidths: {
        for (var c = 0; c < flex.length; c++) c: pw.FlexColumnWidth(flex[c]),
      },
    );

    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'D-P3-02 Registro delle giornate utili',
                style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'Registro: ______    '
                'Ambito (squadra o linea di volo): ${unit?.name ?? 'tutte'}    '
                'Periodo: dal ${df.format(from)} al ${df.format(to)}',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ],
          ),
        ),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Pagina ${ctx.pageNumber} di ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ),
        build: (_) => [
          table(
            const [
              'N.',
              'Nome e cognome',
              'Giornata n.',
              'Data',
              'Abilitazione',
              'Attività svolta',
              'C.I.P. / OdL / WO',
            ],
            [
              for (var i = 0; i < rows.length; i++)
                [
                  '${i + 1}',
                  rows[i].name,
                  '${rows[i].dayNumber}',
                  df.format(rows[i].day),
                  rows[i].qualifications.join('\n'),
                  rows[i].tasks.join('; '),
                  rows[i].orders.join(', '),
                ],
              // ponytail: righe vuote per chi non ha registrato nell'app.
              for (var i = 0; i < 6; i++)
                ['${rows.length + i + 1}', '', '', '', '', '', ''],
            ],
            const [0.7, 3.6, 1.2, 1.6, 2.1, 4.8, 3],
            const {0, 2, 3},
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Riepilogo',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          table(
            const ['N.', 'Nome e cognome', 'Licenza', 'Giornate utili'],
            [
              for (var i = 0; i < totals.length; i++)
                [
                  '${i + 1}',
                  totals[i].name,
                  totals[i].licenseNumber,
                  '${totals[i].dayNumber}',
                ],
              for (var i = 0; i < 3; i++)
                ['${totals.length + i + 1}', '', '', ''],
            ],
            const [0.8, 8.2, 4, 4],
            const {0, 3},
          ),
          pw.SizedBox(height: 28),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              sign('Capo Squadra o Capo Tecnico Linea di Volo'),
              sign('Capo Sez. Manutenzione'),
            ],
          ),
        ],
      ),
    );
    final unitCode = unit == null ? '' : '_${unit.code}';
    await _save(
      pdf,
      'registro_D-P3-02$unitCode'
      '_${DateFormat('yyyyMMdd').format(from)}'
      '_${DateFormat('yyyyMMdd').format(to)}.pdf',
    );
  }

  Future<void> _downloadPdf({
    required String title,
    required List<String> headers,
    required List<List<String>> rows,
    required String fileName,
  }) async {
    final pdf = pw.Document();
    final generatedAt = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        build: (context) => [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text('Generato il $generatedAt'),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows.isEmpty
                ? [List<String>.filled(headers.length, '-')]
                : rows,
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey800,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            cellPadding: const pw.EdgeInsets.all(6),
            // Default IntrinsicColumnWidth misura ogni cella senza wrap: una
            // colonna con testo lungo (es. lista "Privilegi") gonfia la somma
            // e fa scalare proporzionalmente TUTTE le colonne, spezzando anche
            // gli header brevi carattere per carattere. Flex uniforme evita lo shrink.
            defaultColumnWidth: const pw.FlexColumnWidth(),
          ),
        ],
      ),
    );

    await _save(pdf, fileName);
  }

  Future<void> _save(pw.Document pdf, String fileName) async {
    final Uint8List bytes = await pdf.save();
    final blob = html.Blob([bytes], 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.AnchorElement(href: url)
      ..setAttribute('download', fileName)
      ..click();
    html.Url.revokeObjectUrl(url);
  }

  String _formatDate(DateTime? date) {
    if (date == null) {
      return '-';
    }
    return DateFormat('dd/MM/yyyy').format(date);
  }
}
