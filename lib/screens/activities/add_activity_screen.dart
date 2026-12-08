import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/activity_edit_dialog.dart';
import '../../app.dart';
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
    submit: 'Invia attività manutentiva',
    disabled: 'Nessun privilegio manutentivo assegnato.',
  ),
  (
    icon: Icons.flight,
    label: 'Volo',
    title: 'Attività di volo',
    hint: 'Ore di volo come equipaggio T o MTB.',
    submit: 'Invia attività di volo',
    disabled: 'Nessuna abilitazione equipaggio T o MTB assegnata.',
  ),
  (
    icon: Icons.groups_outlined,
    label: 'TOB',
    title: 'Attività TOB',
    hint:
        'Volo come equipaggio TOB, con o senza capacità aggiuntiva. Le ore contano anche per le 3 ore a semestre.',
    submit: 'Invia attività TOB',
    disabled: 'Nessuna abilitazione equipaggio TOB assegnata.',
  ),
  (
    icon: Icons.school_outlined,
    label: 'Seminario',
    title: 'Aggiornamento Seminario NAM e MHF',
    hint:
        'Inserisci la partecipazione al seminario biennale di Normativa Aeronautica Militare (NAM) e Military Human Factor (MHF) come da AER P 2005.',
    submit: 'Invia richiesta seminario NAM/MHF',
    disabled: 'Nessun privilegio manutentivo assegnato.',
  ),
  (
    icon: Icons.menu_book_outlined,
    label: 'Altro',
    title: 'Altra attività tecnica',
    hint:
        'Studio manuali, ricambi, PCPA, documentazione, equipaggiamenti di missione: non serve un privilegio. Conta come giornata utile per i 6 mesi in 2 anni (P-66), non per la currency dei privilegi.',
    submit: 'Invia attività',
    disabled: '',
  ),
];

/// Chiave `type` di `/activities/my` per ogni tab: dopo l'invio si resta sul tipo inserito.
const _typeKeys = ['maintenance', 'flight', 'tob', 'seminar', 'useful'];

class AddActivityScreen extends ConsumerStatefulWidget {
  const AddActivityScreen({super.key, this.initialTab = 0});

  /// 0 manutenzione, 1 volo, 2 TOB, 3 seminario, 4 altro.
  final int initialTab;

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

  late int _type = widget.initialTab.clamp(0, 4);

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
      for (final privilegeId in _maintenancePrivilegeIds) {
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
        );
      }
      _finishSubmit();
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
      await _service.addFlightActivity(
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
      _finishSubmit();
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
      await _service.addTobActivity(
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
      _finishSubmit();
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
      await _service.addSeminarActivity(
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
      if (mounted) {
        setState(() => _saving = false);
        _seminarDescCtrl.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Seminario inviato per la validazione.'),
          ),
        );
        context.go('/activities/my?type=${_typeKeys[_type]}');
      }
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
      await _service.addUsefulActivity(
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
      _finishSubmit();
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      _showMessage(e.toString());
    }
  }

  void _finishSubmit() {
    setState(() {
      _saving = false;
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
    _flightHoursCtrl.clear();
    _tobHoursCtrl.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Attività inserita e inviata per la validazione.'),
      ),
    );
    context.go('/activities/my?type=${_typeKeys[_type]}');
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

    Widget choices(
      List<_HelicopterOption> options,
      int? selected,
      ValueSetter<int> set,
    ) => BigChoices(
      children: [
        for (final o in options)
          BigChoice(
            label: o.name,
            selected: o.id == selected,
            onTap: () => setState(() => set(o.id)),
          ),
      ],
    );
    Widget note(TextEditingController c, {String? hint}) => TextField(
      controller: c,
      minLines: 2,
      maxLines: 4,
      style: const TextStyle(fontSize: 18),
      decoration: InputDecoration(hintText: hint ?? 'Scrivi qui'),
    );
    Widget day(DateTime? date, ValueSetter<DateTime> set) =>
        DayPicker(date: date, onChanged: (d) => setState(() => set(d)));
    const muted = TextStyle(fontSize: 16, color: AppColors.textSecondary);

    final sections = switch (type) {
      0 => <_Section>[
        _Section('Elicottero', [
          choices(
            maintenanceHelicopters,
            _maintenanceHelicopterId,
            (id) => _maintenanceHelicopterId = id,
          ),
        ]),
        if (_maintenanceNeedsLicense)
          _Section('Categoria', [
            choices(
              maintenanceCats,
              _maintenanceLicenseId,
              (id) => _maintenanceLicenseId = id,
            ),
          ]),
        _Section('Privilegi esercitati', [
          if (filteredPrivileges.isEmpty)
            Text(
              _maintenanceHelicopterId == null
                  ? 'Scegli prima l\'elicottero.'
                  : _maintenanceNeedsLicense && _maintenanceLicenseId == null
                  ? 'Scegli prima la categoria.'
                  : 'Nessun privilegio assegnato su questo elicottero.',
              style: muted,
            )
          else ...[
            if (filteredPrivileges.length > 1)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Puoi toccarne più di uno.', style: muted),
              ),
            BigChoices(
              children: [
                for (final e in filteredPrivileges.entries)
                  BigChoice(
                    label: e.value,
                    selected: _maintenancePrivilegeIds.contains(e.key),
                    onTap: () => setState(() {
                      _maintenancePrivilegeIds = {..._maintenancePrivilegeIds};
                      if (!_maintenancePrivilegeIds.remove(e.key)) {
                        _maintenancePrivilegeIds.add(e.key);
                      }
                    }),
                  ),
              ],
            ),
          ],
        ]),
        _Section('Quando', [
          BigChoices(
            children: [
              BigChoice(
                label: 'Un giorno',
                selected: !_maintenanceIsWorkOrder,
                onTap: () => setState(() {
                  _maintenanceIsWorkOrder = false;
                  _maintenanceDateFrom = null;
                  _maintenanceDateTo = null;
                  _maintenanceOrdLavCtrl.clear();
                }),
              ),
              BigChoice(
                label: 'Ordine di lavoro',
                sub: 'più giorni',
                selected: _maintenanceIsWorkOrder,
                onTap: () => setState(() => _maintenanceIsWorkOrder = true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!_maintenanceIsWorkOrder)
            day(_maintenanceDate, (d) => _maintenanceDate = d)
          else ...[
            LabeledField(
              label: 'Primo giorno',
              child: day(_maintenanceDateFrom, (d) => _maintenanceDateFrom = d),
            ),
            LabeledField(
              label: 'Ultimo giorno',
              child: day(_maintenanceDateTo, (d) => _maintenanceDateTo = d),
            ),
            LabeledField(
              label: 'Numero ordine di lavoro',
              child: TextField(
                controller: _maintenanceOrdLavCtrl,
                style: const TextStyle(fontSize: 20),
              ),
            ),
          ],
        ]),
        _Section('Carrozzella', optional: true, [
          if (aircraft.isNotEmpty) ...[
            BigChoices(
              columns: 4,
              children: [
                for (final a in aircraft)
                  BigChoice(
                    label: '${a['carrozzella']}',
                    check: false,
                    selected: a == listed,
                    onTap: () => setState(() {
                      final off = a == listed;
                      _maintenanceNumCarrCtrl.text = off
                          ? ''
                          : '${a['carrozzella']}';
                      _maintenanceMatricolaCtrl.text = off
                          ? ''
                          : a['matricola'] as String? ?? '';
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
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
        ]),
        _Section('Che lavoro hai fatto', optional: true, [
          note(_maintenanceDescCtrl),
        ]),
      ],
      1 => <_Section>[
        _Section('Elicottero', [
          choices(
            flightHelicopters,
            _flightHelicopterId,
            (id) => _flightHelicopterId = id,
          ),
        ]),
        _Section('Giorno del volo', [day(_flightDate, (d) => _flightDate = d)]),
        _Section('Ore di volo', [
          HoursWheel(
            key: const ValueKey('flight'),
            controller: _flightHoursCtrl,
          ),
        ]),
        if (isMdbFlightHelicopter)
          _Section('Attività a fuoco (poligono)?', [
            BigChoices(
              children: [
                BigChoice(
                  label: 'No',
                  selected: !_flightIsPoligono,
                  onTap: () => setState(() => _flightIsPoligono = false),
                ),
                BigChoice(
                  label: 'Sì, poligono',
                  selected: _flightIsPoligono,
                  onTap: () => setState(() => _flightIsPoligono = true),
                ),
              ],
            ),
          ]),
        _Section('Note', optional: true, [note(_flightDescCtrl)]),
      ],
      2 => <_Section>[
        _Section('Elicottero', [
          choices(
            tobHelicopters,
            _tobHelicopterId,
            (id) => _tobHelicopterId = id,
          ),
        ]),
        _Section('Giorno del volo', [day(_tobDate, (d) => _tobDate = d)]),
        _Section('Ore di volo', [
          HoursWheel(key: const ValueKey('tob'), controller: _tobHoursCtrl),
        ]),
        if (filteredCapabilities.isNotEmpty)
          _Section('Capacità aggiuntiva', [
            BigChoices(
              children: [
                BigChoice(
                  label: 'Nessuna, solo volo',
                  selected: _tobCapabilityId == null,
                  onTap: () => setState(() => _tobCapabilityId = null),
                ),
                for (final c in filteredCapabilities)
                  BigChoice(
                    label: c.capabilityName,
                    selected: _tobCapabilityId == c.tobCapabilityId,
                    onTap: () =>
                        setState(() => _tobCapabilityId = c.tobCapabilityId),
                  ),
              ],
            ),
          ]),
        _Section('Note', optional: true, [note(_tobDescCtrl)]),
      ],
      3 => <_Section>[
        _Section('Giorno del seminario', [
          day(_seminarDate, (d) => _seminarDate = d),
        ]),
        _Section('Note', optional: true, [
          note(
            _seminarDescCtrl,
            hint: 'es. Sede: CAAE Viterbo - Nr. ordine giornale ...',
          ),
        ]),
      ],
      4 => <_Section>[
        _Section('Che cosa hai fatto', [
          BigChoices(
            children: [
              for (final kind in usefulActivityKinds)
                BigChoice(
                  label: kind,
                  selected: _usefulKind == kind,
                  onTap: () => setState(() => _usefulKind = kind),
                ),
            ],
          ),
        ]),
        _Section('Giorno', [day(_usefulDate, (d) => _usefulDate = d)]),
        if (usefulHelicopters.isNotEmpty)
          _Section('Elicottero', optional: true, [
            BigChoices(
              children: [
                for (final h in usefulHelicopters)
                  BigChoice(
                    label: h.name,
                    selected: _usefulHelicopterId == h.id,
                    onTap: () => setState(
                      () => _usefulHelicopterId = _usefulHelicopterId == h.id
                          ? null
                          : h.id,
                    ),
                  ),
              ],
            ),
          ]),
        _Section('Descrizione', optional: true, [note(_usefulDescCtrl)]),
      ],
      _ => const <_Section>[],
    };

    final blocks = [
      for (var i = 0; i < sections.length; i++)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepTitle(i + 1, sections[i].title, optional: sections[i].optional),
            ...sections[i].children,
          ],
        ),
    ];

    final submit = switch (type) {
      0 => _submitMaintenance,
      1 => _submitFlight,
      2 => _submitTob,
      3 => _submitSeminar,
      _ => _submitUseful,
    };

    // Solo i tipi abilitati, a pulsanti grandi (al massimo 3 per riga).
    final shown = [
      for (var i = 0; i < _types.length; i++)
        if (enabled[i]) i,
    ];
    // Da PC: pagina larga e sezioni su due colonne, nell'ordine.
    final desk = desktopWidth(context);
    final half = (blocks.length + 1) ~/ 2;

    return Scaffold(
      appBar: AppBar(
        leading: const AdminAppBarLeading(fallbackRoute: '/dashboard'),
        title: const Text('Nuova attività'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: desk ?? 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BigChoices(
                    columns: shown.length > 3 ? 3 : shown.length,
                    children: [
                      for (final i in shown)
                        _TypeTile(
                          icon: _types[i].icon,
                          label: _types[i].label,
                          selected: i == type,
                          onTap: () => setState(() => _type = i),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FormHeader(
                            icon: _types[type].icon,
                            title: _types[type].title,
                            hint: _types[type].hint,
                          ),
                          if (desk == null)
                            ...blocks
                          else
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: blocks.sublist(0, half),
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: blocks.sublist(half),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SaveBar(
        label: _types[type].submit,
        icon: Icons.send_rounded,
        saving: _saving,
        onPressed: () => submit(user),
      ),
    );
  }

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

/// Sezione numerata del modulo; [optional] = «(se serve)» nel titolo.
class _Section {
  const _Section(this.title, this.children, {this.optional = false});

  final String title;
  final List<Widget> children;
  final bool optional;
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
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.textPrimary : AppColors.textSecondary;
    return Material(
      color: selected ? AppColors.accent : AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? AppColors.accentGlow : AppColors.border,
          width: 2,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(
            children: [
              Icon(icon, size: 30, color: color),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
