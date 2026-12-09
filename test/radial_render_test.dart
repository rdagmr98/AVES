import 'package:aves_currency/constants/app_constants.dart';
import 'package:aves_currency/widgets/radial_add_button.dart';
import 'package:aves_currency/widgets/stamp_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'render_helpers.dart';

// Fondo della home utente con il "+" aperto: timbro a sinistra, MAML a destra
// (copiata, maml_viewer.dart importa dart:html), card finte dietro.
// PNG in build/radial_previews/.

void main() {
  for (final (v, size, scale) in [
    ('a', const Size(360, 900), 1.0),
    ('b', const Size(360, 740), 1.3),
  ]) {
    testWidgets('$v ventaglio del +', (tester) async {
      await loadTestFonts();
      int? picked;
      tester.view
        ..physicalSize = size * 2.0
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      Widget card(String t) => Container(
        height: 150,
        margin: const EdgeInsets.only(bottom: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            colors: [AppColors.surfaceVariant, AppColors.surface],
          ),
        ),
        child: Text(t, style: const TextStyle(fontSize: 22)),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: shotKey,
          child: MaterialApp(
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
            home: Scaffold(
              floatingActionButton: RadialAddButton(
                onSelected: (tab) => picked = tab,
              ),
              floatingActionButtonLocation:
                  FloatingActionButtonLocation.centerFloat,
              body: Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    children: [
                      for (final t in ['Manutenzione', 'Volo T', 'Elicotteri'])
                        card(t),
                      card('UH-169D'),
                    ],
                  ),
                  const Positioned(
                    left: 16,
                    bottom: 16,
                    child: StampButton(stamps: [120], fab: true),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton(
                      heroTag: null,
                      onPressed: () {},
                      child: const Icon(Icons.badge_outlined),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await saveShot(tester, 'radial_previews', '${v}_chiuso');
      await tester.tap(find.byTooltip('Inserisci Attività'));
      await saveShot(tester, 'radial_previews', '${v}_aperto');
      await tester.tap(find.text('Volo'));
      await tester.pumpAndSettle();
      expect(picked, 1);
      // fuori dal ventaglio si chiude senza scegliere
      picked = null;
      await tester.tap(find.byTooltip('Inserisci Attività'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(180, 100));
      await tester.pumpAndSettle();
      expect(picked, isNull);
      expect(find.text('Seminario'), findsNothing);
    });
  }
}
