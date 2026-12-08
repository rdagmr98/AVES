import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/gh_db_service.dart';
import '../services/stamp_register.dart';
import '../services/timbro.dart';
import 'date_range_dialog.dart';
import 'stamp_widget.dart';

const _shapeName = {
  StampShape.hexagon: 'Esagono',
  StampShape.circle: 'Cerchio',
  StampShape.square: 'Quadrato',
  StampShape.pentagon: 'Pentagono',
  StampShape.octagon: 'Ottagono',
};

String stampTitle(int n) => '${_shapeName[stampKind(n).$2]} ${stampLabel(n)}';

String _date(Object? iso) => iso == null
    ? ''
    : DateFormat('dd/MM/yyyy').format(DateTime.parse(iso as String));

String _nameOf(String userId) {
  final u = GhDbService().users.where((u) => u['id'] == userId).firstOrNull;
  if (u == null) return 'utente sconosciuto';
  String f(String k) => u[k] as String? ?? '';
  return '${f('nome')} ${f('cognome').toUpperCase()}'.trim();
}

/// Timbri personali di un tecnico nella scheda utente (admin CSL): consegna,
/// restituzione, smarrimento, scambio. Ogni azione va subito nel registro
/// (Annesso 5), indipendente dal «Salva» del profilo.
class StampAdminSection extends StatelessWidget {
  const StampAdminSection({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: GhDbService().changes,
    builder: (context, _, _) {
      final reg = StampRegister().entries;
      final mine = openEntriesOf(reg, userId);
      final dim = Theme.of(context).textTheme.bodySmall;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Timbri personali',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _assign(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Assegna'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (mine.isEmpty) Text('Nessun timbro assegnato.', style: dim),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final e in mine)
                Container(
                  width: 300,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Theme.of(context).dividerColor),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: StampMark(e['numero'] as int, size: 52),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stampTitle(e['numero'] as int),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              e['dal'] == null
                                  ? 'Da consegnare'
                                  : 'Consegnato il ${_date(e['dal'])}',
                              style: dim,
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Azioni sul timbro',
                        onSelected: (a) => _act(context, a, e['numero'] as int),
                        itemBuilder: (_) => [
                          if (e['dal'] == null)
                            const PopupMenuItem(
                              value: 'dal',
                              child: Text('Segna consegnato'),
                            ),
                          const PopupMenuItem(
                            value: 'back',
                            child: Text('Restituito (torna in scorta)'),
                          ),
                          const PopupMenuItem(
                            value: 'lost',
                            child: Text(
                              'Smarrito o rubato (annulla il numero)',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );

  Future<void> _run(BuildContext context, Future<void> Function() op) async {
    try {
      await op();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _act(BuildContext context, String action, int n) async {
    final reg = StampRegister();
    if (action == 'dal') {
      final day = await showDateDialog(
        context,
        firstDate: DateTime(2026),
        lastDate: DateTime.now(),
        label: 'Consegnato il',
      );
      if (day != null && context.mounted) {
        await _run(context, () => reg.delivered(n, day));
      }
      return;
    }
    final lost = action == 'lost';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(lost ? 'Timbro smarrito o rubato' : 'Timbro restituito'),
        content: SizedBox(
          width: 420,
          child: Text(
            lost
                ? 'Il numero ${stampLabel(n)} viene annullato nel registro e '
                      'non si riassegna più. Al tecnico va un timbro nuovo con '
                      'il primo numero libero.'
                : 'Il timbro ${stampLabel(n)} torna in scorta e si potrà '
                      'riassegnare. Il registro conserva il titolare e le date.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Conferma'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _run(context, () => reg.release(n, lost: lost));
    }
  }

  Future<void> _assign(BuildContext context) async {
    final reg = StampRegister();
    final ctrl = TextEditingController();
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Assegna timbro'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Primo numero libero per categoria:'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in ['C', 'B1', 'B2', 'B1 e B2', 'A'])
                    if (firstFree(reg.entries, c) case final f?)
                      ActionChip(
                        avatar: StampMark(f, size: 22),
                        label: Text('$c · ${stampLabel(f)}'),
                        onPressed: () => ctrl.text = stampLabel(f),
                      ),
                ],
              ),
              const SizedBox(height: 16),
              const Text('Numero del timbro'),
              const SizedBox(height: 6),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  hintText: 'es. 117',
                  isDense: true,
                ),
                onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)),
            child: const Text('Assegna'),
          ),
        ],
      ),
    );
    if (n == null || !context.mounted) return;
    if (n < 1 || n > 999) {
      return _run(context, () async => throw Exception('Numero da 1 a 999'));
    }
    try {
      await reg.assign(userId, n);
    } on StampTaken catch (t) {
      if (context.mounted) await _taken(context, n, t.entry);
    } catch (e) {
      if (context.mounted) await _run(context, () async => throw e);
    }
  }

  /// Il numero è di un altro: dire di chi, poi scambio o revoca.
  Future<void> _taken(BuildContext context, int n, StampEntry other) async {
    final reg = StampRegister();
    final holder = _nameOf(other['user_id'] as String);
    final cat = stampKind(n).$1;
    final mineSame = openEntriesOf(
      reg.entries,
      userId,
    ).map((e) => e['numero'] as int).where((m) => stampKind(m).$1 == cat);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Timbro ${stampLabel(n)} già assegnato'),
        content: SizedBox(
          width: 480,
          child: Text(
            'È di $holder'
            '${other['dal'] == null ? ' (da consegnare)' : ' dal ${_date(other['dal'])}'}. '
            '${mineSame.isEmpty ? '' : 'Con lo scambio $holder riceve il ${stampLabel(mineSame.first)}. '}'
            'Con la revoca $holder lo restituisce e resta senza timbro di '
            'categoria $cat.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
          if (mineSame.isNotEmpty)
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'swap'),
              child: const Text('Scambia'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'take'),
            child: Text('Revoca a $holder e assegna'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    await _run(
      context,
      () => choice == 'swap'
          ? reg.swap(userId, mineSame.first, n)
          : reg.reassign(userId, n),
    );
  }
}
