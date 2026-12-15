import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/app_constants.dart';
import '../services/activity_service.dart';
import '../services/hours_format.dart';
import 'activity_edit_dialog.dart';

/// Tipi di attività, nello stesso ordine di `initialTab` e del ventaglio del +.
const activityTypes = [
  (
    icon: Icons.build_outlined,
    label: 'Manutenzione',
    disabled: 'Nessun privilegio manutentivo assegnato.',
  ),
  (
    icon: Icons.flight,
    label: 'Volo',
    disabled: 'Nessuna abilitazione equipaggio T o MTB assegnata.',
  ),
  (
    icon: Icons.groups_outlined,
    label: 'TOB',
    disabled: 'Nessuna abilitazione equipaggio TOB assegnata.',
  ),
  (
    icon: Icons.school_outlined,
    label: 'Seminario',
    disabled: 'Nessun privilegio manutentivo assegnato.',
  ),
  (icon: Icons.menu_book_outlined, label: 'Altro', disabled: ''),
];

/// Attività dell'utente come la mostrano inserimento e «Le mie attività».
/// [type] = indice in [activityTypes].
class SentActivity {
  const SentActivity(
    this.type,
    this.id,
    this.date,
    this.title,
    this.lines,
    this.validated,
    this.edit,
    this.delete,
  );

  final int type;
  final int id;
  final DateTime date;
  final String title;
  final List<String> lines;
  final bool validated;
  final Future<bool> Function() edit;
  final Future<void> Function() delete;
}

/// Attività dell'utente, la più recente prima; [type] e [ids] filtrano.
Future<List<SentActivity>> loadSentActivities(
  BuildContext context,
  String userId, {
  int? type,
  List<int>? ids,
}) async {
  final service = ActivityService();
  final df = DateFormat('EEEE d MMMM yyyy', 'it');
  final short = DateFormat('d/M/yyyy');
  String? text(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
  bool want(int t, int? id) =>
      (type == null || type == t) && (ids == null || ids.contains(id));
  String? machine(String? carr, String? mm) => text(carr) == null
      ? null
      : 'Carrozzella $carr${text(mm) != null ? ' · $mm' : ''}';
  final rows = <SentActivity>[
    if (type == null || type == 0)
      for (final a in await service.getUserMaintenanceActivities(userId))
        if (want(0, a.id))
          SentActivity(
            0,
            a.id!,
            a.activityDate,
            '${a.helicopterMds} · ${a.privilegeName}',
            [
              a.dateFrom != null && a.dateTo != null
                  ? 'Dal ${short.format(a.dateFrom!)} al ${short.format(a.dateTo!)}'
                  : df.format(a.activityDate),
              ?a.amcLabel,
              if (text(a.ordineLavoro) != null)
                'Ordine di lavoro ${a.ordineLavoro}',
              ?machine(a.numeroCorrozzella, a.matricolaMilitare),
              ?text(a.description),
            ],
            a.isValidated,
            () => editMaintenanceActivity(context, a, pendingOnly: true),
            () => service.deleteMaintenanceActivity(a.id!),
          ),
    if (type == null || type == 1)
      for (final a in await service.getUserFlightActivities(userId))
        if (want(1, a.id))
          SentActivity(
            1,
            a.id!,
            a.activityDate,
            '${a.helicopterMds} · ${describeHours(a.flightHours)}',
            [
              df.format(a.activityDate),
              if (a.isPoligono) 'Poligono',
              ?machine(a.numeroCorrozzella, a.matricolaMilitare),
              ?text(a.description),
            ],
            a.isValidated,
            () => editFlightActivity(context, a, pendingOnly: true),
            () => service.deleteFlightActivity(a.id!),
          ),
    if (type == null || type == 2)
      for (final a in await service.getUserTobActivities(userId))
        if (want(2, a.id))
          SentActivity(
            2,
            a.id!,
            a.activityDate,
            '${a.helicopterMds} · ${describeHours(a.flightHours)}',
            [
              df.format(a.activityDate),
              text(a.capabilityName) ?? 'Volo base TOB',
              ?machine(a.numeroCorrozzella, a.matricolaMilitare),
              ?text(a.description),
            ],
            a.isValidated,
            () => editTobActivity(context, a, pendingOnly: true),
            () => service.deleteTobActivity(a.id!),
          ),
    if (type == null || type == 3)
      for (final a in await service.getUserSeminarActivities(userId))
        if (want(3, a.id))
          SentActivity(
            3,
            a.id!,
            a.seminarDate,
            'Seminario NAM e MHF',
            [df.format(a.seminarDate), ?text(a.description)],
            a.isValidated,
            () => editSeminarActivity(context, a, pendingOnly: true),
            () => service.deleteSeminarActivity(a.id!),
          ),
    if (type == null || type == 4)
      for (final a in await service.getUserUsefulActivities(userId))
        if (want(4, a.id))
          SentActivity(
            4,
            a.id!,
            a.activityDate,
            a.activityKind,
            [
              df.format(a.activityDate),
              if (text(a.helicopterMds) != null) a.helicopterMds,
              ?text(a.description),
            ],
            a.isValidated,
            () => editUsefulActivity(context, a, pendingOnly: true),
            () => service.deleteUsefulActivity(a.id!),
          ),
  ];
  return rows..sort((a, b) => b.date.compareTo(a.date));
}

/// Modifica finché non è validata (ricontrollato al salvataggio): messaggio
/// da mostrare, null se annullata.
Future<String?> editSent(SentActivity s) async {
  try {
    return await s.edit() ? 'Attività modificata.' : null;
  } catch (e) {
    return e.toString().replaceFirst('Exception: ', '');
  }
}

/// Eliminazione con conferma: messaggio da mostrare, null se annullata.
Future<String?> deleteSent(BuildContext context, SentActivity s) async {
  if (!await confirmAction(
    context,
    'Eliminare l\'attività?',
    s.title,
    'Elimina',
  )) {
    return null;
  }
  await s.delete();
  return 'Attività eliminata.';
}

Widget sectionHeading(String title, String sub) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: AppColors.textPrimary,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        sub,
        style: const TextStyle(
          fontSize: 14,
          color: AppColors.textSecondary,
          height: 1.35,
        ),
      ),
    ],
  ),
);

class SentActivityCard extends StatelessWidget {
  const SentActivityCard({
    super.key,
    required this.sent,
    this.onEdit,
    this.onDelete,
  });

  final SentActivity sent;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final statusColor = sent.validated
        ? AppColors.currencyValid
        : AppColors.currencyWarning;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(AppColors.surface, AppColors.surfaceVariant, 0.45)!,
            AppColors.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                activityTypes[sent.type].icon,
                size: 17,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  activityTypes[sent.type].label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              Icon(Icons.circle, size: 8, color: statusColor),
              const SizedBox(width: 6),
              Text(
                sent.validated ? 'VALIDATA' : 'IN ATTESA',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: statusColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            sent.title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: AppColors.textPrimary,
            ),
          ),
          for (final l in sent.lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l,
                style: const TextStyle(
                  fontSize: 15,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ),
          if (!sent.validated && (onEdit != null || onDelete != null)) ...[
            const Padding(
              padding: EdgeInsets.only(top: 14, bottom: 12),
              child: Divider(height: 1, color: AppColors.divider),
            ),
            Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: OutlinedButton.icon(
                      onPressed: onEdit,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      label: const Text(
                        'Modifica',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: OutlinedButton.icon(
                      onPressed: onDelete,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: BorderSide(
                          color: AppColors.currencyExpired.withValues(
                            alpha: 0.6,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      label: const Text(
                        'Elimina',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
