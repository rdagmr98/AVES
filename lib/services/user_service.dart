import '../models/reference_models.dart';
import '../models/user_models.dart';
import 'gh_db_service.dart';
import 'name_format.dart';
import 'notification_service.dart';
import 'merge_user_rows.dart';
import 'password_reset.dart';

class UserService {
  final _db = GhDbService();
  final _notificationService = NotificationService();

  String _normalizeUsername(String value) => value.trim().toLowerCase();

  String? _normalizeMamlNumber(String? value) {
    if (value == null) {
      return null;
    }
    final trimmed = value.trim().toUpperCase();
    if (trimmed.isEmpty) {
      return null;
    }
    final match = RegExp(r'[A-Z]{2}\d{6}').firstMatch(trimmed);
    return match?.group(0) ?? trimmed;
  }

  String? _userUsername(Map<String, dynamic> user) {
    final username = user['username'] as String?;
    if (username != null && username.trim().isNotEmpty) {
      return _normalizeUsername(username);
    }

    final numeroLicenza = user['numero_licenza'] as String?;
    if (numeroLicenza != null && numeroLicenza.trim().isNotEmpty) {
      return _normalizeUsername(numeroLicenza);
    }

    return null;
  }

  /// Migrazione una-tantum: porta i nomi già presenti alla forma canonica.
  /// `saveUsers` normalizza da sé, qui basta riscrivere se qualcosa differisce.
  Future<void> normalizeAllNames() async {
    final users = _db.users;
    if (users.every((u) => identical(normalizeUserNames(u), u))) return;
    await _db.saveUsers(users);
  }

  List<Map<String, dynamic>> _referenceList(String key) =>
      List<Map<String, dynamic>>.from(
        (_db.referenceData[key] as List<dynamic>? ?? const []),
      );

  Map<String, dynamic>? _findReference(String key, int? id) {
    if (id == null) {
      return null;
    }
    final items = _referenceList(key);
    for (final item in items) {
      if (item['id'] == id) {
        return Map<String, dynamic>.from(item);
      }
    }
    return null;
  }

  Map<String, dynamic> _withOrgUnit(Map<String, dynamic> user) => {
    ...user,
    'org_units': _findReference('orgUnits', user['org_unit_id'] as int?),
  };

  int _nextId(Iterable<Map<String, dynamic>> existing) {
    final ids = existing.map((item) => item['id']).whereType<int>().toSet();
    var candidate = DateTime.now().microsecondsSinceEpoch;
    while (ids.contains(candidate)) {
      candidate++;
    }
    return candidate;
  }

  String _userFullNameFromMap(Map<String, dynamic> user) {
    final nome = user['nome'] as String? ?? '';
    final cognome = user['cognome'] as String? ?? '';
    final fullName = '$nome $cognome'.trim();
    return fullName.isNotEmpty ? fullName : (user['id'] as String? ?? 'Utente');
  }

  /// Dal login, senza autenticazione: chi chiama non sa se l'utente esiste.
  Future<void> requestPasswordReset(String login) async {
    await _db.refresh();
    final users = _db.users;
    final index = resetRequestIndex(users, login);
    if (index < 0) return;
    users[index] = {
      ...users[index],
      'password_reset_requested_at': DateTime.now().toIso8601String(),
    };
    await _db.saveUsers(users);
    await _notificationService.notifyAllAdmins(
      type: 'PASSWORD_RESET_REQUEST',
      message:
          '${_userFullNameFromMap(users[index])} ha chiesto il reset della password.',
      dedupeUnread: true,
    );
  }

  /// Imposta la password temporanea: al primo accesso va cambiata.
  Future<void> resetPassword(String userId, String tempPassword) =>
      _updateResetState(userId, {
        'password_hash': GhDbService.hashPassword(tempPassword),
        'must_change_password': true,
      });

  Future<void> dismissPasswordResetRequest(String userId) =>
      _updateResetState(userId, const {});

  Future<void> _updateResetState(
    String userId,
    Map<String, dynamic> changes,
  ) async {
    await _db.refresh();
    final users = _db.users;
    final index = users.indexWhere((item) => item['id'] == userId);
    if (index == -1) {
      throw Exception('Utente non trovato');
    }
    users[index] = {
      ...users[index],
      ...changes,
      'updated_at': DateTime.now().toIso8601String(),
    }..remove('password_reset_requested_at');
    await _db.saveUsers(users);
  }

  Future<UserProfile?> getUserProfile(String userId) async {
    for (final user in _db.users) {
      if (user['id'] == userId) {
        return UserProfile.fromJson(_withOrgUnit(user));
      }
    }
    return null;
  }

  Future<UserProfile> createProfile({
    String? id,
    String? username,
    required String nome,
    required String cognome,
    String? numeroLicenza,
    String? email,
    String? profilePhotoBase64,
    String role = 'user',
    int? orgUnitId,
    bool approvedMaint = false,
    bool approvedCrew = false,
    String? provisionedBy,
  }) async {
    await _db.refresh(); // il controllo duplicati va fatto sui dati aggiornati
    final users = _db.users;
    final resolvedUsername = (username ?? numeroLicenza ?? '').trim();
    final normalizedResolvedUsername = resolvedUsername.isEmpty
        ? null
        : _normalizeMamlNumber(resolvedUsername) ?? resolvedUsername;
    if (normalizedResolvedUsername != null) {
      final normalizedUsername = _normalizeUsername(normalizedResolvedUsername);
      if (users.any((item) => _userUsername(item) == normalizedUsername)) {
        throw Exception('Username già registrato');
      }
    }

    final normalizedLicense = _normalizeMamlNumber(numeroLicenza);
    final normalizedStoredUsername = resolvedUsername.isEmpty
        ? null
        : (role == 'user'
              ? (_normalizeMamlNumber(resolvedUsername) ??
                    resolvedUsername.toUpperCase())
              : resolvedUsername.trim());

    final now = DateTime.now().toIso8601String();
    final newUser = <String, dynamic>{
      'id': id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      'username': normalizedStoredUsername,
      'password_hash': '',
      'nome': nome,
      'cognome': cognome,
      'numero_licenza': normalizedLicense,
      'email': email,
      'profile_photo_base64': profilePhotoBase64,
      'org_unit_id': orgUnitId,
      'role': role,
      'is_approved': approvedMaint || approvedCrew,
      'is_approved_maint': approvedMaint,
      'is_approved_crew': approvedCrew,
      'is_active': true,
      'is_ti': false,
      'is_etp': false,
      'note': null,
      'provisioned_by': provisionedBy,
      'created_at': now,
      'updated_at': now,
    };

    await _db.saveUsers([...users, newUser]);
    return UserProfile.fromJson(_withOrgUnit(newUser));
  }

  Future<void> updateProfile(UserProfile profile) async {
    final users = _db.users;
    final index = users.indexWhere((item) => item['id'] == profile.id);
    if (index == -1) {
      throw Exception('Utente non trovato');
    }

    final normalizedLicense = _normalizeMamlNumber(profile.numeroLicenza);
    final normalizedUsername = profile.username == null
        ? null
        : (profile.role == 'user'
              ? (_normalizeMamlNumber(profile.username) ??
                    profile.username!.trim().toUpperCase())
              : profile.username!.trim());

    users[index] = {
      ...users[index],
      ...profile.toJson(),
      'username': normalizedUsername,
      'numero_licenza': normalizedLicense,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _db.saveUsers(users);
  }

  Future<UserProfile> updateUserLicenseNumber({
    required String userId,
    required String newLicenseNumber,
    required String adminId,
  }) async {
    final users = _db.users;
    final admin = users.firstWhere(
      (item) => item['id'] == adminId,
      orElse: () => <String, dynamic>{},
    );
    if (admin.isEmpty) {
      throw Exception('Admin non trovato');
    }
    if ((admin['role'] as String? ?? '') != 'admin_priv') {
      throw Exception('Solo admincsl può modificare il numero licenza');
    }

    final index = users.indexWhere((item) => item['id'] == userId);
    if (index == -1) {
      throw Exception('Utente non trovato');
    }

    final targetRole = users[index]['role'] as String? ?? 'user';
    if (targetRole != 'user') {
      throw Exception(
        'Il numero licenza modificabile è solo per utenti standard',
      );
    }

    final normalizedLicense = _normalizeMamlNumber(newLicenseNumber);
    if (normalizedLicense == null) {
      throw Exception('Numero licenza non valido');
    }

    final normalizedUsername = _normalizeUsername(normalizedLicense);
    final duplicate = users.any(
      (item) =>
          (item['id'] as String?) != userId &&
          _userUsername(item) == normalizedUsername,
    );
    if (duplicate) {
      throw Exception('Numero licenza già in uso');
    }

    final previousLicense = users[index]['numero_licenza'] as String?;
    users[index] = {
      ...users[index],
      'numero_licenza': normalizedLicense,
      'username': normalizedLicense,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _db.saveUsers(users);

    final previousLabel = (previousLicense ?? '').trim();
    final previousText = previousLabel.isEmpty
        ? 'non impostato'
        : previousLabel;
    await _notificationService.createNotification(
      userId: userId,
      type: 'PROFILE_LICENSE_UPDATED',
      message:
          'Numero licenza aggiornato da $previousText a $normalizedLicense. Da ora usa questo numero per il login. La password resta invariata.',
    );

    return UserProfile.fromJson(_withOrgUnit(users[index]));
  }

  Future<void> approveUser(String userId, String adminId) async {
    final users = _db.users;
    final index = users.indexWhere((item) => item['id'] == userId);
    if (index == -1) {
      throw Exception('Utente non trovato');
    }

    users[index] = {
      ...users[index],
      'is_approved': true,
      'is_approved_maint': true,
      'is_approved_crew': true,
      'updated_at': DateTime.now().toIso8601String(),
      'approved_by': adminId,
    };
    await _db.saveUsers(users);
    await _notificationService.createNotification(
      userId: userId,
      type: 'PROFILE_APPROVED',
      message:
          'Il tuo profilo è stato approvato. Puoi ora accedere a tutte le funzionalità.',
    );
  }

  Future<void> approveMaint(String userId, String adminId) async {
    final users = _db.users;
    final index = users.indexWhere((item) => item['id'] == userId);
    if (index == -1) {
      throw Exception('Utente non trovato');
    }

    final isApprovedCrew = users[index]['is_approved_crew'] as bool? ?? false;
    users[index] = {
      ...users[index],
      'is_approved_maint': true,
      'is_approved': true,
      'updated_at': DateTime.now().toIso8601String(),
      'approved_by': adminId,
      'approved_maint_by': adminId,
    };
    await _db.saveUsers(users);

    if (!isApprovedCrew) {
      await _notificationService.createNotification(
        userId: userId,
        type: 'PROFILE_APPROVED',
        message: 'Il tuo profilo è stato approvato per la manutenzione.',
      );
    } else {
      await _notificationService.createNotification(
        userId: userId,
        type: 'PROFILE_APPROVED',
        message: 'Il tuo profilo è stato completamente approvato.',
      );
    }
  }

  Future<void> approveCrew(String userId, String adminId) async {
    final users = _db.users;
    final index = users.indexWhere((item) => item['id'] == userId);
    if (index == -1) {
      throw Exception('Utente non trovato');
    }

    final isApprovedMaint = users[index]['is_approved_maint'] as bool? ?? false;
    users[index] = {
      ...users[index],
      'is_approved_crew': true,
      'is_approved': true,
      'updated_at': DateTime.now().toIso8601String(),
      'approved_by': adminId,
      'approved_crew_by': adminId,
    };
    await _db.saveUsers(users);

    if (!isApprovedMaint) {
      await _notificationService.createNotification(
        userId: userId,
        type: 'PROFILE_APPROVED',
        message: 'Il tuo profilo è stato approvato per l\'equipaggio.',
      );
    } else {
      await _notificationService.createNotification(
        userId: userId,
        type: 'PROFILE_APPROVED',
        message: 'Il tuo profilo è stato completamente approvato.',
      );
    }
  }

  Future<void> bulkApproveMaint(List<String> userIds, String adminId) async {
    for (final userId in userIds) {
      await approveMaint(userId, adminId);
    }
  }

  Future<void> bulkApproveCrew(List<String> userIds, String adminId) async {
    for (final userId in userIds) {
      await approveCrew(userId, adminId);
    }
  }

  Future<List<AccountDeletionRequest>> getDeletionRequests({
    bool onlyPending = false,
  }) async {
    final rows =
        _db.accountDeletionRequests
            .where((item) => !onlyPending || item['status'] == 'pending')
            .map(AccountDeletionRequest.fromJson)
            .toList()
          ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    return rows;
  }

  Future<AccountDeletionRequest?> getPendingDeletionRequestForUser(
    String userId,
  ) async {
    final rows = await getDeletionRequests(onlyPending: true);
    for (final request in rows) {
      if (request.userId == userId) {
        return request;
      }
    }
    return null;
  }

  Future<void> requestAccountDeletion(String userId, {String? reason}) async {
    final user = _db.users.firstWhere(
      (item) => item['id'] == userId,
      orElse: () => <String, dynamic>{},
    );
    if (user.isEmpty) {
      throw Exception('Utente non trovato');
    }
    if ((user['role'] as String? ?? '') != 'user') {
      throw Exception(
        'Solo gli utenti standard possono richiedere l\'eliminazione',
      );
    }
    if (_db.accountDeletionRequests.any(
      (item) => item['user_id'] == userId && item['status'] == 'pending',
    )) {
      throw Exception('Hai già una richiesta di eliminazione in attesa');
    }

    final requests = _db.accountDeletionRequests;
    requests.add(
      AccountDeletionRequest(
        id: _nextId(requests),
        userId: userId,
        userFullName: _userFullNameFromMap(user),
        userLicenza: user['numero_licenza'] as String? ?? '',
        reason: reason,
        requestedAt: DateTime.now(),
        status: 'pending',
      ).toJson(),
    );
    await _db.saveAccountDeletionRequests(requests);
    await _notificationService.notifyAllAdmins(
      type: 'ACCOUNT_DELETION_PENDING',
      message:
          'Richiesta eliminazione account: ${_userFullNameFromMap(user)} (${user['numero_licenza'] as String? ?? userId}).',
    );
  }

  Future<void> rejectDeletionRequest(int requestId, String adminId) async {
    final requests = _db.accountDeletionRequests;
    final index = requests.indexWhere((item) => item['id'] == requestId);
    if (index == -1) {
      throw Exception('Richiesta non trovata');
    }
    final request = AccountDeletionRequest.fromJson(requests[index]);
    requests[index] = {
      ...requests[index],
      'status': 'rejected',
      'handled_by': adminId,
      'handled_at': DateTime.now().toIso8601String(),
    };
    await _db.saveAccountDeletionRequests(requests);
    await _notificationService.createNotification(
      userId: request.userId,
      type: 'ACCOUNT_DELETION_REJECTED',
      message: 'La richiesta di eliminazione account non è stata approvata.',
    );
  }

  Future<void> approveDeletionRequest(int requestId, String adminId) async {
    final requests = _db.accountDeletionRequests;
    final index = requests.indexWhere((item) => item['id'] == requestId);
    if (index == -1) {
      throw Exception('Richiesta non trovata');
    }
    final request = AccountDeletionRequest.fromJson(requests[index]);
    requests[index] = {
      ...requests[index],
      'status': 'approved',
      'handled_by': adminId,
      'handled_at': DateTime.now().toIso8601String(),
    };
    await _db.saveAccountDeletionRequests(requests);
    await deleteUser(request.userId);
  }

  /// Richieste privilegi, le più recenti prima (utenti eliminati esclusi).
  Future<List<PrivilegeRequest>> getPrivilegeRequests({
    String? userId,
    bool onlyPending = false,
  }) async {
    final names = {for (final u in _db.users) u['id']: _userFullNameFromMap(u)};
    return _db.privilegeRequests
        .where(
          (r) =>
              names.containsKey(r['user_id']) &&
              (userId == null || r['user_id'] == userId) &&
              (!onlyPending || r['status'] == 'pending'),
        )
        .map(
          (r) => PrivilegeRequest.fromJson({
            ...r,
            'user_full_name': names[r['user_id']],
          }),
        )
        .toList()
      ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
  }

  /// Chiede licenza e privilegi voluti su un elicottero (nessuno = rimozione)
  /// al posto dell'eventuale richiesta in attesa; se coincidono con quelli
  /// attuali la richiesta sparisce. Con [append] si sommano agli attuali.
  Future<void> requestPrivilegeChange(
    String userId,
    int helicopterTypeId, {
    int? licenseTypeId,
    Iterable<int> privilegeTypeIds = const [],
    bool append = false,
  }) async {
    bool onHeli(Map<String, dynamic> r) =>
        r['user_id'] == userId &&
        r['helicopter_type_id'] == helicopterTypeId &&
        r['active'] != false;
    final current = {
      for (final r in _db.privileges.where(onHeli))
        r['privilege_type_id'] as int,
    };
    final licenses = {
      for (final r in _db.licenses.where(onHeli)) r['license_type_id'] as int,
    };
    final ids = {...privilegeTypeIds, if (append) ...current};
    final license = licenseTypeId ?? (append ? licenses.firstOrNull : null);
    final unchanged =
        ids.length == current.length &&
        ids.containsAll(current) &&
        (license == null
            ? licenses.isEmpty
            : licenses.length == 1 && licenses.contains(license));

    final requests = _db.privilegeRequests;
    final id = _nextId(requests);
    requests.removeWhere(
      (r) =>
          r['user_id'] == userId &&
          r['helicopter_type_id'] == helicopterTypeId &&
          r['status'] == 'pending',
    );
    if (!unchanged) {
      requests.add(
        PrivilegeRequest(
          id: id,
          userId: userId,
          helicopterTypeId: helicopterTypeId,
          licenseTypeId: license,
          privilegeTypeIds: ids,
          requestedAt: DateTime.now(),
        ).toJson(),
      );
    }
    await _db.savePrivilegeRequests(requests);
    if (unchanged) return;
    final user = _db.users.firstWhere(
      (u) => u['id'] == userId,
      orElse: () => {'id': userId},
    );
    await _notificationService.notifyAllAdmins(
      type: 'PRIVILEGE_REQUEST_PENDING',
      message: 'Privilegi da approvare: ${_userFullNameFromMap(user)}.',
      dedupeUnread: true,
    );
  }

  /// Righe privilegi dell'utente, anche revocate: lo storico per il tipo OJT.
  List<Map<String, dynamic>> privilegeHistory(String userId) =>
      _db.privileges.where((r) => r['user_id'] == userId).toList();

  /// Applica licenza e privilegi di [request] (anche corretta dall'admin):
  /// i tolti restano nello storico, gli OJT dei nuovi li registra il chiamante.
  Future<void> approvePrivilegeRequest(
    PrivilegeRequest request,
    String adminId,
  ) async {
    final userId = request.userId;
    final heli = request.helicopterTypeId;
    final licenseTypeId = request.licenseTypeId;
    final privilegeTypeIds = request.privilegeTypeIds;
    final licenses = (await getUserLicenses(
      userId,
    )).where((l) => l.helicopterTypeId == heli).toList();
    // Licenza già posseduta (anche fra più categorie): le altre restano.
    if (!licenses.any((l) => l.licenseTypeId == licenseTypeId)) {
      for (final l in licenses) {
        await deleteUserLicense(l.id!);
      }
    }
    if (licenseTypeId != null) {
      await setUserLicenses(userId, [
        {'helicopter_type_id': heli, 'license_type_id': licenseTypeId},
      ], append: true);
    }
    final held = <int>{};
    for (final p in await getUserPrivileges(userId)) {
      if (p.helicopterTypeId != heli) continue;
      held.add(p.privilegeTypeId);
      if (!privilegeTypeIds.contains(p.privilegeTypeId)) {
        await removePrivilege(userId, heli, p.privilegeTypeId, p.licenseTypeId);
      }
    }
    // Già posseduti in qualche categoria: nessuna riga "tutte" in più.
    await setUserPrivileges(userId, [
      for (final p in privilegeTypeIds)
        if (!held.contains(p))
          {'helicopter_type_id': heli, 'privilege_type_id': p},
    ], append: true);
    await _closePrivilegeRequest(
      request,
      adminId,
      'approved',
      'Privilegi su ${_heliCode(heli)} approvati.',
    );
  }

  Future<void> rejectPrivilegeRequest(
    PrivilegeRequest request,
    String adminId, {
    String? reason,
  }) => _closePrivilegeRequest(
    request,
    adminId,
    'rejected',
    'Richiesta privilegi su ${_heliCode(request.helicopterTypeId)} non approvata'
        '${(reason ?? '').trim().isEmpty ? '' : ': ${reason!.trim()}'}.',
  );

  String _heliCode(int id) =>
      _findReference('helicopterTypes', id)?['code'] as String? ?? '';

  Future<void> _closePrivilegeRequest(
    PrivilegeRequest request,
    String adminId,
    String status,
    String message,
  ) async {
    final requests = _db.privilegeRequests;
    final i = requests.indexWhere((r) => r['id'] == request.id);
    if (i == -1) throw Exception('Richiesta non trovata');
    requests[i] = {
      ...requests[i],
      'status': status,
      'handled_by': adminId,
      'handled_at': DateTime.now().toIso8601String(),
    };
    await _db.savePrivilegeRequests(requests);
    await _notificationService.createNotification(
      userId: request.userId,
      type: 'PRIVILEGE_REQUEST_${status.toUpperCase()}',
      message: message,
    );
  }

  Future<void> deleteUser(String userId) async {
    final user = _db.users.firstWhere(
      (item) => item['id'] == userId,
      orElse: () => <String, dynamic>{},
    );
    if (user.isEmpty) {
      return;
    }
    if ((user['role'] as String? ?? '').startsWith('admin')) {
      throw Exception('Gli account admin non possono essere eliminati');
    }

    await _db.saveUsers(
      _db.users.where((item) => item['id'] != userId).toList(),
    );
    await _db.saveLicenses(
      _db.licenses.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.savePrivileges(
      _db.privileges.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.saveCrew(
      _db.crew.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.saveTobUserCaps(
      _db.tobUserCaps.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.saveMaintenanceActs(
      _db.maintenanceActs.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.saveFlightActs(
      _db.flightActs.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.saveTobActs(
      _db.tobActs.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.saveUsefulActs(
      _db.usefulActs.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.saveNotifications(
      _db.notifications.where((item) => item['user_id'] != userId).toList(),
    );
    await _db.savePtaAcknowledgments(
      _db.ptaAcknowledgments
          .where((item) => item['user_id'] != userId)
          .toList(),
    );
    await _db.saveAccountDeletionRequests(
      _db.accountDeletionRequests
          .where((item) => item['user_id'] != userId)
          .toList(),
    );
  }

  /// Disattivati (trasferiti, congedati) esclusi di default: restano solo in
  /// Gestione Utenti, con tutto lo storico.
  Future<List<UserProfile>> getAllUsers({bool includeInactive = false}) async {
    final users = _db.users
        .where(
          (item) =>
              item['role'] == 'user' &&
              (includeInactive || item['is_active'] != false),
        )
        .map((item) => UserProfile.fromJson(_withOrgUnit(item)))
        .toList();
    users.sort(
      (a, b) => ('${a.cognome}|${a.nome}').compareTo('${b.cognome}|${b.nome}'),
    );
    return users;
  }

  Future<List<UserProfile>> getPendingApprovalUsers() async {
    final users = _db.users
        .where((item) => item['role'] == 'user' && item['is_approved'] != true)
        .map((item) => UserProfile.fromJson(_withOrgUnit(item)))
        .toList();
    users.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return users;
  }

  Future<List<HelicopterType>> getHelicopterTypes() async {
    final items =
        _referenceList(
            'helicopterTypes',
          ).where((item) => item['active'] != false).toList()
          ..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    return items.map(HelicopterType.fromJson).toList();
  }

  Future<List<LicenseType>> getLicenseTypes() async {
    final items = _referenceList('licenseTypes')
      ..sort(
        (a, b) => compareLicenseCode(a['code'] as String, b['code'] as String),
      );
    return items.map(LicenseType.fromJson).toList();
  }

  Future<List<PrivilegeType>> getPrivilegeTypes() async {
    final items = _referenceList('privilegeTypes')
      ..sort(
        (a, b) => (a['sort_order'] as int? ?? 0).compareTo(
          b['sort_order'] as int? ?? 0,
        ),
      );
    return items.map(PrivilegeType.fromJson).toList();
  }

  Future<List<TobCapability>> getTobCapabilities() async {
    final items = _referenceList('tobCapabilities')
      ..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    return items.map(TobCapability.fromJson).toList();
  }

  Future<List<OrgUnit>> getOrgUnits() async {
    final items = _referenceList('orgUnits')
      ..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    return items.map(OrgUnit.fromJson).toList();
  }

  /// Crea ([id] null) o modifica un'unità organizzativa in reference.json.
  Future<void> saveOrgUnit({
    int? id,
    required String code,
    required String name,
  }) async {
    await _db.refresh();
    final units = _referenceList('orgUnits');
    final c = code.trim().toUpperCase();
    final n = name.trim();
    if (c.isEmpty || n.isEmpty) {
      throw Exception('Sigla e nome sono obbligatori');
    }
    if (units.any(
      (u) =>
          u['id'] != id &&
          ((u['code'] as String? ?? '').toUpperCase() == c ||
              (u['name'] as String? ?? '').toLowerCase() == n.toLowerCase()),
    )) {
      throw Exception('Unità già presente');
    }
    if (id == null) {
      final nextId =
          units.fold<int>(
            0,
            (m, u) => (u['id'] as int) > m ? u['id'] as int : m,
          ) +
          1;
      units.add({'id': nextId, 'code': c, 'name': n});
    } else {
      final i = units.indexWhere((u) => u['id'] == id);
      if (i == -1) throw Exception('Unità non trovata');
      units[i] = {...units[i], 'code': c, 'name': n};
    }
    await _db.saveReference({..._db.referenceData, 'orgUnits': units});
  }

  /// Voci di "Tipo attività" dell'OL, gestite dagli admin in reference.json
  /// (`activityTypes`); finché la chiave manca valgono queste.
  static const _defaultActivityTypes = [
    'Ispezione intermedia',
    'Ispezione maggiore',
    'Troubleshooting',
    'Linea',
    'Motori',
    'Altri',
  ];

  List<String> getActivityTypes() =>
      (_db.referenceData['activityTypes'] as List<dynamic>?)
          ?.cast<String>()
          .toList() ??
      [..._defaultActivityTypes];

  /// Aggiunge ([old] null), rinomina o elimina ([value] null) un tipo attività.
  /// Le attività già salvate tengono il testo vecchio.
  Future<void> saveActivityType({String? old, String? value}) async {
    await _db.refresh();
    final types = getActivityTypes();
    final i = old == null ? -1 : types.indexOf(old);
    if (old != null && i == -1) throw Exception('Tipo attività non trovato');
    final v = value?.trim();
    if (v == null) {
      types.removeAt(i);
    } else {
      if (v.isEmpty) throw Exception('Il nome è obbligatorio');
      if (types.any((t) => t != old && t.toLowerCase() == v.toLowerCase())) {
        throw Exception('Tipo attività già presente');
      }
      i == -1 ? types.add(v) : types[i] = v;
    }
    await _db.saveReference({..._db.referenceData, 'activityTypes': types});
  }

  /// Elicotteri che l'admin vuole vedere (GO / NO GO, matrice, notifiche
  /// privilegio scaduto): campo `view_helicopter_ids` della sua riga in
  /// users.json, così vale su ogni dispositivo. null = tutti.
  /// Account raggiungibili da [userId] senza password su qualsiasi dispositivo
  /// (`linked_accounts` in users.json, messo a mano: Responsabile unico ↔ admin).
  List<String> linkedAccountIds(String userId) {
    final user = _db.users.firstWhere(
      (u) => u['id'] == userId,
      orElse: () => const {},
    );
    return (user['linked_accounts'] as List<dynamic>? ?? const [])
        .cast<String>();
  }

  Set<int>? viewHelicopterIds(String userId) {
    final user = _db.users.firstWhere(
      (u) => u['id'] == userId,
      orElse: () => const {},
    );
    return (user['view_helicopter_ids'] as List<dynamic>?)?.cast<int>().toSet();
  }

  Future<void> setViewHelicopterIds(String userId, Set<int>? ids) async {
    final users = _db.users;
    final i = users.indexWhere((u) => u['id'] == userId);
    if (i == -1) throw Exception('Utente non trovato');
    users[i] = {
      ...users[i],
      'view_helicopter_ids': ids == null ? null : (ids.toList()..sort()),
    };
    await _db.saveUsers(users);
  }

  Future<List<UserLicense>> getUserLicenses(String userId) async {
    final rows = _db.licenses
        .where((item) => item['user_id'] == userId && item['active'] != false)
        .map(
          (item) => UserLicense.fromJson({
            ...item,
            'helicopter_types': _findReference(
              'helicopterTypes',
              item['helicopter_type_id'] as int?,
            ),
            'license_types': _findReference(
              'licenseTypes',
              item['license_type_id'] as int?,
            ),
          }),
        )
        .toList();
    rows.sort(
      (a, b) => a.helicopterCode != b.helicopterCode
          ? a.helicopterCode.compareTo(b.helicopterCode)
          : compareLicenseCode(a.licenseCode, b.licenseCode),
    );
    return rows;
  }

  Future<void> setUserLicenses(
    String userId,
    List<Map<String, dynamic>> licenses, {
    bool append = false,
  }) => _db.saveLicenses(
    mergeUserRows(
      _db.licenses,
      userId,
      licenses,
      const ['helicopter_type_id', 'license_type_id'],
      const ['license_number', 'expiry_date'],
      append: append,
      nextId: _nextId,
    ),
  );

  Future<List<UserPrivilege>> getUserPrivileges(String userId) async {
    final rows = _db.privileges
        .where((item) => item['user_id'] == userId && item['active'] != false)
        .map(
          (item) => UserPrivilege.fromJson({
            ...item,
            'helicopter_types': _findReference(
              'helicopterTypes',
              item['helicopter_type_id'] as int?,
            ),
            'privilege_types': _findReference(
              'privilegeTypes',
              item['privilege_type_id'] as int?,
            ),
            'license_types': _findReference(
              'licenseTypes',
              item['license_type_id'] as int?,
            ),
          }),
        )
        .toList();
    rows.sort(
      (a, b) => a.sortOrder != b.sortOrder
          ? a.sortOrder.compareTo(b.sortOrder)
          : a.helicopterCode.compareTo(b.helicopterCode),
    );
    return rows;
  }

  Future<void> setUserPrivileges(
    String userId,
    List<Map<String, dynamic>> privileges, {
    bool append = false,
  }) => _db.savePrivileges(
    mergeUserRows(
      _db.privileges,
      userId,
      privileges,
      // Stesso privilegio in categorie diverse (B1.3, B2) = righe distinte.
      const ['helicopter_type_id', 'privilege_type_id', 'license_type_id'],
      const ['expiry_date'],
      append: append,
      nextId: _nextId,
    ),
  );

  /// Elicotteri su cui un T vale insieme: la famiglia 169 (UH169B/UH169D),
  /// altrimenti solo l'elicottero stesso.
  // ponytail: famiglia riconosciuta dal codice '169'; reference esplicito se ne arrivano altre.
  Set<int> tFamilyOf(int helicopterTypeId) {
    bool is169(Map<String, dynamic>? h) =>
        (h?['code'] as String? ?? '').contains('169');
    if (!is169(_findReference('helicopterTypes', helicopterTypeId))) {
      return {helicopterTypeId};
    }
    return _referenceList(
      'helicopterTypes',
    ).where(is169).map((h) => h['id'] as int).toSet();
  }

  Future<List<UserCrewAssignment>> getUserCrewAssignments(String userId) async {
    final active = _db.crew
        .where((item) => item['user_id'] == userId && item['active'] != false)
        .toList();
    // Un T sul 169 vale su 169B e 169D: riga virtuale sul gemello senza
    // assegnazioni, con l'id della riga vera (l'eliminazione resta valida).
    for (final t in active.where((i) => i['crew_type'] == 'T').toList()) {
      for (final twin in tFamilyOf(t['helicopter_type_id'] as int)) {
        if (!active.any((i) => i['helicopter_type_id'] == twin)) {
          active.add({...t, 'helicopter_type_id': twin});
        }
      }
    }
    final rows = active
        .map(
          (item) => UserCrewAssignment.fromJson({
            ...item,
            'helicopter_types': _findReference(
              'helicopterTypes',
              item['helicopter_type_id'] as int?,
            ),
          }),
        )
        .toList();
    rows.sort(
      (a, b) => ('${a.crewType}|${a.helicopterCode}').compareTo(
        '${b.crewType}|${b.helicopterCode}',
      ),
    );
    return rows;
  }

  Future<void> setUserCrewAssignments(
    String userId,
    List<Map<String, dynamic>> assignments, {
    bool append = false,
  }) => _db.saveCrew(
    mergeUserRows(
      _db.crew,
      userId,
      assignments,
      const ['helicopter_type_id', 'crew_type'],
      const ['tob_grade'],
      append: append,
      nextId: _nextId,
    ),
  );

  Future<List<UserTobCapability>> getUserTobCapabilities(String userId) async {
    final rows = _db.tobUserCaps
        .where((item) => item['user_id'] == userId && item['active'] != false)
        .map(
          (item) => UserTobCapability.fromJson({
            ...item,
            'helicopter_types': _findReference(
              'helicopterTypes',
              item['helicopter_type_id'] as int?,
            ),
            'tob_capabilities': _findReference(
              'tobCapabilities',
              item['tob_capability_id'] as int?,
            ),
          }),
        )
        .toList();
    rows.sort(
      (a, b) => ('${a.helicopterCode}|${a.capabilityCode}').compareTo(
        '${b.helicopterCode}|${b.capabilityCode}',
      ),
    );
    return rows;
  }

  Future<void> setUserTobCapabilities(
    String userId,
    List<Map<String, dynamic>> caps, {
    bool append = false,
  }) => _db.saveTobUserCaps(
    mergeUserRows(
      _db.tobUserCaps,
      userId,
      caps,
      const ['helicopter_type_id', 'tob_capability_id'],
      const ['expiry_date'],
      append: append,
      nextId: _nextId,
    ),
  );

  Future<void> addUserLicense(UserLicense lic) async {
    final licenses = _db.licenses;
    final now = DateTime.now().toIso8601String();
    licenses.add({
      'id': _nextId(licenses),
      ...lic.toInsertJson(),
      'active': true,
      'created_at': now,
      'updated_at': now,
    });
    await _db.saveLicenses(licenses);
  }

  Future<void> deleteUserLicense(int id) async {
    final licenses = _db.licenses;
    final index = licenses.indexWhere((item) => item['id'] == id);
    if (index == -1) {
      return;
    }
    licenses[index] = {
      ...licenses[index],
      'active': false,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _db.saveLicenses(licenses);
  }

  Future<void> addUserPrivilege(UserPrivilege priv) async {
    final privileges = _db.privileges;
    final now = DateTime.now().toIso8601String();
    privileges.add({
      'id': _nextId(privileges),
      ...priv.toInsertJson(),
      'active': true,
      'created_at': now,
      'updated_at': now,
    });
    await _db.savePrivileges(privileges);
  }

  Future<void> deleteUserPrivilege(int id) async {
    final privileges = _db.privileges;
    final index = privileges.indexWhere((item) => item['id'] == id);
    if (index == -1) {
      return;
    }
    privileges[index] = {
      ...privileges[index],
      'active': false,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _db.savePrivileges(privileges);
  }

  /// Revoca la riga privilegio della categoria [licenseTypeId] (null = la
  /// riga senza categoria, quella di chi ha una sola licenza).
  Future<void> removePrivilege(
    String userId,
    int helicopterTypeId,
    int privilegeTypeId, [
    int? licenseTypeId,
  ]) async {
    final privileges = _db.privileges;
    var changed = false;
    for (var i = 0; i < privileges.length; i++) {
      final privilege = privileges[i];
      if (privilege['user_id'] == userId &&
          privilege['helicopter_type_id'] == helicopterTypeId &&
          privilege['privilege_type_id'] == privilegeTypeId &&
          privilege['license_type_id'] == licenseTypeId &&
          privilege['active'] != false) {
        privileges[i] = {
          ...privilege,
          'active': false,
          'updated_at': DateTime.now().toIso8601String(),
        };
        changed = true;
      }
    }
    if (!changed) {
      return;
    }

    await _db.savePrivileges(privileges);
    final helicopter = _findReference('helicopterTypes', helicopterTypeId);
    final privilege = _findReference('privilegeTypes', privilegeTypeId);
    final helicopterLabel =
        helicopter?['code'] as String? ?? helicopter?['name'] as String? ?? '-';
    final privilegeLabel = [
      privilege?['name'] as String? ?? 'privilegio',
      ?_findReference('licenseTypes', licenseTypeId)?['code'] as String?,
    ].join(' · ');
    await _notificationService.createNotification(
      userId: userId,
      type: 'PRIVILEGE_REMOVED_BY_ADMIN',
      message:
          'Il privilegio $privilegeLabel su $helicopterLabel è stato rimosso dall\'amministratore.',
    );
  }

  Future<void> addUserCrewAssignment(UserCrewAssignment crew) async {
    final crews = _db.crew;
    final now = DateTime.now().toIso8601String();
    crews.add({
      'id': _nextId(crews),
      ...crew.toInsertJson(),
      'active': true,
      'created_at': now,
      'updated_at': now,
    });
    await _db.saveCrew(crews);
  }

  Future<void> deleteUserCrewAssignment(int id) async {
    final crews = _db.crew;
    final index = crews.indexWhere((item) => item['id'] == id);
    if (index == -1) {
      return;
    }
    final row = crews[index];
    // Togliere un T sul 169 lo toglie da tutta la famiglia (169B e 169D).
    final family = row['crew_type'] == 'T'
        ? tFamilyOf(row['helicopter_type_id'] as int)
        : const <int>{};
    final now = DateTime.now().toIso8601String();
    for (var i = 0; i < crews.length; i++) {
      final c = crews[i];
      if (i == index ||
          (c['user_id'] == row['user_id'] &&
              c['crew_type'] == 'T' &&
              family.contains(c['helicopter_type_id']))) {
        crews[i] = {...c, 'active': false, 'updated_at': now};
      }
    }
    await _db.saveCrew(crews);
  }

  Future<void> addUserTobCapability(UserTobCapability cap) async {
    final caps = _db.tobUserCaps;
    final now = DateTime.now().toIso8601String();
    caps.add({
      'id': _nextId(caps),
      ...cap.toInsertJson(),
      'active': true,
      'created_at': now,
      'updated_at': now,
    });
    await _db.saveTobUserCaps(caps);
  }

  Future<void> deleteUserTobCapability(int id) async {
    final caps = _db.tobUserCaps;
    final index = caps.indexWhere((item) => item['id'] == id);
    if (index == -1) {
      return;
    }
    caps[index] = {
      ...caps[index],
      'active': false,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _db.saveTobUserCaps(caps);
  }
}
