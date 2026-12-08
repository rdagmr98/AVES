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

// Inserimento passo passo a 360 dp e testo 1.3, dall'ingresso al riepilogo:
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
  final base = FontLoader('FlutterTest');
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
    for (final (id, code) in [(3, 'UH-169B'), (4, 'UH-169D')])
      UserCrewAssignment(
        userId: 'u1',
        helicopterTypeId: id,
        crewType: 'T',
        helicopterCode: code,
        helicopterName: code,
      ),
  ];
  @override
  bool get hasTCrew => true;
  @override
  List<UserPrivilege> get privileges => const [
    UserPrivilege(
      userId: 'u1',
      helicopterTypeId: 1,
      privilegeTypeId: 1,
      helicopterCode: 'RH-206C',
      helicopterName: 'RH-206C',
      privilegeName: 'Ispezione pre e post volo',
    ),
  ];
}

final _key = GlobalKey();

Future<void> _shot(WidgetTester tester, String name) async {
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

/// Pagina d'ingresso a 360 dp, testo 1.3, finto utente, finto GitHub.
Future<void> _open(WidgetTester tester) async {
  await _loadFonts();
  await initializeDateFormatting('it');
  tester.view
    ..physicalSize = const Size(360 * 2.0, 760 * 2.0)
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
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
        ),
      ),
    ),
  );
}

MockClient _github() => MockClient((req) async => http.Response('{}', 404));

void main() {
  testWidgets('manutenzione con ordine di lavoro', (tester) async {
    await http.runWithClient(() async {
      await _open(tester);
      await tester.tap(find.text('Manutenzione'));
      // elicottero e privilegio unici: si parte da «un giorno o un ordine»
      await _shot(tester, 'm1_quando');
      expect(find.text('Domanda 1 di 4'), findsOneWidget);
      await tester.tap(find.text('Ordine di lavoro'));
      await _shot(tester, 'm2_ordine');
      await tester.tap(find.text('Oggi').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oggi').last);
      await tester.enterText(find.byType(TextField), 'OL 123/26');
      await _shot(tester, 'm2b_ordine_compilato');
      await tester.tap(find.text('Avanti'));
      await _shot(tester, 'm3_carrozzella');
      expect(find.text('Salta'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '815');
      await _shot(tester, 'm3b_carrozzella_scritta');
      await tester.tap(find.text('Avanti'));
      await _shot(tester, 'm4_lavoro');
      expect(find.text('Che lavoro hai fatto?'), findsOneWidget);
    }, _github);
  });

  testWidgets('volo dall\'ingresso al riepilogo', (tester) async {
    await http.runWithClient(() async {
      await _open(tester);
      await _shot(tester, '0_ingresso');

      await tester.tap(find.text('Volo'));
      await _shot(tester, '1_elicottero');
      await tester.tap(find.text('UH-169D'));
      await _shot(tester, '2_giorno');
      await tester.tap(find.text('Ieri'));
      await _shot(tester, '3_ore_rotelle');

      // rotella dei minuti: tre tacche = 15 minuti
      await tester.drag(find.text('00').first, const Offset(0, -180));
      await _shot(tester, '3b_ore_girate');
      expect(find.text('15 min'), findsOneWidget);

      await tester.tap(find.text('Scrivi con la tastiera'));
      await _shot(tester, '4_ore_tastiera');
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.at(0), '1');
      await tester.enterText(fields.at(1), '35');
      await _shot(tester, '4b_ore_scritte');
      expect(find.text('1 h 35 min'), findsOneWidget);

      await tester.tap(find.text('Avanti'));
      await _shot(tester, '5_note');
      await tester.tap(find.text('Invia'));
      await _shot(tester, '6_riepilogo');
      expect(find.text('Inviata'), findsOneWidget);
      // codice elicottero vuoto: nel test non c'è reference.json
      expect(find.textContaining('1 h 35 min'), findsOneWidget);

      await tester.tap(find.text('Aggiungi un\'altra attività'));
      await _shot(tester, '7_di_nuovo');
      expect(find.text('Domanda 1 di 4'), findsOneWidget);
    }, _github);
  });
}
