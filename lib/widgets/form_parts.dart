import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../services/gh_db_service.dart';

/// Larghezza da PC (finestra >= 900 px): 80% della finestra, al massimo [max].
/// Null sotto i 900 px: telefono e tablet restano come prima.
double? desktopWidth(BuildContext context, {double max = 1100}) {
  final w = MediaQuery.sizeOf(context).width;
  return w < 900 ? null : math.min(max, w * 0.8);
}

/// Intestazione con icona in riquadro (form e sezioni del profilo).
class FormHeader extends StatelessWidget {
  const FormHeader({
    super.key,
    required this.icon,
    required this.title,
    this.hint,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? hint;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: hint == null
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppColors.accentGlow, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: textTheme.titleMedium),
              if (hint != null) ...[
                const SizedBox(height: 4),
                Text(hint!, style: textTheme.bodySmall),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Etichetta sopra il campo (mai `labelText`: nei campi stretti si taglia).
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.optional = false,
  });

  final String label;
  final Widget child;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              text: label,
              children: [
                if (optional)
                  TextSpan(
                    text: '  facoltativo',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
            style: textTheme.titleSmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// Lista di checkbox con "Seleziona tutti" in testa (privilegi e simili).
class MultiCheckList<T> extends StatelessWidget {
  const MultiCheckList({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.itemWidth,
  });

  final Map<T, String> options;
  final Set<T> selected;
  final ValueChanged<Set<T>> onChanged;

  /// Da PC: larghezza di ogni casella, affiancate su più colonne.
  final double? itemWidth;

  @override
  Widget build(BuildContext context) {
    final picked = selected.where(options.containsKey).length;
    final all = options.isNotEmpty && picked == options.length;
    final tiles = [
      for (final MapEntry(:key, :value) in options.entries)
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: selected.contains(key),
          title: Text(value, softWrap: true),
          onChanged: (on) => onChanged(
            on == true ? {...selected, key} : ({...selected}..remove(key)),
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (options.length > 1)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            tristate: true,
            value: all ? true : (picked == 0 ? false : null),
            title: const Text(
              'Seleziona tutti',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            onChanged: (_) => onChanged(all ? {} : options.keys.toSet()),
          ),
        if (itemWidth == null)
          ...tiles
        else
          Wrap(
            children: [
              for (final t in tiles) SizedBox(width: itemWidth, child: t),
            ],
          ),
      ],
    );
  }
}

/// Barra fissa in basso con l'azione principale del form (pollice su mobile).
class SaveBar extends StatelessWidget {
  const SaveBar({
    super.key,
    required this.label,
    required this.icon,
    required this.saving,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool saving;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final desk = desktopWidth(context);
    final button = ElevatedButton.icon(
      onPressed: saving ? null : onPressed,
      icon: saving
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : Icon(icon),
      label: Text(label),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.primary,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: desk ?? 560),
              // Da PC in basso a destra, allineato al bordo del contenuto.
              child: desk == null
                  ? button
                  : Align(
                      alignment: Alignment.centerRight,
                      heightFactor: 1,
                      child: SizedBox(width: 320, child: button),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Carrozzella della flotta (aves-data aircraft.json) negli inserimenti admin
/// da PC: tendina che filtra mentre si scrive e accetta anche un numero fuori
/// elenco; scelta dall'elenco, la matricola si compila da sola.
class CarrozzellaFields extends StatelessWidget {
  const CarrozzellaFields({
    super.key,
    required this.helicopterId,
    required this.carr,
    required this.matricola,
  });

  final int? helicopterId;
  final TextEditingController carr;
  final TextEditingController matricola;

  @override
  Widget build(BuildContext context) {
    final fleet = {
      for (final a in GhDbService().aircraft)
        if (a['helicopter_type_id'] == helicopterId)
          '${a['carrozzella']}': a['matricola'] as String? ?? '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        DropdownMenu<String>(
          // nuova tendina quando cambia l'elicottero
          key: ValueKey(helicopterId),
          controller: carr,
          expandedInsets: EdgeInsets.zero,
          enableFilter: true,
          requestFocusOnTap: true,
          menuHeight: 320,
          label: const Text('Carrozzella (opzionale)'),
          dropdownMenuEntries: [
            for (final MapEntry(key: c, value: m) in fleet.entries)
              DropdownMenuEntry(
                value: c,
                label: c,
                labelWidget: Text(m.isEmpty ? c : '$c  ·  $m'),
              ),
          ],
          onSelected: (c) {
            if (c != null) matricola.text = fleet[c] ?? '';
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: matricola,
          decoration: const InputDecoration(
            labelText: 'Matricola militare (opzionale)',
            hintText: 'es. MM80588',
          ),
        ),
      ],
    );
  }
}
