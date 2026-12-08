import 'package:aves_currency/services/timbro.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fasce come assegna_timbri.py', () {
    expect(stampKind(1), ('C', StampShape.hexagon));
    expect(stampKind(99).$1, 'C');
    expect(stampKind(100), ('B1', StampShape.circle));
    expect(stampKind(499).$1, 'B1');
    expect(stampKind(500), ('B2', StampShape.square));
    expect(stampKind(799).$1, 'B2');
    expect(stampKind(800), ('B1 e B2', StampShape.pentagon));
    expect(stampKind(900), ('A', StampShape.octagon));
    expect(stampLabel(7), '007');
  });

  test('numeri dell\'admin', () {
    expect(parseStamps('517, 117'), [117, 517]);
    expect(parseStamps(''), <int>[]);
    expect(parseStamps('1000'), isNull);
    expect(parseStamps('117 117'), isNull);
    expect(parseStamps('abc'), isNull);
  });
}
