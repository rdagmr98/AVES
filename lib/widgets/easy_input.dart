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

/// Ore di volo con due rotelle sempre visibili (ore 0-12, minuti a 5) oppure,
/// con «Scrivi con la tastiera», due campi grandi a tastierino numerico nello
/// stesso posto (niente dialog). Scrive in [controller] il formato di
/// `formatHours`, vuoto a zero.
class HoursWheel extends StatefulWidget {
  const HoursWheel({super.key, required this.controller});

  final TextEditingController controller;

  @override
  State<HoursWheel> createState() => _HoursWheelState();
}

class _HoursWheelState extends State<HoursWheel> {
  late int _min = ((parseHours(widget.controller.text) ?? 0) * 60).round();
  late FixedExtentScrollController _h = _wheelAt(_min ~/ 60, 12);
  late FixedExtentScrollController _m = _wheelAt(((_min % 60) / 5).round(), 11);
  final _hText = TextEditingController();
  final _mText = TextEditingController();
  bool _keys = false;

  static FixedExtentScrollController _wheelAt(int i, int max) =>
      FixedExtentScrollController(initialItem: i.clamp(0, max));

  @override
  void dispose() {
    _h.dispose();
    _m.dispose();
    _hText.dispose();
    _mText.dispose();
    super.dispose();
  }

  void _set(int min) {
    setState(() => _min = min);
    widget.controller.text = min == 0 ? '' : formatHours(min / 60);
  }

  // Le rotelle tornano sul valore scritto: controller nuovi con quella
  // posizione (quelli vecchi sono staccati, le rotelle non erano a schermo).
  // I minuti scritti restano esatti (37) anche se la rotella mostra 35.
  void _toggle() => setState(() {
    if (_keys) {
      _h.dispose();
      _m.dispose();
      _h = _wheelAt(_min ~/ 60, 12);
      _m = _wheelAt(((_min % 60) / 5).round(), 11);
    } else {
      _hText.text = _min == 0 ? '' : '${_min ~/ 60}';
      _mText.text = _min == 0 ? '' : '${_min % 60}';
    }
    _keys = !_keys;
  });

  void _typed(String _) => _set(
    (int.tryParse(_hText.text) ?? 0) * 60 +
        (int.tryParse(_mText.text) ?? 0).clamp(0, 59),
  );

  Widget _column(String unit, Widget child) => Expanded(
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
        child,
      ],
    ),
  );

  Widget _wheel(
    FixedExtentScrollController c,
    int count,
    String Function(int) text,
    ValueChanged<int> onChanged,
  ) => SizedBox(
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
          onSelectedItemChanged: onChanged,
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
  );

  Widget _field(TextEditingController c, String hint, {bool first = false}) =>
      SizedBox(
        height: 90,
        child: TextField(
          controller: c,
          autofocus: first,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(2),
          ],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800),
          decoration: InputDecoration(hintText: hint),
          onChanged: _typed,
        ),
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        _min == 0
            ? (_keys ? 'Scrivi ore e minuti' : 'Gira le rotelle')
            : describeHours(_min / 60),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          color: _min == 0 ? AppColors.textHint : AppColors.accentGlow,
        ),
      ),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _column(
            'ORE',
            _keys
                ? _field(_hText, '0', first: true)
                : _wheel(_h, 13, (i) => '$i', (i) => _set(i * 60 + _min % 60)),
          ),
          const SizedBox(width: 16),
          _column(
            'MINUTI',
            _keys
                ? _field(_mText, '00')
                : _wheel(
                    _m,
                    12,
                    (i) => (i * 5).toString().padLeft(2, '0'),
                    (i) => _set((_min ~/ 60) * 60 + i * 5),
                  ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 52,
        child: OutlinedButton.icon(
          onPressed: _toggle,
          icon: Icon(_keys ? Icons.tune_rounded : Icons.dialpad_rounded),
          label: Text(
            _keys ? 'Usa le rotelle' : 'Scrivi con la tastiera',
            style: const TextStyle(fontSize: 17),
          ),
        ),
      ),
    ],
  );
}
