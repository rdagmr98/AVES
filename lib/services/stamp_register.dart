import 'package:intl/intl.dart';

import 'gh_db_service.dart';
import 'timbro.dart';

/// Registro dei timbri personali (MdQ P4-04, Annesso 5) in `db/timbri.json`:
/// una riga per consegna `{numero, user_id, dal, al, annullato}`.
/// `dal` null = assegnato ma da consegnare; `al` null = in uso;
/// `annullato` = smarrito o rubato, il numero non si riassegna più.
/// I numeri in uso stanno anche in `users.json` (`timbri`): li scrive solo
/// questo servizio, insieme al registro. Prima riga: `assegna_timbri.py`.
typedef StampEntry = Map<String, dynamic>;

String _today() => DateFormat('yyyy-MM-dd').format(DateTime.now());

/// Riga aperta (timbro in uso) del numero [n], se c'è.
StampEntry? openEntry(List<StampEntry> reg, int n) =>
    reg.where((e) => e['numero'] == n && e['al'] == null).firstOrNull;

/// Righe aperte di un utente.
List<StampEntry> openEntriesOf(List<StampEntry> reg, String userId) => [
  for (final e in reg)
    if (e['user_id'] == userId && e['al'] == null) e,
]..sort((a, b) => (a['numero'] as int).compareTo(b['numero'] as int));

bool isAnnulled(List<StampEntry> reg, int n) =>
    reg.any((e) => e['numero'] == n && e['annullato'] == true);

/// Primo numero della fascia né in uso né annullato (anche uno restituito:
/// i timbri si riassegnano).
int? firstFree(List<StampEntry> reg, String category) {
  final (a, b) = switch (category) {
    'C' => (1, 99),
    'B1' => (100, 499),
    'B2' => (500, 799),
    'B1 e B2' => (800, 899),
    _ => (900, 999),
  };
  for (var n = a; n <= b; n++) {
    if (openEntry(reg, n) == null && !isAnnulled(reg, n)) return n;
  }
  return null;
}

class StampTaken implements Exception {
  StampTaken(this.entry);
  final StampEntry entry;
}

/// Operazioni del Quality Manager (admin CSL): registro e `users.json` in
/// un'unica scrittura ciascuno.
class StampRegister {
  StampRegister([GhDbService? db]) : _db = db ?? GhDbService();
  final GhDbService _db;

  List<StampEntry> get entries => _db.stampRegister;

  /// Consegna [n] a [userId] (oggi). [StampTaken] se è di un altro.
  Future<void> assign(String userId, int n) =>
      _apply((reg) => _assign(reg, userId, n));

  /// Restituito al Quality Manager (torna in scorta) o, con [lost],
  /// smarrito/rubato (annullato per sempre).
  Future<void> release(int n, {bool lost = false}) =>
      _apply((reg) => _release(reg, n, lost: lost));

  /// Ritira [n] al titolare attuale e lo consegna a [userId].
  Future<void> reassign(String userId, int n) => _apply((reg) {
    _release(reg, n);
    _assign(reg, userId, n);
  });

  /// [userId] dà [mine] al titolare di [theirs] e riceve [theirs].
  Future<void> swap(String userId, int mine, int theirs) => _apply((reg) {
    final other = openEntry(reg, theirs)!['user_id'] as String;
    _release(reg, mine);
    _release(reg, theirs);
    _assign(reg, userId, theirs);
    _assign(reg, other, mine);
  });

  /// Data di consegna per i timbri assegnati ma non ancora consegnati.
  Future<void> delivered(int n, DateTime day) => _apply(
    (reg) => openEntry(reg, n)!['dal'] = DateFormat('yyyy-MM-dd').format(day),
  );

  void _assign(List<StampEntry> reg, String userId, int n) {
    if (isAnnulled(reg, n)) {
      throw Exception('Il timbro ${stampLabel(n)} è annullato (smarrito)');
    }
    final open = openEntry(reg, n);
    if (open != null && open['user_id'] != userId) throw StampTaken(open);
    if (open == null) {
      reg.add({'numero': n, 'user_id': userId, 'dal': _today(), 'al': null});
    }
  }

  void _release(List<StampEntry> reg, int n, {bool lost = false}) {
    final open = openEntry(reg, n);
    if (open == null) return;
    open['al'] = _today();
    if (lost) open['annullato'] = true;
  }

  Future<void> _apply(void Function(List<StampEntry> reg) change) async {
    final reg = [for (final e in entries) Map<String, dynamic>.of(e)];
    change(reg);
    final users = [for (final u in _db.users) Map<String, dynamic>.of(u)];
    for (final u in users) {
      final now = [
        for (final e in openEntriesOf(reg, u['id'] as String))
          e['numero'] as int,
      ];
      if (now.isEmpty) {
        u.remove('timbri');
      } else {
        u['timbri'] = now;
      }
    }
    await _db.saveStampRegister(reg);
    await _db.saveUsers(users);
  }
}
