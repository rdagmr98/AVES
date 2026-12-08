import 'dart:io';
import 'dart:ui' as ui;

import 'package:aves_currency/constants/app_constants.dart';
import 'package:aves_currency/widgets/easy_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

// Inserimento facile a 360 dp e testo 1.3: niente overflow, rotella che
// scrive le ore nel controller. PNG in build/easy_previews/.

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
  final icons = File('$dir\\materialicons-regular.otf');
  if (icons.existsSync()) {
    await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
        .load();
  }
}

void main() {
  testWidgets('pulsanti grandi, giorno e rotelle ore', (tester) async {
    await _loadFonts();
    await initializeDateFormatting('it');
    final key = GlobalKey();
    final hours = TextEditingController();
    var day = DateTime.now();
    var heli = 1;
    tester.view
      ..physicalSize = const Size(360 * 2.0, 1500 * 2.0)
      ..devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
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
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const StepTitle(1, 'Elicottero'),
                  BigChoices(
                    children: [
                      for (final (id, n) in [
                        (1, 'UH-169D'),
                        (2, 'UH-205A'),
                        (3, 'RH-206C'),
                      ])
                        BigChoice(
                          label: n,
                          selected: heli == id,
                          onTap: () => setState(() => heli = id),
                        ),
                    ],
                  ),
                  const StepTitle(2, 'Giorno del volo'),
                  DayPicker(
                    date: day,
                    onChanged: (d) => setState(() => day = d),
                  ),
                  const StepTitle(3, 'Ore di volo'),
                  HoursWheel(controller: hours),
                  const StepTitle(4, 'Carrozzella', optional: true),
                  BigChoices(
                    columns: 4,
                    children: [
                      for (final c in ['801', '802', '815', '1247', '33'])
                        BigChoice(
                          label: c,
                          check: false,
                          selected: c == '815',
                          onTap: () {},
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // una tacca giù sui minuti = 5 minuti
    await tester.drag(find.text('00').first, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(hours.text, '0:05');
    await tester.tap(find.text('Ieri'));
    await tester.pumpAndSettle();
    expect(
      day,
      DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 1)),
    );

    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: 1.0);
      return (await img.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    });
    File('build/easy_previews/volo.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!);
  });
}
