import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../services/hours_format.dart';

/// Campo ore in formato h:mm o minuti, con anteprima del valore interpretato.
class HoursField extends StatelessWidget {
  const HoursField({super.key, required this.controller, required this.label});

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final empty = value.text.trim().isEmpty;
            final hours = parseHours(value.text);
            return TextField(
              controller: controller,
              // Tastierino numerico con punto/virgola: "1.35" = 1 h 35 min.
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.schedule_rounded),
                suffixIcon: IconButton(
                  tooltip: 'Scegli con la rotella',
                  icon: const Icon(Icons.tune_rounded),
                  onPressed: () => _wheel(context, hours),
                ),
                hintText: 'es. 1:35 oppure 95 (minuti)',
                helperText: empty || hours == null
                    ? 'Ore:minuti (1:35, 1.35) o solo minuti (95)'
                    : '= ${describeHours(hours)}',
                helperStyle: TextStyle(
                  color: empty || hours == null
                      ? AppColors.textHint
                      : AppColors.accentGlow,
                  fontWeight: empty ? null : FontWeight.w600,
                ),
                errorText: !empty && hours == null
                    ? 'Formato non valido: usa h:mm (1:35) o minuti (95)'
                    : null,
              ),
            );
          },
        ),
      ],
    );
  }

  /// Rotella ore e minuti (a 5) in alternativa alla tastiera.
  Future<void> _wheel(BuildContext context, double? current) async {
    final total = ((current ?? 0) * 60 / 5).round() * 5;
    var h = (total ~/ 60).clamp(0, 12), m = total % 60;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text(label, style: Theme.of(ctx).textTheme.titleMedium),
            SizedBox(
              height: 180,
              child: Row(
                children: [
                  for (final (count, step, value, unit, set) in [
                    (13, 1, h, 'h', (int v) => h = v),
                    (12, 5, m, 'min', (int v) => m = v),
                  ])
                    Expanded(
                      child: CupertinoPicker(
                        itemExtent: 40,
                        scrollController: FixedExtentScrollController(
                          initialItem: value ~/ step,
                        ),
                        onSelectedItemChanged: (i) => set(i * step),
                        children: [
                          for (var i = 0; i < count; i++)
                            Center(
                              child: Text(
                                '${i * step} $unit',
                                style: Theme.of(ctx).textTheme.titleLarge,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Annulla'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Conferma'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (ok == true) controller.text = formatHours(h + m / 60);
  }
}
