import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/app_constants.dart';
import '../models/activity_models.dart';
import '../services/activity_service.dart';
import '../services/currency_history.dart';
import '../services/hours_format.dart';
import '../services/user_service.dart';
import 'app_dropdown.dart';
import 'date_range_dialog.dart';
import 'form_parts.dart';
import 'hours_field.dart';

/// Modifica di un'attività (admin, o utente finché è in attesa): mostra
/// solo i campi passati e restituisce i campi JSON da salvare (null = annulla).
///
/// [details] sono le opzioni (privilegi, capacità TOB) dell'elicottero scelto.
/// [texts]: chiave JSON → (etichetta, valore iniziale).
/// [choices]: chiave JSON → (etichetta, valore iniziale, opzioni, più di
/// una): a chip, più scelte salvate separate da ', '.
Future<Map<String, dynamic>?> showActivityEditDialog(
  BuildContext context, {
  required String title,
  required DateTime date,
  String dateKey = 'activity_date',
  String? description,
  Map<int, String>? helicopters,
  int? helicopterId,
  bool helicopterOptional = false,
  String detailLabel = '',
  String? detailKey,
  Map<int?, String> Function(int heliId)? details,
  int? detailId,
  bool period = false,
  DateTime? from,
  DateTime? to,
  Map<String, (String, String?)> texts = const {},
  Map<String, (String, String?, List<String>, bool)> choices = const {},
  double? hours,
  bool poligono = false,
  Set<int> poligonoHelicopters = const {},
  String? type,
  List<String> types = const [],
  String typeKey = 'activity_type',
}) {
  final fmt = DateFormat('dd/MM/yyyy');
  final narrow = MediaQuery.sizeOf(context).width < 600;
  var heliId = helicopterId;
  var activityType = type;
  var detail = detailId;
  // ponytail: controller non disposti, il dialog li usa ancora durante
  // l'animazione di chiusura; il GC li raccoglie.
  final desc = TextEditingController(text: description ?? '');
  // 0 = da inserire (nuovo volo, TOB vecchi senza ore): campo vuoto.
  final hoursText = hours == null || hours == 0 ? '' : formatHours(hours);
  final hoursCtrl = TextEditingController(text: hoursText);
  final textCtrls = {
    for (final MapEntry(:key, value: (_, initial)) in texts.entries)
      key: TextEditingController(text: initial ?? ''),
  };
  final picked = {
    for (final MapEntry(:key, value: (_, initial, _, _)) in choices.entries)
      key: {...?initial?.split(', ')},
  };
  String? error;

  // Affiancati da PC, uno sotto l'altro su mobile (niente LayoutBuilder:
  // AlertDialog misura il contenuto con IntrinsicWidth).
  Widget line(List<Widget> children) => narrow
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: c),
            ],
          ],
        );

  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) {
        final detailOptions = heliId == null || details == null
            ? const <int?, String>{}
            : details(heliId!);
        if (!detailOptions.containsKey(detail)) detail = null;
        final showPoligono =
            hours != null && poligonoHelicopters.contains(heliId);
        if (!showPoligono) poligono = false;

        Widget dateField(
          String label,
          DateTime? value,
          void Function(DateTime? d) onChanged, {
          bool clearable = true,
        }) => LabeledField(
          label: label,
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(value == null ? '—' : fmt.format(value)),
                  onPressed: () async {
                    final d = await showDateDialog(
                      c,
                      label: label,
                      initialDate: value ?? date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (d != null) setD(() => onChanged(d));
                  },
                ),
              ),
              if (clearable && value != null)
                IconButton(
                  tooltip: 'Azzera',
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () => setD(() => onChanged(null)),
                ),
            ],
          ),
        );

        Widget dropdown<V>(
          String label,
          V value,
          Map<V, String> options,
          ValueChanged<V> onChanged,
        ) => LabeledField(
          label: label,
          child: AppDropdown<V>(
            key: ValueKey('$label$value${options.length}'),
            initialValue: value,
            hint: const Text('Seleziona'),
            items: [
              for (final MapEntry(:key, :value) in options.entries)
                DropdownMenuItem(
                  value: key,
                  child: Text(value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setD(() => onChanged(v as V)),
          ),
        );

        void save() {
          final f = from;
          final t = to;
          if (f != null && t != null && f.isAfter(t)) {
            setD(() => error = 'La data "Dal" è successiva ad "Al".');
            return;
          }
          if (detailKey != null &&
              detail == null &&
              !detailOptions.containsKey(null)) {
            setD(() => error = 'Seleziona: $detailLabel.');
            return;
          }
          final parsedHours = parseHours(hoursCtrl.text);
          if (hours != null && (parsedHours == null || parsedHours <= 0)) {
            setD(() => error = 'Ore di volo non valide.');
            return;
          }
          String? text(TextEditingController ctrl) =>
              ctrl.text.trim().isEmpty ? null : ctrl.text.trim();
          String? iso(DateTime? d) => d?.toIso8601String().split('T').first;
          Navigator.of(c).pop({
            dateKey: iso(date),
            if (period) ...{'date_from': iso(from), 'date_to': iso(to)},
            if (types.isNotEmpty) typeKey: activityType,
            if (helicopters != null) 'helicopter_type_id': heliId,
            ?detailKey: detail,
            // h:mm arrotonda al minuto: riscrive solo se l'admin ha cambiato
            if (hours != null && hoursCtrl.text != hoursText)
              'flight_hours': parsedHours,
            if (hours != null && poligonoHelicopters.isNotEmpty)
              'is_poligono': poligono,
            'description': text(desc),
            for (final MapEntry(:key, :value) in textCtrls.entries)
              key: text(value),
            for (final MapEntry(:key, value: (_, _, options, _))
                in choices.entries)
              key: picked[key]!.isEmpty
                  ? null
                  : options.where(picked[key]!.contains).join(', '),
          });
        }

        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  line([
                    dateField(
                      'Data attività',
                      date,
                      (d) => date = d ?? date,
                      clearable: false,
                    ),
                    if (period) ...[
                      dateField('Dal', from, (d) => from = d),
                      dateField('Al', to, (d) => to = d),
                    ],
                  ]),
                  if (types.isNotEmpty)
                    dropdown<String?>('Tipo', activityType, {
                      for (final t in types) t: t,
                    }, (v) => activityType = v),
                  if (helicopters != null)
                    line([
                      dropdown<int?>('Elicottero', heliId, {
                        if (helicopterOptional) null: 'Nessuno',
                        ...helicopters,
                      }, (v) => heliId = v),
                      if (detailKey != null)
                        dropdown<int?>(
                          detailLabel,
                          detail,
                          detailOptions,
                          (v) => detail = v,
                        ),
                    ]),
                  if (hours != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: HoursField(
                        controller: hoursCtrl,
                        label: 'Ore di volo',
                      ),
                    ),
                  if (showPoligono)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: poligono,
                      title: const Text('Attività a fuoco (Poligono)'),
                      onChanged: (v) => setD(() => poligono = v ?? false),
                    ),
                  LabeledField(
                    label: 'Descrizione',
                    child: TextField(controller: desc, maxLines: 3),
                  ),
                  if (textCtrls.isNotEmpty)
                    line([
                      for (final MapEntry(:key, :value) in textCtrls.entries)
                        LabeledField(
                          label: texts[key]!.$1,
                          child: TextField(controller: value),
                        ),
                    ]),
                  for (final MapEntry(:key, value: (label, _, options, multi))
                      in choices.entries)
                    LabeledField(
                      label: label,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final o in options)
                            FilterChip(
                              label: Text(o),
                              selected: picked[key]!.contains(o),
                              onSelected: (on) => setD(() {
                                if (!multi) picked[key]!.clear();
                                on
                                    ? picked[key]!.add(o)
                                    : picked[key]!.remove(o);
                              }),
                            ),
                        ],
                      ),
                    ),
                  if (error != null)
                    Text(
                      error!,
                      style: const TextStyle(color: AppColors.currencyExpired),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: const Text('Annulla'),
            ),
            FilledButton(onPressed: save, child: const Text('Salva')),
          ],
        );
      },
    ),
  );
}

// Modifica e salvataggio per tipo di attività (true = salvata). Le opzioni
// vengono dall'utente che l'ha inserita, più il valore attuale.

Future<bool> editMaintenanceActivity(
  BuildContext context,
  MaintenanceActivity a, {
  bool pendingOnly = false,
}) async {
  final users = UserService();
  final privileges = await users.getUserPrivileges(a.userId);
  final licenses = await users.getUserLicenses(a.userId);
  if (!context.mounted) return false;
  final fields = await showActivityEditDialog(
    context,
    title: 'Modifica manutenzione',
    date: a.activityDate,
    description: a.description,
    helicopters: {
      for (final l in licenses) l.helicopterTypeId: l.helicopterMds,
      for (final p in privileges) p.helicopterTypeId: p.helicopterMds,
      a.helicopterTypeId: a.helicopterMds,
    },
    helicopterId: a.helicopterTypeId,
    detailLabel: 'Privilegio',
    detailKey: 'privilege_type_id',
    details: (heli) => {
      for (final p in privileges.where(
        (p) =>
            p.helicopterTypeId == heli &&
            catCovers(p.licenseTypeId, a.licenseTypeId),
      ))
        p.privilegeTypeId: p.privilegeName,
      if (heli == a.helicopterTypeId && a.privilegeTypeId != null)
        a.privilegeTypeId: a.privilegeName,
    },
    detailId: a.privilegeTypeId,
    period: true,
    from: a.dateFrom,
    to: a.dateTo,
    // OJT: il tipo si corregge fra i tre (iniziale, ripristino, nuovo).
    type: a.activityType,
    types: ojtTypes.contains(a.activityType) ? ojtTypes : const [],
    texts: {
      'ordine_lavoro': ('Ordine di lavoro', a.ordineLavoro),
      'matricola_militare': ('Matricola militare', a.matricolaMilitare),
      'numero_corrozzella': ('N. carrozzella', a.numeroCorrozzella),
    },
    choices: {
      'livello': ('Linea o base', a.livello, maintenanceLevels, false),
      'ruolo': ('Ruolo', a.ruolo, maintenanceRoles, true),
    },
  );
  if (fields == null) return false;
  await ActivityService().updateMaintenanceActivity(
    a.id!,
    fields,
    pendingOnly: pendingOnly,
  );
  return true;
}

Future<bool> editFlightActivity(
  BuildContext context,
  FlightActivity a, {
  bool pendingOnly = false,
}) async {
  final crew = await UserService().getUserCrewAssignments(a.userId);
  if (!context.mounted) return false;
  final fields = await showActivityEditDialog(
    context,
    title: 'Modifica volo',
    date: a.activityDate,
    description: a.description,
    helicopters: {
      for (final c in crew)
        if (c.crewType != 'TOB') c.helicopterTypeId: c.helicopterMds,
      a.helicopterTypeId: a.helicopterMds,
    },
    helicopterId: a.helicopterTypeId,
    hours: a.flightHours,
    poligono: a.isPoligono,
    poligonoHelicopters: {
      for (final c in crew)
        if (c.crewType == 'MTB') c.helicopterTypeId,
      if (a.isPoligono) a.helicopterTypeId,
    },
    texts: {
      'numero_corrozzella': ('N. carrozzella', a.numeroCorrozzella),
      'matricola_militare': ('Matricola militare', a.matricolaMilitare),
    },
  );
  if (fields == null) return false;
  await ActivityService().updateFlightActivity(
    a.id!,
    fields,
    pendingOnly: pendingOnly,
  );
  return true;
}

Future<bool> editTobActivity(
  BuildContext context,
  TobActivity a, {
  bool pendingOnly = false,
}) async {
  final users = UserService();
  final crew = await users.getUserCrewAssignments(a.userId);
  final caps = await users.getUserTobCapabilities(a.userId);
  if (!context.mounted) return false;
  final fields = await showActivityEditDialog(
    context,
    title: 'Modifica TOB',
    date: a.activityDate,
    description: a.description,
    helicopters: {
      for (final c in crew)
        if (c.crewType == 'TOB') c.helicopterTypeId: c.helicopterMds,
      a.helicopterTypeId: a.helicopterMds,
    },
    helicopterId: a.helicopterTypeId,
    detailLabel: 'Capacità',
    detailKey: 'tob_capability_id',
    details: (heli) => {
      null: 'Volo base',
      for (final cap in caps.where((cap) => cap.helicopterTypeId == heli))
        cap.tobCapabilityId: cap.capabilityName,
      if (heli == a.helicopterTypeId) a.tobCapabilityId: a.capabilityName,
    },
    detailId: a.tobCapabilityId,
    hours: a.flightHours,
    texts: {
      'numero_corrozzella': ('N. carrozzella', a.numeroCorrozzella),
      'matricola_militare': ('Matricola militare', a.matricolaMilitare),
    },
  );
  if (fields == null) return false;
  await ActivityService().updateTobActivity(
    a.id!,
    fields,
    pendingOnly: pendingOnly,
  );
  return true;
}

// Inserimento admin per un utente (scheda della dashboard): stesso dialog,
// l'attività nasce già validata.

DateTime? _date(Map<String, dynamic> f, String key) =>
    f[key] == null ? null : DateTime.parse(f[key] as String);

Future<bool> insertMaintenanceActivity(
  BuildContext context,
  String userId,
  String adminId,
) async {
  final privileges = await UserService().getUserPrivileges(userId);
  if (!context.mounted) return false;
  final helis = {
    for (final p in privileges) p.helicopterTypeId: p.helicopterMds,
  };
  final f = await showActivityEditDialog(
    context,
    title: 'Nuova attività di manutenzione',
    date: DateTime.now(),
    helicopters: helis,
    helicopterId: helis.keys.firstOrNull,
    detailLabel: 'Privilegio',
    detailKey: 'privilege_type_id',
    details: (heli) => {
      for (final p in privileges.where((p) => p.helicopterTypeId == heli))
        p.privilegeTypeId: p.privilegeName,
    },
    period: true,
    texts: const {
      'ordine_lavoro': ('Ordine di lavoro', null),
      'matricola_militare': ('Matricola militare', null),
      'numero_corrozzella': ('N. carrozzella', null),
    },
    choices: const {
      'livello': ('Linea o base', null, maintenanceLevels, false),
      'ruolo': ('Ruolo', null, maintenanceRoles, true),
    },
  );
  final heli = f?['helicopter_type_id'] as int?;
  if (f == null || heli == null) return false;
  await ActivityService().addMaintenanceActivityValidated(
    MaintenanceActivity(
      userId: userId,
      helicopterTypeId: heli,
      privilegeTypeId: f['privilege_type_id'] as int?,
      activityDate: _date(f, 'activity_date')!,
      dateFrom: _date(f, 'date_from'),
      dateTo: _date(f, 'date_to'),
      description: f['description'] as String?,
      ordineLavoro: f['ordine_lavoro'] as String?,
      matricolaMilitare: f['matricola_militare'] as String?,
      numeroCorrozzella: f['numero_corrozzella'] as String?,
      livello: f['livello'] as String?,
      ruolo: f['ruolo'] as String?,
      submittedBy: adminId,
    ),
    adminId,
  );
  return true;
}

const _volo = -1;

/// Volo inserito dall'admin dalla scheda equipaggio, già validato: T e MTB
/// in `flight_acts`, TOB in `tob_acts` (capacità nulla = volo base).
Future<bool> insertFlight(
  BuildContext context,
  String userId,
  String adminId,
) async {
  final users = UserService();
  final crew = await users.getUserCrewAssignments(userId);
  final caps = await users.getUserTobCapabilities(userId);
  if (!context.mounted) return false;
  final helis = {for (final c in crew) c.helicopterTypeId: c.helicopterMds};
  bool has(int heli, String type) =>
      crew.any((c) => c.helicopterTypeId == heli && c.crewType == type);
  final f = await showActivityEditDialog(
    context,
    title: 'Nuovo volo',
    date: DateTime.now(),
    helicopters: helis,
    helicopterId: helis.keys.firstOrNull,
    detailLabel: 'Tipo',
    detailKey: 'kind',
    details: (heli) => {
      if (has(heli, 'T') || has(heli, 'MTB')) _volo: 'Volo',
      if (has(heli, 'TOB')) ...{
        null: 'TOB · volo base',
        for (final cap in caps.where((c) => c.helicopterTypeId == heli))
          cap.tobCapabilityId: 'TOB · ${cap.capabilityName}',
      },
    },
    // Volo se c'è T/MTB, altrimenti il dialog ripiega sul TOB volo base.
    detailId: _volo,
    hours: 0,
    poligonoHelicopters: {
      for (final c in crew)
        if (c.crewType == 'MTB') c.helicopterTypeId,
    },
    texts: const {
      'numero_corrozzella': ('N. carrozzella', null),
      'matricola_militare': ('Matricola militare', null),
    },
  );
  final heli = f?['helicopter_type_id'] as int?;
  if (f == null || heli == null) return false;
  final date = _date(f, 'activity_date')!;
  final hours = (f['flight_hours'] as num).toDouble();
  final desc = f['description'] as String?;
  final kind = f['kind'] as int?;
  final carr = f['numero_corrozzella'] as String?;
  final matricola = f['matricola_militare'] as String?;
  final acts = ActivityService();
  if (kind == _volo) {
    await acts.addFlightActivityValidated(
      FlightActivity(
        userId: userId,
        helicopterTypeId: heli,
        activityDate: date,
        flightHours: hours,
        description: desc,
        isPoligono: f['is_poligono'] == true,
        numeroCorrozzella: carr,
        matricolaMilitare: matricola,
        submittedBy: adminId,
      ),
      adminId,
    );
  } else {
    await acts.addTobActivityValidated(
      TobActivity(
        userId: userId,
        helicopterTypeId: heli,
        tobCapabilityId: kind,
        activityDate: date,
        flightHours: hours,
        description: desc,
        numeroCorrozzella: carr,
        matricolaMilitare: matricola,
        submittedBy: adminId,
      ),
      adminId,
    );
  }
  return true;
}

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

/// [type]: 'NAM', 'MHF' o 'NAM_MHF' (due seminari nella stessa data).
Future<bool> insertSeminar(
  BuildContext context,
  String userId,
  String adminId,
  String type,
) async {
  final f = await showActivityEditDialog(
    context,
    title: 'Seminario ${type.replaceAll('_', ' + ')}',
    date: DateTime.now(),
    dateKey: 'seminar_date',
  );
  if (f == null) return false;
  for (final t in type.split('_')) {
    await ActivityService().addSeminarActivityValidated(
      SeminarActivity(
        userId: userId,
        seminarType: t,
        seminarDate: _date(f, 'seminar_date')!,
        description: f['description'] as String?,
        submittedBy: adminId,
      ),
      adminId,
    );
  }
  return true;
}

Future<bool> editSeminarActivity(
  BuildContext context,
  SeminarActivity a, {
  bool pendingOnly = false,
}) async {
  final fields = await showActivityEditDialog(
    context,
    title: 'Modifica seminario',
    date: a.seminarDate,
    dateKey: 'seminar_date',
    description: a.description,
  );
  if (fields == null) return false;
  await ActivityService().updateSeminarActivity(
    a.id!,
    fields,
    pendingOnly: pendingOnly,
  );
  return true;
}

Future<bool> editUsefulActivity(
  BuildContext context,
  UsefulActivity a, {
  bool pendingOnly = false,
}) async {
  final users = UserService();
  final licenses = await users.getUserLicenses(a.userId);
  final privileges = await users.getUserPrivileges(a.userId);
  if (!context.mounted) return false;
  final helis = {
    for (final l in licenses) l.helicopterTypeId: l.helicopterMds,
    for (final p in privileges) p.helicopterTypeId: p.helicopterMds,
    if (a.helicopterTypeId != null) a.helicopterTypeId!: a.helicopterMds,
  };
  final fields = await showActivityEditDialog(
    context,
    title: 'Modifica attività utile',
    date: a.activityDate,
    description: a.description,
    type: usefulActivityKinds.contains(a.activityKind)
        ? a.activityKind
        : usefulActivityKinds.first,
    types: [
      ...usefulActivityKinds,
      if (!usefulActivityKinds.contains(a.activityKind)) a.activityKind,
    ],
    typeKey: 'activity_kind',
    helicopters: helis.isEmpty ? null : helis,
    helicopterId: a.helicopterTypeId,
    helicopterOptional: true,
  );
  if (fields == null) return false;
  await ActivityService().updateUsefulActivity(
    a.id!,
    fields,
    pendingOnly: pendingOnly,
  );
  return true;
}
