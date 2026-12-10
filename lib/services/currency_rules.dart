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

/// Tipi coperti da un seminario: NAM_MHF (anche "NAM/MHF" e i dati senza
/// tipo) vale per entrambi.
Set<String> seminarCovers(String? type) {
  final t = (type ?? 'NAM_MHF').trim().toUpperCase().replaceAll(
    RegExp(r'[^A-Z]+'),
    '_',
  );
  return {
    if (t == 'NAM' || t == 'NAM_MHF') 'NAM',
    if (t == 'MHF' || t == 'NAM_MHF') 'MHF',
  };
}

/// Scadenza per tecnico e tipo (NAM, MHF): ultimo seminario validato di quel
/// tipo + 2 anni di calendario, come il Riepilogo CAAE.
Map<String, Map<String, DateTime>> seminarTypeExpiries(
  Iterable<Map<String, dynamic>> seminars,
) {
  final expiry = <String, Map<String, DateTime>>{};
  for (final s in seminars) {
    final id = s['user_id'] as String?;
    final d = DateTime.tryParse(s['seminar_date'] as String? ?? '');
    if (s['is_validated'] != true || id == null || d == null) continue;
    final e = DateTime(d.year + 2, d.month, d.day);
    final byType = expiry.putIfAbsent(id, () => {});
    for (final t in seminarCovers(s['seminar_type'] as String?)) {
      if (byType[t]?.isAfter(e) != true) byType[t] = e;
    }
  }
  return expiry;
}

/// Scadenza seminari per tecnico: GO solo con NAM e MHF entrambi validi,
/// quindi vale il primo che scade. Assente = almeno uno dei due mai svolto.
Map<String, DateTime> seminarExpiries(
  Iterable<Map<String, dynamic>> seminars,
) => {
  for (final MapEntry(:key, :value) in seminarTypeExpiries(seminars).entries)
    if (value.length == 2)
      key: value.values.reduce((a, b) => a.isBefore(b) ? a : b),
};

/// AER(EP).P-66 66.A.20(b)2: privilegi esercitabili solo con 6 mesi di
/// esperienza manutentiva nei 2 anni precedenti. AMC: anche a blocchi,
/// registrata in giornate o frazioni (logbook). Per una MO P-2005 vale questo
/// (le AMC 145.A.35 sono della P-145).
/// 6 mesi = 26 settimane x 3,5 giorni = 91 giornate: conversione della
/// AER(EP).DT-2019-024 § 5.1.1 (1 settimana = 3,5 giorni, 1 giorno = 6 ore),
/// scritta per l'esperienza di base e applicata per analogia: va scritta nel
/// MdQ (P4-02). ponytail: ogni giorno con attività vale una giornata intera; per
/// le frazioni (6 ore = 1 giorno) servirebbero le ore per attività.
const p66RequiredDays = 91;

/// AMC 66.A.20(b)2: al massimo il 20% della durata da formazione, supporto
/// tecnico, gestione e pianificazione = attività «Altro» (`useful_acts.json`).
const p66MaxOtherDays = p66RequiredDays ~/ 5;

/// Attività «Altro» che per il MdQ (P4-02) è un'ispezione: conta come
/// manutenzione, fuori dal 20%.
const usefulMaintenanceKind = 'Controllo degli equipaggiamenti di missione';

/// In scadenza da 4 mesi su 6.
const p66WarningDays = p66RequiredDays * 2 ~/ 3;

DateTime p66From(DateTime now) => DateTime(now.year - 2, now.month, now.day);

DateTime _plus2Years(DateTime d) => DateTime(d.year + 2, d.month, d.day);

DateTime _day(Object? iso) {
  final d = DateTime.parse(iso as String);
  return DateTime(d.year, d.month, d.day);
}

/// Riallineamenti importati dall'Annesso: currency, non giornate lavorate.
bool isAnnexAlignmentRow(Map<String, dynamic> a) =>
    (a['description'] as String? ?? '').startsWith('Riallineamento currency');

/// Giornate utili P-66 di un tecnico nella finestra di 2 anni.
class P66Days {
  P66Days(this.maintenance, this.other, this.ojtInitial);

  /// Giornate con manutenzione validata.
  final Set<DateTime> maintenance;

  /// Giornate con sole attività «Altro» (max [p66MaxOtherDays]).
  final Set<DateTime> other;

  /// GM 66.A.20(b)2: chi ha completato i requisiti per il rilascio (OJT
  /// iniziale) negli ultimi 2 anni non deve ancora i 6 mesi.
  final DateTime? ojtInitial;

  int get counted {
    final o = other.length < p66MaxOtherDays ? other.length : p66MaxOtherDays;
    return maintenance.length + o;
  }

  bool get met => counted >= p66RequiredDays || ojtInitial != null;

  /// Ultimo giorno con il requisito se non si lavora più: quando esce dalla
  /// finestra la giornata che porta sotto la soglia, o 2 anni dall'OJT iniziale.
  DateTime? get expiry {
    DateTime? byDays;
    if (counted >= p66RequiredDays) {
      var m = maintenance.length, o = other.length;
      for (final d in [...maintenance, ...other]..sort()) {
        maintenance.contains(d) ? m-- : o--;
        if (m + (o < p66MaxOtherDays ? o : p66MaxOtherDays) < p66RequiredDays) {
          byDays = _plus2Years(d);
          break;
        }
      }
    }
    final byOjt = ojtInitial == null ? null : _plus2Years(ojtInitial!);
    if (byDays == null || byOjt == null) return byDays ?? byOjt;
    return byDays.isAfter(byOjt) ? byDays : byOjt;
  }

  /// Giornate per mese ('aaaa-mm'), in ordine.
  Map<String, int> get perMonth {
    final out = <String, int>{};
    for (final d in [...maintenance, ...other]..sort()) {
      final k = '${d.year}-${d.month.toString().padLeft(2, '0')}';
      out[k] = (out[k] ?? 0) + 1;
    }
    return out;
  }
}

/// Giornate P-66 di [userId] fino a [now]: un giorno per ogni giorno delle
/// attività su più giorni. I seminari NAM/MHF sono formazione da allievo:
/// vanno nel 20% (MdQ P4-02).
P66Days p66Days(
  String userId,
  Iterable<Map<String, dynamic>> maintenanceActs,
  Iterable<Map<String, dynamic>> usefulActs,
  DateTime now, {
  Iterable<Map<String, dynamic>> seminars = const [],
}) {
  final from = p66From(now), to = DateTime(now.year, now.month, now.day);
  final maint = <DateTime>{}, other = <DateTime>{};
  DateTime? ojt;
  void add(Set<DateTime> set, DateTime a, DateTime b) {
    for (var d = a; !d.isAfter(b); d = DateTime(d.year, d.month, d.day + 1)) {
      if (!d.isBefore(from) && !d.isAfter(to)) set.add(d);
    }
  }

  for (final a in maintenanceActs) {
    if (a['user_id'] != userId || a['is_validated'] != true) continue;
    if (isAnnexAlignmentRow(a)) continue;
    final end = _day(a['date_to'] ?? a['activity_date']);
    if (a['activity_type'] == 'OJT iniziale' &&
        !end.isBefore(from) &&
        (ojt == null || end.isAfter(ojt))) {
      ojt = end;
    }
    add(maint, _day(a['date_from'] ?? a['activity_date']), end);
  }
  for (final a in usefulActs) {
    if (a['user_id'] != userId || a['is_validated'] != true) continue;
    final d = _day(a['activity_date']);
    add(a['activity_kind'] == usefulMaintenanceKind ? maint : other, d, d);
  }
  for (final s in seminars) {
    final d = DateTime.tryParse(s['seminar_date'] as String? ?? '');
    if (s['user_id'] != userId || s['is_validated'] != true || d == null) {
      continue;
    }
    add(
      other,
      DateTime(d.year, d.month, d.day),
      DateTime(d.year, d.month, d.day),
    );
  }
  other.removeAll(maint);
  return P66Days(maint, other, ojt);
}

/// AMC 66.A.20(b)2: per ogni tipo (e categoria) l'esperienza dev'essere su
/// quel tipo. ponytail: basta una giornata validata nei 2 anni; tipi «simili»
/// non gestiti.
bool p66TypeExperience(
  Iterable<Map<String, dynamic>> maintenanceActs,
  String userId,
  Object? helicopterTypeId,
  Object? licenseTypeId,
  DateTime now,
) {
  final from = p66From(now);
  return maintenanceActs.any(
    (a) =>
        a['user_id'] == userId &&
        a['is_validated'] == true &&
        !isAnnexAlignmentRow(a) &&
        a['helicopter_type_id'] == helicopterTypeId &&
        catCovers(a['license_type_id'], licenseTypeId) &&
        !_day(a['date_to'] ?? a['activity_date']).isBefore(from),
  );
}

/// Scadenza P-66 della persona (giornate o OJT iniziale, NAM e MHF): null =
/// NO GO oggi.
DateTime? p66Expiry(P66Days days, DateTime? seminarExpiry, DateTime now) {
  final e = days.met ? days.expiry : null;
  if (e == null || seminarExpiry == null) return null;
  final first = e.isBefore(seminarExpiry) ? e : seminarExpiry;
  return first.isBefore(DateTime(now.year, now.month, now.day)) ? null : first;
}
