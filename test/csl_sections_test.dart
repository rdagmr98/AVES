import 'package:aves_currency/services/csl_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sezioni CSL: UT prima, U.O., GO solo con currency valida', () {
    Map<String, dynamic> user(String id, String cognome, int? unit) => {
      'id': id,
      'role': 'user',
      'is_approved_maint': true,
      'nome': 'Mario',
      'cognome': cognome,
      'numero_licenza': 'EI$id',
      'org_unit_id': unit,
    };
    Map<String, dynamic> priv(String u, int p, [int? cat]) => {
      'user_id': u,
      'helicopter_type_id': 1,
      'privilege_type_id': p,
      'license_type_id': cat,
    };
    Map<String, dynamic> act(String u, int p, String date, [int? cat]) => {
      'user_id': u,
      'helicopter_type_id': 1,
      'privilege_type_id': p,
      'license_type_id': cat,
      'is_validated': true,
      'activity_date': date,
    };
    final sections = buildCslSections(
      reference: {
        'helicopterTypes': [
          {'id': 1, 'code': 'AB206', 'name': 'AB 206'},
        ],
        'licenseTypes': [
          {'id': 3, 'code': 'B1.3', 'name': ''},
          {'id': 4, 'code': 'B2', 'name': ''},
          {'id': 5, 'code': 'C', 'name': ''},
        ],
        'orgUnits': [
          {'id': 1, 'code': 'SQM', 'name': 'Squadrone Mantenimento'},
        ],
      },
      users: [
        user('2', 'BIANCHI', 1),
        {...user('1', 'ROSSI', 1), 'grado': 'Ten.'},
      ],
      licenses: [
        {'user_id': '1', 'helicopter_type_id': 1, 'license_type_id': 5},
        {'user_id': '2', 'helicopter_type_id': 1, 'license_type_id': 3},
        {'user_id': '2', 'helicopter_type_id': 1, 'license_type_id': 4},
      ],
      privileges: [priv('1', 1), priv('2', 6, 3), priv('2', 6, 4)],
      maintenanceActs: [
        act('1', 1, '2026-09-07'),
        act('2', 6, '2026-11-05', 3),
        act('2', 6, '2026-01-10', 4), // scaduta il 10/07
      ],
      periodDays: 180,
      now: DateTime(2026, 11, 29),
    );
    expect(sections.map((s) => s.$1), [
      'Ufficiali Tecnici',
      'Squadrone Mantenimento',
    ]);
    final ut = sections[0].$2.single;
    expect(ut.category, 'Ufficiale Tecnico');
    expect((ut.grade, ut.helicopter), ('Ten.', 'RH-206C')); // designazione MDS
    expect(ut.expiry, DateTime(2027, 3, 7));
    final b = sections[1].$2.single; // la riga B2 senza GO non compare
    expect((b.number, b.category), (1, 'B1.3'));
    expect(b.goPrivilegeIds, {6});
    expect(b.expiry, DateTime(2027, 5, 5));
  });
}
