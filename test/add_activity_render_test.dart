import 'dart:io';
import 'dart:ui' as ui;

import 'package:aves_currency/constants/app_constants.dart';
import 'package:aves_currency/models/user_models.dart';
import 'package:aves_currency/providers/auth_provider.dart';
import 'package:aves_currency/screens/activities/add_activity_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

// Inserimento passo passo su due telefoni, dall'ingresso al riepilogo:
// niente overflow, rotelle e tastiera che scrivono le ore, invio che porta al
// riepilogo. Scritture su un finto GitHub. PNG in build/add_previews/.

Future<void> _loadFonts() async {
  const dir = r'C:\tools\flutter\bin\cache\artifacts\material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in ['regular', 'medium', 'bold', 'black']) {
    final file = File('$dir\\roboto-$f.ttf');
    if (file.existsSync()) {
      roboto.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
  }
  await roboto.load();
  // stesso Roboto anche come font di base dei test (titoli, SnackBar)
  final base = FontLoader('Ahem');
  for (final f in ['regular', 'medium', 'bold', 'black']) {
    final file = File('$dir\\roboto-$f.ttf');
    if (file.existsSync()) {
      base.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
  }
  await base.load();
  final icons = File('$dir\\materialicons-regular.otf');
  if (icons.existsSync()) {
    await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
        .load();
  }
}

class _FakeAuth extends AuthProvider {
  final _now = DateTime(2026, 12, 8);
  @override
  UserProfile? get userProfile => UserProfile(
    id: 'u1',
    nome: 'Mario',
    cognome: 'ROSSI',
    role: 'user',
    createdAt: _now,
    updatedAt: _now,
  );
  @override
  List<UserCrewAssignment> get crewAssignments => [
    for (final (id, code, name) in [
      (3, 'UH169B', 'UH-169B'),
      (4, 'UH169D', 'UH-169D'),
    ])
      UserCrewAssignment(
        userId: 'u1',
        helicopterTypeId: id,
        crewType: 'T',
        helicopterCode: code,
        helicopterName: name,
      ),
  ];
  @override
  bool get hasTCrew => true;
  // nomi veri di reference.json, compresi i più lunghi
  @override
  List<UserPrivilege> get privileges => [
    const UserPrivilege(
      userId: 'u1',
      helicopterTypeId: 1,
      privilegeTypeId: 1,
      helicopterCode: 'AB206',
      helicopterName: 'AB 206',
      privilegeName: 'Delibera al Volo',
    ),
    for (final (id, name) in [
      (1, 'Delibera al Volo'),
      (3, 'Compilazione Documentazione Tecnica (AER 00.1.24 – CIP)'),
      (
        6,
        'Manutenzione di Linea (Ispezione Prevolo, Giornaliera, Post Volo e '
            'Controlli Routinari tipici di Attività di Linea)',
      ),
    ])
      UserPrivilege(
        userId: 'u1',
        helicopterTypeId: 4,
        privilegeTypeId: id,
        helicopterCode: 'UH169D',
        helicopterName: 'UH-169D',
        privilegeName: name,
      ),
  ];
}

final _key = GlobalKey();

Future<void> _shot(WidgetTester tester, String name) async {
  // immagini degli elicotteri: lettura e decodifica fuori dal tempo finto
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: name);
  final boundary =
      _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1.0);
    return (await img.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
  });
  File('build/add_previews/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes!);
}

/// Pagina d'ingresso su un telefono di [size] dp con testo a [scale], finto
/// utente, finto GitHub.
Future<void> _open(WidgetTester tester, Size size, double scale) async {
  await _loadFonts();
  await initializeDateFormatting('it');
  tester.view
    ..physicalSize = size * 2.0
    ..devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const AddActivityScreen())],
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: _key,
      child: ProviderScope(
        overrides: [authProvider.overrideWith((ref) => _FakeAuth())],
        child: MaterialApp.router(
          routerConfig: router,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark.copyWith(
            textTheme: AppTheme.dark.textTheme.apply(fontFamily: 'Roboto'),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    ),
  );
}

MockClient _github() => MockClient((req) async => http.Response('{}', 404));

void main() {
  // a: telefono alto come quello dell'utente; b: piccolo con testo grande
  for (final (v, size, scale) in [
    ('a', const Size(360, 900), 1.0),
    ('b', const Size(360, 740), 1.3),
  ]) {
    Future<void> shot(WidgetTester t, String name) => _shot(t, '${v}_$name');

    testWidgets('$v manutenzione con ordine di lavoro', (tester) async {
      await http.runWithClient(() async {
        await _open(tester, size, scale);
        await tester.tap(find.text('Manutenzione'));
        await shot(tester, 'm1_elicottero');
        expect(find.text('Domanda 1 di 6'), findsOneWidget);
        await tester.tap(find.text('UH-169D'));
        await shot(tester, 'm2_privilegi');
        await tester.tap(find.text('Delibera al Volo'));
        await tester.tap(find.text('Manutenzione di Linea'));
        await shot(tester, 'm2b_privilegi_scelti');
        await tester.tap(find.text('Avanti'));
        await shot(tester, 'm3_singola_o_ordine');
        await tester.tap(find.text('Ordine di lavoro'));
        await shot(tester, 'm4_primo_giorno');
        await tester.tap(find.text('Oggi'));
        await shot(tester, 'm5_ultimo_giorno');
        await tester.tap(find.text('Oggi'));
        await shot(tester, 'm6_numero');
        await tester.enterText(find.byType(TextField), 'OL 123/26');
        await tester.pump();
        await tester.tap(find.text('Avanti'));
        await shot(tester, 'm7_carrozzella');
        await tester.tap(find.text('Salta'));
        await shot(tester, 'm8_lavoro');
        expect(find.text('Che lavoro hai fatto?'), findsOneWidget);
        await tester.tap(find.text('Invia'));
        await shot(tester, 'm9_riepilogo');
        expect(find.text('Ordine di lavoro OL 123/26'), findsNWidgets(2));
      }, _github);
    });

    testWidgets('$v volo dall\'ingresso al riepilogo e ritorno', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await _open(tester, size, scale);
        await shot(tester, '0_ingresso');

        await tester.tap(find.text('Volo'));
        await shot(tester, '1_elicottero');
        await tester.tap(find.text('UH-169D'));
        await shot(tester, '2_giorno');
        await tester.tap(find.text('Oggi'));
        await shot(tester, '3_ore_rotelle');

        await tester.drag(find.text('00').first, const Offset(0, -240));
        await shot(tester, '3b_ore_girate');
        expect(find.text('Gira le rotelle'), findsNothing);

        await tester.tap(find.text('Scrivi con la tastiera'));
        await shot(tester, '4_ore_tastiera');
        final fields = find.byType(TextField);
        expect(fields, findsNWidgets(2));
        // ore diverse per telefono: GhDbService è condiviso, niente avviso di doppio invio
        final h = v == 'a' ? '1' : '2';
        await tester.enterText(fields.at(0), h);
        await tester.enterText(fields.at(1), '35');
        await shot(tester, '4b_ore_scritte');
        expect(find.text('$h h 35 min'), findsOneWidget);

        await tester.tap(find.text('Avanti'));
        await shot(tester, '5_note');
        await tester.tap(find.text('Invia'));
        await shot(tester, '6_riepilogo');
        expect(find.text('Inviata'), findsOneWidget);
        expect(find.textContaining('$h h 35 min'), findsOneWidget);

        await tester.tap(find.text('Le mie attività, anche le validate'));
        await shot(tester, '7_ingresso_con_attivita');
        // GhDbService è un singleton: ci sono anche le righe dei test prima
        expect(find.text('IN ATTESA'), findsWidgets);
        expect(find.text('Modifica'), findsWidgets);

        await tester.tap(find.text('Volo'));
        await shot(tester, '8_di_nuovo');
        expect(find.text('Domanda 1 di 4'), findsOneWidget);
      }, _github);
    });
  }
}
