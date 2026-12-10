import '../models/activity_models.dart';
import '../models/user_models.dart';
import 'currency_history.dart';
import 'gh_db_service.dart';

enum P66Status { go, warning, noGo }

/// Stato P-66 di un tecnico: giornate e seminari, regole in `currency_rules.dart`.
class P66UserData {
  const P66UserData({
    required this.days,
    required this.status,
    required this.missingSeminars,
    required this.statusReason,
    this.expiry,
    this.lastActivityDate,
  });

  final P66Days days;
  final P66Status status;
  final List<String> missingSeminars;
  final String statusReason;

  /// Primo giorno senza requisito se non si lavora più (null = già NO GO).
  final DateTime? expiry;
  final DateTime? lastActivityDate;

  bool get hasRequiredSeminars => missingSeminars.isEmpty;

  /// Stato P-66 come currency, per la dashboard privilegi col criterio P-66.
  CurrencyStatus get asCurrency => CurrencyStatus(
    status: switch (status) {
      P66Status.go => CurrencyStatusEnum.valid,
      P66Status.warning => CurrencyStatusEnum.warning,
      P66Status.noGo => CurrencyStatusEnum.expired,
    },
    lastActivityDate: lastActivityDate,
    expiryDate: expiry,
    label:
        'P-66 — ${days.counted}/$p66RequiredDays giornate negli ultimi 24 mesi · $statusReason',
  );
}

class P66Service {
  final _db = GhDbService();

  P66UserData forUser(UserProfile user) {
    final now = DateTime.now();
    final days = p66Days(
      user.id,
      _db.maintenanceActs,
      _db.usefulActs,
      now,
      seminars: _db.seminars,
    );
    final byType =
        seminarTypeExpiries(
          _db.seminars.where((s) => s['user_id'] == user.id),
        )[user.id] ??
        const {};
    final today = DateTime(now.year, now.month, now.day);
    final missing = [
      for (final t in const ['NAM', 'MHF'])
        if (byType[t] == null || byType[t]!.isBefore(today)) t,
    ];
    final status =
        (!days.met && days.counted < p66WarningDays) || missing.isNotEmpty
        ? P66Status.noGo
        : days.met
        ? P66Status.go
        : P66Status.warning;
    final reasons = [
      if (days.ojtInitial case final o? when days.counted < p66RequiredDays)
        'OJT iniziale del ${o.day}/${o.month}/${o.year}: 6 mesi non ancora '
            'dovuti (GM 66.A.20(b)2)',
      if (!days.met)
        'Giornate utili insufficienti (${days.counted}/$p66RequiredDays)',
      if (missing.isNotEmpty) 'Seminari mancanti: ${missing.join(', ')}',
    ];
    return P66UserData(
      days: days,
      status: status,
      missingSeminars: missing,
      statusReason: reasons.isEmpty
          ? 'Requisiti completi'
          : reasons.join(' · '),
      expiry: p66Expiry(
        days,
        byType.length == 2
            ? byType.values.reduce((a, b) => a.isBefore(b) ? a : b)
            : null,
        now,
      ),
      lastActivityDate: () {
        final all = [...days.maintenance, ...days.other]..sort();
        return all.isEmpty ? null : all.last;
      }(),
    );
  }
}
