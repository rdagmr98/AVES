import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../constants/app_constants.dart';
import '../services/hours_format.dart';

// Inserimento attività «a prova di scemo» (richiesta 08/12): molti tecnici
// sono anziani, quindi pulsanti grandi, giorno a un tocco, ore a rotella
// come il Capolinea di Situazione Flotta, tastiera solo numerica.

/// Titolo numerato di una sezione del modulo.
class StepTitle extends StatelessWidget {
  const StepTitle(this.n, this.title, {super.key, this.optional = false});

  final int n;
  final String title;
  final bool optional;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Row(
      children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: AppColors.accent,
          child: Text(
            '$n',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              children: [
                if (optional)
                  const TextSpan(
                    text: '  (se serve)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Pulsante grande di scelta: pieno e con la spunta quando è scelto.
class BigChoice extends StatelessWidget {
  const BigChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.sub,
    this.check = true,
  });

  final String label;
  final String? sub;
  final bool selected;
  final VoidCallback onTap;

  /// false: niente spunta, testo centrato (pulsanti stretti: giorni, numeri).
  final bool check;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: check
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          label,
          textAlign: check ? TextAlign.start : TextAlign.center,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        if (sub != null)
          Text(
            sub!,
            textAlign: check ? TextAlign.start : TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: selected ? Colors.white70 : AppColors.textSecondary,
            ),
          ),
      ],
    );
    return Material(
      color: selected ? AppColors.accent : AppColors.surfaceVariant,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? AppColors.accentGlow : AppColors.border,
          width: 2,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: check
                ? Row(
                    children: [
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: 26,
                        color: selected ? Colors.white : AppColors.textHint,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: text),
                    ],
                  )
                // stretti: una riga, rimpicciolita se non ci sta
                : Center(
                    child: FittedBox(fit: BoxFit.scaleDown, child: text),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Griglia di pulsanti grandi a [columns] colonne.
class BigChoices extends StatelessWidget {
  const BigChoices({super.key, required this.children, this.columns = 2});

  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 10.0;
      final w = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final c in children) SizedBox(width: w, child: c)],
      );
    },
  );
}

/// Giorno a un tocco: Oggi, Ieri o il calendario.
class DayPicker extends StatelessWidget {
  const DayPicker({super.key, required this.date, required this.onChanged});

  final DateTime? date;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final d = date == null ? null : DateUtils.dateOnly(date!);
    final other = d != null && d != today && d != yesterday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BigChoices(
          columns: 3,
          children: [
            BigChoice(
              label: 'Oggi',
              check: false,
              selected: d == today,
              onTap: () => onChanged(today),
            ),
            BigChoice(
              label: 'Ieri',
              check: false,
              selected: d == yesterday,
              onTap: () => onChanged(yesterday),
            ),
            BigChoice(
              label: other ? DateFormat('d MMM', 'it').format(d) : 'Altro',
              sub: other ? null : 'calendario',
              check: false,
              selected: other,
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: d ?? today,
                  firstDate: DateTime(2020),
                  lastDate: today,
                );
                if (picked != null) onChanged(picked);
              },
            ),
          ],
        ),
        if (d != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              DateFormat('EEEE d MMMM yyyy', 'it').format(d),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                color: AppColors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

/// Ore di volo con due rotelle sempre visibili (ore 0-12, minuti a 5) e
/// «Scrivi con la tastiera» (tastierino numerico). Scrive in [controller]
/// il formato di `formatHours`, vuoto a zero.
class HoursWheel extends StatefulWidget {
  const HoursWheel({super.key, required this.controller});

  final TextEditingController controller;

  @override
  State<HoursWheel> createState() => _HoursWheelState();
}

class _HoursWheelState extends State<HoursWheel> {
  late int _min = ((parseHours(widget.controller.text) ?? 0) * 60).round();
  late final _h = FixedExtentScrollController(initialItem: _hIndex(_min));
  late final _m = FixedExtentScrollController(initialItem: _mIndex(_min));
  // Durante i salti dopo la tastiera le rotelle non riscrivono il valore:
  // 1 h 37 scritto resta 1 h 37 anche se la rotella dei minuti mostra 35.
  bool _jumping = false;

  static int _hIndex(int min) => (min ~/ 60).clamp(0, 12);
  static int _mIndex(int min) => ((min % 60) / 5).round().clamp(0, 11);

  @override
  void dispose() {
    _h.dispose();
    _m.dispose();
    super.dispose();
  }

  void _set(int min) {
    setState(() => _min = min);
    widget.controller.text = min == 0 ? '' : formatHours(min / 60);
  }

  Future<void> _type() async {
    final h = TextEditingController(text: '${_min ~/ 60}');
    final m = TextEditingController(text: '${_min % 60}');
    Widget field(TextEditingController c, String label, bool first) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: c,
            autofocus: first,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            onTap: () => c.selection = TextSelection(
              baseOffset: 0,
              extentOffset: c.text.length,
            ),
          ),
        ],
      ),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ore di volo'),
        content: Row(
          children: [
            field(h, 'Ore', true),
            const SizedBox(width: 14),
            field(m, 'Minuti', false),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    final total =
        (int.tryParse(h.text) ?? 0) * 60 +
        (int.tryParse(m.text) ?? 0).clamp(0, 59);
    h.dispose();
    m.dispose();
    if (ok != true || !mounted) return;
    _jumping = true;
    _h.jumpToItem(_hIndex(total));
    _m.jumpToItem(_mIndex(total));
    _jumping = false;
    _set(total);
  }

  Widget _wheel(
    FixedExtentScrollController c,
    int count,
    String Function(int) text,
    String unit,
    ValueChanged<int> onChanged,
  ) => Expanded(
    child: Column(
      children: [
        Text(
          unit,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 180,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 60,
                decoration: BoxDecoration(
                  color: AppColors.accent.withAlpha(70),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.accentGlow, width: 2),
                ),
              ),
              ListWheelScrollView.useDelegate(
                controller: c,
                itemExtent: 60,
                diameterRatio: 1.4,
                overAndUnderCenterOpacity: 0.35,
                physics: const FixedExtentScrollPhysics(),
                onSelectedItemChanged: (i) {
                  if (!_jumping) onChanged(i);
                },
                childDelegate: ListWheelChildBuilderDelegate(
                  childCount: count,
                  builder: (_, i) => Center(
                    child: Text(
                      text(i),
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        _min == 0 ? 'Gira le rotelle' : describeHours(_min / 60),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          color: _min == 0 ? AppColors.textHint : AppColors.accentGlow,
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          _wheel(_h, 13, (i) => '$i', 'ORE', (i) => _set(i * 60 + _min % 60)),
          const SizedBox(width: 16),
          _wheel(
            _m,
            12,
            (i) => (i * 5).toString().padLeft(2, '0'),
            'MINUTI',
            (i) => _set((_min ~/ 60) * 60 + i * 5),
          ),
        ],
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 52,
        child: OutlinedButton.icon(
          onPressed: _type,
          icon: const Icon(Icons.dialpad_rounded),
          label: const Text(
            'Scrivi con la tastiera',
            style: TextStyle(fontSize: 17),
          ),
        ),
      ),
    ],
  );
}
