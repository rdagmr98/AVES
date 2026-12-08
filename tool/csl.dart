// Certifying Staff List dai dati locali, stesso layout del PDF dell'app.
// Dalla cartella AVES:
//   dart run --packages=.dart_tool/package_config.json tool/csl.dart <aves-data/db> <out.pdf> [--timbri]
// --timbri: colonna del timbro personale, per la versione timbri del MdQ.
// Niente dati nel repo: si leggono dalla cartella db passata come argomento.
import 'dart:convert';
import 'dart:io';

import 'package:aves_currency/models/reference_models.dart';
import 'package:aves_currency/services/crypto_service.dart';
import 'package:aves_currency/services/csl_pdf.dart';
import 'package:pdf/widgets.dart' as pw;

Future<void> main(List<String> argv) async {
  final args = [...argv];
  final timbri = args.remove('--timbri');
  if (args.length != 2) {
    stderr.writeln('uso: dart run tool/csl.dart <aves-data/db> <out.pdf>');
    exit(64);
  }
  dynamic read(String name) =>
      jsonDecode(File('${args[0]}/$name').readAsStringSync());
  List<Map<String, dynamic>> rows(String name) =>
      List<Map<String, dynamic>>.from(read(name) as List);

  final crypto = CryptoService();
  final users = [
    for (final u in rows('users.json'))
      {
        ...u,
        for (final k in ['nome', 'cognome', 'numero_licenza'])
          if (u[k] is String) k: crypto.decrypt(u[k] as String),
      },
  ];
  final reference = read('reference.json') as Map<String, dynamic>;
  final maintenance = rows('criteria.json').firstWhere(
    (c) =>
        c['criteria_type'] == 'MAINTENANCE' && c['tob_capability_id'] == null,
    orElse: () => const {},
  );
  final now = DateTime.now();
  final privilegeTypes = [
    for (final p in reference['privilegeTypes'] as List)
      PrivilegeType.fromJson(p as Map<String, dynamic>),
  ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  pw.Font font(String name) => pw.Font.ttf(
    File('assets/fonts/Roboto-$name.ttf').readAsBytesSync().buffer.asByteData(),
  );
  final pdf = buildCslPdf(
    privilegeTypes: privilegeTypes,
    sections: buildCslSections(
      reference: reference,
      users: users,
      licenses: rows('licenses.json'),
      privileges: rows('privileges.json'),
      maintenanceActs: rows('maintenance.json'),
      periodDays: maintenance['period_days'] as int? ?? 180,
      now: now,
    ),
    updatedAt: now,
    regular: font('Regular'),
    medium: font('Medium'),
    bold: font('Bold'),
    timbri: timbri,
    logo: pw.MemoryImage(
      File('assets/images/aves_logo_pdf.png').readAsBytesSync(),
    ),
  );
  File(args[1]).writeAsBytesSync(await pdf.save());
  stdout.writeln('CSL scritta in ${args[1]}');
}
