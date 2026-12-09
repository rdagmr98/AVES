import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// Render di schermate vere in PNG (build/<cartella>/), per guardarle prima di
// consegnare. Testi senza fontFamily esplicito (titoli AppBar, etichette dei
// pulsanti del tema) escono come rettangoli: limite del font dei test.

/// Roboto e icone Material dalla cache di Flutter.
Future<void> loadTestFonts() async {
  const dir = r'C:\tools\flutter\bin\cache\artifacts\material_fonts';
  ByteData bytes(String f) =>
      ByteData.sublistView(File('$dir\\$f').readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final f in ['regular', 'medium', 'bold', 'black']) {
    if (File('$dir\\roboto-$f.ttf').existsSync()) {
      roboto.addFont(Future.value(bytes('roboto-$f.ttf')));
    }
  }
  await roboto.load();
  if (File('$dir\\materialicons-regular.otf').existsSync()) {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(Future.value(bytes('materialicons-regular.otf')))).load();
  }
}

/// Da mettere su un RepaintBoundary attorno all'app.
final shotKey = GlobalKey();

/// Fotografa [shotKey] in build/[dir]/[name].png, dopo aver lasciato caricare
/// le immagini (lettura e decodifica fuori dal tempo finto). Fallisce se la
/// schermata ha sollevato eccezioni (overflow compresi).
Future<void> saveShot(WidgetTester tester, String dir, String name) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: name);
  final boundary =
      shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final png = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1.0);
    return (await img.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
  });
  File('build/$dir/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!);
}
