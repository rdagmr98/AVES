import 'package:aves_currency/services/timbro.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('figura e numero come assegna_timbri.py', () {
    expect(stampCode(['A3', 'C'], 'EI000003'), 'C 0003');
    expect(stampCode(['B1.3'], 'EI000435'), 'B1 0435');
    expect(stampCode(['A3', 'B1.3', 'B2'], 'EI000841'), 'B1·B2 0841');
    expect(stampCode(['B2'], 'EI001278'), 'B2 1278');
    expect(stampCode(['A3'], 'EI000010'), 'A 0010');
    expect(stampCode([], 'EI000010'), isNull);
    expect(stampCode(['B1.3'], null), isNull);
  });
}
