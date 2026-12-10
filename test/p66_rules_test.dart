import 'package:aves_currency/services/csl_pdf.dart';
import 'package:aves_currency/services/currency_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 10);
  Map<String, dynamic> act(
    String from,
    String to, {
    int heli = 1,
    String type = 'Manutenzione',
    String? desc,
  }) => {
    'user_id': 'u',
    'helicopter_type_id': heli,
    'privilege_type_id': 1,
    'is_validated': true,
    'activity_type': type,
    'activity_date': from,
    'date_from': from,
    'date_to': to,
    'description': ?desc,
  };

  test('91 giornate, riallineamenti esclusi, scadenza', () {
    final d = p66Days(
      'u',
      [
        act('2025-06-02', '2025-08-31'), // 91 giorni
        act('2026-11-01', '2026-11-01', desc: 'Riallineamento currency'),
      ],
      const [],
      now,
    );
    expect(d.counted, p66RequiredDays);
    expect(d.met, isTrue);
    // esce il 02/06/2025 e si scende a 90
    expect(d.expiry, DateTime(2027, 6, 2));
  });

  test('attività «Altro» al massimo il 20%', () {
    final d = p66Days(
      'u',
      [act('2025-06-02', '2025-08-13')], // 73 giorni
      [
        for (var i = 0; i < 40; i++)
          {
            'user_id': 'u',
            'is_validated': true,
            'activity_date': DateTime(
              2026,
              1,
              1 + i,
            ).toIso8601String().substring(0, 10),
          },
      ],
      now,
    );
    expect(d.counted, 73 + p66MaxOtherDays);
    expect(d.expiry, DateTime(2027, 6, 2));
    expect(
      p66Days('u', [act('2025-06-02', '2025-08-13')], const [], now).met,
      isFalse,
    );
    // il controllo degli equipaggiamenti è ispezione: fuori dal 20%
    final e = p66Days(
      'u',
      [act('2025-06-02', '2025-08-13')],
      [
        for (var i = 0; i < 40; i++)
          {
            'user_id': 'u',
            'is_validated': true,
            'activity_kind': usefulMaintenanceKind,
            'activity_date': DateTime(
              2026,
              1,
              1 + i,
            ).toIso8601String().substring(0, 10),
          },
      ],
      now,
    );
    expect(e.counted, 73 + 40);
    // seminari NAM/MHF = formazione: nel 20%, una giornata già di manutenzione
    // non conta due volte
    final s = p66Days(
      'u',
      [act('2025-06-02', '2025-08-13')],
      const [],
      now,
      seminars: [
        for (final d in ['2026-03-02', '2026-03-03', '2025-06-02'])
          {'user_id': 'u', 'is_validated': true, 'seminar_date': d},
        {'user_id': 'u', 'is_validated': false, 'seminar_date': '2026-03-04'},
      ],
    );
    expect(s.counted, 73 + 2);
  });

  test('OJT iniziale: 6 mesi non dovuti per 2 anni (GM 66.A.20(b)2)', () {
    final d = p66Days(
      'u',
      [act('2026-03-01', '2026-03-01', type: 'OJT iniziale')],
      const [],
      now,
    );
    expect((d.counted, d.met), (1, true));
    expect(d.expiry, DateTime(2028, 3, 1));
    expect(p66Expiry(d, DateTime(2027, 1, 1), now), DateTime(2027, 1, 1));
    expect(p66Expiry(d, null, now), isNull);
  });

  test('CSL con P-66: GO solo sul tipo con esperienza', () {
    final sections = buildCslSections(
      reference: {
        'helicopterTypes': [
          {'id': 1, 'code': 'AB206', 'name': 'AB 206'},
          {'id': 2, 'code': 'AB212', 'name': 'AB 212'},
        ],
        'licenseTypes': [
          {'id': 3, 'code': 'B1.3', 'name': ''},
        ],
        'orgUnits': const [],
      },
      users: [
        {
          'id': 'u',
          'role': 'user',
          'is_approved_maint': true,
          'nome': 'Mario',
          'cognome': 'ROSSI',
        },
      ],
      licenses: [
        {'user_id': 'u', 'helicopter_type_id': 1, 'license_type_id': 3},
        {'user_id': 'u', 'helicopter_type_id': 2, 'license_type_id': 3},
      ],
      privileges: [
        for (final h in [1, 2])
          {'user_id': 'u', 'helicopter_type_id': h, 'privilege_type_id': 1},
      ],
      maintenanceActs: [act('2025-06-02', '2025-08-31')],
      periodDays: 180,
      now: now,
      p66: true,
      seminars: [
        {
          'user_id': 'u',
          'is_validated': true,
          'seminar_date': '2026-01-01',
          'seminar_type': 'NAM_MHF',
        },
      ],
    );
    final row = sections.single.$2.single;
    expect(row.helicopter, isNot(contains('212')));
    // 91 giornate + il seminario: scende sotto soglia quando esce il 03/06/2025
    expect(row.expiry, DateTime(2027, 6, 3));
  });
}
