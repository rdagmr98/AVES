import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/activity_models.dart';
import '../models/reference_models.dart';
import '../models/user_models.dart';
import '../services/auth_service.dart';
import '../services/currency_service.dart';
import '../services/gh_db_service.dart';
import '../services/notification_service.dart';
import '../services/user_service.dart';

// Qui e non in app.dart (che tira dentro codice solo web): così le schermate
// si provano anche nei test su VM.
final authProvider = ChangeNotifierProvider<AuthProvider>(
  (ref) => AuthProvider(),
);

class AuthProvider extends ChangeNotifier {
  AuthProvider() {
    // ponytail: un listing GitHub al minuto per client aperto; il PAT è unico
    // (5000 richieste/h), allungare il periodo se gli utenti contemporanei crescono.
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => sync());
    _lifecycle = AppLifecycleListener(onResume: sync);
  }

  late final Timer _poll;
  late final AppLifecycleListener _lifecycle;
  bool _syncing = false;

  final _authService = AuthService();
  final _userService = UserService();
  final _currencyService = CurrencyService();
  final _notifService = NotificationService();

  UserProfile? _userProfile;
  bool _isLoading = false;
  String? _error;
  bool _initialized = false;

  List<UserLicense> _licenses = [];
  List<UserPrivilege> _privileges = [];
  List<UserCrewAssignment> _crewAssignments = [];
  List<UserTobCapability> _tobCapabilities = [];
  Map<String, CurrencyStatus> _currency = {};
  int _unreadNotifications = 0;
  List<UserProfile> _otherAccounts = [];

  List<HelicopterType> _helicopterTypes = [];
  List<PrivilegeType> _privilegeTypes = [];
  List<LicenseType> _licenseTypes = [];
  List<TobCapability> _tobCapabilityTypes = [];
  List<OrgUnit> _orgUnits = [];

  UserProfile? get userProfile => _userProfile;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isAuthenticated => _userProfile != null;
  bool get initialized => _initialized;
  String get role => _userProfile?.role ?? '';
  bool get isAdmin => _userProfile?.isAdmin ?? false;
  bool get isAdminPriv => _userProfile?.isAdminPriv ?? false;
  bool get isAdminCrew => _userProfile?.isAdminCrew ?? false;

  List<UserLicense> get licenses => _licenses;
  List<UserPrivilege> get privileges => _privileges;
  List<UserCrewAssignment> get crewAssignments => _crewAssignments;
  List<UserTobCapability> get tobCapabilities => _tobCapabilities;
  Map<String, CurrencyStatus> get currency => _currency;
  int get unreadNotifications => _unreadNotifications;

  /// Altri account entrati su questo dispositivo, raggiungibili senza password.
  List<UserProfile> get otherAccounts => _otherAccounts;

  List<HelicopterType> get helicopterTypes => _helicopterTypes;

  /// Elicotteri nelle tendine admin: quelli scelti in Opzioni → Elicotteri da
  /// mostrare (`view_helicopter_ids`), più [keep] per non perdere un valore già salvato.
  List<HelicopterType> visibleHelicopters({int? keep}) {
    final userId = _userProfile?.id;
    final ids = userId == null ? null : _userService.viewHelicopterIds(userId);
    if (ids == null) return _helicopterTypes;
    return [
      for (final h in _helicopterTypes)
        if (ids.contains(h.id) || h.id == keep) h,
    ];
  }

  List<PrivilegeType> get privilegeTypes => _privilegeTypes;
  List<LicenseType> get licenseTypes => _licenseTypes;
  List<TobCapability> get tobCapabilityTypes => _tobCapabilityTypes;
  List<OrgUnit> get orgUnits => _orgUnits;

  bool get hasTCrew => _crewAssignments.any((item) => item.crewType == 'T');
  bool get hasTobCrew => _crewAssignments.any((item) => item.crewType == 'TOB');
  bool get hasMdbCrew => _crewAssignments.any((item) => item.crewType == 'MTB');

  Future<void> initialize() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _loadReferenceData();
      final session = await _authService.loadSession();
      final userId = session?['userId'];
      if (userId != null) {
        // ponytail: nessuno dipende dal risultato; attenderlo bloccava il login finché
        // l'utente non risponde al prompt del browser.
        unawaited(_notifService.enablePush(userId));
        await _loadUserData(userId);
        if (_userProfile == null) {
          await _authService.signOut();
        } else if (_userProfile!.nome.startsWith('ENC:') ||
            _userProfile!.cognome.startsWith('ENC:')) {
          // Sessione obsoleta con chiave di cifratura diversa: forza logout
          await _authService.signOut();
          _userProfile = null;
        } else {
          // Sessioni aperte prima del cambio account: l'account corrente entra nell'elenco.
          await _authService.rememberAccount(userId);
          await _loadAccounts();
        }
      }
    } catch (e) {
      _error = _parseError(e);
    } finally {
      _isLoading = false;
      _initialized = true;
      notifyListeners();
    }
  }

  Future<void> _loadReferenceData() async {
    _helicopterTypes = await _userService.getHelicopterTypes();
    _privilegeTypes = await _userService.getPrivilegeTypes();
    _licenseTypes = await _userService.getLicenseTypes();
    _tobCapabilityTypes = await _userService.getTobCapabilities();
    _orgUnits = await _userService.getOrgUnits();
  }

  /// Dopo la modifica delle unità organizzative da parte di un admin.
  Future<void> reloadOrgUnits() async {
    _orgUnits = await _userService.getOrgUnits();
    notifyListeners();
  }

  Future<void> _loadUserData(String userId) async {
    _licenses = [];
    _privileges = [];
    _crewAssignments = [];
    _tobCapabilities = [];
    _currency = {};
    _unreadNotifications = 0;

    _userProfile = await _userService.getUserProfile(userId);
    if (_userProfile == null) {
      return;
    }

    if (_userProfile!.isAdmin) {
      // Allinea i nomi già registrati (maiuscole/minuscole); non blocca il login.
      try {
        await _userService.normalizeAllNames();
      } catch (e) {
        debugPrint('normalizeAllNames: $e');
      }
    }

    if (_userProfile!.isUser || _userProfile!.isApproved) {
      await Future.wait([
        _userService.getUserLicenses(userId).then((value) => _licenses = value),
        _userService
            .getUserPrivileges(userId)
            .then((value) => _privileges = value),
        _userService
            .getUserCrewAssignments(userId)
            .then((value) => _crewAssignments = value),
        _userService
            .getUserTobCapabilities(userId)
            .then((value) => _tobCapabilities = value),
      ]);

      _currency = await _currencyService.getFullCurrency(
        userId,
        _tobCapabilities,
      );
      await _currencyService.checkAndNotify(userId, _tobCapabilities);
      _unreadNotifications = await _notifService.getUnreadCount(userId);
      await _notifService.syncUnreadSystemNotifications(userId);
    }
  }

  Future<bool> signIn(String username, String password) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _userProfile = await _authService.signIn(username, password);
      if (_userProfile == null) {
        _error = 'Credenziali non valide';
        return false;
      }

      await _loadReferenceData();
      await _authService.saveSession(_userProfile!.id, _userProfile!.role);
      await _authService.rememberAccount(_userProfile!.id);
      // ponytail: nessuno dipende dal risultato; attenderlo bloccava il login finché
      // l'utente non risponde al prompt del browser.
      unawaited(_notifService.enablePush(_userProfile!.id));
      await _loadUserData(_userProfile!.id);
      await _loadAccounts();
      return true;
    } catch (e) {
      _error = _parseError(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> signUp({
    required String password,
    required String nome,
    required String cognome,
    required String numeroLicenza,
    required String email,
    bool isTi = false,
    bool isEtp = false,
    String? claimUserId,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _userProfile = await _authService.signUp(
        password: password,
        nome: nome,
        cognome: cognome,
        numeroLicenza: numeroLicenza,
        email: email,
        isTi: isTi,
        isEtp: isEtp,
        claimUserId: claimUserId,
      );
      await _loadReferenceData();
      await _authService.saveSession(_userProfile!.id, _userProfile!.role);
      await _loadUserData(_userProfile!.id);
      return true;
    } catch (e) {
      _error = _parseError(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadAccounts() async {
    final current = _userProfile?.id;
    _otherAccounts = [];
    final linked = current == null
        ? const <String>[]
        : _userService.linkedAccountIds(current);
    for (final id in {...linked, ...await _authService.savedAccounts()}) {
      if (id == current) continue;
      final p = await _userService.getUserProfile(id);
      if (p == null || !p.isActive) {
        await _authService.forgetAccount(id);
      } else {
        _otherAccounts.add(p);
      }
    }
  }

  /// Passa a un altro account già entrato su questo dispositivo.
  Future<void> switchAccount(String userId) async {
    _isLoading = true;
    notifyListeners();
    try {
      final p = await _userService.getUserProfile(userId);
      if (p == null || !p.isActive) {
        await _authService.forgetAccount(userId);
        await _loadAccounts();
        return;
      }
      await _authService.saveSession(p.id, p.role);
      unawaited(_notifService.enablePush(p.id));
      await _loadUserData(p.id);
      await _loadAccounts();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// [keepAccount]: «Aggiungi account», la sessione si chiude ma l'account
  /// resta nell'elenco del cambio account. «Esci» lo toglie.
  Future<void> signOut({bool keepAccount = false}) async {
    final id = _userProfile?.id;
    if (!keepAccount && id != null) await _authService.forgetAccount(id);
    await _authService.signOut();
    _userProfile = null;
    _otherAccounts = [];
    _licenses = [];
    _privileges = [];
    _crewAssignments = [];
    _tobCapabilities = [];
    _currency = {};
    _unreadNotifications = 0;
    notifyListeners();
  }

  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final userId = _userProfile?.id;
    if (userId == null) {
      throw Exception('Utente non autenticato');
    }
    await _authService.changePassword(userId, currentPassword, newPassword);
    // Fa cadere mustChangePassword: il router lascia la schermata di cambio.
    _userProfile = await _userService.getUserProfile(userId) ?? _userProfile;
    notifyListeners();
  }

  /// Stessa richiesta del login, con l'utente già noto. Gli admin non possono
  /// farla: la gestione utenti non li elenca.
  Future<void> requestPasswordReset() async {
    final profile = _userProfile;
    if (profile == null) {
      throw Exception('Utente non autenticato');
    }
    final username = profile.username?.trim() ?? '';
    await _userService.requestPasswordReset(
      username.isNotEmpty ? username : profile.numeroLicenza ?? '',
    );
  }

  /// Riallinea i dati a GitHub senza ricaricare la pagina: ogni minuto con
  /// l'app in primo piano, al ritorno in primo piano e dai tasti Aggiorna.
  /// Le schermate aperte si ricaricano da [GhDbService.changes]; qui si
  /// aggiornano currency, badge e notifiche di sistema dell'utente.
  Future<void> sync() async {
    final userId = _userProfile?.id;
    final visible =
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;
    if (userId == null || !visible || _syncing) return;
    _syncing = true;
    try {
      if (await GhDbService().refresh()) {
        await _loadUserData(userId);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('sync: $e');
    } finally {
      _syncing = false;
    }
  }

  @override
  void dispose() {
    _poll.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> refreshUserData() async {
    if (_userProfile == null) {
      return;
    }

    _isLoading = true;
    notifyListeners();
    try {
      await _loadUserData(_userProfile!.id);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateProfile(UserProfile updated) async {
    await _authService.updateProfile(updated);
    final refreshed = await _userService.getUserProfile(updated.id);
    if (refreshed == null) {
      throw Exception('Profilo non trovato dopo l\'aggiornamento');
    }
    _userProfile = refreshed;
    notifyListeners();
  }

  void decrementUnread() {
    if (_unreadNotifications > 0) {
      _unreadNotifications--;
      notifyListeners();
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  String _parseError(dynamic e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('invalid credentials') || msg.contains('credenziali')) {
      return 'Identificativo o password non corretti';
    }
    if (msg.contains('username già registrato') ||
        msg.contains('username already') ||
        msg.contains('numero di licenza già registrato') ||
        (msg.contains('unique') && msg.contains('numero_licenza'))) {
      return 'Numero licenza / username già registrato';
    }
    if (msg.contains('account disabilitato')) {
      return 'Account disabilitato';
    }
    return 'Errore: ${e.toString()}';
  }
}
