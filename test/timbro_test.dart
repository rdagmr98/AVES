import 'package:aves_currency/services/timbro.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fasce come assegna_timbri.py', () {
    expect(stampKind(1), ('C', StampShape.hexagon));
    expect(stampKind(99).$1, 'C');
    expect(stampKind(100), ('B', StampShape.circle));
    expect(stampKind(899).$1, 'B');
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
