/// Regole pure della currency manutentiva, senza Flutter: le usa anche
/// `tool/csl.dart` da `dart run`. Riesportate da `currency_history.dart`.
library;

/// Categoria di licenza (`license_type_id`) di un privilegio e di un'attività:
/// nulla = tutte le categorie, quindi si coprono se una delle due è nulla o
/// se coincidono (B1.3 e B2 sullo stesso privilegio hanno currency separate).
bool catCovers(Object? a, Object? b) => a == null || b == null || a == b;

/// Scadenza della currency manutentiva: [periodDays] dei criteri contati in
/// mesi di calendario (180 = 6 mesi), come l'Annesso 1 (05/11 → 05/05); il
/// giorno che manca nel mese diventa l'ultimo (31/08 → 28/02).
DateTime maintenanceExpiry(DateTime last, int periodDays) {
  final month = last.month + periodDays ~/ 30;
  final lastDay = DateTime(last.year, month + 1, 0).day;
  return DateTime(last.year, month, last.day > lastDay ? lastDay : last.day);
}

/// Ultima attività validata in [acts] (data fine, o data) che tiene corrente
/// il privilegio su quell'elicottero nella categoria [licenseTypeId] (null =
/// tutte, vedi [catCovers]); null = mai svolta.
DateTime? lastValidatedMaintenance(
  Iterable<Map<String, dynamic>> acts,
  String userId,
  int helicopterTypeId,
  int privilegeTypeId, {
  int? licenseTypeId,
}) {
  DateTime? last;
  for (final a in acts) {
    if (a['user_id'] != userId ||
        a['is_validated'] != true ||
        a['helicopter_type_id'] != helicopterTypeId ||
        (a['privilege_type_id'] != null &&
            a['privilege_type_id'] != privilegeTypeId) ||
        !catCovers(a['license_type_id'], licenseTypeId)) {
      continue;
    }
    final d = DateTime.parse((a['date_to'] ?? a['activity_date']) as String);
    if (last == null || d.isAfter(last)) last = d;
  }
  return last;
}
