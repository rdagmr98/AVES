import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../models/activity_models.dart';
import '../../services/hours_format.dart';
import '../../widgets/admin_app_bar_leading.dart';
import '../../widgets/admin_write_pat_button.dart';
import '../../widgets/aircraft_settings_card.dart';
import '../../widgets/hours_field.dart';

class CurrencySettingsScreen extends ConsumerStatefulWidget {
  const CurrencySettingsScreen({super.key});

  @override
  ConsumerState<CurrencySettingsScreen> createState() =>
      _CurrencySettingsScreenState();
}

class _CurrencySettingsScreenState
    extends ConsumerState<CurrencySettingsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(currencyProviderProv).loadCriteria();
    });
  }

  Future<void> _editCriteria(CurrencyCriteria criteria) async {
    final auth = ref.read(authProvider);
    final isAdminCrew = auth.isAdminCrew;

    // Admin priv edits MAINTENANCE; admin crew edits crew and MTB criteria.
    final canEdit =
        (auth.isAdminPriv && criteria.criteriaType == 'MAINTENANCE') ||
        (isAdminCrew &&
            (criteria.criteriaType == 'FLIGHT_T' ||
                criteria.criteriaType == 'TOB_BASE' ||
                criteria.criteriaType == 'TOB_CAPABILITY' ||
                criteria.criteriaType == 'MTB_POLIGONO' ||
                criteria.criteriaType == 'MDB_FLIGHT' ||
                criteria.criteriaType == 'MDB_POLIGONO'));
    if (!canEdit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Non hai i permessi per modificare questo criterio.'),
        ),
      );
      return;
    }

    final periodCtrl = TextEditingController(text: '${criteria.periodDays}');
    final hoursCtrl = TextEditingController(
      text: criteria.minHours == null ? '' : formatHours(criteria.minHours!),
    );
    final countCtrl = TextEditingController(
      text: criteria.minCount == null ? '' : '${criteria.minCount}',
    );
    // Fascia-specific fields (only for TOB_BASE and TOB_CAPABILITY)
    final hasFascia =
        criteria.criteriaType == 'TOB_BASE' ||
        criteria.criteriaType == 'TOB_CAPABILITY';
    final hasHoursField =
        criteria.criteriaType == 'FLIGHT_T' ||
        criteria.criteriaType == 'MDB_FLIGHT' ||
        criteria.minHours != null;
    final hasCountField =
        criteria.criteriaType == 'MDB_POLIGONO' || criteria.minCount != null;
    final periodACtrl = TextEditingController(
      text: criteria.periodDaysA != null ? '${criteria.periodDaysA}' : '',
    );
    final periodBCCtrl = TextEditingController(
      text: criteria.periodDaysBC != null ? '${criteria.periodDaysBC}' : '',
    );
    final isMaintenance = criteria.criteriaType == 'MAINTENANCE';
    final warningCtrl = TextEditingController(
      text: '${criteria.warningDays ?? 30}',
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_criteriaLabel(criteria)),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!hasFascia) ...[
                  // Volo T è a semestri di calendario: il periodo in giorni non si usa.
                  if (criteria.criteriaType != 'FLIGHT_T')
                    TextField(
                      controller: periodCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Periodo (giorni)',
                        helperText: isMaintenance
                            ? '30 giorni = 1 mese di calendario (180 = 6 mesi)'
                            : null,
                      ),
                    ),
                  if (hasHoursField) ...[
                    if (criteria.criteriaType != 'FLIGHT_T')
                      const SizedBox(height: 16),
                    HoursField(
                      controller: hoursCtrl,
                      label: criteria.criteriaType == 'MDB_FLIGHT'
                          ? 'Ore di volo semestrale MTB'
                          : 'Ore minime (volo)',
                    ),
                  ],
                  if (hasCountField) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: countCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Poligoni annuali MTB',
                      ),
                    ),
                  ],
                  if (isMaintenance) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: warningCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Preavviso "in scadenza" (giorni)',
                        helperText: 'Vale per tutte le currency, anche volo',
                      ),
                    ),
                  ],
                ] else ...[
                  const Text(
                    'Periodi massimi di inattività per fascia:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: periodACtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Fascia A (giorni)',
                      helperText: 'Periodo massimo per TOB di fascia A',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: periodBCCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Fascia B/C (giorni) — vuoto = N/A',
                      helperText:
                          'Lasciare vuoto se non applicabile per fascia B/C',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Annulla'),
          ),
          ElevatedButton(
            onPressed: () async {
              final userId = auth.userProfile?.id;
              if (userId == null) return;
              try {
                if (hasFascia) {
                  final periodA =
                      int.tryParse(periodACtrl.text.trim()) ??
                      criteria.periodDays;
                  final periodBC = periodBCCtrl.text.trim().isEmpty
                      ? null
                      : int.tryParse(periodBCCtrl.text.trim());
                  // Use period A as the main period for backward compat
                  await ref
                      .read(currencyProviderProv)
                      .updateCriteriaFascia(
                        criteria,
                        periodA,
                        periodBC,
                        userId,
                      );
                } else {
                  final period = int.tryParse(periodCtrl.text);
                  final hours = hoursCtrl.text.trim().isEmpty
                      ? null
                      : parseHours(hoursCtrl.text);
                  final count = countCtrl.text.trim().isEmpty
                      ? null
                      : int.tryParse(countCtrl.text.trim());
                  final warning = int.tryParse(warningCtrl.text.trim());
                  if (period == null ||
                      (isMaintenance && (warning == null || warning < 0))) {
                    return;
                  }
                  await ref
                      .read(currencyProviderProv)
                      .updateCriteria(
                        CurrencyCriteria(
                          id: criteria.id,
                          criteriaType: criteria.criteriaType,
                          tobCapabilityId: criteria.tobCapabilityId,
                          periodDays: period,
                          minHours: hasHoursField ? hours : null,
                          minCount: hasCountField ? count : null,
                          description: criteria.description,
                          tobCapabilityName: criteria.tobCapabilityName,
                          warningDays: isMaintenance ? warning : null,
                        ),
                        userId,
                      );
                }
                if (!mounted || !dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Criterio aggiornato.')),
                );
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(e.toString())));
              }
            },
            child: const Text('Salva'),
          ),
        ],
      ),
    );

    periodCtrl.dispose();
    hoursCtrl.dispose();
    countCtrl.dispose();
    periodACtrl.dispose();
    periodBCCtrl.dispose();
    warningCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final provider = ref.watch(currencyProviderProv);

    // Filter criteria by admin type
    final criteria = provider.criteria.where((c) {
      // MDB_FLIGHT non è più usato: le ore MTB sono le 3 h a semestre di FLIGHT_T.
      if (c.criteriaType == 'MDB_FLIGHT') return false;
      if (auth.isAdminPriv && auth.isAdminCrew) return true;
      if (auth.isAdminPriv) return c.criteriaType == 'MAINTENANCE';
      if (auth.isAdminCrew) {
        return c.criteriaType == 'FLIGHT_T' ||
            c.criteriaType == 'TOB_BASE' ||
            c.criteriaType == 'TOB_CAPABILITY' ||
            c.criteriaType == 'MTB_POLIGONO' ||
            c.criteriaType == 'MDB_FLIGHT' ||
            c.criteriaType == 'MDB_POLIGONO';
      }
      return false;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        leading: const AdminAppBarLeading(),
        title: const Text('Impostazioni Currency'),
        actions: const [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: AdminWritePatButton(),
          ),
        ],
      ),
      body: provider.isLoading
          ? const Center(child: CircularProgressIndicator())
          // Da PC criteri a griglia (2-3 colonne) fino a 1200 px, carrozzelle
          // sotto a tutta larghezza; mobile una colonna.
          : LayoutBuilder(
              builder: (context, box) {
                final pad = ((box.maxWidth - 1200) / 2).clamp(
                  16.0,
                  double.infinity,
                );
                final inner = box.maxWidth - 2 * pad;
                final cols = inner >= 1100
                    ? 3
                    : inner >= 700
                    ? 2
                    : 1;
                final cardW = (inner - (cols - 1) * 12) / cols;
                return ListView(
                  padding: EdgeInsets.symmetric(horizontal: pad, vertical: 24),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final c in criteria)
                          SizedBox(
                            width: cardW,
                            child: Card(
                              child: ListTile(
                                title: Text(_criteriaLabel(c)),
                                subtitle: Text(_criteriaSubtitle(c)),
                                trailing: IconButton(
                                  onPressed: () => _editCriteria(c),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (auth.isAdminPriv) ...[
                      const SizedBox(height: 12),
                      const AircraftSettingsCard(),
                    ],
                  ],
                );
              },
            ),
    );
  }

  String _criteriaLabel(CurrencyCriteria criteria) {
    switch (criteria.criteriaType) {
      case 'MAINTENANCE':
        return 'Currency manutentiva';
      case 'FLIGHT_T':
        return 'Ore di volo a semestre (T, TOB, MTB)';
      case 'TOB_BASE':
        return 'Currency base TOB (qualsiasi volo come equipaggio)';
      case 'TOB_CAPABILITY':
        return 'TOB · ${criteria.tobCapabilityName ?? 'Capacità'}';
      case 'MTB_POLIGONO':
        return 'Mitragliere di Bordo (MTB) · Attività a fuoco';
      case 'MDB_FLIGHT':
        return 'Mitragliere di Bordo · Ore di volo';
      case 'MDB_POLIGONO':
        return 'Mitragliere di Bordo · Poligoni';
      default:
        return criteria.criteriaType;
    }
  }

  String _criteriaSubtitle(CurrencyCriteria c) {
    if (c.criteriaType == 'TOB_BASE' || c.criteriaType == 'TOB_CAPABILITY') {
      final a = c.periodDaysA ?? c.periodDays;
      final bc = c.periodDaysBC != null ? '${c.periodDaysBC} gg' : 'N/A';
      return 'Fascia A: $a gg · Fascia B/C: $bc';
    }
    if (c.criteriaType == 'FLIGHT_T') {
      return 'Per semestre (gen-giu, lug-dic) · Ore minime: ${c.minHours == null ? '-' : formatHours(c.minHours!)}';
    }
    if (c.criteriaType == 'MDB_FLIGHT') {
      return 'Periodo: ${c.periodDays} gg · Ore minime: ${c.minHours == null ? '-' : formatHours(c.minHours!)}';
    }
    if (c.criteriaType == 'MTB_POLIGONO') {
      return 'Periodo base: ${c.periodDays} gg · Poligoni minimi: ${c.minCount ?? 1} (TI: 730 gg)';
    }
    if (c.criteriaType == 'MDB_POLIGONO') {
      return 'Periodo: ${c.periodDays} gg · Poligoni minimi: ${c.minCount ?? '-'}';
    }
    if (c.criteriaType == 'MAINTENANCE') {
      return 'Periodo: ${c.periodDays ~/ 30} mesi · Preavviso: ${c.warningDays ?? 30} gg';
    }
    return 'Periodo: ${c.periodDays} giorni';
  }
}
