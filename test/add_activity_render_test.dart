import 'dart:convert';

import 'package:aves_currency/constants/app_constants.dart';
import 'package:aves_currency/models/reference_models.dart';
import 'package:aves_currency/models/user_models.dart';
import 'package:aves_currency/providers/auth_provider.dart';
import 'package:aves_currency/screens/activities/add_activity_screen.dart';
import 'package:aves_currency/services/gh_db_service.dart';
import 'package:aves_currency/widgets/form_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'render_helpers.dart';

// Inserimento passo passo su due telefoni, dall'ingresso al riepilogo:
// niente overflow, rotelle e tastiera che scrivono le ore, invio che porta al
// riepilogo. Scritture su un finto GitHub. PNG in build/add_previews/.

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
  List<HelicopterType> get helicopterTypes => const [
    HelicopterType(id: 1, code: 'AB206', name: 'RH-206C'),
    HelicopterType(id: 3, code: 'UH169B', name: 'UH-169B'),
    HelicopterType(id: 4, code: 'UH169D', name: 'UH-169D'),
  ];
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
        helicopterMds: code,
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
      helicopterMds: 'AB206',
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
        helicopterMds: 'UH169D',
        helicopterName: 'UH-169D',
        privilegeName: name,
      ),
  ];
}

/// Pagina d'ingresso su un telefono di [size] dp con testo a [scale], finto
/// utente, finto GitHub.
Future<void> _open(WidgetTester tester, Size size, double scale) async {
  await loadTestFonts();
  await initializeDateFormatting('it');
  await tester.runAsync(GhDbService().init);
  tester.view
    ..physicalSize = size * 2.0
    ..devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const AddActivityScreen())],
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: shotKey,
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

// Carrozzelle: le 4 vere del UH-169D, sul UH-169B 25 numeri come gli RH-206C
// per vedere la griglia piena.
final _aircraft = [
  for (final (c, m) in [(118, 82216), (119, 82218), (120, 82219), (121, 82220)])
    {'helicopter_type_id': 4, 'carrozzella': '$c', 'matricola': 'MM$m'},
  for (var i = 0; i < 25; i++)
    {
      'helicopter_type_id': 3,
      'carrozzella': '${527 + i * 5}',
      'matricola': 'MM${80588 + i * 5}',
    },
];

MockClient _github() => MockClient((req) async {
  if (req.method != 'GET' || req.url.pathSegments.last != 'aircraft.json') {
    return http.Response('{}', 404);
  }
  return http.Response(
    jsonEncode({
      'sha': 'x',
      'content': base64.encode(utf8.encode(jsonEncode(_aircraft))),
    }),
    200,
  );
});

void main() {
  testWidgets('admin: carrozzella dalla tendina, matricola da sola', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await loadTestFonts();
      await tester.runAsync(GhDbService().init);
      tester.view
        ..physicalSize = const Size(500, 700) * 2.0
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      final carr = TextEditingController();
      final matricola = TextEditingController();
      await tester.pumpWidget(
        RepaintBoundary(
          key: shotKey,
          child: MaterialApp(
            theme: AppTheme.dark.copyWith(
              textTheme: AppTheme.dark.textTheme.apply(fontFamily: 'Roboto'),
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: CarrozzellaFields(
                  helicopterId: 4,
                  carr: carr,
                  matricola: matricola,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField).first);
      await saveShot(tester, 'add_previews', 'admin_tendina');
      await tester.tap(find.text('119  ·  MM82218').last);
      await tester.pumpAndSettle();
      expect(carr.text, '119');
      expect(matricola.text, 'MM82218');
      // fuori elenco: il numero scritto resta
      await tester.enterText(find.byType(TextField).first, '601');
      await tester.pumpAndSettle();
      expect(carr.text, '601');
    }, _github);
  });

  // a: telefono alto come quello dell'utente; b: piccolo con testo grande
  for (final (v, size, scale) in [
    ('a', const Size(360, 900), 1.0),
    ('b', const Size(360, 740), 1.3),
  ]) {
    Future<void> shot(WidgetTester t, String name) =>
        saveShot(t, 'add_previews', '${v}_$name');

    testWidgets('$v manutenzione con ordine di lavoro', (tester) async {
      await http.runWithClient(() async {
        await _open(tester, size, scale);
        await tester.tap(find.text('Manutenzione'));
        await shot(tester, 'm1_elicottero');
        expect(find.text('Domanda 1 di 8'), findsOneWidget);
        await tester.tap(find.text('UH-169D'));
        await shot(tester, 'm1b_carrozzella');
        expect(find.text('Su quale carrozzella?'), findsOneWidget);
        await tester.tap(find.text('Salta'));
        await shot(tester, 'm2_privilegi');
        await tester.tap(find.text('Delibera al Volo'));
        await tester.tap(find.text('Manutenzione di Linea'));
        await shot(tester, 'm2b_privilegi_scelti');
        await tester.tap(find.text('Avanti'));
        await shot(tester, 'm2c_linea_o_base');
        await tester.tap(find.text('Base'));
        await shot(tester, 'm2d_ruolo');
        await tester.tap(find.text('Rilasciata'));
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
        await shot(tester, 'm8_lavoro');
        expect(find.text('Che lavoro hai fatto?'), findsOneWidget);
        await tester.tap(find.text('Invia'));
        await shot(tester, 'm9_riepilogo');
        expect(find.text('Ordine di lavoro OL 123/26'), findsNWidgets(2));
        expect(find.text('Base · Eseguita, Rilasciata'), findsNWidgets(2));
      }, _github);
    });

    testWidgets('$v altro: le 8 voci stanno nello schermo', (tester) async {
      await http.runWithClient(() async {
        await _open(tester, size, scale);
        await tester.tap(find.text('Altro'));
        await shot(tester, 'a1_cosa');
        final last = find.text('Controllo degli equipaggiamenti di missione');
        await tester.ensureVisible(last);
        await shot(tester, 'a1b_cosa_in_fondo');
        await tester.tap(last);
        await shot(tester, 'a2_giorno');
        expect(find.text('Oggi'), findsOneWidget);
      }, _github);
    });

    testWidgets('$v carrozzelle: un tocco e si va avanti', (tester) async {
      await http.runWithClient(() async {
        await _open(tester, size, scale);
        await tester.tap(find.text('Volo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('UH-169B'));
        await shot(tester, 'c1_carrozzelle_25');
        expect(find.text('Su quale carrozzella?'), findsOneWidget);
        // 25 carrozzelle: la griglia parte dal fondo, l'ultima è a portata
        await tester.tap(find.text('647'));
        await shot(tester, 'c2_giorno');
        expect(find.text('In che giorno hai volato?'), findsOneWidget);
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
        await shot(tester, '1b_carrozzella');
        // fuori elenco: numero e matricola a mano
        await tester.enterText(find.byType(TextField), '601');
        await tester.pump();
        await tester.enterText(find.byType(TextField).at(1), 'MM81234');
        await shot(tester, '1c_carrozzella_scritta');
        await tester.tap(find.text('Avanti'));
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
        expect(find.text('Carrozzella 601 · MM81234'), findsOneWidget);

        final mine = find.text('Le mie attività, anche le validate');
        await tester.ensureVisible(mine);
        await tester.pumpAndSettle();
        await tester.tap(mine);
        await shot(tester, '7_ingresso_con_attivita');
        // GhDbService è un singleton: ci sono anche le righe dei test prima
        expect(find.text('IN ATTESA'), findsWidgets);
        expect(find.text('Modifica'), findsWidgets);

        await tester.tap(find.text('Volo'));
        await shot(tester, '8_di_nuovo');
        expect(find.text('Domanda 1 di 5'), findsOneWidget);
        // il tipo è lo stesso, ma dopo l'invio la carrozzella riparte vuota
        await tester.tap(find.text('UH-169D'));
        await tester.pumpAndSettle();
        expect(find.text('Su quale carrozzella?'), findsOneWidget);
        expect(find.text('601'), findsNothing);
      }, _github);
    });
  }
}
