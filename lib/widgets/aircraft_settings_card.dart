import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../services/gh_db_service.dart';
import 'app_dropdown.dart';

/// Carrozzelle per tipo (Impostazioni, admin privilegi): le sceglie il tecnico
/// nell'inserimento delle attività. Prima riga da Situazione Flotta.
class AircraftSettingsCard extends ConsumerWidget {
  const AircraftSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final types = ref.watch(authProvider).helicopterTypes;
    return ValueListenableBuilder(
      valueListenable: GhDbService().changes,
      builder: (context, _, _) {
        final all = GhDbService().aircraft;
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Carrozzelle',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _add(context, types),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Aggiungi'),
                    ),
                  ],
                ),
                Text(
                  'Le scelgono i tecnici quando inseriscono un\'attività; '
                  'la matricola si compila da sola.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (final t in types)
                  if (all.where((a) => a['helicopter_type_id'] == t.id)
                      case final list when list.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text('${t.name} · ${list.length}'),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final a in list)
                                InputChip(
                                  label: Text(
                                    '${a['carrozzella']}'
                                    '${a['matricola'] == null ? '' : ' · ${a['matricola']}'}',
                                  ),
                                  onDeleted: () => GhDbService().saveAircraft([
                                    for (final x in all)
                                      if (!identical(x, a)) x,
                                  ]),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _add(BuildContext context, List<dynamic> types) async {
    int? typeId;
    final carr = TextEditingController(), mm = TextEditingController();
    Widget labeled(String l, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(l), const SizedBox(height: 6), child],
      ),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nuova carrozzella'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              labeled(
                'Elicottero',
                AppDropdown<int>(
                  isExpanded: true,
                  items: [
                    for (final t in types)
                      DropdownMenuItem(value: t.id as int, child: Text(t.name)),
                  ],
                  onChanged: (v) => typeId = v,
                ),
              ),
              labeled('Carrozzella', TextField(controller: carr)),
              labeled(
                'Matricola militare (facoltativa)',
                TextField(
                  controller: mm,
                  decoration: const InputDecoration(hintText: 'es. MM80588'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Aggiungi'),
          ),
        ],
      ),
    );
    if (ok != true || typeId == null || carr.text.trim().isEmpty) return;
    await GhDbService().saveAircraft([
      ...GhDbService().aircraft,
      {
        'helicopter_type_id': typeId,
        'carrozzella': carr.text.trim(),
        'matricola': mm.text.trim().isEmpty ? null : mm.text.trim(),
      },
    ]);
  }
}
