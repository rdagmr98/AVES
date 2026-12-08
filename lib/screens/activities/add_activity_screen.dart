import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/activity_edit_dialog.dart';
import '../../providers/auth_provider.dart';
import '../../constants/app_constants.dart';
import '../../data/helicopter_catalog.dart';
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

class AddActivityScreen extends ConsumerStatefulWidget {
  const AddActivityScreen({super.key, this.initialTab});

  /// 0 manutenzione, 1 volo, 2 TOB, 3 seminario, 4 altro; null = pagina
  /// d'ingresso (fila dei tipi e attività già inviate), altrimenti si parte
  /// subito con le domande.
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

  // Ingresso (fila dei tipi + attività in attesa e validate) → domande a
  // tutto schermo → riepilogo dopo l'invio (richiesta 08/12: tecnici anziani,
  // una domanda per schermata).
  late bool _running = widget.initialTab != null;
  int _step = 0;
  List<int>? _sentIds;
  Future<List<_Sent>>? _sent;
  Future<List<_Sent>>? _mine;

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
      _sentIds = ids;
      _sent = _loadSent(type: _type, ids: ids);
      _mine = null;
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
      ValueSetter<int> set, {
      bool images = false,
    }) => BigChoices(
      fill: true,
      children: [
        for (final o in options)
          BigChoice(
            label: o.name,
            image: images ? helicopterImage(o.code) : null,
            selected: o.id == selected,
            onTap: () => pick(() => set(o.id)),
          ),
      ],
    );
    // Note a tutta altezza: con la tastiera aperta si accorciano da sole.
    Widget note(TextEditingController c, {String? hint}) => TextField(
      controller: c,
      expands: true,
      minLines: null,
      maxLines: null,
      textAlignVertical: TextAlignVertical.top,
      style: const TextStyle(fontSize: 20),
      decoration: InputDecoration(hintText: hint ?? 'Scrivi qui'),
    );
    Widget day(DateTime? date, ValueSetter<DateTime> set, {DateTime? first}) =>
        DayPicker(
          date: date,
          first: first,
          onChanged: (d) => pick(() => set(d)),
        );
    const muted = TextStyle(
      fontSize: 15,
      color: AppColors.textSecondary,
      height: 1.35,
    );
    _Step heliStep(
      List<_HelicopterOption> options,
      int? id,
      ValueSetter<int> set,
    ) => _Step(
      'Su quale elicottero?',
      choices(options, id, set, images: true),
      skip: options.length == 1,
      ready: id != null,
    );
    // «Nome (dettagli)»: i dettagli sotto, più piccoli.
    (String, String?) split(String s) {
      final i = s.indexOf(' (');
      return i < 0 || !s.endsWith(')')
          ? (s, null)
          : (s.substring(0, i), s.substring(i + 2, s.length - 1));
    }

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
          _Step(
            'Con quale categoria?',
            ready: _maintenanceLicenseId != null,
            choices(
              maintenanceCats,
              _maintenanceLicenseId,
              (id) => _maintenanceLicenseId = id,
            ),
          ),
        _Step(
          'Quali privilegi hai esercitato?',
          skip: filteredPrivileges.length == 1,
          ready: _maintenancePrivilegeIds.isNotEmpty,
          filteredPrivileges.isEmpty
              ? const Text(
                  'Nessun privilegio assegnato su questo elicottero.',
                  style: muted,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Puoi toccarne più di uno.', style: muted),
                    const SizedBox(height: 12),
                    Expanded(
                      child: BigChoices(
                        fill: true,
                        children: [
                          for (final e in filteredPrivileges.entries)
                            BigChoice(
                              label: split(e.value).$1,
                              sub: split(e.value).$2,
                              selected: _maintenancePrivilegeIds.contains(
                                e.key,
                              ),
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
                    ),
                  ],
                ),
        ),
        _Step(
          'Attività singola o ordine di lavoro?',
          BigChoices(
            fill: true,
            children: [
              BigChoice(
                label: 'Attività singola',
                sub: 'in un giorno',
                icon: Icons.event_available_rounded,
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
                icon: Icons.assignment_outlined,
                selected: _maintenanceIsWorkOrder,
                onTap: () => pick(() => _maintenanceIsWorkOrder = true),
              ),
            ],
          ),
        ),
        if (!_maintenanceIsWorkOrder)
          _Step(
            'In che giorno?',
            day(_maintenanceDate, (d) => _maintenanceDate = d),
          )
        else ...[
          _Step(
            'Primo giorno dell\'ordine di lavoro?',
            ready: _maintenanceDateFrom != null,
            day(_maintenanceDateFrom, (d) {
              _maintenanceDateFrom = d;
              if (_maintenanceDateTo?.isBefore(d) ?? false) {
                _maintenanceDateTo = null;
              }
            }),
          ),
          _Step(
            'Ultimo giorno dell\'ordine di lavoro?',
            ready: _maintenanceDateTo != null,
            day(
              _maintenanceDateTo,
              (d) => _maintenanceDateTo = d,
              first: _maintenanceDateFrom,
            ),
          ),
          _Step(
            'Numero dell\'ordine di lavoro?',
            ready: _maintenanceOrdLavCtrl.text.trim().isNotEmpty,
            Align(
              alignment: Alignment.topCenter,
              child: TextField(
                controller: _maintenanceOrdLavCtrl,
                style: const TextStyle(fontSize: 26),
                decoration: const InputDecoration(hintText: 'es. 123/26'),
              ),
            ),
          ),
        ],
        _Step(
          'Su quale carrozzella?',
          optional: true,
          filled: carr.isNotEmpty,
          ListView(
            children: [
              if (aircraft.isNotEmpty) ...[
                BigChoices(
                  columns: 3,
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
                style: const TextStyle(fontSize: 22),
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
                      style: const TextStyle(fontSize: 22),
                      decoration: const InputDecoration(
                        hintText: 'es. MM80588',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _Step(
          'Che lavoro hai fatto?',
          optional: true,
          note(_maintenanceDescCtrl),
        ),
      ],
      1 => <_Step>[
        heliStep(
          flightHelicopters,
          _flightHelicopterId,
          (id) => _flightHelicopterId = id,
        ),
        _Step(
          'In che giorno hai volato?',
          day(_flightDate, (d) => _flightDate = d),
        ),
        _Step(
          'Quanto hai volato?',
          ready: flightMin > 0,
          HoursWheel(
            key: const ValueKey('flight'),
            controller: _flightHoursCtrl,
          ),
        ),
        if (isMdbFlightHelicopter)
          _Step(
            'Attività a fuoco (poligono)?',
            BigChoices(
              fill: true,
              children: [
                BigChoice(
                  label: 'No',
                  icon: Icons.flight_rounded,
                  selected: !_flightIsPoligono,
                  onTap: () => pick(() => _flightIsPoligono = false),
                ),
                BigChoice(
                  label: 'Sì, poligono',
                  icon: Icons.gps_fixed_rounded,
                  selected: _flightIsPoligono,
                  onTap: () => pick(() => _flightIsPoligono = true),
                ),
              ],
            ),
          ),
        _Step('Note', optional: true, note(_flightDescCtrl)),
      ],
      2 => <_Step>[
        heliStep(
          tobHelicopters,
          _tobHelicopterId,
          (id) => _tobHelicopterId = id,
        ),
        _Step('In che giorno hai volato?', day(_tobDate, (d) => _tobDate = d)),
        _Step(
          'Quanto hai volato?',
          ready: tobMin > 0,
          HoursWheel(key: const ValueKey('tob'), controller: _tobHoursCtrl),
        ),
        if (filteredCapabilities.isNotEmpty)
          _Step(
            'Con una capacità aggiuntiva?',
            BigChoices(
              fill: true,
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
          ),
        _Step('Note', optional: true, note(_tobDescCtrl)),
      ],
      3 => <_Step>[
        _Step(
          'In che giorno c\'era il seminario?',
          day(_seminarDate, (d) => _seminarDate = d),
        ),
        _Step(
          'Note',
          optional: true,
          note(
            _seminarDescCtrl,
            hint: 'es. Sede: CAAE Viterbo - Nr. ordine giornale ...',
          ),
        ),
      ],
      _ => <_Step>[
        _Step(
          'Che cosa hai fatto?',
          ready: _usefulKind != null,
          BigChoices(
            fill: true,
            children: [
              for (final kind in usefulActivityKinds)
                BigChoice(
                  label: kind,
                  selected: _usefulKind == kind,
                  onTap: () => pick(() => _usefulKind = kind),
                ),
            ],
          ),
        ),
        _Step('In che giorno?', day(_usefulDate, (d) => _usefulDate = d)),
        _Step(
          'Su quale elicottero?',
          skip: usefulHelicopters.isEmpty,
          optional: true,
          filled: _usefulHelicopterId != null,
          choices(
            usefulHelicopters,
            _usefulHelicopterId,
            (id) => _usefulHelicopterId = id,
            images: true,
          ),
        ),
        _Step('Descrizione', optional: true, note(_usefulDescCtrl)),
      ],
    };

    if (_sent != null) return _summary(type);
    if (!_running) return _landing(enabled);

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

    // Indietro del telefono: domanda precedente, poi l'ingresso.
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
              Icon(_types[type].icon, size: 20, color: AppColors.textSecondary),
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
            preferredSize: const Size.fromHeight(3),
            child: LinearProgressIndicator(
              value: (step + 1) / visible.length,
              minHeight: 3,
              color: AppColors.accent,
              backgroundColor: AppColors.divider,
            ),
          ),
        ),
        // La risposta prende tutta l'altezza sotto la domanda.
        body: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Domanda ${step + 1} di ${visible.length}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    current.question,
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      height: 1.2,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (current.optional)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Non è obbligatorio: se non serve vai avanti.',
                        style: muted,
                      ),
                    ),
                  const SizedBox(height: 16),
                  Expanded(child: current.body),
                ],
              ),
            ),
          ),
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

  static Widget _heading(String title, String sub) => Padding(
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

  /// Ingresso: la fila dei tipi com'era prima (un tocco apre le domande),
  /// sotto le attività in attesa con Modifica ed Elimina e le ultime validate.
  Widget _landing(List<bool> enabled) {
    _mine ??= _loadSent();
    const muted = TextStyle(fontSize: 15, color: AppColors.textSecondary);
    return Scaffold(
      appBar: AppBar(
        leading: const AdminAppBarLeading(fallbackRoute: '/dashboard'),
        title: const Text('Attività'),
      ),
      body: FutureBuilder<List<_Sent>>(
        future: _mine,
        builder: (context, snap) {
          final all = snap.data;
          final pending = [
            for (final s in all ?? const <_Sent>[])
              if (!s.validated) s,
          ];
          final done = [
            for (final s in all ?? const <_Sent>[])
              if (s.validated) s,
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _heading(
                        'Nuova attività',
                        'Tocca il tipo: una domanda alla volta.',
                      ),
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
                      _heading(
                        'In attesa di validazione',
                        'Finché un amministratore non le valida puoi '
                            'modificarle o eliminarle.',
                      ),
                      if (all == null)
                        const Center(child: CircularProgressIndicator())
                      else if (pending.isEmpty)
                        const Text('Nessuna attività in attesa.', style: muted)
                      else
                        for (final s in pending)
                          _SentCard(
                            sent: s,
                            onEdit: () => _editSent(s),
                            onDelete: () => _deleteSent(s),
                          ),
                      const SizedBox(height: 24),
                      _heading('Validate', 'Le ultime 10.'),
                      if (all != null && done.isEmpty)
                        const Text('Nessuna attività validata.', style: muted),
                      for (final s in done.take(10))
                        _SentCard(sent: s, onEdit: () {}, onDelete: () {}),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 56),
                        child: OutlinedButton.icon(
                          onPressed: () => context.go('/activities/my'),
                          icon: const Icon(Icons.list_alt_rounded),
                          label: const Text(
                            'Tutte le mie attività',
                            style: TextStyle(fontSize: 17),
                          ),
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
  }

  /// Attività dell'utente, più recenti prima: tutte (ingresso) o solo le
  /// righe [ids] di tipo [type] appena inviate (riepilogo).
  Future<List<_Sent>> _loadSent({int? type, List<int>? ids}) async {
    final userId = ref.read(authProvider).userProfile!.id;
    final df = DateFormat('EEEE d MMMM yyyy', 'it');
    final short = DateFormat('d/M/yyyy');
    String? text(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    bool want(int t, int? id) =>
        (type == null || type == t) && (ids == null || ids.contains(id));
    final rows = <_Sent>[
      if (type == null || type == 0)
        for (final a in await _service.getUserMaintenanceActivities(userId))
          if (want(0, a.id))
            _Sent(
              0,
              a.id!,
              a.activityDate,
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
      if (type == null || type == 1)
        for (final a in await _service.getUserFlightActivities(userId))
          if (want(1, a.id))
            _Sent(
              1,
              a.id!,
              a.activityDate,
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
      if (type == null || type == 2)
        for (final a in await _service.getUserTobActivities(userId))
          if (want(2, a.id))
            _Sent(
              2,
              a.id!,
              a.activityDate,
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
      if (type == null || type == 3)
        for (final a in await _service.getUserSeminarActivities(userId))
          if (want(3, a.id))
            _Sent(
              3,
              a.id!,
              a.seminarDate,
              'Seminario NAM e MHF',
              [df.format(a.seminarDate), ?text(a.description)],
              a.isValidated,
              () => editSeminarActivity(context, a, pendingOnly: true),
              () => _service.deleteSeminarActivity(a.id!),
            ),
      if (type == null || type == 4)
        for (final a in await _service.getUserUsefulActivities(userId))
          if (want(4, a.id))
            _Sent(
              4,
              a.id!,
              a.activityDate,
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
    ];
    return rows..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Riepilogo e ingresso riletti dopo una modifica o un'eliminazione.
  void _reload() => setState(() {
    _mine = null;
    if (_sentIds != null) _sent = _loadSent(type: _type, ids: _sentIds);
  });

  Future<void> _editSent(_Sent s) async {
    String? message;
    try {
      if (!await s.edit()) return;
      message = 'Attività modificata.';
    } catch (e) {
      message = e.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    _reload();
    _showMessage(message);
  }

  Future<void> _deleteSent(_Sent s) async {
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
    _reload();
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
        final deleted = items != null && items.isEmpty;
        final statusColor = deleted
            ? AppColors.textHint
            : AppColors.currencyValid;
        const big = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: statusColor.withValues(alpha: 0.14),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          deleted
                              ? Icons.delete_outline_rounded
                              : Icons.check_rounded,
                          size: 38,
                          color: statusColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      deleted ? 'Attività eliminata' : 'Inviata',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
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
                            fontSize: 15,
                            color: AppColors.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    if (items == null)
                      const Center(child: CircularProgressIndicator()),
                    for (final s in items ?? const <_Sent>[])
                      _SentCard(
                        sent: s,
                        onEdit: () => _editSent(s),
                        onDelete: () => _deleteSent(s),
                      ),
                    const SizedBox(height: 24),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: ElevatedButton.icon(
                        onPressed: () => setState(() {
                          _sent = null;
                          _sentIds = null;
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
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: OutlinedButton.icon(
                        onPressed: () => setState(() {
                          _sent = null;
                          _sentIds = null;
                          _running = false;
                        }),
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
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                        minimumSize: const Size(0, 48),
                      ),
                      child: const Text(
                        'Torna alla home',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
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

/// Una domanda a tutto schermo: [body] riceve tutta l'altezza sotto la
/// domanda. [skip]: risposta già data da sola (unica opzione); [ready]: si
/// può andare avanti; [optional]: «Salta» finché [filled] è falso.
class _Step {
  const _Step(
    this.question,
    this.body, {
    this.skip = false,
    this.ready = true,
    this.optional = false,
    this.filled = false,
  });

  final String question;
  final Widget body;
  final bool skip;
  final bool ready;
  final bool optional;
  final bool filled;
}

/// Attività inviata, per il riepilogo e l'ingresso. [type] = indice in
/// `_types`.
class _Sent {
  const _Sent(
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
                _types[sent.type].icon,
                size: 17,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _types[sent.type].label.toUpperCase(),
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
          if (!sent.validated) ...[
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
    final radius = BorderRadius.circular(16);
    final color = selected || enabled
        ? AppColors.textPrimary
        : AppColors.textSecondary;
    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: [
                      AppColors.accent,
                      Color.lerp(AppColors.accent, AppColors.surface, 0.35)!,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : enabled
                ? const LinearGradient(
                    colors: [AppColors.surfaceVariant, AppColors.surface],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  )
                : null,
            color: selected || enabled ? null : AppColors.surface,
            borderRadius: radius,
            border: Border.all(
              color: selected
                  ? AppColors.accentGlow.withValues(alpha: 0.7)
                  : AppColors.border,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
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
      ),
    );
  }
}
