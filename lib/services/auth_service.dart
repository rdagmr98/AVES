import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_models.dart';
import 'gh_db_service.dart';
import 'name_format.dart';
import 'notification_service.dart';
import 'user_service.dart';

class AuthService {
  final _db = GhDbService();
  final _notificationService = NotificationService();
  final _userService = UserService();

  String _normalizeUsername(String value) => value.trim().toLowerCase();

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

  String? _rawUserUsername(Map<String, dynamic> user) {
    final username = user['username'] as String?;
    if (username != null && username.trim().isNotEmpty) {
      return username.trim();
    }

    final numeroLicenza = user['numero_licenza'] as String?;
    if (numeroLicenza != null && numeroLicenza.trim().isNotEmpty) {
      return numeroLicenza.trim();
    }

    return null;
  }

  Future<UserProfile?> signIn(String username, String password) async {
    if (_db.users.isEmpty) {
      throw Exception('Database non caricato. Riprova tra qualche secondo.');
    }

    final hash = GhDbService.hashPassword(password);
    final normalizedUsername = _normalizeUsername(username);
    final rawUsername = username.trim();
    Map<String, dynamic>? match;

    for (final user in _db.users) {
      if (_userUsername(user) == normalizedUsername &&
          user['password_hash'] == hash) {
        match = user;
        break;
      }
    }

    if (match == null) {
      debugPrint(
        'AuthService.signIn mismatch for "$rawUsername": no normalized match, trying raw case-insensitive fallback.',
      );
      for (final user in _db.users) {
        final candidate = _rawUserUsername(user);
        if (candidate != null &&
            candidate.toLowerCase() == rawUsername.toLowerCase() &&
            user['password_hash'] == hash) {
          debugPrint(
            'AuthService.signIn fallback matched raw username "$candidate" for "$rawUsername".',
          );
          match = user;
          break;
        }
      }
      if (match == null) {
        debugPrint(
          'AuthService.signIn failed for "$rawUsername": no user matched provided credentials.',
        );
        return null;
      }
    }
    if (match['is_active'] == false) {
      throw Exception('Account disabilitato');
    }

    return UserProfile.fromJson(_withOrgUnit(match));
  }

  Map<String, dynamic> _withOrgUnit(Map<String, dynamic> userMap) {
    final orgUnitId = userMap['org_unit_id'] as int?;
    if (orgUnitId == null) {
      return {...userMap, 'org_units': null};
    }

    final ref = _db.referenceData;
    final units = (ref['orgUnits'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final unit = units.firstWhere(
      (item) => item['id'] == orgUnitId,
      orElse: () => <String, dynamic>{},
    );

    return {...userMap, 'org_units': unit.isNotEmpty ? unit : null};
  }

  Future<UserProfile> signUp({
    required String password,
    required String nome,
    required String cognome,
    required String numeroLicenza,
    required String email,
    bool isTi = false,
    bool isEtp = false,
    String? claimUserId,
  }) async {
    nome = formatNome(nome);
    cognome = formatCognome(cognome);
    await _db.refresh(); // il controllo duplicati va fatto sui dati aggiornati
    final users = _db.users;
    final licenseNumber = numeroLicenza.trim().toUpperCase();
    final mamlMatch = RegExp(r'[A-Z]{2}\d{6}').firstMatch(licenseNumber);
    final normalizedLicense = mamlMatch != null
        ? mamlMatch.group(0)!
        : licenseNumber;
    final normalizedUsername = _normalizeUsername(normalizedLicense);
    final now = DateTime.now().toIso8601String();

    // claimUserId: pre-registrato trovato per nome, anche senza licenza.
    final existing = users.indexWhere(
      (user) => claimUserId != null
          ? user['id'] == claimUserId
          : _userUsername(user) == normalizedUsername,
    );
    if (claimUserId != null &&
        users.any(
          (u) =>
              u['id'] != claimUserId && _userUsername(u) == normalizedUsername,
        )) {
      throw Exception('Numero licenza già usato da un altro account');
    }
    if (existing >= 0) {
      final preset = users[existing];
      if (!UserProfile.preRegistered(preset)) {
        throw Exception('Username già registrato');
      }
      // Account creato da un admin: chi si registra con la stessa licenza ne
      // prende possesso, mantenendo approvazioni, privilegi e attività.
      final claimed = <String, dynamic>{
        ...preset,
        'password_hash': GhDbService.hashPassword(password),
        'nome': (preset['nome'] as String?)?.trim().isNotEmpty == true
            ? preset['nome']
            : nome,
        'cognome': (preset['cognome'] as String?)?.trim().isNotEmpty == true
            ? preset['cognome']
            : cognome,
        'username': normalizedLicense,
        'numero_licenza': normalizedLicense,
        'email': email.trim().toLowerCase(),
        'is_ti': isTi,
        'is_etp': isEtp,
        'claimed_at': now,
        'updated_at': now,
      };
      users[existing] = claimed;
      await _db.saveUsers(users);
      await _notificationService.notifyAllAdmins(
        type: 'PROFILE_CLAIMED',
        message:
            'Account pre-registrato attivato: ${claimed['nome']} ${claimed['cognome']} (${normalizedLicense.toUpperCase()}).',
      );
      return UserProfile.fromJson(_withOrgUnit(claimed));
    }

    final id = _generateId();
    final newUser = <String, dynamic>{
      'id': id,
      'username': normalizedLicense,
      'password_hash': GhDbService.hashPassword(password),
      'nome': nome,
      'cognome': cognome,
      'numero_licenza': normalizedLicense,
      'email': email.trim().toLowerCase(),
      'profile_photo_base64': null,
      'org_unit_id': null,
      'role': 'user',
      'is_approved': false,
      'is_approved_maint': false,
      'is_approved_crew': false,
      'is_active': true,
      'is_ti': isTi,
      'is_etp': isEtp,
      'note': null,
      'created_at': now,
      'updated_at': now,
    };

    await _db.saveUsers([...users, newUser]);
    await _notificationService.notifyAllAdmins(
      type: 'PROFILE_PENDING',
      message:
          'Nuovo profilo da approvare: $nome $cognome (${normalizedLicense.toUpperCase()}).',
    );
    return UserProfile.fromJson({...newUser, 'org_units': null});
  }

  Future<void> signOut() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('aves_session');
  }

  /// Account entrati con password su questo dispositivo, per il cambio
  /// account senza password (Responsabile unico: suo account e i due admin).
  /// Vale quanto la sessione salvata: «Esci» toglie l'account dall'elenco.
  Future<List<String>> savedAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('aves_accounts') ?? [];
  }

  Future<void> rememberAccount(String userId) async {
    final ids = await savedAccounts();
    if (ids.contains(userId)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('aves_accounts', [...ids, userId]);
  }

  Future<void> forgetAccount(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('aves_accounts', [
      for (final id in await savedAccounts())
        if (id != userId) id,
    ]);
  }

  Future<void> saveSession(String userId, String role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'aves_session',
      jsonEncode({'userId': userId, 'role': role}),
    );
  }

  Future<Map<String, String>?> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('aves_session');
    if (raw == null) {
      return null;
    }

    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return {
        'userId': data['userId'] as String,
        'role': data['role'] as String,
      };
    } catch (_) {
      return null;
    }
  }

  Future<void> changePassword(
    String userId,
    String currentPassword,
    String newPassword,
  ) async {
    await _db.refresh(); // la temporanea può essere appena stata impostata
    final users = _db.users;
    final index = users.indexWhere((user) => user['id'] == userId);
    if (index == -1) {
      throw Exception('Utente non trovato');
    }

    final currentHash = GhDbService.hashPassword(currentPassword);
    final storedHash = users[index]['password_hash'] as String? ?? '';
    if (storedHash != currentHash) {
      throw Exception('Password attuale non corretta');
    }

    users[index] =
        {
            ...users[index],
            'password_hash': GhDbService.hashPassword(newPassword),
            'updated_at': DateTime.now().toIso8601String(),
          }
          ..remove('must_change_password')
          ..remove('password_reset_requested_at');
    await _db.saveUsers(users);
  }

  Future<void> updateProfile(UserProfile profile) async {
    await _userService.updateProfile(profile);
  }

  String _generateId() {
    final ts = DateTime.now().microsecondsSinceEpoch.toString();
    final bytes = utf8.encode(ts);
    return sha256.convert(bytes).toString().substring(0, 16);
  }
}
