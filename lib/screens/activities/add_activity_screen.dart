import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/activity_edit_dialog.dart';
import '../../providers/auth_provider.dart';
import '../../constants/app_constants.dart';
import '../../models/activity_models.dart';
import '../../models/user_models.dart';
import '../../services/activity_service.dart';
import '../../services/currency_history.dart';
import '../../services/gh_db_service.dart';
import '../../services/hours_format.dart';
import '../../widgets/easy_input.dart';
import '../../widgets/form_parts.dart';

/// Tipi di attività, nello stesso ordine di `initialTab`.
const _types = [
  (
    icon: Icons.build_outlined,
    label: 'Manutenzione',
    title: 'Attività manutentiva',
    hint: 'Lavoro eseguito su un elicottero per cui hai il privilegio.',
    disabled: 'Nessun privilegio manutentivo assegnato.',
  ),
  (
    icon: Icons.flight,
    label: 'Volo',
    title: 'Attività di volo',
    hint: 'Ore di volo come equipaggio T o MTB.',
    disabled: 'Nessuna abilitazione equipaggio T o MTB assegnata.',
  ),
  (
    icon: Icons.groups_outlined,
    label: 'TOB',
    title: 'Attività TOB',
    hint:
        'Volo come equipaggio TOB, con o senza capacità aggiuntiva. Le ore contano anche per le 3 ore a semestre.',
    disabled: 'Nessuna abilitazione equipaggio TOB assegnata.',
  ),
  (
    icon: Icons.school_outlined,
    label: 'Seminario',
    title: 'Aggiornamento Seminario NAM e MHF',
    hint:
        'Inserisci la partecipazione al seminario biennale di Normativa Aeronautica Militare (NAM) e Military Human Factor (MHF) come da AER P 2005.',
    disabled: 'Nessun privilegio manutentivo assegnato.',
  ),
  (
    icon: Icons.menu_book_outlined,
    label: 'Altro',
    title: 'Altra attività tecnica',
    hint:
        'Studio manuali, ricambi, PCPA, documentazione, equipaggiamenti di missione: non serve un privilegio. Conta come giornata utile per i 6 mesi in 2 anni (P-66), non per la currency dei privilegi.',
    disabled: '',
  ),
];

/// Chiave `type` di `/activities/my` per ogni tab: dopo l'invio si resta sul tipo inserito.
const _typeKeys = ['maintenance', 'flight', 'tob', 'seminar', 'useful'];

class AddActivityScreen extends ConsumerStatefulWidget {
  const AddActivityScreen({super.key, this.initialTab});

  /// 0 manutenzione, 1 volo, 2 TOB, 3 seminario, 4 altro; null = pagina
  /// d'ingresso con la fila dei tipi, altrimenti si parte subito coi passi.
  final int? initialTab;

  @override
  ConsumerState<AddActivityScreen> createState() => _AddActivityScreenState();
}

class _AddActivityScreenState extends ConsumerState<AddActivityScreen> {
  final _service = ActivityService();
  final _maintenanceDescCtrl = TextEditingController();
  final _flightDescCtrl = TextEditingController();
  final _tobDescCtrl = TextEditingController();
  final _seminarDescCtrl = TextEditingController();
  final _usefulDescCtrl = TextEditingController();
  final _flightHoursCtrl = TextEditingController();
  final _tobHoursCtrl = TextEditingController();

  late int _type = (widget.initialTab ?? 0).clamp(0, 4);

  // Ingresso (fila dei tipi) → passi a tutto schermo → riepilogo dopo l'invio
  // (richiesta 08/12: tecnici anziani, una domanda per schermata).
  late bool _running = widget.initialTab != null;
  int _step = 0;
  Future<List<_Sent>>? _sent;

  int? _maintenanceHelicopterId;
  Set<int> _maintenancePrivilegeIds = {};
  // Categoria (B1.3/B2) solo con più licenze sull'elicottero.
  int? _maintenanceLicenseId;
  bool _maintenanceNeedsLicense = false;
  DateTime _maintenanceDate = DateTime.now();
  bool _maintenanceIsWorkOrder = false;
  DateTime? _maintenanceDateFrom;
  DateTime? _maintenanceDateTo;
  final _maintenanceMatricolaCtrl = TextEditingController();
  final _maintenanceNumCarrCtrl = TextEditingController();
  final _maintenanceOrdLavCtrl = TextEditingController();

  int? _flightHelicopterId;
  DateTime _flightDate = DateTime.now();
  bool _flightIsPoligono = false;

  int? _tobHelicopterId;
  int? _tobCapabilityId;
  DateTime _tobDate = DateTime.now();
  DateTime _seminarDate = DateTime.now();
  String? _usefulKind;
  DateTime _usefulDate = DateTime.now();
  int? _usefulHelicopterId;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Ore (rotelle) e numero dell'ordine di lavoro: «Avanti» si riaccende.
    for (final c in [_flightHoursCtrl, _tobHoursCtrl, _maintenanceOrdLavCtrl]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _maintenanceDescCtrl.dispose();
    _maintenanceMatricolaCtrl.dispose();
    _maintenanceNumCarrCtrl.dispose();
    _maintenanceOrdLavCtrl.dispose();
    _flightDescCtrl.dispose();
    _tobDescCtrl.dispose();
    _seminarDescCtrl.dispose();
    _usefulDescCtrl.dispose();
    _flightHoursCtrl.dispose();
    _tobHoursCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitMaintenance(UserProfile user) async {
    if (_maintenanceHelicopterId == null) {
      _showMessage('Seleziona l\'elicottero.');
      return;
    }
    if (_maintenanceNeedsLicense && _maintenanceLicenseId == null) {
      _showMessage('Seleziona la categoria (B1.3 / B2).');
      return;
    }
    if (_maintenancePrivilegeIds.isEmpty) {
      _showMessage('Seleziona almeno un privilegio esercitato.');
      return;
    }
    if (_maintenanceIsWorkOrder) {
      if (_maintenanceDateFrom == null || _maintenanceDateTo == null) {
        _showMessage(
          'Inserisci entrambe le date (Dal / Al) per l\'ordine di lavoro.',
        );
        return;
      }
      if (_maintenanceDateTo!.isBefore(_maintenanceDateFrom!)) {
        _showMessage('La data "Al" deve essere successiva alla data "Dal".');
        return;
      }
      if (_maintenanceOrdLavCtrl.text.trim().isEmpty) {
        _showMessage('Inserisci il numero ordine di lavoro.');
        return;
      }
    }
    setState(() => _saving = true);
    try {
      // Un'attività per privilegio: la currency è calcolata per privilegio.
      final ids = <int>[];
      for (final privilegeId in _maintenancePrivilegeIds) {
        ids.add(
          await _service.addMaintenanceActivity(
            MaintenanceActivity(
              userId: user.id,
              helicopterTypeId: _maintenanceHelicopterId!,
              privilegeTypeId: privilegeId,
              licenseTypeId: _maintenanceLicenseId,
              activityDate: _maintenanceIsWorkOrder
                  ? (_maintenanceDateTo ?? _maintenanceDate)
                  : _maintenanceDate,
              dateFrom: _maintenanceIsWorkOrder ? _maintenanceDateFrom : null,
              dateTo: _maintenanceIsWorkOrder ? _maintenanceDateTo : null,
              description: _maintenanceDescCtrl.text.trim().isEmpty
                  ? null
                  : _maintenanceDescCtrl.text.trim(),
              activityType: null,
              matricolaMilitare: _maintenanceMatricolaCtrl.text.trim().isEmpty
                  ? null
                  : _maintenanceMatricolaCtrl.text.trim(),
              numeroCorrozzella: _maintenanceNumCarrCtrl.text.trim().isEmpty
                  ? null
                  : _maintenanceNumCarrCtrl.text.trim(),
              ordineLavoro: _maintenanceOrdLavCtrl.text.trim().isEmpty
                  ? null
                  : _maintenanceOrdLavCtrl.text.trim(),
              submittedBy: user.id,
            ),
          ),
        );
      }
      _finishSubmit(ids);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
      }
      _showMessage(e.toString());
    }
  }

  /// Stesso giorno, elicottero e ore di un volo già inviato: quasi sempre un
  /// doppio invio (un tecnico ha reinviato lo stesso volo 3 volte).
  Future<bool> _confirmIfDuplicate(
    Iterable<({DateTime date, int heli, double hours})> sent,
    DateTime date,
    int heli,
    double hours,
  ) async =>
      !sent.any(
        (a) =>
            DateUtils.isSameDay(a.date, date) &&
            a.heli == heli &&
            a.hours == hours,
      ) ||
      await confirmAction(
        context,
        'Volo già inviato',
        'Hai già inviato un volo con la stessa data, elicottero e ore. '
            'Inviarlo di nuovo?',
        'Invia di nuovo',
      );

  Future<void> _submitFlight(UserProfile user) async {
    final hours = parseHours(_flightHoursCtrl.text);
    if (_flightHelicopterId == null || hours == null || hours <= 0) {
      _showMessage("Scegli l'elicottero e le ore di volo.");
      return;
    }
    final sent = await _service.getUserFlightActivities(user.id);
    if (!await _confirmIfDuplicate(
      sent.map(
        (a) => (
          date: a.activityDate,
          heli: a.helicopterTypeId,
          hours: a.flightHours,
        ),
      ),
      _flightDate,
      _flightHelicopterId!,
      hours,
    )) {
      return;
    }
    setState(() => _saving = true);
    try {
      final id = await _service.addFlightActivity(
        FlightActivity(
          userId: user.id,
          helicopterTypeId: _flightHelicopterId!,
          activityDate: _flightDate,
          flightHours: hours,
          description: _flightDescCtrl.text.trim().isEmpty
              ? null
              : _flightDescCtrl.text.trim(),
          isPoligono: _flightIsPoligono,
          submittedBy: user.id,
        ),
      );
      _finishSubmit([id]);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
      }
      _showMessage(e.toString());
    }
  }

  Future<void> _submitTob(UserProfile user) async {
    final hours = parseHours(_tobHoursCtrl.text);
    if (_tobHelicopterId == null || hours == null || hours <= 0) {
      _showMessage("Scegli l'elicottero e le ore di volo.");
      return;
    }
    final description = _tobDescCtrl.text.trim().isEmpty
        ? null
        : _tobDescCtrl.text.trim();
    final sent = await _service.getUserTobActivities(user.id);
    if (!await _confirmIfDuplicate(
      sent
          .where((a) => a.tobCapabilityId == _tobCapabilityId)
          .map(
            (a) => (
              date: a.activityDate,
              heli: a.helicopterTypeId,
              hours: a.flightHours,
            ),
          ),
      _tobDate,
      _tobHelicopterId!,
      hours,
    )) {
      return;
    }
    setState(() => _saving = true);
    try {
      // Senza capacità = volo base TOB: resta tra le attività TOB.
      final id = await _service.addTobActivity(
        TobActivity(
          userId: user.id,
          helicopterTypeId: _tobHelicopterId!,
          tobCapabilityId: _tobCapabilityId,
          activityDate: _tobDate,
          flightHours: hours,
          description: description,
          submittedBy: user.id,
        ),
      );
      _finishSubmit([id]);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
      }
      _showMessage(e.toString());
    }
  }

  Future<void> _submitSeminar(UserProfile user) async {
    setState(() => _saving = true);
    try {
      final id = await _service.addSeminarActivity(
        SeminarActivity(
          userId: user.id,
          seminarType: 'NAM_MHF',
          seminarDate: _seminarDate,
          description: _seminarDescCtrl.text.trim().isEmpty
              ? null
              : _seminarDescCtrl.text.trim(),
          submittedBy: user.id,
        ),
      );
      _finishSubmit([id]);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      _showMessage(e.toString());
    }
  }

  Future<void> _submitUseful(UserProfile user) async {
    if (_usefulKind == null) {
      _showMessage('Seleziona il tipo di attività.');
      return;
    }
    setState(() => _saving = true);
    try {
      final id = await _service.addUsefulActivity(
        UsefulActivity(
          userId: user.id,
          activityKind: _usefulKind!,
          activityDate: _usefulDate,
          helicopterTypeId: _usefulHelicopterId,
          description: _usefulDescCtrl.text.trim().isEmpty
              ? null
              : _usefulDescCtrl.text.trim(),
          submittedBy: user.id,
        ),
      );
      _finishSubmit([id]);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      _showMessage(e.toString());
    }
  }

  /// Dopo l'invio: riepilogo delle righe appena create, campi puliti per
  /// «Aggiungi un'altra» (elicottero e privilegi restano scelti).
  void _finishSubmit(List<int> ids) {
    if (!mounted) return;
    final now = DateTime.now();
    setState(() {
      _saving = false;
      _running = false;
      _step = 0;
      _sent = _loadSent(_type, ids);
      _maintenanceDate = _flightDate = _tobDate = _seminarDate = _usefulDate =
          now;
      _maintenanceIsWorkOrder = false;
      _maintenanceDateFrom = null;
      _maintenanceDateTo = null;
      _flightIsPoligono = false;
      _usefulKind = null;
      _usefulHelicopterId = null;
    });
    _maintenanceDescCtrl.clear();
    _maintenanceMatricolaCtrl.clear();
    _maintenanceNumCarrCtrl.clear();
    _maintenanceOrdLavCtrl.clear();
    _flightDescCtrl.clear();
    _tobDescCtrl.clear();
    _usefulDescCtrl.clear();
    _seminarDescCtrl.clear();
    _flightHoursCtrl.clear();
    _tobHoursCtrl.clear();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Selezione ancora valida, altrimenti l'unica opzione disponibile o null.
  static int? _keepOrOnly(int? current, Iterable<int> ids) =>
      ids.contains(current) ? current : (ids.length == 1 ? ids.first : null);

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final user = auth.userProfile;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final enabled = [
      auth.privileges.isNotEmpty,
      auth.hasTCrew || auth.hasMdbCrew,
      auth.hasTobCrew,
      auth.privileges.isNotEmpty,
      true,
    ];
    // Tipo richiesto non abilitato: si apre il primo abilitato.
    final type = enabled[_type] ? _type : enabled.indexOf(true);

    final maintenancePrivileges = auth.privileges;
    final maintenanceHelicopters = _uniqueHelicoptersFromPrivileges(
      maintenancePrivileges,
    );
    final tCrewAssignments = auth.crewAssignments
        .where((item) => item.crewType == 'T')
        .toList();
    final mdbCrewAssignments = auth.crewAssignments
        .where((item) => item.crewType == 'MTB')
        .toList();
    final tobCrewAssignments = auth.crewAssignments
        .where((item) => item.crewType == 'TOB')
        .toList();
    final flightHelicopters = _uniqueCrewHelicopters([
      ...tCrewAssignments,
      ...mdbCrewAssignments,
    ]);
    final tobHelicopters = _uniqueCrewHelicopters(tobCrewAssignments);
    final mdbHelicopterIds = mdbCrewAssignments
        .map((item) => item.helicopterTypeId)
        .toSet();

    // ponytail: stato normalizzato qui, idempotente e senza setState. Un solo
    // elicottero/capacità = selezionato in automatico; una selezione che non
    // vale più per l'elicottero scelto viene azzerata (prima restava appesa e
    // finiva nell'invio pur non essendo mostrata).
    _maintenanceHelicopterId = _keepOrOnly(
      _maintenanceHelicopterId,
      maintenanceHelicopters.map((item) => item.id),
    );
    final maintenanceCats = [
      for (final l in auth.licenses)
        if (l.helicopterTypeId == _maintenanceHelicopterId)
          _HelicopterOption(
            id: l.licenseTypeId,
            code: l.licenseCode,
            name: l.licenseCode,
          ),
    ];
    _maintenanceNeedsLicense = maintenanceCats.length > 1;
    _maintenanceLicenseId = _maintenanceNeedsLicense
        ? _keepOrOnly(
            _maintenanceLicenseId,
            maintenanceCats.map((item) => item.id),
          )
        : null;
    // Privilegi della categoria scelta (righe senza categoria = tutte).
    final filteredPrivileges = <int, String>{
      if (!_maintenanceNeedsLicense || _maintenanceLicenseId != null)
        for (final item in maintenancePrivileges)
          if (item.helicopterTypeId == _maintenanceHelicopterId &&
              catCovers(item.licenseTypeId, _maintenanceLicenseId))
            item.privilegeTypeId: item.privilegeName,
    };
    _maintenancePrivilegeIds.retainWhere(filteredPrivileges.containsKey);
    if (filteredPrivileges.length == 1) {
      _maintenancePrivilegeIds = {filteredPrivileges.keys.single};
    }
    _flightHelicopterId = _keepOrOnly(
      _flightHelicopterId,
      flightHelicopters.map((item) => item.id),
    );
    final isMdbFlightHelicopter = mdbHelicopterIds.contains(
      _flightHelicopterId,
    );
    if (!isMdbFlightHelicopter) _flightIsPoligono = false;
    _tobHelicopterId = _keepOrOnly(
      _tobHelicopterId,
      tobHelicopters.map((item) => item.id),
    );
    final filteredCapabilities = auth.tobCapabilities
        .where((item) => item.helicopterTypeId == _tobHelicopterId)
        .toList();
    // Capacità facoltativa: null = solo volo base TOB, niente auto-selezione.
    if (!filteredCapabilities.any(
      (c) => c.tobCapabilityId == _tobCapabilityId,
    )) {
      _tobCapabilityId = null;
    }
    final usefulHelicopters = <int, _HelicopterOption>{
      for (final l in auth.licenses)
        l.helicopterTypeId: _HelicopterOption(
          id: l.helicopterTypeId,
          code: l.helicopterCode,
          name: l.helicopterName,
        ),
      for (final p in auth.privileges)
        p.helicopterTypeId: _HelicopterOption(
          id: p.helicopterTypeId,
          code: p.helicopterCode,
          name: p.helicopterName,
        ),
    }.values.toList()..sort((a, b) => a.code.compareTo(b.code));
    if (!usefulHelicopters.any((h) => h.id == _usefulHelicopterId)) {
      _usefulHelicopterId = null;
    }

    _type = type;
    final aircraft = [
      for (final a in GhDbService().aircraft)
        if (a['helicopter_type_id'] == _maintenanceHelicopterId) a,
    ];
    // Carrozzelle da Situazione Flotta (aves-data aircraft.json, admin in
    // Impostazioni): la matricola viene da sola; fuori elenco si scrive a mano.
    final carr = _maintenanceNumCarrCtrl.text.trim();
    final listed = aircraft
        .where((a) => '${a['carrozzella']}' == carr)
        .firstOrNull;

    // Scelta singola: si passa da soli alla domanda dopo.
    void pick(VoidCallback change) => setState(() {
      change();
      _step++;
    });
    Widget choices(
      List<_HelicopterOption> options,
      int? selected,
      ValueSetter<int> set,
    ) => BigChoices(
      columns: 1,
      children: [
        for (final o in options)
          BigChoice(
            label: o.name,
            selected: o.id == selected,
            onTap: () => pick(() => set(o.id)),
          ),
      ],
    );
    Widget note(TextEditingController c, {String? hint}) => TextField(
      controller: c,
      minLines: 3,
      maxLines: 6,
      style: const TextStyle(fontSize: 18),
      decoration: InputDecoration(hintText: hint ?? 'Scrivi qui'),
    );
    Widget day(DateTime? date, ValueSetter<DateTime> set, {bool next = true}) =>
        DayPicker(
          date: date,
          onChanged: (d) => next ? pick(() => set(d)) : setState(() => set(d)),
        );
    const muted = TextStyle(fontSize: 16, color: AppColors.textSecondary);
    _Step heliStep(
      List<_HelicopterOption> options,
      int? id,
      ValueSetter<int> set,
    ) => _Step(
      'Su quale elicottero?',
      [choices(options, id, set)],
      skip: options.length == 1,
      ready: id != null,
    );
    final olReady =
        _maintenanceDateFrom != null &&
        _maintenanceDateTo != null &&
        !_maintenanceDateTo!.isBefore(_maintenanceDateFrom!) &&
        _maintenanceOrdLavCtrl.text.trim().isNotEmpty;
    final flightMin = parseHours(_flightHoursCtrl.text) ?? 0;
    final tobMin = parseHours(_tobHoursCtrl.text) ?? 0;

    final steps = switch (type) {
      0 => <_Step>[
        heliStep(
          maintenanceHelicopters,
          _maintenanceHelicopterId,
          (id) => _maintenanceHelicopterId = id,
        ),
        if (_maintenanceNeedsLicense)
          _Step('Con quale categoria?', ready: _maintenanceLicenseId != null, [
            choices(
              maintenanceCats,
              _maintenanceLicenseId,
              (id) => _maintenanceLicenseId = id,
            ),
          ]),
        _Step(
          'Quali privilegi hai esercitato?',
          skip: filteredPrivileges.length == 1,
          ready: _maintenancePrivilegeIds.isNotEmpty,
          [
            if (filteredPrivileges.isEmpty)
              const Text(
                'Nessun privilegio assegnato su questo elicottero.',
                style: muted,
              )
            else ...[
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text('Puoi toccarne più di uno.', style: muted),
              ),
              BigChoices(
                columns: 1,
                children: [
                  for (final e in filteredPrivileges.entries)
                    BigChoice(
                      label: e.value,
                      selected: _maintenancePrivilegeIds.contains(e.key),
                      onTap: () => setState(() {
                        _maintenancePrivilegeIds = {
                          ..._maintenancePrivilegeIds,
                        };
                        if (!_maintenancePrivilegeIds.remove(e.key)) {
                          _maintenancePrivilegeIds.add(e.key);
                        }
                      }),
                    ),
                ],
              ),
            ],
          ],
        ),
        _Step('Un giorno solo o un ordine di lavoro?', [
          BigChoices(
            columns: 1,
            children: [
              BigChoice(
                label: 'Un giorno solo',
                selected: !_maintenanceIsWorkOrder,
                onTap: () => pick(() {
                  _maintenanceIsWorkOrder = false;
                  _maintenanceDateFrom = null;
                  _maintenanceDateTo = null;
                  _maintenanceOrdLavCtrl.clear();
                }),
              ),
              BigChoice(
                label: 'Ordine di lavoro',
                sub: 'più giorni, con il numero dell\'ordine',
                selected: _maintenanceIsWorkOrder,
                onTap: () => pick(() => _maintenanceIsWorkOrder = true),
              ),
            ],
          ),
        ]),
        if (!_maintenanceIsWorkOrder)
          _Step('In che giorno?', [
            day(_maintenanceDate, (d) => _maintenanceDate = d),
          ])
        else
          _Step('Ordine di lavoro', ready: olReady, [
            LabeledField(
              label: 'Primo giorno',
              child: day(
                _maintenanceDateFrom,
                (d) => _maintenanceDateFrom = d,
                next: false,
              ),
            ),
            LabeledField(
              label: 'Ultimo giorno',
              child: day(
                _maintenanceDateTo,
                (d) => _maintenanceDateTo = d,
                next: false,
              ),
            ),
            LabeledField(
              label: 'Numero ordine di lavoro',
              child: TextField(
                controller: _maintenanceOrdLavCtrl,
                style: const TextStyle(fontSize: 20),
              ),
            ),
          ]),
        _Step(
          'Su quale carrozzella?',
          optional: true,
          filled: carr.isNotEmpty,
          [
            if (aircraft.isNotEmpty) ...[
              BigChoices(
                columns: 4,
                children: [
                  for (final a in aircraft)
                    BigChoice(
                      label: '${a['carrozzella']}',
                      check: false,
                      selected: a == listed,
                      onTap: () => pick(() {
                        _maintenanceNumCarrCtrl.text = '${a['carrozzella']}';
                        _maintenanceMatricolaCtrl.text =
                            a['matricola'] as String? ?? '';
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _maintenanceNumCarrCtrl,
              keyboardType: TextInputType.number,
              style: const TextStyle(fontSize: 20),
              onChanged: (v) => setState(() {
                final m = aircraft
                    .where((a) => '${a['carrozzella']}' == v.trim())
                    .firstOrNull;
                // matricola dell'elenco solo per una carrozzella dell'elenco
                if (m != null) {
                  _maintenanceMatricolaCtrl.text =
                      m['matricola'] as String? ?? '';
                } else if (aircraft.any(
                  (a) => a['matricola'] == _maintenanceMatricolaCtrl.text,
                )) {
                  _maintenanceMatricolaCtrl.clear();
                }
              }),
              decoration: InputDecoration(
                hintText: aircraft.isEmpty
                    ? 'Numero di carrozzella'
                    : 'Non è in elenco? Scrivi il numero',
              ),
            ),
            if (listed != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Matricola ${listed['matricola'] ?? '-'}',
                  textAlign: TextAlign.center,
                  style: muted,
                ),
              )
            else if (carr.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: LabeledField(
                  label: 'Matricola militare',
                  optional: true,
                  child: TextField(
                    controller: _maintenanceMatricolaCtrl,
                    style: const TextStyle(fontSize: 20),
                    decoration: const InputDecoration(hintText: 'es. MM80588'),
                  ),
                ),
              ),
          ],
        ),
        _Step('Che lavoro hai fatto?', optional: true, [
          note(_maintenanceDescCtrl),
        ]),
      ],
      1 => <_Step>[
        heliStep(
          flightHelicopters,
          _flightHelicopterId,
          (id) => _flightHelicopterId = id,
        ),
        _Step('In che giorno hai volato?', [
          day(_flightDate, (d) => _flightDate = d),
        ]),
        _Step('Quanto hai volato?', ready: flightMin > 0, [
          HoursWheel(
            key: const ValueKey('flight'),
            controller: _flightHoursCtrl,
          ),
        ]),
        if (isMdbFlightHelicopter)
          _Step('Attività a fuoco (poligono)?', [
            BigChoices(
              children: [
                BigChoice(
                  label: 'No',
                  selected: !_flightIsPoligono,
                  onTap: () => pick(() => _flightIsPoligono = false),
                ),
                BigChoice(
                  label: 'Sì',
                  selected: _flightIsPoligono,
                  onTap: () => pick(() => _flightIsPoligono = true),
                ),
              ],
            ),
          ]),
        _Step('Note', optional: true, [note(_flightDescCtrl)]),
      ],
      2 => <_Step>[
        heliStep(
          tobHelicopters,
          _tobHelicopterId,
          (id) => _tobHelicopterId = id,
        ),
        _Step('In che giorno hai volato?', [
          day(_tobDate, (d) => _tobDate = d),
        ]),
        _Step('Quanto hai volato?', ready: tobMin > 0, [
          HoursWheel(key: const ValueKey('tob'), controller: _tobHoursCtrl),
        ]),
        if (filteredCapabilities.isNotEmpty)
          _Step('Con una capacità aggiuntiva?', [
            BigChoices(
              columns: 1,
              children: [
                BigChoice(
                  label: 'No, solo volo',
                  selected: _tobCapabilityId == null,
                  onTap: () => pick(() => _tobCapabilityId = null),
                ),
                for (final c in filteredCapabilities)
                  BigChoice(
                    label: c.capabilityName,
                    selected: _tobCapabilityId == c.tobCapabilityId,
                    onTap: () =>
                        pick(() => _tobCapabilityId = c.tobCapabilityId),
                  ),
              ],
            ),
          ]),
        _Step('Note', optional: true, [note(_tobDescCtrl)]),
      ],
      3 => <_Step>[
        _Step('In che giorno c\'era il seminario?', [
          day(_seminarDate, (d) => _seminarDate = d),
        ]),
        _Step('Note', optional: true, [
          note(
            _seminarDescCtrl,
            hint: 'es. Sede: CAAE Viterbo - Nr. ordine giornale ...',
          ),
        ]),
      ],
      _ => <_Step>[
        _Step('Che cosa hai fatto?', ready: _usefulKind != null, [
          BigChoices(
            columns: 1,
            children: [
              for (final kind in usefulActivityKinds)
                BigChoice(
                  label: kind,
                  selected: _usefulKind == kind,
                  onTap: () => pick(() => _usefulKind = kind),
                ),
            ],
          ),
        ]),
        _Step('In che giorno?', [day(_usefulDate, (d) => _usefulDate = d)]),
        _Step(
          'Su quale elicottero?',
          skip: usefulHelicopters.isEmpty,
          optional: true,
          filled: _usefulHelicopterId != null,
          [
            BigChoices(
              children: [
                for (final h in usefulHelicopters)
                  BigChoice(
                    label: h.name,
                    selected: _usefulHelicopterId == h.id,
                    onTap: () => pick(() => _usefulHelicopterId = h.id),
                  ),
              ],
            ),
          ],
        ),
        _Step('Descrizione', optional: true, [note(_usefulDescCtrl)]),
      ],
    };

    if (_sent != null) return _summary(type);
    if (!_running) return _landing(enabled, type);

    final visible = steps.where((s) => !s.skip).toList();
    final step = _step.clamp(0, visible.length - 1);
    final current = visible[step];
    final last = step == visible.length - 1;
    void back() => setState(() {
      if (step == 0) {
        _running = false;
      } else {
        _step = step - 1;
      }
    });
    final submit = switch (type) {
      0 => _submitMaintenance,
      1 => _submitFlight,
      2 => _submitTob,
      3 => _submitSeminar,
      _ => _submitUseful,
    };

    // Indietro del telefono: domanda precedente, poi la fila dei tipi.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: step == 0 ? 'Torna ai tipi' : 'Domanda precedente',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: back,
          ),
          title: Row(
            children: [
              Icon(_types[type].icon, size: 22),
              const SizedBox(width: 10),
              Flexible(child: Text(_types[type].label)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Esci',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() => _running = false),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: LinearProgressIndicator(
              value: (step + 1) / visible.length,
              minHeight: 4,
              color: AppColors.accentGlow,
              backgroundColor: AppColors.border,
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Domanda ${step + 1} di ${visible.length}',
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      current.question,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (current.optional)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Non è obbligatorio: se non serve vai avanti.',
                          style: muted,
                        ),
                      ),
                    const SizedBox(height: 22),
                    ...current.children,
                  ],
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: last
            ? SaveBar(
                label: 'Invia',
                icon: Icons.send_rounded,
                saving: _saving,
                onPressed: () => submit(user),
              )
            : Opacity(
                opacity: current.ready ? 1 : 0.5,
                child: SaveBar(
                  label: current.optional && !current.filled
                      ? 'Salta'
                      : 'Avanti',
                  icon: Icons.arrow_forward_rounded,
                  saving: false,
                  onPressed: () => current.ready
                      ? setState(() => _step = step + 1)
                      : _showMessage('Prima rispondi alla domanda.'),
                ),
              ),
      ),
    );
  }

  /// Pagina d'ingresso: la fila dei tipi com'era prima; un tocco apre i passi.
  Widget _landing(List<bool> enabled, int type) => Scaffold(
    appBar: AppBar(
      leading: const AdminAppBarLeading(fallbackRoute: '/dashboard'),
      title: const Text('Nuova attività'),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (var i = 0; i < _types.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      // Larghezza secondo l'etichetta: a 360 dp anche
                      // «Manutenzione» resta a 12 px con cinque tessere.
                      Expanded(
                        flex: _types[i].label.length + 4,
                        child: _TypeTile(
                          icon: _types[i].icon,
                          label: _types[i].label,
                          selected: false,
                          enabled: enabled[i],
                          onTap: () => enabled[i]
                              ? setState(() {
                                  _type = i;
                                  _step = 0;
                                  _running = true;
                                })
                              : _showMessage(_types[i].disabled),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 28),
                const Icon(
                  Icons.touch_app_outlined,
                  size: 48,
                  color: AppColors.textHint,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Tocca il tipo di attività.\nUna domanda alla volta.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  /// Righe appena inviate, rilette dal servizio (codici e nomi già pronti).
  Future<List<_Sent>> _loadSent(int type, List<int> ids) async {
    final userId = ref.read(authProvider).userProfile!.id;
    final df = DateFormat('EEEE d MMMM yyyy', 'it');
    final short = DateFormat('d/M/yyyy');
    String? text(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    return switch (type) {
      0 => [
        for (final a in await _service.getUserMaintenanceActivities(userId))
          if (ids.contains(a.id))
            _Sent(
              a.id!,
              '${a.helicopterCode} · ${a.privilegeName}',
              [
                a.dateFrom != null && a.dateTo != null
                    ? 'Dal ${short.format(a.dateFrom!)} al ${short.format(a.dateTo!)}'
                    : df.format(a.activityDate),
                if (text(a.ordineLavoro) != null)
                  'Ordine di lavoro ${a.ordineLavoro}',
                if (text(a.numeroCorrozzella) != null)
                  'Carrozzella ${a.numeroCorrozzella}'
                      '${text(a.matricolaMilitare) != null ? ' · ${a.matricolaMilitare}' : ''}',
                ?text(a.description),
              ],
              a.isValidated,
              () => editMaintenanceActivity(context, a, pendingOnly: true),
              () => _service.deleteMaintenanceActivity(a.id!),
            ),
      ],
      1 => [
        for (final a in await _service.getUserFlightActivities(userId))
          if (ids.contains(a.id))
            _Sent(
              a.id!,
              '${a.helicopterCode} · ${describeHours(a.flightHours)}',
              [
                df.format(a.activityDate),
                if (a.isPoligono) 'Poligono',
                ?text(a.description),
              ],
              a.isValidated,
              () => editFlightActivity(context, a, pendingOnly: true),
              () => _service.deleteFlightActivity(a.id!),
            ),
      ],
      2 => [
        for (final a in await _service.getUserTobActivities(userId))
          if (ids.contains(a.id))
            _Sent(
              a.id!,
              '${a.helicopterCode} · ${describeHours(a.flightHours)}',
              [
                df.format(a.activityDate),
                text(a.capabilityName) ?? 'Volo base TOB',
                ?text(a.description),
              ],
              a.isValidated,
              () => editTobActivity(context, a, pendingOnly: true),
              () => _service.deleteTobActivity(a.id!),
            ),
      ],
      3 => [
        for (final a in await _service.getUserSeminarActivities(userId))
          if (ids.contains(a.id))
            _Sent(
              a.id!,
              'Seminario NAM e MHF',
              [df.format(a.seminarDate), ?text(a.description)],
              a.isValidated,
              () => editSeminarActivity(context, a, pendingOnly: true),
              () => _service.deleteSeminarActivity(a.id!),
            ),
      ],
      _ => [
        for (final a in await _service.getUserUsefulActivities(userId))
          if (ids.contains(a.id))
            _Sent(
              a.id!,
              a.activityKind,
              [
                df.format(a.activityDate),
                if (text(a.helicopterCode) != null) a.helicopterCode,
                ?text(a.description),
              ],
              a.isValidated,
              () => editUsefulActivity(context, a, pendingOnly: true),
              () => _service.deleteUsefulActivity(a.id!),
            ),
      ],
    };
  }

  Future<void> _editSent(_Sent s, int type, List<int> ids) async {
    String? message;
    try {
      if (!await s.edit()) return;
      message = 'Attività modificata.';
    } catch (e) {
      message = e.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    setState(() => _sent = _loadSent(type, ids));
    _showMessage(message);
  }

  Future<void> _deleteSent(_Sent s, int type, List<int> ids) async {
    if (!await confirmAction(
      context,
      'Eliminare l\'attività?',
      s.title,
      'Elimina',
    )) {
      return;
    }
    await s.delete();
    if (!mounted) return;
    setState(() => _sent = _loadSent(type, ids));
    _showMessage('Attività eliminata.');
  }

  /// Dopo l'invio: l'attività com'è stata salvata, con Modifica ed Elimina
  /// finché non è validata, e le strade per continuare.
  Widget _summary(int type) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: const Text('Attività inviata'),
    ),
    body: FutureBuilder<List<_Sent>>(
      future: _sent,
      builder: (context, snap) {
        final items = snap.data;
        final ids = [for (final s in items ?? const <_Sent>[]) s.id];
        const big = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      items != null && items.isEmpty
                          ? Icons.delete_outline_rounded
                          : Icons.check_circle_rounded,
                      size: 72,
                      color: items != null && items.isEmpty
                          ? AppColors.textHint
                          : AppColors.currencyValid,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      items != null && items.isEmpty
                          ? 'Attività eliminata'
                          : 'Inviata',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (items == null || items.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Ora la valida un amministratore. Fino ad allora '
                          'puoi modificarla o eliminarla.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 16,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    if (items == null)
                      const Center(child: CircularProgressIndicator()),
                    for (final s in items ?? const <_Sent>[])
                      _SentCard(
                        sent: s,
                        onEdit: () => _editSent(s, type, ids),
                        onDelete: () => _deleteSent(s, type, ids),
                      ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 60,
                      child: FilledButton.icon(
                        onPressed: () => setState(() {
                          _sent = null;
                          _step = 0;
                          _running = true;
                        }),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text(
                          'Aggiungi un\'altra attività',
                          style: big,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 56,
                      child: OutlinedButton.icon(
                        onPressed: () => context.go(
                          '/activities/my?type=${_typeKeys[type]}',
                        ),
                        icon: const Icon(Icons.list_alt_rounded),
                        label: const Text(
                          'Le mie attività, anche le validate',
                          style: TextStyle(fontSize: 17),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => context.go('/dashboard'),
                      child: const Text(
                        'Torna alla home',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  List<_HelicopterOption> _uniqueHelicoptersFromPrivileges(
    List<UserPrivilege> privileges,
  ) {
    final map = <int, _HelicopterOption>{};
    for (final privilege in privileges) {
      map[privilege.helicopterTypeId] = _HelicopterOption(
        id: privilege.helicopterTypeId,
        code: privilege.helicopterCode,
        name: privilege.helicopterName,
      );
    }
    return map.values.toList()..sort((a, b) => a.code.compareTo(b.code));
  }

  List<_HelicopterOption> _uniqueCrewHelicopters(
    List<UserCrewAssignment> assignments,
  ) {
    final map = <int, _HelicopterOption>{};
    for (final assignment in assignments) {
      map[assignment.helicopterTypeId] = _HelicopterOption(
        id: assignment.helicopterTypeId,
        code: assignment.helicopterCode,
        name: assignment.helicopterName,
      );
    }
    return map.values.toList()..sort((a, b) => a.code.compareTo(b.code));
  }
}

/// Una domanda a tutto schermo. [skip]: risposta già data da sola (unica
/// opzione); [ready]: si può andare avanti; [optional]: «Salta» finché
/// [filled] è falso.
class _Step {
  const _Step(
    this.question,
    this.children, {
    this.skip = false,
    this.ready = true,
    this.optional = false,
    this.filled = false,
  });

  final String question;
  final List<Widget> children;
  final bool skip;
  final bool ready;
  final bool optional;
  final bool filled;
}

/// Riga appena inviata, per il riepilogo.
class _Sent {
  const _Sent(
    this.id,
    this.title,
    this.lines,
    this.validated,
    this.edit,
    this.delete,
  );

  final int id;
  final String title;
  final List<String> lines;
  final bool validated;
  final Future<bool> Function() edit;
  final Future<void> Function() delete;
}

class _SentCard extends StatelessWidget {
  const _SentCard({
    required this.sent,
    required this.onEdit,
    required this.onDelete,
  });

  final _Sent sent;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sent.validated ? 'VALIDATA' : 'IN ATTESA DI VALIDAZIONE',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: sent.validated
                  ? AppColors.currencyValid
                  : AppColors.currencyWarning,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sent.title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          for (final l in sent.lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(l, style: const TextStyle(fontSize: 16)),
            ),
          if (!sent.validated) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text(
                        'Modifica',
                        style: TextStyle(fontSize: 17),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: onDelete,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.currencyExpired,
                        side: const BorderSide(
                          color: AppColors.currencyExpired,
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text(
                        'Elimina',
                        style: TextStyle(fontSize: 17),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

class _HelicopterOption {
  const _HelicopterOption({
    required this.id,
    required this.code,
    required this.name,
  });

  final int id;
  final String code;
  final String name;
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.textPrimary : AppColors.textSecondary;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Material(
        color: selected ? AppColors.accent : AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppColors.accentGlow : AppColors.border,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Column(
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
