import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/activity_edit_dialog.dart';
import '../../widgets/app_dropdown.dart';
import '../../app.dart';
import '../../constants/app_constants.dart';
import '../../models/activity_models.dart';
import '../../models/user_models.dart';
import '../../services/activity_service.dart';
import '../../services/currency_history.dart';
import '../../services/gh_db_service.dart';
import '../../services/hours_format.dart';
import '../../widgets/hours_field.dart';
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

  // Inserimento guidato su mobile: passo corrente tra quelli visibili.
  int _step = 0;
  bool _wizard = false;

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

  Future<void> _pickDate(
    ValueSetter<DateTime> onSelected,
    DateTime initial,
  ) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => onSelected(picked));
    }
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
      _showMessage(
        'Inserisci elicottero e ore di volo valide (h:mm o minuti).',
      );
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
      _showMessage(
        'Inserisci elicottero e ore di volo valide (h:mm o minuti).',
      );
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

    // Scelta a tocco: su mobile (passi) porta al passo successivo.
    void pick(VoidCallback change) => setState(() {
      change();
      if (_wizard) _step++;
    });
    final aircraft = [
      for (final a in GhDbService().aircraft)
        if (a['helicopter_type_id'] == _maintenanceHelicopterId) a,
    ];
    final steps = switch (type) {
      0 => <_Step>[
        _Step(
          'Elicottero',
          skip: maintenanceHelicopters.length == 1,
          ready: _maintenanceHelicopterId != null,
          [
            LabeledField(
              label: 'Elicottero',
              child: _HelicopterChips(
                options: maintenanceHelicopters,
                selected: _maintenanceHelicopterId,
                onSelected: (id) => pick(() => _maintenanceHelicopterId = id),
              ),
            ),
          ],
        ),
        if (_maintenanceNeedsLicense)
          _Step('Categoria', ready: _maintenanceLicenseId != null, [
            LabeledField(
              label: 'Categoria',
              child: _HelicopterChips(
                options: maintenanceCats,
                selected: _maintenanceLicenseId,
                onSelected: (id) => pick(() => _maintenanceLicenseId = id),
              ),
            ),
          ]),
        _Step(
          'Privilegi',
          skip: filteredPrivileges.length == 1,
          ready: _maintenancePrivilegeIds.isNotEmpty,
          [
            LabeledField(
              label: 'Privilegi esercitati',
              child: filteredPrivileges.isEmpty
                  ? Text(
                      _maintenanceHelicopterId == null
                          ? 'Scegli prima l\'elicottero.'
                          : _maintenanceNeedsLicense &&
                                _maintenanceLicenseId == null
                          ? 'Scegli prima la categoria.'
                          : 'Nessun privilegio assegnato su questo elicottero.',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  : MultiCheckList<int>(
                      options: filteredPrivileges,
                      selected: _maintenancePrivilegeIds,
                      onChanged: (ids) =>
                          setState(() => _maintenancePrivilegeIds = ids),
                    ),
            ),
          ],
        ),
        _Step('Quando', [
          LabeledField(
            label: 'Modalità',
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: AppColors.accent,
                selectedForegroundColor: Colors.white,
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('Attività singola')),
                ButtonSegment(value: true, label: Text('Ordine di lavoro')),
              ],
              selected: {_maintenanceIsWorkOrder},
              onSelectionChanged: (selection) => setState(() {
                _maintenanceIsWorkOrder = selection.first;
                if (!_maintenanceIsWorkOrder) {
                  _maintenanceDateFrom = null;
                  _maintenanceDateTo = null;
                  _maintenanceOrdLavCtrl.clear();
                }
              }),
            ),
          ),
          if (!_maintenanceIsWorkOrder)
            LabeledField(
              label: 'Data attività',
              child: _DateTile(
                date: _maintenanceDate,
                onTap: () => _pickDate(
                  (value) => _maintenanceDate = value,
                  _maintenanceDate,
                ),
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'Dal (inizio OL)',
                    child: _DateTile(
                      date: _maintenanceDateFrom,
                      compact: true,
                      onTap: () => _pickDate(
                        (value) => _maintenanceDateFrom = value,
                        _maintenanceDateFrom ?? DateTime.now(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LabeledField(
                    label: 'Al (fine OL)',
                    child: _DateTile(
                      date: _maintenanceDateTo,
                      compact: true,
                      onTap: () => _pickDate(
                        (value) => _maintenanceDateTo = value,
                        _maintenanceDateTo ??
                            _maintenanceDateFrom ??
                            DateTime.now(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            LabeledField(
              label: 'Numero ordine di lavoro',
              child: TextField(
                controller: _maintenanceOrdLavCtrl,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.tag_rounded),
                ),
              ),
            ),
          ],
        ]),
        // Carrozzelle da Situazione Flotta (aves-data aircraft.json, admin in
        // Impostazioni); fuori elenco si scrive a mano e si vede in validazione.
        _Step('Carrozzella', [
          LabeledField(
            label: 'Carrozzella',
            optional: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (aircraft.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final a in aircraft)
                        ChoiceChip(
                          label: Text('${a['carrozzella']}'),
                          showCheckmark: false,
                          selected:
                              _maintenanceNumCarrCtrl.text == a['carrozzella'],
                          onSelected: (_) => setState(() {
                            _maintenanceNumCarrCtrl.text =
                                '${a['carrozzella']}';
                            _maintenanceMatricolaCtrl.text =
                                a['matricola'] as String? ?? '';
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: _maintenanceNumCarrCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: aircraft.isEmpty
                        ? 'Numero di carrozzella'
                        : 'Altra, non in elenco',
                  ),
                ),
              ],
            ),
          ),
          LabeledField(
            label: 'Matricola militare',
            optional: true,
            child: TextField(
              controller: _maintenanceMatricolaCtrl,
              decoration: const InputDecoration(hintText: 'es. MM80588'),
            ),
          ),
        ]),
        _Step('Descrizione', [
          LabeledField(
            label: 'Descrizione',
            optional: true,
            child: TextField(
              controller: _maintenanceDescCtrl,
              minLines: 2,
              maxLines: 4,
            ),
          ),
        ]),
      ],
      1 => <_Step>[
        _Step(
          'Elicottero',
          skip: flightHelicopters.length == 1,
          ready: _flightHelicopterId != null,
          [
            LabeledField(
              label: 'Elicottero',
              child: _HelicopterChips(
                options: flightHelicopters,
                selected: _flightHelicopterId,
                onSelected: (id) => pick(() => _flightHelicopterId = id),
              ),
            ),
          ],
        ),
        _Step('Data e ore', [
          LabeledField(
            label: 'Data volo',
            child: _DateTile(
              date: _flightDate,
              onTap: () =>
                  _pickDate((value) => _flightDate = value, _flightDate),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: HoursField(
              controller: _flightHoursCtrl,
              label: 'Ore di volo',
            ),
          ),
        ]),
        _Step('Dettagli', [
          if (isMdbFlightHelicopter)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.gps_fixed_rounded),
                title: const Text('Attività a fuoco (Poligono)'),
                value: _flightIsPoligono,
                onChanged: (value) => setState(() => _flightIsPoligono = value),
              ),
            ),
          LabeledField(
            label: 'Descrizione',
            optional: true,
            child: TextField(
              controller: _flightDescCtrl,
              minLines: 2,
              maxLines: 4,
            ),
          ),
        ]),
      ],
      2 => <_Step>[
        _Step(
          'Elicottero',
          skip: tobHelicopters.length == 1,
          ready: _tobHelicopterId != null,
          [
            LabeledField(
              label: 'Elicottero',
              child: _HelicopterChips(
                options: tobHelicopters,
                selected: _tobHelicopterId,
                onSelected: (id) => pick(() => _tobHelicopterId = id),
              ),
            ),
          ],
        ),
        _Step('Data e ore', [
          LabeledField(
            label: 'Data volo',
            child: _DateTile(
              date: _tobDate,
              onTap: () => _pickDate((value) => _tobDate = value, _tobDate),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: HoursField(controller: _tobHoursCtrl, label: 'Ore di volo'),
          ),
        ]),
        _Step('Dettagli', [
          LabeledField(
            label: 'Capacità aggiuntiva',
            optional: true,
            child: AppDropdown<int?>(
              key: ValueKey('tobcap$_tobHelicopterId'),
              initialValue: _tobCapabilityId,
              menuMaxHeight: 300,
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Nessuna (solo volo)'),
                ),
                for (final item in filteredCapabilities)
                  DropdownMenuItem<int?>(
                    value: item.tobCapabilityId,
                    child: Text(item.capabilityName),
                  ),
              ],
              onChanged: (value) => setState(() => _tobCapabilityId = value),
            ),
          ),
          LabeledField(
            label: 'Descrizione',
            optional: true,
            child: TextField(
              controller: _tobDescCtrl,
              minLines: 2,
              maxLines: 4,
            ),
          ),
        ]),
      ],
      3 => <_Step>[
        _Step('Seminario', [
          LabeledField(
            label: 'Data seminario',
            child: _DateTile(
              date: _seminarDate,
              onTap: () =>
                  _pickDate((value) => _seminarDate = value, _seminarDate),
            ),
          ),
          LabeledField(
            label: 'Note',
            optional: true,
            child: TextField(
              controller: _seminarDescCtrl,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'es. Sede: CAAE Viterbo - Nr. ordine giornale ...',
              ),
            ),
          ),
        ]),
      ],
      4 => <_Step>[
        _Step('Tipo', ready: _usefulKind != null, [
          LabeledField(
            label: 'Tipo',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final kind in usefulActivityKinds)
                  ChoiceChip(
                    label: Text(kind),
                    selected: _usefulKind == kind,
                    showCheckmark: false,
                    onSelected: (_) => pick(() => _usefulKind = kind),
                  ),
              ],
            ),
          ),
        ]),
        _Step('Data ed elicottero', [
          LabeledField(
            label: 'Data attività',
            child: _DateTile(
              date: _usefulDate,
              onTap: () =>
                  _pickDate((value) => _usefulDate = value, _usefulDate),
            ),
          ),
          if (usefulHelicopters.isNotEmpty)
            LabeledField(
              label: 'Elicottero',
              optional: true,
              child: _HelicopterChips(
                options: usefulHelicopters,
                selected: _usefulHelicopterId,
                onSelected: (id) => setState(
                  () => _usefulHelicopterId = _usefulHelicopterId == id
                      ? null
                      : id,
                ),
              ),
            ),
        ]),
        _Step('Descrizione', [
          LabeledField(
            label: 'Descrizione',
            optional: true,
            child: TextField(
              controller: _usefulDescCtrl,
              minLines: 2,
              maxLines: 4,
            ),
          ),
        ]),
      ],
      _ => const <_Step>[],
    };

    // Mobile: un passo alla volta (le scelte uniche si saltano); desktop:
    // tutti i campi su due colonne come prima.
    final desk = desktopWidth(context);
    final visible = steps.where((s) => !s.skip).toList();
    _wizard = desk == null && visible.length > 1;
    final step = _step.clamp(0, visible.isEmpty ? 0 : visible.length - 1);
    final fields = _wizard
        ? visible[step].children
        : [for (final s in steps) ...s.children];
    final lastStep = !_wizard || step == visible.length - 1;
    final recap = switch (type) {
      0 => [
        maintenanceHelicopters
            .where((h) => h.id == _maintenanceHelicopterId)
            .firstOrNull
            ?.code,
        maintenanceCats
            .where((c) => c.id == _maintenanceLicenseId)
            .firstOrNull
            ?.code,
        if (_maintenancePrivilegeIds.isNotEmpty)
          _maintenancePrivilegeIds
              .map((id) => filteredPrivileges[id])
              .join(', '),
      ],
      1 => [
        flightHelicopters
            .where((h) => h.id == _flightHelicopterId)
            .firstOrNull
            ?.code,
      ],
      2 => [
        tobHelicopters.where((h) => h.id == _tobHelicopterId).firstOrNull?.code,
      ],
      4 => [_usefulKind],
      _ => const <String?>[],
    }.nonNulls.join(' · ');

    final submit = switch (type) {
      0 => _submitMaintenance,
      1 => _submitFlight,
      2 => _submitTob,
      3 => _submitSeminar,
      _ => _submitUseful,
    };

    // Da PC: pagina larga e campi su due colonne, nell'ordine (prima la
    // sinistra dall'alto, poi la destra).
    final half = (fields.length + 1) ~/ 2;

    // Indietro del telefono: passo precedente prima di uscire.
    return PopScope(
      canPop: !_wizard || step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step = step - 1);
      },
      child: Scaffold(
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
                              selected: i == type,
                              enabled: enabled[i],
                              onTap: () => enabled[i]
                                  ? setState(() {
                                      _type = i;
                                      _step = 0;
                                    })
                                  : _showMessage(_types[i].disabled),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FormHeader(
                              icon: _types[type].icon,
                              title: _types[type].title,
                              hint: _types[type].hint,
                            ),
                            const SizedBox(height: 20),
                            if (_wizard) ...[
                              Row(
                                children: [
                                  if (step > 0)
                                    IconButton(
                                      tooltip: 'Passo precedente',
                                      icon: const Icon(
                                        Icons.arrow_back_rounded,
                                      ),
                                      onPressed: () =>
                                          setState(() => _step = step - 1),
                                    ),
                                  Expanded(
                                    child: Text(
                                      'Passo ${step + 1} di ${visible.length} · '
                                      '${visible[step].title}',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(
                                value: (step + 1) / visible.length,
                              ),
                              if (recap.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    recap,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              const SizedBox(height: 16),
                            ],
                            if (desk == null)
                              ...fields
                            else
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: fields.sublist(0, half),
                                    ),
                                  ),
                                  const SizedBox(width: 24),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: fields.sublist(half),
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
        bottomNavigationBar: lastStep
            ? SaveBar(
                label: _types[type].submit,
                icon: Icons.send_rounded,
                saving: _saving,
                onPressed: () => submit(user),
              )
            : Opacity(
                opacity: visible[step].ready ? 1 : 0.5,
                child: SaveBar(
                  label: 'Avanti',
                  icon: Icons.arrow_forward_rounded,
                  saving: false,
                  onPressed: () => visible[step].ready
                      ? setState(() => _step = step + 1)
                      : _showMessage('Fai prima la scelta.'),
                ),
              ),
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

/// Passo dell'inserimento guidato: [skip] = scelta già fatta da sola (unica
/// opzione), [ready] = si può andare avanti.
class _Step {
  const _Step(
    this.title,
    this.children, {
    this.skip = false,
    this.ready = true,
  });

  final String title;
  final List<Widget> children;
  final bool skip;
  final bool ready;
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

class _HelicopterChips extends StatelessWidget {
  const _HelicopterChips({
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<_HelicopterOption> options;
  final int? selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final item in options)
          ChoiceChip(
            label: Text(item.name),
            selected: item.id == selected,
            showCheckmark: false,
            onSelected: (_) => onSelected(item.id),
          ),
      ],
    );
  }
}

/// Data con l'aspetto di un campo; `compact` per le colonne affiancate.
class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.date,
    required this.onTap,
    this.compact = false,
  });

  final DateTime? date;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final date = this.date;
    final textTheme = Theme.of(context).textTheme;
    String? relative;
    if (date != null && !compact) {
      final now = DateTime.now();
      final days = DateTime(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime(date.year, date.month, date.day)).inDays;
      relative = switch (days) {
        0 => 'oggi',
        1 => 'ieri',
        _ => '$days giorni fa',
      };
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: InputDecorator(
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.event_outlined),
          suffixText: relative,
        ),
        child: Text(
          date == null
              ? 'Seleziona'
              : DateFormat(
                  compact ? 'dd/MM/yyyy' : 'EEE d MMM yyyy',
                  'it',
                ).format(date),
          style: date == null
              ? textTheme.bodyLarge?.copyWith(color: AppColors.textHint)
              : textTheme.bodyLarge,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
