import 'package:aves_currency/services/stamp_register.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('in uso, annullati e primo libero', () {
    final reg = <StampEntry>[
      {'numero': 1, 'user_id': 'a', 'dal': null, 'al': null},
      {'numero': 2, 'user_id': 'b', 'dal': '2026-01-01', 'al': '2026-02-01'},
      {
        'numero': 3,
        'user_id': 'c',
        'dal': '2026-01-01',
        'al': '2026-02-01',
        'annullato': true,
      },
      {'numero': 100, 'user_id': 'a', 'dal': null, 'al': null},
    ];
    expect(openEntry(reg, 1)?['user_id'], 'a');
    expect(openEntry(reg, 2), isNull);
    expect(openEntriesOf(reg, 'a').map((e) => e['numero']), [1, 100]);
    expect(firstFree(reg, 'C'), 2); // restituito: si riassegna
    expect(isAnnulled(reg, 3), isTrue);
    expect(firstFree(reg, 'B1'), 101);
    expect(firstFree(reg, 'B2'), 500);
  });
}
