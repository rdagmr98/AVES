import 'dart:convert';

import 'package:aves_currency/constants/app_constants.dart';
import 'package:aves_currency/models/user_models.dart';
import 'package:aves_currency/providers/auth_provider.dart';
import 'package:aves_currency/screens/activities/my_activities_screen.dart';
import 'package:aves_currency/services/gh_db_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'render_helpers.dart';

// «Le mie attività» su due telefoni: tessere dei tipi, card in attesa con
// Modifica/Elimina e validate, cambio tipo. PNG in build/my_previews/.

class _FakeAuth extends AuthProvider {
  final _now = DateTime(2026, 12, 10);
  @override
  UserProfile? get userProfile => UserProfile(
    id: 'u9',
    nome: 'Mario',
    cognome: 'ROSSI',
    role: 'user',
    createdAt: _now,
    updatedAt: _now,
  );
}

Map<String, dynamic> _maintenance(int id, String date, int priv, bool ok) => {
  'id': id,
  'user_id': 'u9',
  'helicopter_type_id': 4,
  'privilege_type_id': priv,
  'activity_date': date,
  'is_validated': ok,
  'created_at': date,
};

final _files = <String, Object>{
  'reference.json': {
    'helicopterTypes': [
      {'id': 4, 'code': 'UH169D', 'name': 'UH-169D', 'active': true},
    ],
    'privilegeTypes': [
      {'id': 1, 'code': 'DLV', 'name': 'Delibera al Volo'},
      {
        'id': 6,
        'code': 'MLN',
        'name':
            'Manutenzione di Linea (Ispezione Prevolo, Giornaliera, Post Volo '
            'e Controlli Routinari tipici di Attività di Linea)',
      },
    ],
  },
  'maintenance.json': [
    _maintenance(1, '2026-12-09', 6, false),
    _maintenance(2, '2026-11-20', 1, true),
    _maintenance(3, '2026-10-02', 6, true),
  ],
  'flight.json': [
    {
      'id': 4,
      'user_id': 'u9',
      'helicopter_type_id': 4,
      'activity_date': '2026-12-01',
      'flight_hours': 1.5,
      'is_validated': true,
      'created_at': '2026-12-01',
    },
  ],
};

MockClient _github() => MockClient((req) async {
  final data = _files[req.url.pathSegments.last];
  if (req.method != 'GET' || data == null) return http.Response('{}', 404);
  return http.Response(
    jsonEncode({
      'sha': 'x',
      'content': base64.encode(utf8.encode(jsonEncode(data))),
    }),
    200,
  );
});

void main() {
  for (final (v, size, scale) in [
    ('a', const Size(360, 900), 1.0),
    ('b', const Size(360, 740), 1.3),
  ]) {
    testWidgets('$v le mie attività', (tester) async {
      await http.runWithClient(() async {
        await loadTestFonts();
        await initializeDateFormatting('it');
        await tester.runAsync(GhDbService().init);
        tester.view
          ..physicalSize = size * 2.0
          ..devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const MyActivitiesScreen(initialType: 'maintenance'),
            ),
          ],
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
                  textTheme: AppTheme.dark.textTheme.apply(
                    fontFamily: 'Roboto',
                  ),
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
        await saveShot(tester, 'my_previews', '${v}_1_manutenzione');
        expect(find.text('IN ATTESA'), findsOneWidget);
        expect(find.text('VALIDATA'), findsNWidgets(2));
        expect(find.text('Modifica'), findsOneWidget);

        await tester.tap(find.text('Volo'));
        await saveShot(tester, 'my_previews', '${v}_2_volo');
        expect(find.text('Modifica'), findsNothing);

        await tester.tap(find.text('Seminario'));
        await saveShot(tester, 'my_previews', '${v}_3_seminario_vuoto');
        expect(find.text('Nessuna attività'), findsOneWidget);
      }, _github);
    });
  }
}
