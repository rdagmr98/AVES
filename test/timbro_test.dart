import 'package:aves_currency/services/timbro.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fasce come assegna_timbri.py', () {
    expect(stampKind(1), ('C', StampShape.hexagon));
    expect(stampKind(99).$1, 'C');
    expect(stampKind(100), ('B1', StampShape.circle));
    expect(stampKind(499).$1, 'B1');
    expect(stampKind(500), ('B2', StampShape.square));
    expect(stampKind(900), ('A', StampShape.octagon));
    expect(stampLabel(7), '007');
  });

  test('timbri della riga CSL', () {
    expect(stampsFor([117, 517], 'B1.3'), [117]);
    expect(stampsFor([117, 517], 'B2'), [517]);
    expect(stampsFor([3], 'Ufficiale Tecnico'), [3]);
    expect(stampsFor([117, 517], 'B1.3, B2'), [117, 517]);
  });

  test('numeri dell\'admin', () {
    expect(parseStamps('517, 117'), [117, 517]);
    expect(parseStamps(''), <int>[]);
    expect(parseStamps('1000'), isNull);
    expect(parseStamps('117 117'), isNull);
    expect(parseStamps('abc'), isNull);
  });
}
