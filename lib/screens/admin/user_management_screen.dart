import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../widgets/app_dropdown.dart';
import '../../widgets/date_range_dialog.dart';
import '../../widgets/flight_course_dialog.dart';
import '../../widgets/form_parts.dart';
import '../../app.dart';
import '../../constants/app_constants.dart';
import '../../models/activity_models.dart';
import '../../models/reference_models.dart';
import '../../models/user_models.dart';
import '../../services/activity_service.dart';
import '../../services/currency_history.dart';
import '../../services/password_reset.dart';
import '../../services/user_service.dart';
import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/maml_scan_panel.dart';
import '../../widgets/stamp_admin_section.dart';
import '../../widgets/user_avatar.dart';

// ─────────────────────────────────────────────────────────────
// Main screen: filters + list only
// ─────────────────────────────────────────────────────────────

class UserManagementScreen extends ConsumerStatefulWidget {
  const UserManagementScreen({super.key});

  @override
  ConsumerState<UserManagementScreen> createState() =>
      _UserManagementScreenState();
}

class _UserManagementScreenState extends ConsumerState<UserManagementScreen> {
  final _service = UserService();
  final _searchCtrl = TextEditingController();

  bool _loading = true;
  List<UserProfile> _users = [];
  List<AccountDeletionRequest> _deletionRequests = [];
  String _search = '';
  int? _orgUnitId;
  String _approvalFilter = 'all';

  // kept only for desktop side-by-side selection
  UserProfile? _selectedUser;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() => _loading = true);
    final users = await _service.getAllUsers(includeInactive: true);
    final deletionRequests = await _service.getDeletionRequests(
      onlyPending: true,
    );
    if (!mounted) return;
    setState(() {
      _users = users;
      _deletionRequests = deletionRequests;
      _loading = false;
    });
    // On desktop keep the previously selected user in sync
    if (_selectedUser != null && users.isNotEmpty) {
      final matched = users.firstWhere(
        (u) => u.id == _selectedUser!.id,
        orElse: () => users.first,
      );
      await _selectUser(matched);
    }
  }

  Future<void> _rejectDeletionRequest(AccountDeletionRequest request) async {
    final adminId = ref.read(authProvider).userProfile?.id;
    if (adminId == null) {
      return;
    }
    try {
      await _service.rejectDeletionRequest(request.id!, adminId);
      await _loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Richiesta eliminazione rifiutata.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _approveDeletionRequest(AccountDeletionRequest request) async {
    final adminId = ref.read(authProvider).userProfile?.id;
    if (adminId == null) {
      return;
    }
    try {
      await _service.approveDeletionRequest(request.id!, adminId);
      await _loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Utente eliminato.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _selectUser(UserProfile user) async {
    setState(() => _selectedUser = user);
  }

  List<UserProfile> _filteredUsers() {
    final auth = ref.read(authProvider);
    final filtered = _users.where((user) {
      final search = _search.trim().toLowerCase();
      final matchesSearch =
          search.isEmpty ||
          user.fullName.toLowerCase().contains(search) ||
          (user.numeroLicenza ?? '').toLowerCase().contains(search) ||
          user.timbri.contains(int.tryParse(search) ?? -1);
      final matchesOrg = _orgUnitId == null || user.orgUnitId == _orgUnitId;
      final matchesApproval = switch (_approvalFilter) {
        'approved' => user.isApproved,
        'pending_maint' => auth.isAdminPriv && !user.isApprovedMaint,
        'pending_crew' => auth.isAdminCrew && !user.isApprovedCrew,
        'pending' => !user.isApproved,
        'unclaimed' => user.isPreRegistered,
        'inactive' => !user.isActive,
        _ => true,
      };
      return matchesSearch && matchesOrg && matchesApproval;
    }).toList();
    // Chi ha chiesto il reset della password in cima.
    return [
      ...filtered.where((user) => user.passwordResetRequested),
      ...filtered.where((user) => !user.passwordResetRequested),
    ];
  }

  Future<void> _bulkApproveMaint() async {
    final adminId = ref.read(authProvider).userProfile?.id;
    if (adminId == null) return;

    final pendingUsers = _filteredUsers()
        .where((u) => !u.isApprovedMaint)
        .toList();

    if (pendingUsers.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approva manutenzione'),
        content: Text(
          'Approvare ${pendingUsers.length} utenti per la manutenzione?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Approva'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _service.bulkApproveMaint(
        pendingUsers.map((u) => u.id).toList(),
        adminId,
      );
      await _loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${pendingUsers.length} utenti approvati per manutenzione.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _bulkApproveCrew() async {
    final adminId = ref.read(authProvider).userProfile?.id;
    if (adminId == null) return;

    final pendingUsers = _filteredUsers()
        .where((u) => !u.isApprovedCrew)
        .toList();

    if (pendingUsers.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approva equipaggio'),
        content: Text(
          'Approvare ${pendingUsers.length} utenti per l\'equipaggio?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Approva'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _service.bulkApproveCrew(
        pendingUsers.map((u) => u.id).toList(),
        adminId,
      );
      await _loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${pendingUsers.length} utenti approvati per equipaggio.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Account creato dall'admin senza password: chi si registra con lo stesso
  /// numero di licenza ne prende possesso (AuthService.signUp).
  Future<void> _createPreRegistered() async {
    final auth = ref.read(authProvider);
    final licCtrl = TextEditingController();
    final cognomeCtrl = TextEditingController();
    final nomeCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    int? unitId = _orgUnitId;
    String? required(String? v) =>
        (v ?? '').trim().isEmpty ? 'Campo obbligatorio' : null;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nuovo account pre-registrato'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'L\'utente ne prenderà possesso registrandosi con lo stesso '
                  'numero di licenza: privilegi e attività inseriti ora restano.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: licCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Numero licenza (es. IT123456)',
                  ),
                  textCapitalization: TextCapitalization.characters,
                  validator: required,
                ),
                TextFormField(
                  controller: cognomeCtrl,
                  decoration: const InputDecoration(labelText: 'Cognome'),
                  validator: required,
                ),
                TextFormField(
                  controller: nomeCtrl,
                  decoration: const InputDecoration(labelText: 'Nome'),
                  validator: required,
                ),
                const SizedBox(height: 8),
                AppDropdown<int?>(
                  initialValue: unitId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Unità organizzativa',
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Nessuna'),
                    ),
                    for (final u in auth.orgUnits)
                      DropdownMenuItem<int?>(
                        value: u.id,
                        child: Text(u.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => unitId = v,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('Crea'),
          ),
        ],
      ),
    );

    final licenza = licCtrl.text;
    final cognome = cognomeCtrl.text.trim();
    final nome = nomeCtrl.text.trim();
    licCtrl.dispose();
    cognomeCtrl.dispose();
    nomeCtrl.dispose();
    if (ok != true) return;

    try {
      final created = await _service.createProfile(
        numeroLicenza: licenza,
        nome: nome,
        cognome: cognome,
        orgUnitId: unitId,
        approvedMaint: auth.isAdminPriv,
        approvedCrew: auth.isAdminCrew,
        provisionedBy: auth.userProfile?.id,
      );
      await _loadUsers();
      if (!mounted) return;
      await _openUserDetail(
        context,
        _users.firstWhere((u) => u.id == created.id, orElse: () => created),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  /// Navigate to detail: push page on mobile, select in side-panel on desktop.
  Future<void> _openUserDetail(BuildContext context, UserProfile user) async {
    final isWide = MediaQuery.sizeOf(context).width >= 700;
    if (isWide) {
      await _selectUser(user);
    } else {
      final auth = ref.read(authProvider);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _UserDetailPage(
            initialUser: user,
            service: _service,
            showMaintenanceSections: auth.isAdminPriv || !auth.isAdminCrew,
            showCrewSections: auth.isAdminCrew || !auth.isAdminPriv,
            helicopterTypes: auth.helicopterTypes,
            licenseTypes: auth.licenseTypes,
            privilegeTypes: auth.privilegeTypes,
            tobCapabilities: auth.tobCapabilityTypes,
          ),
        ),
      );
      // Reload list after returning so any changes are reflected.
      if (mounted) _loadUsers();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final filteredUsers = _filteredUsers();
    final isWide = MediaQuery.sizeOf(context).width >= 700;
    final search = TextField(
      controller: _searchCtrl,
      decoration: const InputDecoration(
        hintText: 'Cerca per nome, licenza o numero di timbro…',
        prefixIcon: Icon(Icons.search),
        isDense: true,
      ),
      onChanged: (v) => setState(() => _search = v),
    );

    return Scaffold(
      appBar: AppBar(
        leading: const AdminAppBarLeading(),
        title: const Text('Gestione Utenti'),
        actions: [
          IconButton(
            tooltip: 'Nuovo account pre-registrato',
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: _createPreRegistered,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // ── Filter bar ────────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // PC: ricerca e filtri su una riga sola
                          if (!isWide) ...[search, const SizedBox(height: 8)],
                          Row(
                            children: [
                              if (isWide) ...[
                                Expanded(flex: 2, child: search),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: AppDropdown<int?>(
                                  key: ValueKey(_orgUnitId),
                                  initialValue: _orgUnitId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Unità',
                                    isDense: true,
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('Tutte'),
                                    ),
                                    ...auth.orgUnits.map(
                                      (u) => DropdownMenuItem<int?>(
                                        value: u.id,
                                        child: Text(
                                          u.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _orgUnitId = v),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: AppDropdown<String>(
                                  key: ValueKey(_approvalFilter),
                                  initialValue: _approvalFilter,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Stato',
                                    isDense: true,
                                  ),
                                  items: [
                                    const DropdownMenuItem(
                                      value: 'all',
                                      child: Text('Tutti'),
                                    ),
                                    const DropdownMenuItem(
                                      value: 'approved',
                                      child: Text('Approvati'),
                                    ),
                                    const DropdownMenuItem(
                                      value: 'pending',
                                      child: Text('In attesa'),
                                    ),
                                    if (auth.isAdminPriv || !auth.isAdminCrew)
                                      const DropdownMenuItem(
                                        value: 'pending_maint',
                                        child: Text('In attesa - Manutenzione'),
                                      ),
                                    if (auth.isAdminCrew || !auth.isAdminPriv)
                                      const DropdownMenuItem(
                                        value: 'pending_crew',
                                        child: Text('In attesa - Equipaggio'),
                                      ),
                                    const DropdownMenuItem(
                                      value: 'unclaimed',
                                      child: Text('Non ancora registrati'),
                                    ),
                                    const DropdownMenuItem(
                                      value: 'inactive',
                                      child: Text('Disattivati'),
                                    ),
                                  ],
                                  onChanged: (v) => setState(
                                    () => _approvalFilter = v ?? 'all',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (auth.isAdminPriv || !auth.isAdminCrew) ...[
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed:
                                        filteredUsers.any(
                                          (u) => !u.isApprovedMaint,
                                        )
                                        ? _bulkApproveMaint
                                        : null,
                                    icon: const Icon(
                                      Icons.engineering_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Approva Manutenzione'),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (auth.isAdminCrew || !auth.isAdminPriv)
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed:
                                        filteredUsers.any(
                                          (u) => !u.isApprovedCrew,
                                        )
                                        ? _bulkApproveCrew
                                        : null,
                                    icon: const Icon(
                                      Icons.flight_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Approva Equipaggio'),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // ── Deletion requests ─────────────────────────────────────
                if (_deletionRequests.isNotEmpty)
                  _DeletionRequestsBanner(
                    requests: _deletionRequests,
                    onApprove: _approveDeletionRequest,
                    onReject: _rejectDeletionRequest,
                  ),
                const SizedBox(height: 4),
                // ── User list / side-by-side ───────────────────────────────
                Expanded(
                  child: isWide
                      ? Row(
                          children: [
                            SizedBox(
                              width: 400,
                              child: _UserList(
                                users: filteredUsers,
                                selected: _selectedUser,
                                dense: true,
                                onSelected: (u) => _openUserDetail(context, u),
                                isMaintenanceContext:
                                    auth.isAdminPriv || !auth.isAdminCrew,
                                isCrewContext:
                                    auth.isAdminCrew || !auth.isAdminPriv,
                              ),
                            ),
                            const VerticalDivider(width: 1),
                            Expanded(
                              child: _selectedUser == null
                                  ? const Center(
                                      child: Text(
                                        'Seleziona un utente per vedere i dettagli.',
                                      ),
                                    )
                                  : _UserDetailPage(
                                      key: ValueKey(_selectedUser!.id),
                                      initialUser: _selectedUser!,
                                      service: _service,
                                      showMaintenanceSections:
                                          auth.isAdminPriv || !auth.isAdminCrew,
                                      showCrewSections:
                                          auth.isAdminCrew || !auth.isAdminPriv,
                                      helicopterTypes: auth.helicopterTypes,
                                      licenseTypes: auth.licenseTypes,
                                      privilegeTypes: auth.privilegeTypes,
                                      tobCapabilities: auth.tobCapabilityTypes,
                                      onSaved: _loadUsers,
                                    ),
                            ),
                          ],
                        )
                      : _UserList(
                          users: filteredUsers,
                          selected: null,
                          onSelected: (u) => _openUserDetail(context, u),
                          isMaintenanceContext:
                              auth.isAdminPriv || !auth.isAdminCrew,
                          isCrewContext: auth.isAdminCrew || !auth.isAdminPriv,
                        ),
                ),
              ],
            ),
    );
  }
}

class _UserList extends StatelessWidget {
  const _UserList({
    required this.users,
    required this.selected,
    required this.onSelected,
    required this.isMaintenanceContext,
    required this.isCrewContext,
    this.dense = false,
  });

  final List<UserProfile> users;
  final UserProfile? selected;
  final bool dense;
  final ValueChanged<UserProfile> onSelected;
  final bool isMaintenanceContext;
  final bool isCrewContext;

  @override
  Widget build(BuildContext context) {
    if (users.isEmpty) {
      return const Center(child: Text('Nessun utente trovato.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: users.length,
      separatorBuilder: (_, _) => SizedBox(height: dense ? 2 : 6),
      itemBuilder: (context, index) {
        final user = users[index];
        final isSelected = selected?.id == user.id;
        final isPending = isMaintenanceContext
            ? !user.isApprovedMaint
            : isCrewContext
            ? !user.isApprovedCrew
            : !user.isApproved;
        return Card(
          color: isSelected
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.18)
              : isPending
              ? Theme.of(
                  context,
                ).colorScheme.errorContainer.withValues(alpha: 0.25)
              : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onSelected(user),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: dense ? 12 : 16,
                vertical: dense ? 6 : 14,
              ),
              child: Row(
                children: [
                  UserAvatar(
                    user: user,
                    radius: dense ? 16 : 22,
                    backgroundColor: isPending
                        ? Colors.amber.shade700
                        : Theme.of(context).colorScheme.primary,
                    textStyle: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: dense ? 13 : 16,
                    ),
                  ),
                  SizedBox(width: dense ? 10 : 14),
                  // Name + licence (Expanded so it never overflows)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${user.passwordResetRequested ? 'Reset password richiesto · ' : ''}'
                          '${user.numeroLicenza ?? 'Licenza non indicata'}'
                          '${user.isPreRegistered ? ' · non ancora registrato' : ''}'
                          '${user.isActive ? '' : ' · disattivato'}'
                          '${dense ? ' · ${user.orgUnitName}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.65),
                              ),
                        ),
                        if (!dense)
                          Text(
                            user.orgUnitName,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.onSurface
                                      .withValues(alpha: 0.55),
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  // Status badge
                  const SizedBox(width: 8),
                  if (user.passwordResetRequested) ...[
                    const Icon(Icons.lock_reset, color: Colors.amber, size: 22),
                    const SizedBox(width: 4),
                  ],
                  !user.isActive
                      ? const Icon(Icons.block, color: Colors.grey, size: 22)
                      : isPending
                      ? const Icon(
                          Icons.pending_rounded,
                          color: Colors.amber,
                          size: 22,
                        )
                      : const Icon(
                          Icons.verified_rounded,
                          color: Colors.green,
                          size: 22,
                        ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Deletion requests banner
// ─────────────────────────────────────────────────────────────

class _DeletionRequestsBanner extends StatelessWidget {
  const _DeletionRequestsBanner({
    required this.requests,
    required this.onApprove,
    required this.onReject,
  });

  final List<AccountDeletionRequest> requests;
  final Future<void> Function(AccountDeletionRequest) onApprove;
  final Future<void> Function(AccountDeletionRequest) onReject;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        color: Theme.of(
          context,
        ).colorScheme.errorContainer.withValues(alpha: 0.35),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Richieste eliminazione (${requests.length})',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ...requests.map(
                (r) => _DeletionRequestRow(
                  request: r,
                  onApprove: () => onApprove(r),
                  onReject: () => onReject(r),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeletionRequestRow extends StatelessWidget {
  const _DeletionRequestRow({
    required this.request,
    required this.onApprove,
    required this.onReject,
  });
  final AccountDeletionRequest request;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${request.userFullName} · ${request.userLicenza}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            DateFormat('dd/MM/yyyy HH:mm').format(request.requestedAt),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (request.reason != null && request.reason!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Motivo: ${request.reason}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton.icon(
                onPressed: onApprove,
                icon: const Icon(Icons.delete_forever, size: 16),
                label: const Text('Elimina utente'),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  textStyle: const TextStyle(fontSize: 13),
                ),
              ),
              OutlinedButton.icon(
                onPressed: onReject,
                icon: const Icon(Icons.close, size: 16),
                label: const Text('Rifiuta'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  textStyle: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// User detail page (self-contained, can be pushed or embedded)
// ─────────────────────────────────────────────────────────────

class _UserDetailPage extends ConsumerStatefulWidget {
  const _UserDetailPage({
    super.key,
    required this.initialUser,
    required this.service,
    required this.showMaintenanceSections,
    required this.showCrewSections,
    required this.helicopterTypes,
    required this.licenseTypes,
    required this.privilegeTypes,
    required this.tobCapabilities,
    this.onSaved,
  });

  final UserProfile initialUser;
  final UserService service;
  final bool showMaintenanceSections;
  final bool showCrewSections;
  final List<HelicopterType> helicopterTypes;
  final List<LicenseType> licenseTypes;
  final List<PrivilegeType> privilegeTypes;
  final List<TobCapability> tobCapabilities;
  final VoidCallback? onSaved;

  @override
  ConsumerState<_UserDetailPage> createState() => _UserDetailPageState();
}

class _UserDetailPageState extends ConsumerState<_UserDetailPage> {
  late UserProfile _user;
  late String _selectedRole;
  late final TextEditingController _licenseNumberCtrl;
  bool _loading = true;
  bool _saving = false;

  Set<String> _licenseKeys = <String>{};
  Set<String> _privilegeKeys = <String>{};
  Set<int> _tCrewHelicopters = <int>{};
  Set<int> _tobCrewHelicopters = <int>{};
  Set<int> _mdbCrewHelicopters = <int>{};
  final Set<int> _addedHelicopters = <int>{};
  Set<String> _tobCapabilityKeys = <String>{};
  // Già assegnate all'ultimo caricamento/salvataggio: le nuove chiedono il corso.
  Set<int> _savedT = <int>{};
  Set<String> _savedPrivs = <String>{};
  Set<String> _savedCaps = <String>{};
  Map<int, String> _tobGrades = <int, String>{};

  @override
  void initState() {
    super.initState();
    _user = widget.initialUser;
    _selectedRole = _user.role;
    _licenseNumberCtrl = TextEditingController(text: _user.numeroLicenza ?? '');
    _loadData();
  }

  @override
  void dispose() {
    _licenseNumberCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final s = widget.service;
    final licenses = await s.getUserLicenses(_user.id);
    final privileges = await s.getUserPrivileges(_user.id);
    final crews = await s.getUserCrewAssignments(_user.id);
    final tobCaps = await s.getUserTobCapabilities(_user.id);
    if (!mounted) return;
    setState(() {
      _licenseKeys = licenses
          .map((i) => '${i.helicopterTypeId}:${i.licenseTypeId}')
          .toSet();
      _privilegeKeys = privileges
          .map(
            (i) =>
                '${i.helicopterTypeId}:${i.privilegeTypeId}:${i.licenseTypeId ?? ''}',
          )
          .toSet();
      _tCrewHelicopters = crews
          .where((i) => i.crewType == 'T')
          .map((i) => i.helicopterTypeId)
          .toSet();
      _tobCrewHelicopters = crews
          .where((i) => i.crewType == 'TOB')
          .map((i) => i.helicopterTypeId)
          .toSet();
      _mdbCrewHelicopters = crews
          .where((i) => i.crewType == 'MTB')
          .map((i) => i.helicopterTypeId)
          .toSet();
      _tobGrades = {
        for (final i in crews.where((c) => c.crewType == 'TOB'))
          i.helicopterTypeId: i.fascia ?? 'A',
      };
      _tobCapabilityKeys = tobCaps
          .map((i) => '${i.helicopterTypeId}:${i.tobCapabilityId}')
          .toSet();
      _savedT = {..._tCrewHelicopters};
      _savedCaps = {..._tobCapabilityKeys};
      _savedPrivs = {..._privilegeKeys};
      _addedHelicopters.clear();
      _loading = false;
    });
  }

  Set<int> _selectedPrivilegeIdsFor(int helicopterTypeId) {
    return _privilegeKeys
        .where((key) => key.startsWith('$helicopterTypeId:'))
        .map((key) => int.parse(key.split(':')[1]))
        .toSet();
  }

  List<int> _selectedLicenseIdsFor(int h) => [
    for (final k in _licenseKeys)
      if (k.startsWith('$h:')) int.parse(k.split(':')[1]),
  ]..sort();

  void _toggleLicense(int h, int l, bool on) => setState(() {
    if (on) {
      _licenseKeys.add('$h:$l');
      return;
    }
    _licenseKeys.remove('$h:$l');
    // Tolta la licenza, via i privilegi di quella categoria.
    _privilegeKeys.removeWhere((k) => k.startsWith('$h:') && k.endsWith(':$l'));
  });

  /// [cat] null = una sola licenza sull'elicottero: conta qualsiasi riga.
  bool _privilegeSelected(int h, int p, int? cat) => cat == null
      ? _privilegeKeys.any((k) => k.startsWith('$h:$p:'))
      : _privilegeKeys.contains('$h:$p:') ||
            _privilegeKeys.contains('$h:$p:$cat');

  void _togglePrivilege(int h, int p, int? cat, bool on) => setState(() {
    if (cat == null) {
      _privilegeKeys.removeWhere((k) => k.startsWith('$h:$p:'));
      if (on) _privilegeKeys.add('$h:$p:');
      return;
    }
    // La riga "tutte le categorie" si divide per licenza prima di cambiarne una.
    if (_privilegeKeys.remove('$h:$p:')) {
      _privilegeKeys.addAll([
        for (final l in _selectedLicenseIdsFor(h)) '$h:$p:$l',
      ]);
    }
    if (on) {
      _privilegeKeys.add('$h:$p:$cat');
    } else {
      _privilegeKeys.remove('$h:$p:$cat');
    }
  });

  String _licenseCode(int id) =>
      widget.licenseTypes.where((l) => l.id == id).firstOrNull?.code ?? '$id';

  String _crewTypeForHelicopter(int helicopterTypeId) {
    if (_tobCrewHelicopters.contains(helicopterTypeId)) {
      return 'TOB';
    }
    if (_tCrewHelicopters.contains(helicopterTypeId)) {
      return 'T';
    }
    if (_mdbCrewHelicopters.contains(helicopterTypeId)) {
      return 'MTB';
    }
    return 'NONE';
  }

  void _setCrewTypeForHelicopter(int helicopterTypeId, String crewType) {
    // Il T sul 169 vale per 169B e 169D: i gemelli liberi o T cambiano insieme.
    final coupled =
        crewType == 'T' || _crewTypeForHelicopter(helicopterTypeId) == 'T';
    final ids = coupled
        ? widget.service
              .tFamilyOf(helicopterTypeId)
              .where(
                (id) =>
                    id == helicopterTypeId ||
                    const {'T', 'NONE'}.contains(_crewTypeForHelicopter(id)),
              )
        : [helicopterTypeId];
    for (final id in ids) {
      _setCrewTypeForOne(id, crewType);
    }
  }

  void _setCrewTypeForOne(int helicopterTypeId, String crewType) {
    setState(() {
      _tCrewHelicopters.remove(helicopterTypeId);
      _tobCrewHelicopters.remove(helicopterTypeId);
      _mdbCrewHelicopters.remove(helicopterTypeId);
      if (crewType == 'T') {
        _tCrewHelicopters.add(helicopterTypeId);
      } else if (crewType == 'TOB') {
        _tobCrewHelicopters.add(helicopterTypeId);
        _tobGrades.putIfAbsent(helicopterTypeId, () => 'A');
      } else if (crewType == 'MTB') {
        _mdbCrewHelicopters.add(helicopterTypeId);
      } else {
        _tobGrades.remove(helicopterTypeId);
        _tobCapabilityKeys.removeWhere(
          (key) => key.startsWith('$helicopterTypeId:'),
        );
      }
      if (crewType != 'TOB') {
        _tobGrades.remove(helicopterTypeId);
        _tobCapabilityKeys.removeWhere(
          (key) => key.startsWith('$helicopterTypeId:'),
        );
      }
    });
  }

  Set<int> _selectedTobCapabilityIdsFor(int helicopterTypeId) {
    return _tobCapabilityKeys
        .where((key) => key.startsWith('$helicopterTypeId:'))
        .map((key) => int.parse(key.split(':')[1]))
        .toSet();
  }

  List<int> _assignedHelicopterIds() {
    final ids = <int>{};
    for (final key in _licenseKeys) {
      ids.add(int.parse(key.split(':').first));
    }
    for (final key in _privilegeKeys) {
      ids.add(int.parse(key.split(':').first));
    }
    ids.addAll(_tCrewHelicopters);
    ids.addAll(_tobCrewHelicopters);
    ids.addAll(_mdbCrewHelicopters);
    ids.addAll(_addedHelicopters);
    final sorted = ids.toList()..sort();
    return sorted;
  }

  String _formatDate(DateTime? date) {
    if (date == null) {
      return 'Non impostata';
    }
    return DateFormat('dd/MM/yyyy').format(date);
  }

  Future<void> _pickFlightFitnessExpiry() async {
    final now = DateTime.now();
    final picked = await showDateDialog(
      context,
      initialDate: _user.flightFitnessExpiry ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 20),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _user = _user.copyWith(flightFitnessExpiry: picked);
    });
  }

  Future<void> _approveMaint() async {
    final adminId = ref.read(authProvider).userProfile?.id;
    if (adminId == null) return;
    try {
      await widget.service.approveMaint(_user.id, adminId);
      if (!mounted) return;
      final updated = _user.copyWith(isApprovedMaint: true, isApproved: true);
      setState(() => _user = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Utente approvato per manutenzione.')),
      );
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _approveCrew() async {
    final adminId = ref.read(authProvider).userProfile?.id;
    if (adminId == null) return;
    try {
      await widget.service.approveCrew(_user.id, adminId);
      if (!mounted) return;
      final updated = _user.copyWith(isApprovedCrew: true, isApproved: true);
      setState(() => _user = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Utente approvato per equipaggio.')),
      );
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// OJT dei privilegi appena assegnati su [heliId]: [plan] = tipo proposto
  /// dallo storico per privilegio, l'admin corregge tipo, data e note.
  /// "Senza OJT" = privilegi assegnati senza attività (come il corso T).
  Future<void> _registerOjt(
    int heliId,
    Map<int, String> plan, [
    int? cat,
  ]) async {
    final auth = ref.read(authProvider);
    final adminId = auth.userProfile?.id;
    if (adminId == null) return;
    String name(int id) =>
        auth.privilegeTypes.where((p) => p.id == id).firstOrNull?.name ??
        '#$id';
    final heli =
        auth.helicopterTypes.where((h) => h.id == heliId).firstOrNull?.code ??
        '?';
    final types = {...plan};
    var date = DateTime.now();
    // ponytail: controller non disposto, come in registerFlightCourse.
    final notes = TextEditingController();
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 4, top: 12),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
    );
    // Da PC: privilegi su due colonne, data e note affiancate.
    final desk = desktopWidth(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) {
          final rows = [
            for (final e in plan.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(name(e.key), overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 220,
                      child: AppDropdown<String>(
                        initialValue: e.value,
                        isDense: true,
                        isExpanded: true,
                        items: [
                          for (final t in ojtTypes)
                            DropdownMenuItem(
                              value: t,
                              child: Text(t, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => types[e.key] = v ?? e.value,
                      ),
                    ),
                  ],
                ),
              ),
          ];
          final dateNotes = [
            [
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
            ],
            [
              label('Note'),
              TextField(
                controller: notes,
                maxLines: 2,
                decoration: const InputDecoration(isDense: true),
              ),
            ],
          ];
          return AlertDialog(
            title: Text(
              'OJT  ·  ${_user.fullName}  ·  $heli'
              '${cat == null ? '' : ' ${_licenseCode(cat)}'}',
              overflow: TextOverflow.ellipsis,
            ),
            content: SizedBox(
              width: desk ?? 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    label('Privilegi assegnati'),
                    if (desk == null)
                      ...rows
                    else
                      Wrap(
                        spacing: 16,
                        children: [
                          for (final r in rows)
                            SizedBox(
                              width: ((desk - 16) / 2).floorToDouble(),
                              child: r,
                            ),
                        ],
                      ),
                    if (desk == null)
                      ...dateNotes.expand((g) => g)
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 240,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: dateNotes[0],
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: dateNotes[1],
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
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('Senza OJT'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('Registra OJT'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    final note = notes.text.trim();
    for (final MapEntry(key: p, value: type) in types.entries) {
      await ActivityService().addMaintenanceActivityValidated(
        MaintenanceActivity(
          userId: _user.id,
          helicopterTypeId: heliId,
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
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final currentAdmin = ref.read(authProvider).userProfile;
      if (currentAdmin == null) {
        throw Exception('Admin non autenticato');
      }
      final canEditLicenseNumber = currentAdmin.isAdminPriv && _user.isUser;
      if (canEditLicenseNumber) {
        final requestedLicense = _licenseNumberCtrl.text.trim();
        if (requestedLicense.isEmpty) {
          throw Exception('Numero licenza obbligatorio');
        }
        final currentLicense = (_user.numeroLicenza ?? '').trim();
        if (requestedLicense.toUpperCase() != currentLicense.toUpperCase()) {
          final updatedUser = await widget.service.updateUserLicenseNumber(
            userId: _user.id,
            newLicenseNumber: requestedLicense,
            adminId: currentAdmin.id,
          );
          _user = updatedUser;
          _licenseNumberCtrl.text = updatedUser.numeroLicenza ?? '';
        }
      }

      await widget.service.updateProfile(
        _user.copyWith(
          role: _selectedRole,
          isTi: _user.isTi,
          isEtp: _user.isEtp,
          flightFitnessExpiry: _user.flightFitnessExpiry,
        ),
      );
      await widget.service.setUserLicenses(
        _user.id,
        _licenseKeys.map((k) {
          final p = k.split(':');
          return {
            'helicopter_type_id': int.parse(p[0]),
            'license_type_id': int.parse(p[1]),
          };
        }).toList(),
      );
      // Privilegi nuovi: OJT col tipo dallo storico, calcolato prima di
      // salvare (dopo risultano già attivi).
      final history = widget.service.privilegeHistory(_user.id);
      final added = <(int, int?), Set<int>>{};
      for (final k in _privilegeKeys.difference(_savedPrivs)) {
        final p = k.split(':');
        (added[(int.parse(p[0]), int.tryParse(p[2]))] ??= {}).add(
          int.parse(p[1]),
        );
      }
      final ojt = {
        for (final MapEntry(key: (h, l), value: ids) in added.entries)
          (h, l): proposedOjt(history, h, ids, l),
      };
      await widget.service.setUserPrivileges(
        _user.id,
        _privilegeKeys.map((k) {
          final p = k.split(':');
          return {
            'helicopter_type_id': int.parse(p[0]),
            'privilege_type_id': int.parse(p[1]),
            'license_type_id': int.tryParse(p[2]),
          };
        }).toList(),
      );
      final assignments = <Map<String, dynamic>>[
        for (final id in _tCrewHelicopters)
          {'helicopter_type_id': id, 'crew_type': 'T', 'tob_grade': null},
        for (final id in _tobCrewHelicopters)
          {
            'helicopter_type_id': id,
            'crew_type': 'TOB',
            'tob_grade': _tobGrades[id] ?? 'A',
          },
        for (final id in _mdbCrewHelicopters)
          {'helicopter_type_id': id, 'crew_type': 'MTB', 'tob_grade': null},
      ];
      await widget.service.setUserCrewAssignments(_user.id, assignments);
      await widget.service.setUserTobCapabilities(
        _user.id,
        _tobCapabilityKeys.map((k) {
          final p = k.split(':');
          return {
            'helicopter_type_id': int.parse(p[0]),
            'tob_capability_id': int.parse(p[1]),
          };
        }).toList(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ruoli e assegnazioni salvati.')),
      );
      for (final MapEntry(key: (h, l), value: plan) in ojt.entries) {
        if (!mounted) return;
        if (plan.isNotEmpty) await _registerOjt(h, plan, l);
      }
      _savedPrivs = {..._privilegeKeys};
      // T e capacità nuove si acquisiscono con un corso: per la T i voli del
      // corso contano per il semestre. Annulla = assegnata senza corso.
      for (final id in _tCrewHelicopters.difference(_savedT)) {
        if (!mounted) return;
        await registerFlightCourse(context, ref, _user, heliId: id, t: true);
      }
      for (final k in _tobCapabilityKeys.difference(_savedCaps)) {
        if (!mounted) return;
        final p = k.split(':');
        await registerFlightCourse(
          context,
          ref,
          _user,
          heliId: int.parse(p[0]),
          capId: int.parse(p[1]),
        );
      }
      _savedT = {..._tCrewHelicopters};
      _savedCaps = {..._tobCapabilityKeys};
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resetPassword() async {
    final temp = generateTempPassword();
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reimposta password'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _user.passwordResetRequested
                    ? '${_user.fullName} ha chiesto il reset della password.'
                    : 'Reimpostare la password di ${_user.fullName}?',
              ),
              const SizedBox(height: 12),
              const Text('Password temporanea'),
              SelectableText(
                temp,
                style: Theme.of(ctx).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              const Text(
                'Annotala e comunicala di persona dopo aver verificato l\'identità: '
                'al primo accesso dovrà sceglierne una nuova.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          if (_user.passwordResetRequested)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('dismiss'),
              child: const Text('Ignora richiesta'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('reset'),
            child: const Text('Reimposta'),
          ),
        ],
      ),
    );
    if (action == null) return;
    try {
      if (action == 'reset') {
        await widget.service.resetPassword(_user.id, temp);
      } else {
        await widget.service.dismissPasswordResetRequest(_user.id);
      }
      final updated = await widget.service.getUserProfile(_user.id);
      if (!mounted) return;
      setState(() => _user = updated ?? _user);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action == 'reset' ? 'Password reimpostata.' : 'Richiesta ignorata.',
          ),
        ),
      );
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _deleteUser() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Elimina utente'),
        content: Text(
          'Eliminare definitivamente ${_user.fullName}? Questa azione non è reversibile.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.service.deleteUser(_user.id);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Utente eliminato.')));
      widget.onSaved?.call();
      Navigator.of(context).maybePop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final canEditInstructorQualifications = auth.isAdminPriv;
    final canEditLicenseNumber = auth.isAdminPriv && _user.isUser;
    final today = DateTime.now();
    final isFlightFitnessExpired =
        _user.flightFitnessExpiry != null &&
        _user.flightFitnessExpiry!.isBefore(
          DateTime(today.year, today.month, today.day),
        );

    return Scaffold(
      appBar: AppBar(
        leading: const AdminAppBarLeading(),
        title: Text(_user.fullName, overflow: TextOverflow.ellipsis),
        actions: [
          // Mai sui pre-registrati: un hash impedirebbe a chi si registra di
          // prendere possesso dell'account.
          if (!_user.isPreRegistered)
            IconButton(
              icon: const Icon(Icons.lock_reset),
              color: _user.passwordResetRequested ? Colors.amber : null,
              tooltip: 'Reimposta password',
              onPressed: _resetPassword,
            ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            color: Colors.redAccent,
            tooltip: 'Elimina utente',
            onPressed: _deleteUser,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // ── Pending approval banner ───────────────────────────────
                if ((widget.showMaintenanceSections &&
                        !_user.isApprovedMaint) ||
                    (widget.showCrewSections && !_user.isApprovedCrew))
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade700.withValues(alpha: 0.18),
                      border: Border.all(color: Colors.amber.shade700),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.pending_rounded,
                              color: Colors.amber,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Profilo in attesa di approvazione',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.amber,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Builder(
                          builder: (ctx) {
                            final showMaint =
                                widget.showMaintenanceSections &&
                                !_user.isApprovedMaint;
                            final showCrew =
                                widget.showCrewSections &&
                                !_user.isApprovedCrew;

                            return Column(
                              children: [
                                if (showMaint)
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton.icon(
                                      onPressed: _approveMaint,
                                      icon: const Icon(
                                        Icons.engineering_outlined,
                                      ),
                                      label: const Text('APPROVA MANUTENZIONE'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.green.shade700,
                                      ),
                                    ),
                                  ),
                                if (showMaint && showCrew)
                                  const SizedBox(height: 8),
                                if (showCrew)
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton.icon(
                                      onPressed: _approveCrew,
                                      icon: const Icon(Icons.flight_outlined),
                                      label: const Text('APPROVA EQUIPAGGIO'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.blue.shade700,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                // ── Anagrafica (stile Utenti di Corsi SMAM): intestazione a
                //    sinistra, campi con etichetta sopra su 3/2/1 colonne ──
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final cols = box.maxWidth >= 900
                            ? 3
                            : box.maxWidth >= 560
                            ? 2
                            : 1;
                        final fieldW = (box.maxWidth - (cols - 1) * 16) / cols;
                        final dim = Theme.of(context).textTheme.bodySmall;
                        Widget field(String label, Widget child) => SizedBox(
                          width: fieldW,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: dim?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 5),
                              child,
                            ],
                          ),
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                UserAvatar(user: _user, radius: 30),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _user.fullName,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleLarge,
                                      ),
                                      Text(
                                        [
                                          if ((_user.email ?? '')
                                              .trim()
                                              .isNotEmpty)
                                            _user.email!,
                                          if (_user.username != null)
                                            'Username: ${_user.username}',
                                        ].join('  ·  '),
                                        overflow: TextOverflow.ellipsis,
                                        style: dim,
                                      ),
                                    ],
                                  ),
                                ),
                                if (_user.isTi)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: Chip(
                                      label: const Text('TI'),
                                      backgroundColor: Colors.blue.shade700,
                                    ),
                                  ),
                                if (_user.isEtp)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: Chip(
                                      label: const Text('ETP'),
                                      backgroundColor: Colors.purple.shade700,
                                    ),
                                  ),
                              ],
                            ),
                            if (isFlightFitnessExpired)
                              Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade700.withValues(
                                    alpha: 0.18,
                                  ),
                                  border: Border.all(
                                    color: Colors.red.shade400,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      color: Colors.redAccent,
                                    ),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Idoneità al volo scaduta. Aggiorna la data di scadenza.',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 16,
                              runSpacing: 14,
                              children: [
                                field(
                                  'Numero licenza (login)',
                                  canEditLicenseNumber
                                      ? TextField(
                                          controller: _licenseNumberCtrl,
                                          textCapitalization:
                                              TextCapitalization.characters,
                                          decoration: const InputDecoration(
                                            helperText:
                                                'La password resta invariata',
                                            isDense: true,
                                          ),
                                        )
                                      : Text(
                                          _user.numeroLicenza ??
                                              'Licenza non indicata',
                                        ),
                                ),
                                // ponytail: niente "Nessuna": copyWith non
                                // azzera orgUnitId.
                                field(
                                  'Unità organizzativa',
                                  AppDropdown<int>(
                                    initialValue:
                                        ref
                                            .watch(authProvider)
                                            .orgUnits
                                            .any((u) => u.id == _user.orgUnitId)
                                        ? _user.orgUnitId
                                        : null,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                    ),
                                    items: [
                                      for (final u
                                          in ref.watch(authProvider).orgUnits)
                                        DropdownMenuItem(
                                          value: u.id,
                                          child: Text(
                                            u.name,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    onChanged: (v) => setState(
                                      () =>
                                          _user = _user.copyWith(orgUnitId: v),
                                    ),
                                  ),
                                ),
                                // Il ruolo admin è fisso e non modificabile
                                // da qui (solo admin_priv / admin_crew).
                                field(
                                  'Ruolo',
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      _user.isAdminPriv
                                          ? 'Admin Privilegi (non modificabile)'
                                          : _user.isAdminCrew
                                          ? 'Admin Equipaggi (non modificabile)'
                                          : 'Utente',
                                    ),
                                  ),
                                ),
                                field(
                                  'Idoneità al volo - scadenza',
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _formatDate(
                                            _user.flightFitnessExpiry,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (_user.flightFitnessExpiry != null)
                                        IconButton(
                                          tooltip: 'Rimuovi data',
                                          onPressed: () => setState(
                                            () => _user = _user.copyWith(
                                              flightFitnessExpiry: null,
                                            ),
                                          ),
                                          icon: const Icon(Icons.close),
                                        ),
                                      OutlinedButton.icon(
                                        onPressed: _pickFlightFitnessExpiry,
                                        icon: const Icon(
                                          Icons.calendar_month_outlined,
                                        ),
                                        label: const Text('Seleziona'),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_user.isUser)
                                  field(
                                    'Utente attivo',
                                    Row(
                                      children: [
                                        Switch(
                                          value: _user.isActive,
                                          onChanged: (value) => setState(
                                            () => _user = _user.copyWith(
                                              isActive: value,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Disattivato: niente accesso, '
                                            'escluso da GO / NO GO, matrice, '
                                            'squadra OL e seminari. Lo '
                                            'storico resta.',
                                            style: dim,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                // ── MAML e timbri affiancati su desktop ──────────────────
                LayoutBuilder(
                  builder: (context, box) {
                    final maml = Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Scansione MAML',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            MamlScanPanel(
                              userId: _user.id,
                              viewerId: auth.userProfile?.id ?? '',
                              isAdmin: true,
                            ),
                          ],
                        ),
                      ),
                    );
                    if (!canEditLicenseNumber) return maml;
                    final stamps = Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: StampAdminSection(userId: _user.id),
                      ),
                    );
                    if (box.maxWidth < 900) {
                      return Column(children: [maml, stamps]);
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: maml),
                        const SizedBox(width: 12),
                        Expanded(child: stamps),
                      ],
                    );
                  },
                ),
                // ── Maintenance sections ──────────────────────────────────
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Qualifiche Istruttori',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        if (!canEditInstructorQualifications)
                          Text(
                            'Solo Admin privilegi può modificare TI/ETP.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Istruttore T.A. (TI)'),
                          value: _user.isTi,
                          onChanged: canEditInstructorQualifications
                              ? (value) => setState(
                                  () => _user = _user.copyWith(isTi: value),
                                )
                              : null,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Esaminatore T.P. (ETP)'),
                          value: _user.isEtp,
                          onChanged: canEditInstructorQualifications
                              ? (value) => setState(
                                  () => _user = _user.copyWith(isEtp: value),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
                if (widget.showMaintenanceSections ||
                    widget.showCrewSections) ...[
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Builder(
                        builder: (context) {
                          final helicopterIds = _assignedHelicopterIds();
                          final helicopters = helicopterIds
                              .map(
                                (id) => widget.helicopterTypes.firstWhere(
                                  (item) => item.id == id,
                                  orElse: () => HelicopterType(
                                    id: id,
                                    code: '$id',
                                    name: 'Elicottero $id',
                                  ),
                                ),
                              )
                              .toList();

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Assegnazioni per elicottero',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 12),
                              if (helicopters.isEmpty)
                                const Text(
                                  'Nessuna assegnazione configurata per questo utente.',
                                )
                              else
                                ...helicopters.map((helicopter) {
                                  final selectedLicenseIds =
                                      _selectedLicenseIdsFor(helicopter.id);
                                  final selectedPrivilegeIds =
                                      _selectedPrivilegeIdsFor(helicopter.id);
                                  final selectedPrivileges =
                                      widget.privilegeTypes
                                          .where(
                                            (item) => selectedPrivilegeIds
                                                .contains(item.id),
                                          )
                                          .toList()
                                        ..sort(
                                          (a, b) => a.sortOrder.compareTo(
                                            b.sortOrder,
                                          ),
                                        );
                                  final crewType = _crewTypeForHelicopter(
                                    helicopter.id,
                                  );
                                  final selectedCapabilityIds =
                                      _selectedTobCapabilityIdsFor(
                                        helicopter.id,
                                      );
                                  final selectedCapabilities = widget
                                      .tobCapabilities
                                      .where(
                                        (item) => selectedCapabilityIds
                                            .contains(item.id),
                                      )
                                      .toList();
                                  final licenseLabel =
                                      selectedLicenseIds.isEmpty
                                      ? 'Nessuna'
                                      : selectedLicenseIds
                                            .map(_licenseCode)
                                            .join(', ');
                                  // Più licenze (B1.3 e B2): privilegi per
                                  // categoria; null = una riga sola.
                                  final cats = selectedLicenseIds.length > 1
                                      ? <int?>[...selectedLicenseIds]
                                      : const <int?>[null];
                                  final privilegeLabel =
                                      selectedPrivileges.isEmpty
                                      ? 'Nessuno'
                                      : selectedPrivileges
                                            .map((item) => item.code)
                                            .join(', ');
                                  final crewLabel = switch (crewType) {
                                    'T' => 'T',
                                    'MTB' => 'MTB',
                                    'TOB' =>
                                      selectedCapabilities.isEmpty
                                          ? 'TOB - Fascia ${_tobGrades[helicopter.id] ?? 'A'}'
                                          : 'TOB - Fascia ${_tobGrades[helicopter.id] ?? 'A'} [${selectedCapabilities.map((item) => item.code).join(', ')}]',
                                    _ => 'Nessuno',
                                  };

                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    child: ExpansionTile(
                                      initiallyExpanded: true,
                                      tilePadding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 4,
                                      ),
                                      childrenPadding:
                                          const EdgeInsets.fromLTRB(
                                            16,
                                            4,
                                            16,
                                            16,
                                          ),
                                      title: Text(helicopter.name),
                                      subtitle: Text(
                                        'Licenza: $licenseLabel\nPrivilegi: $privilegeLabel\nCrew: $crewLabel',
                                      ),
                                      children: [
                                        if (widget.showMaintenanceSections) ...[
                                          const SizedBox(height: 8),
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              'Licenze',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleSmall,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: [
                                              for (final item
                                                  in widget.licenseTypes)
                                                FilterChip(
                                                  selected: selectedLicenseIds
                                                      .contains(item.id),
                                                  label: Text(item.code),
                                                  onSelected: (on) =>
                                                      _toggleLicense(
                                                        helicopter.id,
                                                        item.id,
                                                        on,
                                                      ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              'Privilegi manutentivi',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleSmall,
                                            ),
                                          ),
                                          for (final cat in cats) ...[
                                            const SizedBox(height: 8),
                                            if (cat != null)
                                              Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  _licenseCode(cat),
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall,
                                                ),
                                              ),
                                            if (cat != null)
                                              const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                for (final item
                                                    in widget.privilegeTypes)
                                                  Tooltip(
                                                    message: item.name,
                                                    child: FilterChip(
                                                      selected:
                                                          _privilegeSelected(
                                                            helicopter.id,
                                                            item.id,
                                                            cat,
                                                          ),
                                                      label: Text(item.code),
                                                      onSelected: (on) =>
                                                          _togglePrivilege(
                                                            helicopter.id,
                                                            item.id,
                                                            cat,
                                                            on,
                                                          ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ],
                                        if (widget.showMaintenanceSections &&
                                            widget.showCrewSections)
                                          const Divider(height: 24),
                                        if (widget.showCrewSections) ...[
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              'Tipo equipaggio',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleSmall,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children:
                                                [
                                                      ('NONE', 'Nessuno'),
                                                      ('T', 'T'),
                                                      ('TOB', 'TOB'),
                                                      ('MTB', 'MTB'),
                                                    ]
                                                    .map(
                                                      (item) => ChoiceChip(
                                                        label: Text(item.$2),
                                                        selected:
                                                            crewType == item.$1,
                                                        onSelected: (_) =>
                                                            _setCrewTypeForHelicopter(
                                                              helicopter.id,
                                                              item.$1,
                                                            ),
                                                      ),
                                                    )
                                                    .toList(),
                                          ),
                                          if (crewType == 'TOB') ...[
                                            const SizedBox(height: 12),
                                            AppDropdown<String>(
                                              key: ValueKey(
                                                'tob_grade_${helicopter.id}_${_tobGrades[helicopter.id] ?? 'A'}',
                                              ),
                                              initialValue:
                                                  _tobGrades[helicopter.id] ??
                                                  'A',
                                              decoration: const InputDecoration(
                                                labelText: 'Fascia TOB',
                                              ),
                                              items: const [
                                                DropdownMenuItem(
                                                  value: 'A',
                                                  child: Text('A'),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'B',
                                                  child: Text('B'),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'C',
                                                  child: Text('C'),
                                                ),
                                              ],
                                              onChanged: (value) => setState(
                                                () =>
                                                    _tobGrades[helicopter.id] =
                                                        value ?? 'A',
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            Align(
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                'Capacità TOB',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.titleSmall,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: widget.tobCapabilities
                                                  .map(
                                                    (item) => FilterChip(
                                                      selected:
                                                          selectedCapabilityIds
                                                              .contains(
                                                                item.id,
                                                              ),
                                                      label: Text(item.code),
                                                      onSelected: (selected) =>
                                                          setState(() {
                                                            final key =
                                                                '${helicopter.id}:${item.id}';
                                                            if (selected) {
                                                              _tobCapabilityKeys
                                                                  .add(key);
                                                            } else {
                                                              _tobCapabilityKeys
                                                                  .remove(key);
                                                            }
                                                          }),
                                                    ),
                                                  )
                                                  .toList(),
                                            ),
                                          ],
                                        ],
                                      ],
                                    ),
                                  );
                                }),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final assignedIds = _assignedHelicopterIds()
                                      .toSet();
                                  final available = ref
                                      .read(authProvider)
                                      .visibleHelicopters()
                                      .where((h) => !assignedIds.contains(h.id))
                                      .toList();
                                  if (available.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Tutti gli elicotteri da mostrare sono già assegnati.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  int? selectedId;
                                  await showDialog<void>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Aggiungi Elicottero'),
                                      content: StatefulBuilder(
                                        builder: (ctx, setD) =>
                                            AppDropdown<int>(
                                              decoration: const InputDecoration(
                                                labelText: 'Elicottero',
                                              ),
                                              items: available
                                                  .map(
                                                    (h) =>
                                                        DropdownMenuItem<int>(
                                                          value: h.id,
                                                          child: Text(h.name),
                                                        ),
                                                  )
                                                  .toList(),
                                              onChanged: (v) =>
                                                  setD(() => selectedId = v),
                                            ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('Annulla'),
                                        ),
                                        FilledButton(
                                          onPressed: () {
                                            if (selectedId != null) {
                                              setState(
                                                () => _addedHelicopters.add(
                                                  selectedId!,
                                                ),
                                              );
                                            }
                                            Navigator.pop(ctx);
                                          },
                                          child: const Text('Aggiungi'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.add),
                                label: const Text('Aggiungi Elicottero'),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: const Text('Salva ruolo e assegnazioni'),
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
    );
  }
}
