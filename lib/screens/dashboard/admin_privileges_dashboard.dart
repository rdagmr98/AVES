import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../constants/app_constants.dart';
import '../../models/activity_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/gh_db_service.dart';
import '../../services/activity_service.dart';
import '../../services/currency_history.dart';
import '../../services/currency_service.dart';
import '../../services/p66_service.dart';
import '../../services/pta_service.dart';
import '../../services/report_service.dart';
import '../../services/timbro.dart';
import '../../services/user_service.dart';
import '../../widgets/account_menu_button.dart';
import '../../widgets/activity_edit_dialog.dart';
import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/aves_logo_widget.dart';
import '../../widgets/currency_badge_widget.dart';
import '../../widgets/currency_event_tile.dart';
import '../../widgets/date_range_dialog.dart';
import '../../widgets/filter_panel.dart';
import '../../widgets/form_parts.dart';
import '../../widgets/maml_viewer.dart';
import '../../widgets/stamp_widget.dart';
import '../../widgets/user_avatar.dart';

enum _MaintenanceSortMode { status, alphabetical, lastModified, lastActivity }

class AdminPrivilegesDashboard extends ConsumerStatefulWidget {
  const AdminPrivilegesDashboard({super.key});

  @override
  ConsumerState<AdminPrivilegesDashboard> createState() =>
      _AdminPrivilegesDashboardState();
}

class _AdminPrivilegesDashboardState
    extends ConsumerState<AdminPrivilegesDashboard> {
  bool _attentionView =
      false; // card «Fermi e in scadenza»: vista per motivo al posto della griglia
  final _userService = UserService();
  final _activityService = ActivityService();
  final _currencyService = CurrencyService();
  final _reportService = ReportService();
  final _ptaService = PtaService();
  final _p66Service = P66Service();
  final _searchCtrl = TextEditingController();

  bool _loading = true;
  int _pendingActivities = 0;
  int _activePtaCount = 0;
  int _pendingAcksCount = 0;
  List<_MaintenanceUserRow> _rows = [];
  // Utenti con licenze solo su macchine fuori da «Elicotteri da mostrare»:
  // esclusi da conteggi e azioni, compaiono solo filtrando per licenza.
  List<_MaintenanceUserRow> _otherRows = [];
  String _search = '';
  final List<int> _orgUnitChipIds = [];
  final List<int> _licenseTypeChipIds = [];
  final List<String> _statusChipFilters = [];
  final List<int> _helicopterTypeIds = [];
  final List<int> _privilegeTypeIds = [];
  // Timbro: categoria del timbro ('C', 'B', 'A', `stampKind`) o '-' = senza.
  final List<String> _stampFilters = [];
  // Numero di timbro esatto («17» = 017), separato dalla ricerca per nome.
  String _stampNumber = '';
  final _stampCtrl = TextEditingController();
  bool _andMode = false;
  bool _onlyTi = false;
  bool _onlyEtp = false;
  _MaintenanceSortMode _sortMode = _MaintenanceSortMode.status;
  // Elicotteri su cui si calcola GO / NO GO; null = tutti.
  Set<int>? _goHeliIds;
  // Criterio currency: false = MdQ (privilegio, ultima attività + 6 mesi),
  // true = P-66 66.A.20(b)2 (`p66RequiredDays` giornate in 24 mesi + NAM e MHF).
  // ponytail: preferenza per dispositivo, nel profilo se servisse ovunque.
  bool _p66 = false;
  static const _p66PrefsKey = 'currency_criterion_p66';

  @override
  void initState() {
    super.initState();
    GhDbService().changes.addListener(_loadData);
    _loadGoHeliIds().then((ids) async {
      _goHeliIds = ids;
      _p66 =
          (await SharedPreferences.getInstance()).getBool(_p66PrefsKey) ??
          false;
      if (mounted) _loadData();
    });
  }

  @override
  void dispose() {
    GhDbService().changes.removeListener(_loadData);
    _searchCtrl.dispose();
    _stampCtrl.dispose();
    super.dispose();
  }

  Future<void> _setP66(bool value) async {
    if (value == _p66) return;
    setState(() => _p66 = value);
    await (await SharedPreferences.getInstance()).setBool(_p66PrefsKey, value);
    await _loadData();
  }

  void _toggleFilterId(List<int> values, int id) {
    setState(() {
      if (values.contains(id)) {
        values.remove(id);
      } else {
        values.add(id);
      }
    });
  }

  void _toggleFilterValue(List<String> values, String value) {
    setState(() {
      if (values.contains(value)) {
        values.remove(value);
      } else {
        values.add(value);
      }
    });
  }

  bool _matchSelectedValues<T>(
    List<T> selected,
    bool Function(T value) predicate,
  ) {
    if (selected.isEmpty) {
      return true;
    }
    return _andMode ? selected.every(predicate) : selected.any(predicate);
  }

  int get _activeFilterCount =>
      _orgUnitChipIds.length +
      _licenseTypeChipIds.length +
      _statusChipFilters.length +
      _helicopterTypeIds.length +
      _privilegeTypeIds.length +
      _stampFilters.length +
      (_stampNumber.trim().isEmpty ? 0 : 1) +
      (_onlyTi ? 1 : 0) +
      (_onlyEtp ? 1 : 0);

  void _clearFilters() {
    setState(() {
      _orgUnitChipIds.clear();
      _licenseTypeChipIds.clear();
      _statusChipFilters.clear();
      _helicopterTypeIds.clear();
      _privilegeTypeIds.clear();
      _stampFilters.clear();
      _stampNumber = '';
      _stampCtrl.clear();
      _onlyTi = false;
      _onlyEtp = false;
      _search = '';
      _searchCtrl.clear();
    });
  }

  static const _matrixDefaultHeliPrefsKey =
      'privilege_matrix_default_helicopter_ids';

  Future<Set<int>> _loadDefaultHeliIds(
    List<HelicopterType> helicopterTypes,
  ) async {
    final allIds = helicopterTypes.map((h) => h.id).toSet();
    // Filtro elicottero attivo in dashboard: ha sempre priorità sul
    // predefinito salvato, altrimenti un elicottero escluso a schermo
    // rischia di rientrare nel PDF tramite un vecchio "predefinito".
    if (_helicopterTypeIds.isNotEmpty) {
      return _helicopterTypeIds.toSet();
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_matrixDefaultHeliPrefsKey);
    if (saved == null) {
      return _goHeliIds?.toSet() ?? allIds;
    }
    if (saved.length == 1 && saved.first == 'all') {
      return allIds;
    }
    final restored = saved.map(int.parse).where(allIds.contains).toSet();
    return restored.isEmpty ? allIds : restored;
  }

  Future<void> _saveDefaultHeliIds(Set<int> ids, int totalCount) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _matrixDefaultHeliPrefsKey,
      ids.length == totalCount
          ? ['all']
          : ids.map((id) => id.toString()).toList(),
    );
  }

  // Preferenza nel profilo dell'admin (UserService.viewHelicopterIds): vale
  // su ogni dispositivo e filtra anche le sue notifiche privilegio scaduto.
  Future<Set<int>?> _loadGoHeliIds() async {
    final userId = ref.read(authProvider).userProfile?.id;
    return userId == null ? null : _userService.viewHelicopterIds(userId);
  }

  Future<void> _saveGoHeliIds(Set<int>? ids) async {
    final userId = ref.read(authProvider).userProfile?.id;
    if (userId != null) await _userService.setViewHelicopterIds(userId, ids);
  }

  String _goHeliSummary(List<HelicopterType> helicopterTypes) {
    final ids = _goHeliIds;
    if (ids == null) return 'Tutti';
    return helicopterTypes
        .where((h) => ids.contains(h.id))
        .map((h) => h.code)
        .join(', ');
  }

  /// [save]: da Opzioni, solo "Salva" (sempre nel profilo); dalla dashboard
  /// anche "Applica" per la sola sessione.
  Future<void> _chooseGoHelicopters({bool save = false}) async {
    final helicopterTypes = ref.read(authProvider).helicopterTypes;
    final selected = (_goHeliIds ?? helicopterTypes.map((h) => h.id)).toSet();
    var saveAsDefault = save;
    final desk = desktopWidth(context, max: 800);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Elicotteri da mostrare'),
          content: SizedBox(
            width: desk ?? double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Privilegi e licenze degli altri elicotteri non incidono '
                  'sullo stato GO / NO GO. '
                  '${save ? 'La scelta' : 'Con "Imposta predefiniti" la scelta'} '
                  'resta nel tuo profilo e vale anche per le tendine '
                  'elicotteri e per le notifiche di privilegio scaduto.',
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setDialogState(
                      () => selected.length == helicopterTypes.length
                          ? selected.clear()
                          : selected.addAll(helicopterTypes.map((h) => h.id)),
                    ),
                    child: Text(
                      selected.length == helicopterTypes.length
                          ? 'Deseleziona tutti'
                          : 'Seleziona tutti',
                    ),
                  ),
                ),
                Flexible(
                  child: _listOrGrid(
                    desk != null,
                    200,
                    48,
                    helicopterTypes
                        .map(
                          (heli) => CheckboxListTile(
                            dense: true,
                            title: Text(
                              heli.code,
                              overflow: TextOverflow.ellipsis,
                            ),
                            value: selected.contains(heli.id),
                            onChanged: (checked) => setDialogState(() {
                              if (checked == true) {
                                selected.add(heli.id);
                              } else {
                                selected.remove(heli.id);
                              }
                            }),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annulla'),
            ),
            if (!save)
              TextButton.icon(
                onPressed: selected.isEmpty
                    ? null
                    : () {
                        saveAsDefault = true;
                        Navigator.of(ctx).pop(true);
                      },
                icon: const Icon(Icons.bookmark_outline, size: 18),
                label: const Text('Imposta predefiniti'),
              ),
            ElevatedButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: Text(save ? 'Salva' : 'Applica'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final ids = selected.length == helicopterTypes.length ? null : selected;
    if (saveAsDefault) {
      await _saveGoHeliIds(ids);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Elicotteri da mostrare salvati')),
      );
    }
    setState(() => _goHeliIds = ids);
    await _loadData();
  }

  Future<void> _printPrivilegeMatrix() async {
    final helicopterTypes = ref.read(authProvider).helicopterTypes;
    final selectedHeliIds = await _loadDefaultHeliIds(helicopterTypes);
    if (!mounted) return;
    final desk = desktopWidth(context, max: 800);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            'Certifying Staff List · criterio ${_p66 ? 'P-66' : 'MdQ'}',
          ),
          content: SizedBox(
            width: desk ?? double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text('Elicotteri'),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setDialogState(
                        () => selectedHeliIds.length == helicopterTypes.length
                            ? selectedHeliIds.clear()
                            : selectedHeliIds.addAll(
                                helicopterTypes.map((h) => h.id),
                              ),
                      ),
                      child: Text(
                        selectedHeliIds.length == helicopterTypes.length
                            ? 'Deseleziona tutti'
                            : 'Seleziona tutti',
                      ),
                    ),
                  ],
                ),
                Flexible(
                  child: _listOrGrid(
                    desk != null,
                    200,
                    48,
                    helicopterTypes
                        .map(
                          (heli) => CheckboxListTile(
                            dense: true,
                            title: Text(heli.code),
                            value: selectedHeliIds.contains(heli.id),
                            onChanged: (checked) => setDialogState(() {
                              if (checked == true) {
                                selectedHeliIds.add(heli.id);
                              } else {
                                selectedHeliIds.remove(heli.id);
                              }
                            }),
                          ),
                        )
                        .toList(),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: selectedHeliIds.isEmpty
                        ? null
                        : () async {
                            await _saveDefaultHeliIds(
                              selectedHeliIds,
                              helicopterTypes.length,
                            );
                            if (!ctx.mounted) return;
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Selezione salvata come predefinita',
                                ),
                              ),
                            );
                          },
                    icon: const Icon(Icons.bookmark_outline, size: 18),
                    label: const Text('Imposta predefiniti'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annulla'),
            ),
            ElevatedButton(
              onPressed: selectedHeliIds.isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: const Text('Stampa'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await _reportService.downloadPrivilegeMatrix(
      orgUnitId: _orgUnitChipIds.length == 1 ? _orgUnitChipIds.first : null,
      helicopterTypeIds: selectedHeliIds.length == helicopterTypes.length
          ? null
          : selectedHeliIds.toList(),
      licenseTypeId: _licenseTypeChipIds.length == 1
          ? _licenseTypeChipIds.first
          : null,
      p66: _p66,
    );
  }

  Future<void> _loadData() async {
    final users = await _userService.getAllUsers();
    final pendingActivities = await _activityService
        .getPendingMaintenanceActivities();
    final pendingSeminars = await _activityService
        .getPendingSeminarActivities();
    final pendingRequests = await _userService.getPrivilegeRequests(
      onlyPending: true,
    );
    final rows = <_MaintenanceUserRow>[];
    final others = <_MaintenanceUserRow>[];
    final scope = _goHeliIds;

    for (final user in users.where((item) => item.isApprovedMaint)) {
      final allLicenses = await _userService.getUserLicenses(user.id);
      final licenses = allLicenses
          .where((l) => scope == null || scope.contains(l.helicopterTypeId))
          .toList();
      final privileges = (await _userService.getUserPrivileges(user.id))
          .where((p) => scope == null || scope.contains(p.helicopterTypeId))
          .toList();
      final inScope = licenses.isNotEmpty || privileges.isNotEmpty;
      if (!inScope && allLicenses.isEmpty) {
        continue;
      }
      final status = await _currencyService.getMaintenanceCurrency(
        user.id,
        helicopterTypeIds: scope,
      );
      final lastActivity = await _activityService.getLastValidatedMaintenance(
        user.id,
      );

      final perPrivilegeCurrency = await _currencyService
          .getPerPrivilegeCurrency(user.id, helicopterTypeIds: scope);
      final p66 = _p66Service.forUser(user);

      (inScope ? rows : others).add(
        _MaintenanceUserRow(
          user: user,
          licenses: licenses,
          allLicenses: allLicenses,
          privileges: privileges,
          // La PTA non vista ferma in entrambi i criteri.
          status: _p66 && !status.isSuspended ? p66.asCurrency : status,
          lastActivityDate: lastActivity?.effectiveDate,
          perPrivilegeCurrency: perPrivilegeCurrency,
          p66: p66,
        ),
      );
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _pendingActivities =
          pendingActivities.length +
          pendingSeminars.length +
          pendingRequests.length;
      _activePtaCount = _ptaService.getActivePta().length;
      _pendingAcksCount = _ptaService.getPendingAcknowledgments().length;
      _rows = rows;
      _otherRows = others;
      _loading = false;
    });
  }

  List<_MaintenanceUserRow> _sortedRows(List<_MaintenanceUserRow> rows) {
    final sorted = List<_MaintenanceUserRow>.from(rows);
    switch (_sortMode) {
      case _MaintenanceSortMode.status:
        sorted.sort((a, b) {
          final priority = _statusPriority(
            a.status.status,
          ).compareTo(_statusPriority(b.status.status));
          if (priority != 0) {
            return priority;
          }
          return a.user.sortKey.compareTo(b.user.sortKey);
        });
        break;
      case _MaintenanceSortMode.alphabetical:
        sorted.sort((a, b) => a.user.sortKey.compareTo(b.user.sortKey));
        break;
      case _MaintenanceSortMode.lastModified:
        sorted.sort((a, b) => (b.user.updatedAt).compareTo(a.user.updatedAt));
        break;
      case _MaintenanceSortMode.lastActivity:
        sorted.sort((a, b) {
          final aDate = a.lastActivityDate ?? DateTime(1970);
          final bDate = b.lastActivityDate ?? DateTime(1970);
          return bDate.compareTo(aDate);
        });
        break;
    }
    return sorted;
  }

  int _statusPriority(CurrencyStatusEnum? status) {
    if (status == CurrencyStatusEnum.expired ||
        status == CurrencyStatusEnum.suspended) {
      return 0;
    }
    if (status == CurrencyStatusEnum.warning) {
      return 1;
    }
    if (status == CurrencyStatusEnum.noData) {
      return 2;
    }
    return 3;
  }

  List<_MaintenanceUserRow> _filteredRows() {
    return [
      ..._rows,
      if (_licenseTypeChipIds.isNotEmpty) ..._otherRows,
    ].where((row) {
      final search = _search.trim().toLowerCase();
      final matchesSearch =
          search.isEmpty ||
          row.user.fullName.toLowerCase().contains(search) ||
          (row.user.numeroLicenza ?? '').toLowerCase().contains(search);

      final rowStatusKey = (row.status.isExpired || row.status.isSuspended)
          ? 'expired'
          : row.status.isWarning
          ? 'warning'
          : row.status.isValid
          ? 'valid'
          : 'all';

      // Categoria su qualunque macchina, anche fuori dagli elicotteri mostrati.
      final licenseTypes = row.allLicenses
          .map((item) => item.licenseTypeId)
          .toSet();
      // AND tra le voci; dentro una voce: unità e stato sono valori unici
      // (sempre "almeno uno"), le altre seguono _andMode.
      final matchesFilters =
          (_orgUnitChipIds.isEmpty ||
              _orgUnitChipIds.contains(row.user.orgUnitId)) &&
          (_statusChipFilters.isEmpty ||
              _statusChipFilters.contains(rowStatusKey)) &&
          _matchSelectedValues<int>(
            _licenseTypeChipIds,
            licenseTypes.contains,
          ) &&
          matchPairs<int, int>(
            [
              for (final p in row.privileges)
                (p.helicopterTypeId, p.privilegeTypeId),
              // ponytail: -1 = macchina solo su licenza (UC-228, VC-180A...),
              // vale finché non si sceglie un privilegio.
              for (final l in row.allLicenses) (l.helicopterTypeId, -1),
            ],
            _helicopterTypeIds,
            _privilegeTypeIds,
            all: _andMode,
          );

      final matchesQualifications =
          (!_onlyTi || row.user.isTi) && (!_onlyEtp || row.user.isEtp);
      final stamps = row.user.timbri;
      final stampNo = int.tryParse(_stampNumber.trim());
      final matchesStamp =
          (stampNo == null || stamps.contains(stampNo)) &&
          (_stampFilters.isEmpty ||
              (stamps.isEmpty
                  ? _stampFilters.contains('-')
                  : stamps.any(
                      (n) => _stampFilters.contains(stampKind(n).$1),
                    )));

      return matchesSearch &&
          matchesFilters &&
          matchesQualifications &&
          matchesStamp;
    }).toList();
  }

  Future<void> _launchMaintenanceEmail(List<_MaintenanceUserRow> rows) async {
    final recipients = rows
        .where(
          (row) => row.user.email != null && row.user.email!.trim().isNotEmpty,
        )
        .toList();
    if (recipients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nessun indirizzo email disponibile.')),
      );
      return;
    }

    final uri = Uri(
      scheme: 'mailto',
      path: recipients.map((row) => row.user.email!.trim()).join(','),
      queryParameters: {
        'subject': 'AVES - Avviso Scadenza Currency Manutentiva',
        'body': recipients
            .map(
              (row) =>
                  '${row.user.fullName} — ${row.status.statusText} — ${row.status.label}${row.status.expiryDate != null ? ' (Scadenza: ${_formatDate(row.status.expiryDate)})' : ''}',
            )
            .join('\n'),
      },
    );
    await launchUrl(uri);
  }

  Future<void> _emailExpiringUsers() async {
    final rowsToNotify = _rows
        .where(
          (row) =>
              row.status.isWarning ||
              row.status.isExpired ||
              row.status.isSuspended,
        )
        .toList();
    await _launchMaintenanceEmail(rowsToNotify);
  }

  Future<void> _showUserDetail(_MaintenanceUserRow row) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ServiceRecordDialog(
        initialRow: row,
        reload: () async {
          await _loadData();
          return [
            ..._rows,
            ..._otherRows,
          ].where((r) => r.user.id == row.user.id).firstOrNull;
        },
        onEmail: (r) => _launchMaintenanceEmail([r]),
        privilegeTypes: ref.read(authProvider).privilegeTypes,
      ),
    );
  }

  /// Privilegi scaduti: togli o riabilita con OJT. In coda gli utenti NO GO
  /// per altri motivi (seminario, ...), che si gestiscono dalla scheda.
  Future<void> _showExpired() async {
    final df = DateFormat('dd/MM/yyyy');
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) {
          final privs =
              [
                for (final r in _rows)
                  for (final ps in r.perPrivilegeCurrency)
                    if (ps.status.isExpired) (r, ps),
              ]..sort(
                (a, b) => (a.$2.status.expiryDate ?? DateTime(0)).compareTo(
                  b.$2.status.expiryDate ?? DateTime(0),
                ),
              );
          final others = _rows.where(
            (r) =>
                (r.status.isExpired || r.status.isSuspended) &&
                !r.perPrivilegeCurrency.any((ps) => ps.status.isExpired),
          );
          Future<void> after(bool changed) async {
            if (!changed) return;
            await _loadData();
            if (c.mounted) setD(() {});
          }

          Future<void> open(_MaintenanceUserRow r) async {
            await _showUserDetail(r);
            if (c.mounted) setD(() {});
          }

          DataCell cell(String text, double width) => DataCell(
            SizedBox(
              width: width,
              child: Text(text, overflow: TextOverflow.ellipsis),
            ),
          );
          DataCell user(_MaintenanceUserRow r) => DataCell(
            SizedBox(
              width: 200,
              child: Text(r.user.fullName, overflow: TextOverflow.ellipsis),
            ),
            onTap: () => open(r),
          );
          return AlertDialog(
            title: Text('Currency scadute (${privs.length + others.length})'),
            content: SizedBox(
              width: 920,
              child: privs.isEmpty && others.isEmpty
                  ? const Text('Nessuna currency scaduta.')
                  : SingleChildScrollView(
                      child: DataTable(
                        headingRowHeight: 36,
                        dataRowMinHeight: 36,
                        dataRowMaxHeight: 44,
                        columnSpacing: 16,
                        columns: const [
                          DataColumn(label: Text('Utente')),
                          DataColumn(label: Text('Elicottero')),
                          DataColumn(label: Text('Privilegio')),
                          DataColumn(label: Text('Scadenza')),
                          DataColumn(label: Text('')),
                        ],
                        rows: [
                          for (final (r, ps) in privs)
                            DataRow(
                              cells: [
                                user(r),
                                DataCell(Text(ps.helicopterCode)),
                                cell(ps.privilegeName, 220),
                                DataCell(
                                  Text(
                                    ps.status.expiryDate == null
                                        ? 'mai svolto'
                                        : df.format(ps.status.expiryDate!),
                                  ),
                                ),
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TextButton(
                                        onPressed: () async => after(
                                          await _revokePrivilege(c, r.user, ps),
                                        ),
                                        child: const Text('Togli'),
                                      ),
                                      FilledButton.tonal(
                                        onPressed: () async => after(
                                          await _registerOjt(
                                            c,
                                            ref,
                                            r.user,
                                            heliId: ps.helicopterTypeId,
                                            privId: ps.privilegeTypeId,
                                            licId: ps.licenseTypeId,
                                          ),
                                        ),
                                        child: const Text('Riabilita (OJT)'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          for (final r in others)
                            DataRow(
                              cells: [
                                user(r),
                                const DataCell(Text('-')),
                                cell(r.status.label, 220),
                                DataCell(
                                  Text(
                                    r.status.expiryDate == null
                                        ? '-'
                                        : df.format(r.status.expiryDate!),
                                  ),
                                ),
                                DataCell(
                                  TextButton(
                                    onPressed: () => open(r),
                                    child: const Text('Apri scheda'),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(),
                child: const Text('Chiudi'),
              ),
            ],
          );
        },
      ),
    );
  }

  ({
    String key,
    String title,
    IconData icon,
    Color color,
    int severity,
    String detail,
    String badge,
    Color badgeColor,
  })
  _classifyAttentionRow(_MaintenanceUserRow row) {
    final expiredPrivs =
        row.perPrivilegeCurrency.where((p) => p.status.isExpired).toList()
          ..sort(
            (a, b) => (a.status.expiryDate ?? DateTime(1970)).compareTo(
              b.status.expiryDate ?? DateTime(1970),
            ),
          );
    final warningPrivs =
        row.perPrivilegeCurrency.where((p) => p.status.isWarning).toList()
          ..sort(
            (a, b) => (a.status.expiryDate ?? DateTime(1970)).compareTo(
              b.status.expiryDate ?? DateTime(1970),
            ),
          );

    String formatPrivList(List<PrivilegeCurrencyStatus> list, String suffix) {
      if (list.isEmpty) return '';
      final head = list
          .take(2)
          .map((p) => '${p.helicopterCode} · ${p.privilegeName}')
          .join('  •  ');
      final extra = list.length > 2 ? ' (+${list.length - 2} $suffix)' : '';
      return '$head$extra';
    }

    if (row.status.isSuspended) {
      final ptaText = row.status.label.replaceFirst(
        'Currency Manutentiva — ',
        '',
      );
      final extra = expiredPrivs.isNotEmpty
          ? '  ·  ${expiredPrivs.length} priv. scad.'
          : '';
      return (
        key: 'pta',
        title: 'Sospesi per PTA non visionata',
        icon: Icons.block,
        color: const Color(0xFF8E44AD),
        severity: 0,
        detail: '$ptaText$extra',
        badge: 'NO GO – PTA',
        badgeColor: const Color(0xFF8E44AD),
      );
    }

    final p66 = row.p66;
    if (_p66 && p66 != null) {
      final color = row.status.isWarning
          ? AppColors.currencyWarning
          : AppColors.currencyExpired;
      final noSeminar = !p66.hasRequiredSeminars;
      final warn = row.status.isWarning;
      return (
        key: noSeminar ? 'p66_sem' : (warn ? 'p66_quasi' : 'p66_mesi'),
        title: noSeminar
            ? 'Seminario NAM / MHF mancante negli ultimi 24 mesi'
            : warn
            ? 'Da $p66WarningDays a ${p66RequiredDays - 1} giornate utili negli ultimi 24 mesi'
            : 'Meno di $p66WarningDays giornate utili negli ultimi 24 mesi',
        icon: noSeminar ? Icons.school_outlined : Icons.calendar_month_outlined,
        color: color,
        severity: row.status.isWarning ? 1 : 0,
        detail: p66.statusReason,
        badge: '${p66.days.counted}/$p66RequiredDays gg',
        badgeColor: color,
      );
    }

    if (row.status.isExpired && row.status.label.contains('seminario')) {
      final semText = row.status.label.replaceFirst(
        'Currency Manutentiva – ',
        '',
      );
      final extra = expiredPrivs.isNotEmpty
          ? '  ·  +${expiredPrivs.length} priv. scad.'
          : '';
      final (badge, badgeColor) = expiryBadge(
        row.status.expiryDate,
        never: 'Mancante',
      );
      return (
        key: 'sem_exp',
        title: 'Seminario NAM / MHF scaduto o mancante',
        icon: Icons.school_outlined,
        color: AppColors.currencyExpired,
        severity: 0,
        detail: '${semText[0].toUpperCase()}${semText.substring(1)}$extra',
        badge: badge,
        badgeColor: badgeColor,
      );
    }

    if (row.status.isExpired || expiredPrivs.isNotEmpty) {
      final privDetail = expiredPrivs.isNotEmpty
          ? formatPrivList(expiredPrivs, 'scad.')
          : row.status.label.replaceFirst('Currency Manutentiva — ', '');
      final warnExtra = warningPrivs.isNotEmpty
          ? '  ·  ${warningPrivs.length} in scad.'
          : '';
      final worstDate = expiredPrivs.isNotEmpty
          ? expiredPrivs.first.status.expiryDate
          : row.status.expiryDate;
      final (badge, badgeColor) = expiryBadge(worstDate, never: 'Mai svolta');
      return (
        key: 'priv_exp',
        title: 'Privilegi manutentivi scaduti',
        icon: Icons.build_circle_outlined,
        color: AppColors.currencyExpired,
        severity: 0,
        detail: '$privDetail$warnExtra',
        badge: badge,
        badgeColor: badgeColor,
      );
    }

    if (row.status.isWarning && row.status.label.contains('seminario')) {
      final semText = row.status.label.replaceFirst(
        'Currency Manutentiva – ',
        '',
      );
      final extra = warningPrivs.isNotEmpty
          ? '  ·  +${warningPrivs.length} priv. in scad.'
          : '';
      final (badge, badgeColor) = expiryBadge(
        row.status.secondaryExpiryDate ?? row.status.expiryDate,
      );
      return (
        key: 'sem_warn',
        title: 'Seminario NAM / MHF in scadenza',
        icon: Icons.school_outlined,
        color: AppColors.currencyWarning,
        severity: 1,
        detail: '${semText[0].toUpperCase()}${semText.substring(1)}$extra',
        badge: badge,
        badgeColor: badgeColor,
      );
    }

    if (row.status.isWarning || warningPrivs.isNotEmpty) {
      final privDetail = warningPrivs.isNotEmpty
          ? formatPrivList(warningPrivs, 'in scad.')
          : row.status.label.replaceFirst('Currency Manutentiva — ', '');
      final nearestDate = warningPrivs.isNotEmpty
          ? warningPrivs.first.status.expiryDate
          : row.status.expiryDate;
      final (badge, badgeColor) = expiryBadge(nearestDate);
      return (
        key: 'priv_warn',
        title: 'Privilegi manutentivi in scadenza',
        icon: Icons.schedule,
        color: AppColors.currencyWarning,
        severity: 1,
        detail: privDetail,
        badge: badge,
        badgeColor: badgeColor,
      );
    }

    return (
      key: 'other',
      title: 'Dati non disponibili',
      icon: Icons.help_outline,
      color: AppColors.textSecondary,
      severity: 2,
      detail: row.status.label,
      badge: row.status.statusText,
      badgeColor: AppColors.textSecondary,
    );
  }

  Widget _buildAttentionPanel(List<_MaintenanceUserRow> attentionRows) {
    final noGoCount = attentionRows
        .where((r) => r.status.isExpired || r.status.isSuspended)
        .length;
    final warnCount = attentionRows.where((r) => r.status.isWarning).length;

    final byKey =
        <
          String,
          ({
            String title,
            IconData icon,
            Color color,
            int severity,
            List<
              (
                _MaintenanceUserRow row,
                String detail,
                String badge,
                Color badgeColor,
              )
            >
            items,
          })
        >{};

    final far = DateTime(9999); // dentro ogni gruppo: prima chi scade prima
    final sorted = [...attentionRows]
      ..sort(
        (a, b) =>
            (a.status.expiryDate ?? far).compareTo(b.status.expiryDate ?? far),
      );
    for (final row in sorted) {
      final info = _classifyAttentionRow(row);
      final group = byKey.putIfAbsent(
        info.key,
        () => (
          title: info.title,
          icon: info.icon,
          color: info.color,
          severity: info.severity,
          items: [],
        ),
      );
      group.items.add((row, info.detail, info.badge, info.badgeColor));
    }

    final groups = byKey.values.toList()
      ..sort((a, b) {
        final bySeverity = a.severity.compareTo(
          b.severity,
        ); // prima i NO GO, poi le scadenze
        if (bySeverity != 0) return bySeverity;
        return b.items.length.compareTo(a.items.length);
      });

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.currencyExpired.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: AppColors.currencyExpired,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fermi e in scadenza (${attentionRows.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Raggruppati per motivo (gruppi più numerosi prima) · $noGoCount NO GO, $warnCount in scadenza',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (noGoCount > 0)
                  TextButton.icon(
                    onPressed: _showExpired,
                    icon: const Icon(Icons.build_outlined, size: 16),
                    label: const Text('Azioni OJT'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < groups.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _buildAttentionGroupCard(groups[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAttentionGroupCard(
    ({
      String title,
      IconData icon,
      Color color,
      int severity,
      List<
        (_MaintenanceUserRow row, String detail, String badge, Color badgeColor)
      >
      items,
    })
    group,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: group.color.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: group.color.withValues(alpha: 0.16),
              border: Border(
                bottom: BorderSide(color: group.color.withValues(alpha: 0.3)),
              ),
            ),
            child: Row(
              children: [
                Icon(group.icon, size: 16, color: group.color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    group.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: group.color,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${group.items.length}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < group.items.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                color: AppColors.border.withValues(alpha: 0.5),
              ),
            _buildAttentionUserTile(group.items[i], group.color),
          ],
        ],
      ),
    );
  }

  Widget _buildAttentionUserTile(
    (_MaintenanceUserRow row, String detail, String badge, Color badgeColor)
    item,
    Color groupColor,
  ) {
    final (row, detail, badge, badgeColor) = item;
    final meta = [
      if (row.user.orgUnitName.isNotEmpty) row.user.orgUnitName,
      if (row.user.isTi) 'TI',
      if (row.user.isEtp) 'ETP',
    ].join(' · ');
    return InkWell(
      onTap: () => _showUserDetail(row),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            UserAvatar(user: row.user, radius: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          row.user.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: badgeColor.withValues(alpha: 0.6)),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: badgeColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserGrid(List<_MaintenanceUserRow> filteredRows) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: filteredRows.length,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 110,
        childAspectRatio: 1.0,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemBuilder: (context, index) {
        final row = filteredRows[index];
        final backgroundColor = row.status.isExpired || row.status.isSuspended
            ? const Color(0xFF3A0A0A)
            : row.status.isWarning
            ? const Color(0xFF3A2A0A)
            : row.status.isValid
            ? const Color(0xFF1A3A1A)
            : AppColors.surface;
        final borderColor = row.status.isExpired || row.status.isSuspended
            ? const Color(0xFFC0392B)
            : row.status.isWarning
            ? const Color(0xFFE67E22)
            : row.status.isValid
            ? const Color(0xFF27AE60)
            : AppColors.border;
        return InkWell(
          onTap: () => _showUserDetail(row),
          borderRadius: BorderRadius.circular(12),
          child: Card(
            color: backgroundColor,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor, width: 1.5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  Expanded(
                    child: Center(child: UserAvatar.fill(user: row.user)),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          row.user.nome,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          row.user.cognome,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildNavigationDrawer() {
    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Navigazione',
              style: Theme.of(context).textTheme.titleLarge,
              softWrap: true,
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.add_task_outlined),
              title: const Text('Inserisci Attività'),
              onTap: () {
                Navigator.of(context).pop();
                context.go('/admin/insert');
              },
            ),
            ListTile(
              leading: const Icon(Icons.grid_on_outlined),
              title: const Text('Certifying Staff List'),
              onTap: () {
                Navigator.of(context).pop();
                _printPrivilegeMatrix();
              },
            ),
            ListTile(
              leading: const Icon(Icons.assignment_outlined),
              title: const Text('Registro D-P3-02'),
              onTap: () {
                Navigator.of(context).pop();
                _printRegister();
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Impostazioni'),
              onTap: () {
                Navigator.of(context).pop();
                _openOptions();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openOptions() async {
    final helicopterTypes = ref.read(authProvider).helicopterTypes;
    final action = await showDialog<VoidCallback>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Impostazioni'),
        children: [
          // Impostazioni Currency e Opzioni unite (richiesta 08/12).
          ListTile(
            leading: const Icon(Icons.rule_outlined),
            title: const Text('Criteri currency e carrozzelle'),
            onTap: () =>
                Navigator.of(ctx).pop(() => context.go('/admin/settings')),
          ),
          ListTile(
            leading: const Icon(Icons.account_tree_outlined),
            title: const Text('Unità organizzative'),
            onTap: () => Navigator.of(ctx).pop(_manageOrgUnits),
          ),
          ListTile(
            leading: const Icon(Icons.build_outlined),
            title: const Text('Tipi di attività OL'),
            onTap: () => Navigator.of(ctx).pop(_manageActivityTypes),
          ),
          ListTile(
            leading: const Icon(Icons.flight_outlined),
            title: const Text('Elicotteri da mostrare'),
            subtitle: Text(
              _goHeliSummary(helicopterTypes),
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () =>
                Navigator.of(ctx).pop(() => _chooseGoHelicopters(save: true)),
          ),
        ],
      ),
    );
    action?.call();
  }

  Future<void> _manageActivityTypes() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final types = _userService.getActivityTypes();
          final desk = desktopWidth(ctx, max: 1000);
          Future<void> edit(String? old) async {
            if (await _editActivityType(old)) setDialogState(() {});
          }

          return AlertDialog(
            title: const Text('Tipi di attività OL'),
            content: SizedBox(
              width: desk ?? 480,
              height: 420,
              child: _listOrGrid(desk != null, 320, 56, [
                for (final t in types)
                  ListTile(
                    title: Text(t, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.edit_outlined, size: 18),
                    onTap: () => edit(t),
                  ),
              ]),
            ),
            actions: [
              TextButton.icon(
                onPressed: () => edit(null),
                icon: const Icon(Icons.add),
                label: const Text('Nuovo tipo'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Chiudi'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// true se la lista dei tipi attività è cambiata.
  Future<bool> _editActivityType(String? old) async {
    final ctrl = TextEditingController(text: old);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          old == null ? 'Nuovo tipo attività' : 'Modifica tipo attività',
        ),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nome'),
          ),
        ),
        actions: [
          if (old != null)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: () => Navigator.of(ctx).pop('delete'),
              child: const Text('Elimina'),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    final value = ctrl.text;
    ctrl.dispose();
    if (choice == null) return false;
    try {
      await _userService.saveActivityType(
        old: old,
        value: choice == 'delete' ? null : value,
      );
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
      return false;
    }
  }

  Future<void> _manageOrgUnits() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final units = ref.read(authProvider).orgUnits;
          final desk = desktopWidth(ctx, max: 1000);
          Future<void> edit(OrgUnit? unit) async {
            if (await _editOrgUnit(unit)) setDialogState(() {});
          }

          return AlertDialog(
            title: const Text('Unità organizzative'),
            content: SizedBox(
              width: desk ?? 480,
              height: 420,
              child: _listOrGrid(desk != null, 320, 56, [
                for (final u in units)
                  ListTile(
                    leading: SizedBox(
                      width: 64,
                      child: Text(
                        u.code,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    title: Text(u.name, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.edit_outlined, size: 18),
                    onTap: () => edit(u),
                  ),
              ]),
            ),
            actions: [
              TextButton.icon(
                onPressed: () => edit(null),
                icon: const Icon(Icons.add),
                label: const Text('Nuova unità'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Chiudi'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// true se l'unità è stata salvata.
  Future<bool> _editOrgUnit(OrgUnit? unit) async {
    final codeCtrl = TextEditingController(text: unit?.code);
    final nameCtrl = TextEditingController(text: unit?.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(unit == null ? 'Nuova unità' : 'Modifica unità'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Sigla'),
              ),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    final code = codeCtrl.text;
    final name = nameCtrl.text;
    codeCtrl.dispose();
    nameCtrl.dispose();
    if (ok != true) return false;
    try {
      await UserService().saveOrgUnit(id: unit?.id, code: code, name: name);
      await ref.read(authProvider).reloadOrgUnits();
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
      return false;
    }
  }

  Widget _buildStatCardsSection(
    List<_StatCardData> statCardData,
    bool isMobileLayout,
  ) {
    if (isMobileLayout) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: statCardData.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.5,
        ),
        itemBuilder: (context, index) {
          final data = statCardData[index];
          return _StatCard(
            title: data.title,
            value: data.value,
            icon: data.icon,
            color: data.color,
            onTap: data.onTap,
          );
        },
      );
    }
    return SizedBox(
      height: 76,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: statCardData.asMap().entries.map((entry) {
          final idx = entry.key;
          final data = entry.value;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: idx == 0 ? 0 : 12),
              child: _StatCard(
                title: data.title,
                value: data.value,
                icon: data.icon,
                color: data.color,
                onTap: data.onTap,
                compact: true,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final filteredRows = _sortedRows(_filteredRows());
    final approvedUsersCount = _rows.length;
    final expiredCount = _rows
        .where((row) => row.status.isExpired || row.status.isSuspended)
        .length;
    final warningCount = _rows.where((row) => row.status.isWarning).length;
    final validCount = _rows.where((row) => row.status.isValid).length;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobileLayout = screenWidth < 650;

    final statCardData = <_StatCardData>[
      _StatCardData(
        title: 'Attività manutentive in attesa',
        value: '$_pendingActivities',
        icon: Icons.pending_actions,
        onTap: () => context.go('/admin/validate'),
      ),
      _StatCardData(
        title: 'Utenti manutenzione approvati',
        value: '$approvedUsersCount',
        icon: Icons.groups,
        onTap: () => context.go('/admin/users'),
      ),
      _StatCardData(
        title: 'Fermi e in scadenza',
        value: '${expiredCount + warningCount}',
        icon: Icons.warning_amber_rounded,
        color: _attentionView ? AppColors.currencyExpired : null,
        onTap: () => setState(() => _attentionView = !_attentionView),
      ),
      _StatCardData(
        title: 'PTA attive',
        value: '$_activePtaCount',
        icon: Icons.block,
        color: _activePtaCount > 0 ? const Color(0xFF8E44AD) : null,
        onTap: () => context.go('/admin/pta'),
      ),
      if (_pendingAcksCount > 0)
        _StatCardData(
          title: 'Prese visione da validare',
          value: '$_pendingAcksCount',
          icon: Icons.pending_actions,
          color: AppColors.currencyWarning,
          onTap: () => context.go('/admin/pta'),
        ),
    ];

    final content = [
      _buildStatCardsSection(statCardData, isMobileLayout),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Utenti con currency manutentiva (${filteredRows.length})',
            style: Theme.of(context).textTheme.titleLarge,
            softWrap: true,
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Criterio',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              FilterPill(
                label: 'MdQ',
                tooltip:
                    'Per privilegio: ultima attività + 6 mesi di calendario',
                selected: !_p66,
                onTap: () => _setP66(false),
              ),
              FilterPill(
                label: 'P-66',
                tooltip:
                    '6 mesi ($p66RequiredDays giornate utili) negli ultimi 24, NAM e MHF validi',
                selected: _p66,
                onTap: () => _setP66(true),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilterPill(
                label: 'NO GO ($expiredCount)',
                color: AppColors.currencyExpired,
                selected: _statusChipFilters.contains('expired'),
                onTap: () => _toggleFilterValue(_statusChipFilters, 'expired'),
              ),
              FilterPill(
                label: 'In scadenza ($warningCount)',
                color: AppColors.currencyWarning,
                selected: _statusChipFilters.contains('warning'),
                onTap: () => _toggleFilterValue(_statusChipFilters, 'warning'),
              ),
              FilterPill(
                label: 'GO ($validCount)',
                color: AppColors.currencyValid,
                selected: _statusChipFilters.contains('valid'),
                onTap: () => _toggleFilterValue(_statusChipFilters, 'valid'),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (filteredRows.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Nessun utente corrisponde ai filtri selezionati.',
              textAlign: TextAlign.center,
              softWrap: true,
            ),
          ),
        )
      else
        _attentionView
            ? _buildAttentionPanel(
                filteredRows.where((r) => !r.status.isValid).toList(),
              )
            : _buildUserGrid(filteredRows),
    ];

    return Scaffold(
      drawer: isMobileLayout ? _buildNavigationDrawer() : null,
      appBar: AppBar(
        leading: isMobileLayout
            ? Builder(
                builder: (ctx) => IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                ),
              )
            : const AdminAppBarLeading(fallbackRoute: '/admin/priv'),
        titleSpacing: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AvesLogoWidget(size: 32),
            const SizedBox(width: 8),
            Text(isMobileLayout ? 'CSL' : 'Manutenzione Currency'),
          ],
        ),
        centerTitle: true,
        actions: [
          PopupMenuButton<_MaintenanceSortMode>(
            icon: const Icon(Icons.sort),
            onSelected: (value) => setState(() => _sortMode = value),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _MaintenanceSortMode.status,
                child: Text('Predefinito (Stato)'),
              ),
              PopupMenuItem(
                value: _MaintenanceSortMode.alphabetical,
                child: Text('Alfabetico A-Z'),
              ),
              PopupMenuItem(
                value: _MaintenanceSortMode.lastModified,
                child: Text('Ultima modifica'),
              ),
              PopupMenuItem(
                value: _MaintenanceSortMode.lastActivity,
                child: Text('Ultima attività'),
              ),
            ],
          ),
          if (isMobileLayout)
            PopupMenuButton<String>(
              onSelected: (value) {
                switch (value) {
                  case 'email':
                    _emailExpiringUsers();
                    break;
                  case 'refresh':
                    ref.read(authProvider).sync();
                    break;
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'email',
                  child: Text('Invia avvisi scadenza'),
                ),
                const PopupMenuItem(
                  value: 'refresh',
                  child: Text('Aggiorna dashboard'),
                ),
              ],
            )
          else ...[
            IconButton(
              onPressed: _emailExpiringUsers,
              icon: const Icon(Icons.email_outlined),
              tooltip: '📧 Invia Avvisi Scadenza',
            ),
            IconButton(
              onPressed: ref.read(authProvider).sync,
              tooltip: 'Aggiorna dal server',
              icon: const Icon(Icons.refresh),
            ),
          ],
          const AccountMenuButton(),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final showDrawerLayout = constraints.maxWidth < 650;
                  if (!showDrawerLayout) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 300,
                          child: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              _buildNavigationSidebar(),
                              const SizedBox(height: 16),
                              _buildFiltersCard(auth),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.all(16),
                            children: content,
                          ),
                        ),
                      ],
                    );
                  }

                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildFiltersCard(auth),
                      const SizedBox(height: 16),
                      ...content,
                    ],
                  );
                },
              ),
            ),
    );
  }

  /// Registro giornate utili (D-P3-02): periodo predefinito = trimestre in
  /// corso, perché a fine trimestre il Reparto comunica il 25%.
  Future<void> _printRegister() async {
    final now = DateTime.now();
    final q = DateTime(now.year, (now.month - 1) ~/ 3 * 3 + 1);
    var period = DateTimeRange(start: q, end: DateTime(q.year, q.month + 3, 0));
    OrgUnit? unit;
    final units = ref.read(authProvider).orgUnits;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Registro D-P3-02'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Giornate utili per tecnico, precompilate con le attività '
                  'validate. Restano le firme in fondo.',
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    '${_formatDate(period.start)} – ${_formatDate(period.end)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () async {
                    final r = await showDateRangeDialog(
                      ctx,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(now.year + 1, 12, 31),
                      initialDateRange: period,
                    );
                    if (r != null) setDialogState(() => period = r);
                  },
                ),
                const SizedBox(height: 12),
                const Text('U.O.'),
                const SizedBox(height: 4),
                AppDropdown<OrgUnit?>(
                  initialValue: unit,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Tutte')),
                    for (final u in units)
                      DropdownMenuItem(
                        value: u,
                        child: Text(u.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => unit = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annulla'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Stampa'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _reportService.downloadUsefulDaysRegister(
      from: period.start,
      to: period.end,
      unit: unit,
    );
  }

  String _formatDate(DateTime? date) {
    if (date == null) {
      return '-';
    }
    return DateFormat('dd/MM/yyyy').format(date);
  }

  Widget _buildFiltersCard(AuthProvider auth) {
    const statusChips = [
      ('valid', 'GO', AppColors.currencyValid),
      ('warning', 'In scadenza', AppColors.currencyWarning),
      ('expired', 'NO GO', AppColors.currencyExpired),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FiltersHeader(active: _activeFilterCount, onClear: _clearFilters),
            const SizedBox(height: 8),
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                hintText: 'Cerca nome o licenza',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (value) => setState(() => _search = value),
            ),
            const SizedBox(height: 4),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.flight, size: 20),
              title: const Text(
                'Elicotteri da mostrare',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                _goHeliSummary(auth.helicopterTypes),
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.tune, size: 20),
              onTap: _chooseGoHelicopters,
            ),
            FilterSection(
              title: 'Stato currency',
              children: [
                for (final (key, label, color) in statusChips)
                  FilterPill(
                    label: label,
                    color: color,
                    selected: _statusChipFilters.contains(key),
                    onTap: () => _toggleFilterValue(_statusChipFilters, key),
                  ),
              ],
            ),
            FilterSection(
              title: 'Unità',
              children: [
                for (final unit in auth.orgUnits)
                  FilterPill(
                    label: unit.code,
                    tooltip: unit.name,
                    selected: _orgUnitChipIds.contains(unit.id),
                    onTap: () => _toggleFilterId(_orgUnitChipIds, unit.id),
                  ),
              ],
            ),
            FilterSection(
              title: 'Licenza',
              children: [
                for (final item in auth.licenseTypes)
                  FilterPill(
                    label: item.code,
                    tooltip: item.name,
                    selected: _licenseTypeChipIds.contains(item.id),
                    onTap: () => _toggleFilterId(_licenseTypeChipIds, item.id),
                  ),
              ],
            ),
            FilterSection(
              title: 'Macchine',
              children: [
                for (final heli in auth.helicopterTypes)
                  if (_goHeliIds?.contains(heli.id) ?? true)
                    FilterPill(
                      label: heli.code,
                      tooltip: heli.name,
                      selected: _helicopterTypeIds.contains(heli.id),
                      onTap: () => _toggleFilterId(_helicopterTypeIds, heli.id),
                    ),
              ],
            ),
            FilterSection(
              title: 'Privilegi',
              children: [
                for (final priv in auth.privilegeTypes)
                  FilterPill(
                    label: priv.code,
                    tooltip: priv.name,
                    selected: _privilegeTypeIds.contains(priv.id),
                    onTap: () => _toggleFilterId(_privilegeTypeIds, priv.id),
                  ),
              ],
            ),
            FilterSection(
              title: 'Timbro',
              children: [
                for (final (key, label, tip) in const [
                  ('C', 'C', 'Esagono, 001-099'),
                  ('B', 'B', 'Cerchio, 100-899'),
                  ('A', 'A', 'Quadrato, 900-999'),
                  ('-', 'Senza timbro', 'Nessun timbro assegnato'),
                ])
                  FilterPill(
                    label: label,
                    tooltip: tip,
                    selected: _stampFilters.contains(key),
                    onTap: () => _toggleFilterValue(_stampFilters, key),
                  ),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _stampCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      hintText: 'N. timbro',
                      prefixIcon: Icon(Icons.tag, size: 18),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _stampNumber = v),
                  ),
                ),
              ],
            ),
            FilterSection(
              title: 'Qualifiche istruttori',
              children: [
                FilterPill(
                  label: 'Solo TI',
                  selected: _onlyTi,
                  onTap: () => setState(() => _onlyTi = !_onlyTi),
                ),
                FilterPill(
                  label: 'Solo ETP',
                  selected: _onlyEtp,
                  onTap: () => setState(() => _onlyEtp = !_onlyEtp),
                ),
              ],
            ),
            FilterMatchMode(
              all: _andMode,
              onChanged: (value) => setState(() => _andMode = value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavigationSidebar() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Navigazione',
              style: Theme.of(context).textTheme.titleLarge,
              softWrap: true,
            ),
            const SizedBox(height: 16),
            _NavButton(
              label: 'Inserisci Attività',
              icon: Icons.add_task_outlined,
              onTap: () => context.go('/admin/insert'),
            ),
            const SizedBox(height: 8),
            _NavButton(
              label: 'Registro D-P3-02',
              icon: Icons.assignment_outlined,
              onTap: _printRegister,
            ),
            const SizedBox(height: 8),
            _NavButton(
              label: 'Certifying Staff List',
              icon: Icons.grid_on_outlined,
              onTap: _printPrivilegeMatrix,
            ),
            const SizedBox(height: 8),
            _NavButton(
              label: 'Registro timbri',
              icon: Icons.approval_outlined,
              onTap: _reportService.downloadStampRegister,
            ),
            const SizedBox(height: 8),
            _NavButton(
              label: 'Impostazioni',
              icon: Icons.settings_outlined,
              onTap: _openOptions,
            ),
          ],
        ),
      ),
    );
  }
}

class _MaintenanceUserRow {
  const _MaintenanceUserRow({
    required this.user,
    required this.licenses,
    required this.allLicenses,
    required this.privileges,
    required this.status,
    required this.lastActivityDate,
    this.perPrivilegeCurrency = const [],
    this.p66,
  });

  final UserProfile user;
  final List<UserLicense> licenses;
  // Anche fuori da «Elicotteri da mostrare»: per il filtro Licenza.
  final List<UserLicense> allLicenses;
  final List<UserPrivilege> privileges;
  final CurrencyStatus status;
  final DateTime? lastActivityDate;
  final List<PrivilegeCurrencyStatus> perPrivilegeCurrency;
  final P66UserData? p66;
}

class _StatCardData {
  const _StatCardData({
    required this.title,
    required this.value,
    required this.icon,
    this.color,
    this.onTap,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;
}

/// Revoca con conferma: la riga passa ad `active: false` e resta nello storico.
/// Voci di un dialog: da PC in griglia (celle [extent] x [height]), sul
/// telefono lista come prima.
Widget _listOrGrid(
  bool grid,
  double extent,
  double height,
  List<Widget> children,
) => grid
    ? GridView(
        shrinkWrap: true,
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: extent,
          mainAxisExtent: height,
        ),
        children: children,
      )
    : ListView(shrinkWrap: true, children: children);

Future<bool> _revokePrivilege(
  BuildContext context,
  UserProfile user,
  PrivilegeCurrencyStatus ps,
) async {
  final ok = await confirmAction(
    context,
    'Togli privilegio',
    'Togliere il privilegio ${ps.privilegeName} su ${ps.helicopterCode} a ${user.fullName}? Resta nello storico currency; l\'utente torna GO se era l\'unico privilegio scaduto.',
    'Togli',
  );
  if (!ok) return false;
  await UserService().removePrivilege(
    user.id,
    ps.helicopterTypeId,
    ps.privilegeTypeId,
    ps.licenseTypeId,
  );
  return true;
}

/// OJT di manutenzione: assegna i privilegi che mancano e li registra come
/// attività validate alla data dell'OJT, da cui la currency riparte.
Future<bool> _registerOjt(
  BuildContext context,
  WidgetRef ref,
  UserProfile user, {
  int? heliId,
  int? privId,
  int? licId,
}) async {
  final auth = ref.read(authProvider);
  final adminId = auth.userProfile?.id;
  final privs = auth.privilegeTypes;
  // Non filtrato per il GO/NO GO: serve sapere cosa è già assegnato ovunque.
  final current = await CurrencyService().getPerPrivilegeCurrency(user.id);
  final lics = await UserService().getUserLicenses(user.id);
  if (!context.mounted) return false;
  // Categorie dell'utente sull'elicottero: la scelta compare solo se più
  // d'una (B1.3 e B2); null = tutte.
  Map<int, String> catsOn(int? h) => {
    for (final l in lics)
      if (l.helicopterTypeId == h) l.licenseTypeId: l.licenseCode,
  };
  int? cat = licId;
  Map<int, String> options(String t, int? h, [int? c]) =>
      ojtOptions(t, h, privs, current, c);
  final helis = auth.visibleHelicopters(keep: heliId);
  // Elicottero bloccato (da riga privilegio): resta quello anche se vuoto.
  List<HelicopterType> helisFor(String t) => heliId != null
      ? helis
      : helis.where((h) => options(t, h.id).isNotEmpty).toList();
  var type = options(ojtTypes[1], heliId, licId).containsKey(privId)
      ? ojtTypes[1]
      : ojtTypes[0];
  var date = DateTime.now();
  var heli = heliId ?? helisFor(type).firstOrNull?.id;
  var selected = <int>{?privId};
  void setType(String t) {
    type = t;
    final hs = helisFor(t);
    if (heliId == null && !hs.any((h) => h.id == heli)) {
      heli = hs.firstOrNull?.id;
    }
    if (catsOn(heli).length < 2) cat = null;
    selected = selected.where(options(t, heli, cat).containsKey).toSet();
  }

  // ponytail: controller non disposto, come in _editActivity.
  final notes = TextEditingController();
  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4, top: 12),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
    ),
  );
  // Da PC: campi a sinistra, privilegi su due colonne a destra.
  final desk = desktopWidth(context, max: 1000);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) {
        final fields = <Widget>[
          label('Tipo'),
          AppDropdown<String>(
            initialValue: type,
            isDense: true,
            items: [
              for (final t in ojtTypes)
                DropdownMenuItem(value: t, child: Text(t)),
            ],
            onChanged: (v) => setD(() => setType(v ?? type)),
          ),
          label('Data OJT'),
          OutlinedButton.icon(
            icon: const Icon(Icons.event, size: 18),
            label: Text(DateFormat('dd/MM/yyyy').format(date)),
            onPressed: () async {
              final d = await showDateDialog(
                c,
                initialDate: date,
                firstDate: DateTime(2000),
                lastDate: DateTime.now(),
              );
              if (d != null) setD(() => date = d);
            },
          ),
          label('Elicottero'),
          AppDropdown<int>(
            // Il tipo cambia la lista e la scelta: ricrea il campo.
            key: ValueKey(type),
            initialValue: heli,
            isDense: true,
            items: [
              for (final h in helisFor(type))
                DropdownMenuItem(
                  value: h.id,
                  child: Text(h.code, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: heliId != null
                ? null
                : (v) => setD(() {
                    heli = v;
                    cat = null;
                    selected = {};
                  }),
          ),
          if (catsOn(heli).length > 1) ...[
            label('Categoria'),
            AppDropdown<int>(
              key: ValueKey('cat$heli'),
              initialValue: cat ?? 0,
              isDense: true,
              items: [
                const DropdownMenuItem(value: 0, child: Text('Tutte')),
                for (final MapEntry(:key, :value) in catsOn(heli).entries)
                  DropdownMenuItem(value: key, child: Text(value)),
              ],
              onChanged: (v) => setD(() {
                cat = v == 0 ? null : v;
                setType(type);
              }),
            ),
          ],
        ];
        final privileges = <Widget>[
          label('Privilegi'),
          if (options(type, heli, cat).isEmpty)
            Text(
              switch (ojtTypes.indexOf(type)) {
                1 => 'Nessun privilegio scaduto.',
                2 => 'Tutti i privilegi sono già assegnati.',
                _ => 'Nessun privilegio.',
              },
              style: const TextStyle(
                fontStyle: FontStyle.italic,
                color: AppColors.textSecondary,
              ),
            )
          else
            MultiCheckList<int>(
              options: options(type, heli, cat),
              selected: selected,
              onChanged: (ids) => setD(() => selected = ids),
              itemWidth: desk == null
                  ? null
                  : ((desk - 324) / 2).floorToDouble(),
            ),
        ];
        final note = <Widget>[
          label('Note'),
          TextField(
            controller: notes,
            maxLines: 2,
            decoration: const InputDecoration(isDense: true),
          ),
        ];
        return AlertDialog(
          title: Text(
            'OJT  ·  ${user.fullName}',
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: desk ?? 420,
            child: SingleChildScrollView(
              child: desk == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [...fields, ...privileges, ...note],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 300,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [...fields, ...note],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: privileges,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: heli == null || selected.isEmpty
                  ? null
                  : () => Navigator.of(c).pop(true),
              child: const Text('Registra OJT'),
            ),
          ],
        );
      },
    ),
  );
  final h = heli;
  if (ok != true || h == null || selected.isEmpty || adminId == null) {
    return false;
  }
  final missing = selected.where(
    (p) => !current.any(
      (s) =>
          s.helicopterTypeId == h &&
          s.privilegeTypeId == p &&
          catCovers(s.licenseTypeId, cat),
    ),
  );
  if (missing.isNotEmpty) {
    await UserService().setUserPrivileges(user.id, [
      for (final p in missing)
        {
          'helicopter_type_id': h,
          'privilege_type_id': p,
          'license_type_id': ?cat,
        },
    ], append: true);
  }
  final note = notes.text.trim();
  for (final p in selected) {
    await ActivityService().addMaintenanceActivityValidated(
      MaintenanceActivity(
        userId: user.id,
        helicopterTypeId: h,
        privilegeTypeId: p,
        licenseTypeId: cat,
        activityDate: date,
        activityType: type,
        description: note.isEmpty ? null : note,
        submittedBy: adminId,
      ),
      adminId,
    );
  }
  return true;
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    this.color,
    this.compact = false,
    this.onTap,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color? color;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppColors.secondary;
    if (compact) {
      final card = Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  softWrap: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      );
      return onTap != null
          ? InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: card,
            )
          : card;
    }

    final card = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: accent),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
              softWrap: true,
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(color: accent),
            ),
          ],
        ),
      ),
    );
    return onTap != null
        ? InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: card,
          )
        : card;
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      label: Text(label, softWrap: true),
      style: OutlinedButton.styleFrom(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );
  }
}

/// Scheda "stato di servizio" dell'utente: privilegi con currency a sinistra,
/// attività manutentive validate (ricerca, filtri, modifica, eliminazione)
/// a destra. A tutto schermo su desktop, colonna unica su schermi stretti.
class _ServiceRecordDialog extends ConsumerStatefulWidget {
  const _ServiceRecordDialog({
    required this.initialRow,
    required this.reload,
    required this.onEmail,
    required this.privilegeTypes,
  });

  final _MaintenanceUserRow initialRow;
  final Future<_MaintenanceUserRow?> Function() reload;
  final void Function(_MaintenanceUserRow row) onEmail;
  final List<PrivilegeType> privilegeTypes;

  @override
  ConsumerState<_ServiceRecordDialog> createState() =>
      _ServiceRecordDialogState();
}

class _ServiceRecordDialogState extends ConsumerState<_ServiceRecordDialog> {
  static final _df = DateFormat('dd/MM/yyyy');
  final _activityService = ActivityService();
  final _searchCtrl = TextEditingController();
  late _MaintenanceUserRow _row = widget.initialRow;
  List<MaintenanceActivity> _acts = [];
  List<SeminarActivity> _seminars = [];
  List<CurrencyEvent> _history = [];
  bool _loading = true;
  String _query = '';
  int? _heliId;
  int? _privId;
  DateTimeRange? _period;

  @override
  void initState() {
    super.initState();
    _loadActivities();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadActivities() async {
    final userId = _row.user.id;
    final acts = await _activityService.getUserMaintenanceActivities(userId);
    final seminars = await _activityService.getUserSeminarActivities(userId);
    final history = await CurrencyService().getCurrencyHistory(userId);
    if (!mounted) return;
    setState(() {
      _acts = acts.where((a) => a.isValidated).toList();
      _seminars = seminars.where((s) => s.isValidated).toList();
      _history = history;
      _loading = false;
    });
  }

  Future<void> _afterChange() async {
    final row = await widget.reload();
    if (!mounted) return;
    if (row != null) setState(() => _row = row);
    await _loadActivities();
  }

  String _fmt(DateTime? d) => d == null ? '-' : _df.format(d);

  List<MaintenanceActivity> get _filtered {
    final q = _query.trim().toLowerCase();
    return _acts.where((a) {
      if (_heliId != null && a.helicopterTypeId != _heliId) return false;
      if (_privId != null && a.privilegeTypeId != _privId) {
        return false;
      }
      final period = _period;
      if (period != null &&
          (a.effectiveDate.isBefore(period.start) ||
              (a.dateFrom ?? a.activityDate).isAfter(period.end))) {
        return false;
      }
      if (q.isEmpty) return true;
      return [
        a.helicopterCode,
        a.privilegeName,
        a.description,
        a.ordineLavoro,
        a.matricolaMilitare,
        a.numeroCorrozzella,
        a.amcLabel,
        _fmt(a.activityDate),
        _fmt(a.dateFrom),
        _fmt(a.dateTo),
      ].any((v) => (v ?? '').toLowerCase().contains(q));
    }).toList();
  }

  Future<bool> _confirm(String title, String message, String action) =>
      confirmAction(context, title, message, action);

  Future<void> _removePrivilege(PrivilegeCurrencyStatus ps) async {
    if (await _revokePrivilege(context, _row.user, ps)) await _afterChange();
  }

  Future<void> _ojt([PrivilegeCurrencyStatus? ps]) async {
    final ok = await _registerOjt(
      context,
      ref,
      _row.user,
      heliId: ps?.helicopterTypeId,
      privId: ps?.privilegeTypeId,
      licId: ps?.licenseTypeId,
    );
    if (ok) await _afterChange();
  }

  Future<void> _deleteActivity(MaintenanceActivity a) async {
    final ok = await _confirm(
      'Elimina attività',
      'Eliminare l\'attività del ${_fmt(a.effectiveDate)} su ${a.helicopterCode} (${a.privilegeName})? La currency verrà ricalcolata.',
      'Elimina',
    );
    if (!ok) return;
    await _activityService.deleteMaintenanceActivity(a.id!);
    await _afterChange();
  }

  Future<void> _deleteSeminar(SeminarActivity s) async {
    final ok = await _confirm(
      'Elimina seminario',
      'Eliminare il seminario ${s.seminarType.replaceAll('_', '/')} del ${_fmt(s.seminarDate)}? Senza seminario valido l\'utente risulta NO GO.',
      'Elimina',
    );
    if (!ok) return;
    await _activityService.deleteSeminarActivity(s.id!);
    await _afterChange();
  }

  Future<void> _editActivity(MaintenanceActivity a) async {
    if (await editMaintenanceActivity(context, a)) await _afterChange();
  }

  String get _adminId => ref.read(authProvider).userProfile!.id;

  Future<void> _addActivity() async {
    if (await insertMaintenanceActivity(context, _row.user.id, _adminId)) {
      await _afterChange();
    }
  }

  Future<void> _addSeminar(String type) async {
    if (await insertSeminar(context, _row.user.id, _adminId, type)) {
      await _afterChange();
    }
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 12,
        letterSpacing: 1.2,
        fontWeight: FontWeight.w800,
        color: AppColors.secondary,
      ),
    ),
  );

  Widget _statusChip(CurrencyStatus status) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: status.isExpired
          ? const Color(0xFFC0392B)
          : status.isWarning
          ? const Color(0xFFE67E22)
          : const Color(0xFF27AE60),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      status.statusText,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
    ),
  );

  /// Scadenza NAM o MHF (ultimo seminario + 2 anni), con stato come i privilegi.
  Widget _seminarExpiry(String type) {
    final exp = seminarTypeExpiries(
      GhDbService().seminars,
    )[_row.user.id]?[type];
    final days = exp?.difference(DateTime.now()).inDays;
    final status = CurrencyStatus(
      status: days == null || days < 0
          ? CurrencyStatusEnum.expired
          : days <= CurrencyService.warningDays
          ? CurrencyStatusEnum.warning
          : CurrencyStatusEnum.valid,
      label: type,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$type  ·  Scadenza: ${exp == null ? 'mai svolto' : _fmt(exp)}',
            ),
          ),
          _statusChip(status),
        ],
      ),
    );
  }

  Widget _info(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: AppColors.textSecondary),
      const SizedBox(width: 6),
      Flexible(child: Text(text)),
    ],
  );

  Widget _heliCard(int heliId, List<PrivilegeCurrencyStatus> privileges) {
    final licenses = _row.licenses
        .where((l) => l.helicopterTypeId == heliId)
        .toList();
    final heliCode = privileges.isNotEmpty
        ? privileges.first.helicopterCode
        : licenses.first.helicopterCode;
    final cat = licenses.isNotEmpty
        ? '  ·  Cat. ${licenses.map((l) => l.licenseCode).join(' / ')}'
        : '';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$heliCode$cat',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (privileges.isEmpty)
              const Text(
                'Nessun privilegio assegnato.',
                style: TextStyle(fontStyle: FontStyle.italic),
              ),
            for (final ps in privileges)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(ps.privilegeName),
                          Text(
                            'Scadenza: ${_fmt(ps.status.expiryDate)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // OJT solo per ripristinare: sui GO non serve.
                    if (ps.status.isExpired)
                      IconButton(
                        tooltip: 'Registra OJT',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.how_to_reg_outlined, size: 18),
                        onPressed: () => _ojt(ps),
                      ),
                    IconButton(
                      tooltip: 'Togli privilegio',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                      onPressed: () => _removePrivilege(ps),
                    ),
                    const SizedBox(width: 6),
                    _statusChip(ps.status),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrivileges() {
    final accent = Theme.of(context).colorScheme.primary;
    final groups = <int, List<PrivilegeCurrencyStatus>>{};
    for (final ps in _row.perPrivilegeCurrency) {
      groups.putIfAbsent(ps.helicopterTypeId, () => []).add(ps);
    }
    for (final lic in _row.licenses) {
      groups.putIfAbsent(lic.helicopterTypeId, () => []);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _sectionTitle('Licenze e privilegi')),
            TextButton.icon(
              onPressed: _ojt,
              icon: const Icon(Icons.how_to_reg_outlined, size: 18),
              label: const Text('OJT'),
            ),
          ],
        ),
        if (groups.isEmpty)
          const Text('Nessuna licenza o privilegio assegnato.'),
        for (final e in groups.entries) _heliCard(e.key, e.value),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: _sectionTitle('Seminari validati')),
            PopupMenuButton<String>(
              tooltip: 'Aggiungi seminario',
              onSelected: _addSeminar,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'NAM', child: Text('NAM')),
                PopupMenuItem(value: 'MHF', child: Text('MHF')),
                PopupMenuItem(value: 'NAM_MHF', child: Text('NAM + MHF')),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 18, color: accent),
                    const SizedBox(width: 6),
                    Text('Seminario', style: TextStyle(color: accent)),
                  ],
                ),
              ),
            ),
          ],
        ),
        for (final t in const ['NAM', 'MHF']) _seminarExpiry(t),
        if (_seminars.isEmpty)
          const Text(
            'Nessun seminario validato.',
            style: TextStyle(
              fontStyle: FontStyle.italic,
              color: AppColors.textSecondary,
            ),
          ),
        for (final s in _seminars)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.school_outlined),
            title: Text(
              '${s.seminarType.replaceAll('_', '/')}  ·  ${_fmt(s.seminarDate)}',
            ),
            subtitle: (s.description ?? '').isEmpty
                ? null
                : Text(s.description!),
            trailing: IconButton(
              tooltip: 'Elimina seminario',
              icon: const Icon(
                Icons.delete_outline,
                size: 20,
                color: AppColors.currencyExpired,
              ),
              onPressed: () => _deleteSeminar(s),
            ),
          ),
        if (_row.p66 case final p?) ...[
          const SizedBox(height: 16),
          _sectionTitle(
            'P-66 · ${p.days.counted}/$p66RequiredDays giornate utili negli '
            'ultimi 24 mesi',
          ),
          Text(p.statusReason),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (p.days.perMonth.isEmpty)
                const Chip(label: Text('Nessuna giornata utile')),
              for (final MapEntry(key: m, value: n) in p.days.perMonth.entries)
                Chip(
                  label: Text('${m.substring(5)}/${m.substring(0, 4)} · $n gg'),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        _sectionTitle('Storico currency'),
        if (_history.isEmpty)
          const Text(
            'Nessun evento.',
            style: TextStyle(
              fontStyle: FontStyle.italic,
              color: AppColors.textSecondary,
            ),
          ),
        // OJT: la matita modifica la stessa riga delle attività validate.
        for (final e in _history)
          CurrencyEventTile(
            e,
            onDeleted: _afterChange,
            onEdit: switch (_acts
                .where((a) => a.id == e.activityId)
                .firstOrNull) {
              null => null,
              final a => () => _editActivity(a),
            },
          ),
      ],
    );
  }

  Widget _activityTile(MaintenanceActivity a) {
    final hasRange = a.dateFrom != null || a.dateTo != null;
    final refs = [
      ?a.amcLabel,
      if ((a.ordineLavoro ?? '').isNotEmpty) 'OdL ${a.ordineLavoro}',
      if ((a.matricolaMilitare ?? '').isNotEmpty) 'MM ${a.matricolaMilitare}',
      if ((a.numeroCorrozzella ?? '').isNotEmpty)
        'Corr. ${a.numeroCorrozzella}',
    ].join('  ·  ');
    const small = TextStyle(fontSize: 12, color: AppColors.textSecondary);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              child: Text(
                _fmt(a.effectiveDate),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      a.helicopterCode,
                      a.privilegeName,
                      if ((a.activityType ?? '').isNotEmpty) a.activityType,
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (hasRange)
                    Text(
                      'dal ${_fmt(a.dateFrom ?? a.activityDate)} al ${_fmt(a.effectiveDate)}',
                      style: small,
                    ),
                  if ((a.description ?? '').isNotEmpty)
                    Text(
                      a.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (refs.isNotEmpty)
                    Text(
                      refs,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Modifica',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => _editActivity(a),
            ),
            IconButton(
              tooltip: 'Elimina',
              icon: const Icon(
                Icons.delete_outline,
                size: 20,
                color: AppColors.currencyExpired,
              ),
              onPressed: () => _deleteActivity(a),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivities({required bool scrollable}) {
    final items = _filtered;
    final heliOptions = <int, String>{
      for (final a in _acts) a.helicopterTypeId: a.helicopterCode,
    };
    final privOptions = <int, String>{
      for (final a in _acts)
        if (a.privilegeTypeId != null &&
            (_heliId == null || a.helicopterTypeId == _heliId))
          a.privilegeTypeId!: a.privilegeName.split(' · ').first,
    };
    final filtersActive =
        _query.isNotEmpty ||
        _heliId != null ||
        _privId != null ||
        _period != null;

    final filters = Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 280,
          child: TextField(
            controller: _searchCtrl,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Cerca OdL, matricola, descrizione...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        DropdownButton<int?>(
          borderRadius: BorderRadius.circular(14),
          dropdownColor: AppColors.surfaceVariant,
          value: heliOptions.containsKey(_heliId) ? _heliId : null,
          items: [
            const DropdownMenuItem(value: null, child: Text('Ogni elicottero')),
            for (final e in heliOptions.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => setState(() {
            _heliId = v;
            _privId = null;
          }),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: DropdownButton<int?>(
            borderRadius: BorderRadius.circular(14),
            dropdownColor: AppColors.surfaceVariant,
            value: privOptions.containsKey(_privId) ? _privId : null,
            isExpanded: true,
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('Ogni privilegio'),
              ),
              for (final e in privOptions.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _privId = v),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range, size: 18),
          label: Text(
            _period == null
                ? 'Periodo'
                : '${_fmt(_period!.start)} – ${_fmt(_period!.end)}',
          ),
          onPressed: () async {
            final r = await showDateRangeDialog(
              context,
              firstDate: DateTime(2000),
              lastDate: DateTime.now().add(const Duration(days: 365)),
              initialDateRange: _period,
            );
            if (r != null) setState(() => _period = r);
          },
        ),
        if (filtersActive)
          TextButton.icon(
            icon: const Icon(Icons.filter_alt_off, size: 18),
            label: const Text('Azzera filtri'),
            onPressed: () {
              _searchCtrl.clear();
              setState(() {
                _query = '';
                _heliId = null;
                _privId = null;
                _period = null;
              });
            },
          ),
      ],
    );

    final header = <Widget>[
      Row(
        children: [
          Expanded(child: _sectionTitle('Attività manutentive validate')),
          TextButton.icon(
            onPressed: _addActivity,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Attività'),
          ),
        ],
      ),
      filters,
      const SizedBox(height: 8),
      Text(
        '${items.length} di ${_acts.length} attività',
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 8),
    ];
    final empty = Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(
          _acts.isEmpty
              ? 'Nessuna attività validata.'
              : 'Nessuna attività corrisponde ai filtri.',
          style: const TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...header,
        if (items.isEmpty)
          empty
        else if (scrollable)
          Expanded(
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) => _activityTile(items[i]),
            ),
          )
        else
          ...items.map(_activityTile),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 1100;
    final user = _row.user;
    final email = user.email?.trim() ?? '';
    final subtitle = [
      'Lic. ${user.numeroLicenza ?? '-'}',
      user.orgUnitName.isEmpty ? 'Unità non indicata' : user.orgUnitName,
      if (user.isPreRegistered) 'non ancora registrato',
    ].join('  ·  ');

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: wide ? 1480 : 760,
          maxHeight: (size.height - 48).clamp(420, 900),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 14),
              child: Row(
                children: [
                  UserAvatar(user: user, radius: 24),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  CurrencyBadgeWidget(status: _row.status),
                  MamlButton(
                    userId: user.id,
                    name: user.fullName,
                    canPrint: true,
                  ),
                  StampButton(stamps: user.timbri, name: user.fullName),
                  if (email.isNotEmpty)
                    IconButton(
                      tooltip: 'Invia email',
                      icon: const Icon(Icons.email_outlined),
                      onPressed: () => widget.onEmail(_row),
                    ),
                  IconButton(
                    tooltip: 'Chiudi',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Container(
              color: AppColors.surfaceVariant.withValues(alpha: 0.35),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Wrap(
                spacing: 28,
                runSpacing: 6,
                children: [
                  _info(Icons.info_outline, _row.status.label),
                  _info(
                    Icons.history,
                    'Ultima attività: ${_fmt(_row.lastActivityDate)}',
                  ),
                  _info(
                    Icons.event,
                    'Scadenza: ${_fmt(_row.status.expiryDate)}',
                  ),
                  _info(
                    Icons.build_outlined,
                    'Attività validate: ${_acts.length}',
                  ),
                ],
              ),
            ),
            if (wide)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 2,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: _buildPrivileges(),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      flex: 3,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: _buildActivities(scrollable: true),
                      ),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPrivileges(),
                      const SizedBox(height: 20),
                      _buildActivities(scrollable: false),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
