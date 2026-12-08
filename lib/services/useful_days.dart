import 'name_format.dart';
import '../models/activity_models.dart';

/// Riga del registro giornate lavorative utili (Allegato D-P3-02 del MdQ):
/// un tecnico in un giorno, con tutte le attività validate di quel giorno.
class UsefulDayRow {
  UsefulDayRow(this.day, this.userId, this.name, this.licenseNumber);

  final DateTime day;
  final String userId;
  final String name;
  final String licenseNumber;
  final qualifications = <String>{};
  final tasks = <String>{};
  final orders = <String>{};

  /// Giornata n. del tecnico nel registro: riparte da 1 per ognuno.
  int dayNumber = 0;
}

/// Righe importate dall'Annesso: riallineano la currency, non sono giornate
/// di lavoro e non vanno nel registro.
bool isAnnexAlignment(MaintenanceActivity a) =>
    (a.description ?? '').startsWith('Riallineamento currency');

/// Una riga per tecnico e giorno in [from, to] (date incluse), ordinate per
/// tecnico e data, con la giornata n. progressiva di ciascuno. Le attività su più giorni (`date_from`-`date_to`) danno una
/// giornata per ogni giorno, come il conteggio P-66.
List<UsefulDayRow> usefulDayRows(
  Iterable<MaintenanceActivity> activities,
  DateTime from,
  DateTime to, {
  Iterable<UsefulActivity> usefulActivities = const [],
}) {
  DateTime d(DateTime x) => DateTime(x.year, x.month, x.day);
  final start = d(from), end = d(to);
  final rows = <String, UsefulDayRow>{};
  UsefulDayRow rowFor(
    DateTime day,
    String userId,
    String name,
    String licenseNumber,
  ) => rows.putIfAbsent(
    '${day.toIso8601String()}|$userId',
    () => UsefulDayRow(day, userId, name, licenseNumber),
  );
  for (final a in activities) {
    if (!a.isValidated || isAnnexAlignment(a)) continue;
    // privilegeName = "Privilegio · Categoria" (categoria facoltativa).
    final parts = a.privilegeName.split(' · ');
    final qualification = [
      a.helicopterCode,
      if (parts.length > 1) parts[1],
    ].where((s) => s.isNotEmpty).join(' ');
    final desc = a.description?.trim() ?? '';
    final task = [
      desc.isNotEmpty ? desc : parts.first,
      if ((a.matricolaMilitare ?? '').trim().isNotEmpty)
        '(MM ${a.matricolaMilitare!.trim()})',
    ].where((s) => s.isNotEmpty).join(' ');
    for (
      var day = d(a.dateFrom ?? a.activityDate);
      !day.isAfter(d(a.dateTo ?? a.activityDate));
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      if (day.isBefore(start) || day.isAfter(end)) continue;
      final row = rowFor(day, a.userId, a.userFullName, a.userLicenza);
      if (qualification.isNotEmpty) row.qualifications.add(qualification);
      if (task.isNotEmpty) row.tasks.add(task);
      final order = a.ordineLavoro?.trim() ?? '';
      if (order.isNotEmpty) row.orders.add(order);
    }
  }
  for (final a in usefulActivities) {
    if (!a.isValidated) continue;
    final day = d(a.activityDate);
    if (day.isBefore(start) || day.isAfter(end)) continue;
    final row = rowFor(day, a.userId, a.userFullName, a.userLicenza);
    if (a.helicopterCode.isNotEmpty) row.qualifications.add(a.helicopterCode);
    final desc = a.description?.trim() ?? '';
    final task = desc.isNotEmpty ? '${a.activityKind}: $desc' : a.activityKind;
    if (task.isNotEmpty) row.tasks.add(task);
  }
  final list = rows.values.toList()
    ..sort((a, b) {
      final c = surnameFirst(a.name).compareTo(surnameFirst(b.name));
      if (c != 0) return c;
      final u = a.userId.compareTo(b.userId); // omonimi
      return u != 0 ? u : a.day.compareTo(b.day);
    });
  for (var i = 0; i < list.length; i++) {
    list[i].dayNumber = i > 0 && list[i - 1].userId == list[i].userId
        ? list[i - 1].dayNumber + 1
        : 1;
  }
  return list;
}
