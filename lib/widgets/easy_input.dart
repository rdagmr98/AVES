import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../constants/app_constants.dart';
import '../services/hours_format.dart';

// Inserimento attività «a prova di scemo» (richiesta 08/12): molti tecnici
// sono anziani, quindi pulsanti grandi che riempiono lo schermo, giorno a un
// tocco, ore a rotella come il Capolinea di Situazione Flotta, tastiera solo
// numerica.

/// Pulsante grande di scelta: pieno quando è scelto. Con [icon] o [image] e
/// almeno 170 dp di altezza (BigChoices a riempimento) la figura va grande
/// sopra il testo; altrimenti in riga, con la spunta se [check].
class BigChoice extends StatelessWidget {
  const BigChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.sub,
    this.check = true,
    this.icon,
    this.image,
  });

  final String label;
  final String? sub;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  /// Asset (ritaglio dell'elicottero).
  final String? image;

  /// false: niente spunta, testo centrato su una riga (pulsanti stretti).
  final bool check;

  Widget _texts(double size, {bool center = false}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: center
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start,
    children: [
      Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          letterSpacing: size >= 24 ? -0.3 : -0.1,
          height: 1.15,
          color: AppColors.textPrimary,
        ),
      ),
      if (sub != null) ...[
        const SizedBox(height: 2),
        Text(
          sub!,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: center ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            fontSize: size * 0.72,
            height: 1.25,
            color: selected
                ? AppColors.textPrimary.withValues(alpha: 0.82)
                : AppColors.textSecondary,
          ),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(
                  colors: [
                    AppColors.accent,
                    Color.lerp(AppColors.accent, AppColors.surface, 0.35)!,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : const LinearGradient(
                  colors: [AppColors.surfaceVariant, AppColors.surface],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
          borderRadius: radius,
          border: Border.all(
            color: selected
                ? AppColors.accentGlow.withValues(alpha: 0.7)
                : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: LayoutBuilder(
              builder: (context, box) {
                final tall =
                    (icon != null || image != null) &&
                    box.maxHeight.isFinite &&
                    box.maxHeight >= 170;
                final ink = selected
                    ? AppColors.textPrimary
                    : AppColors.textSecondary;
                if (tall) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Expanded(
                          child: image != null
                              ? Image.asset(image!, fit: BoxFit.contain)
                              : Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? Colors.white.withValues(
                                                alpha: 0.14,
                                              )
                                            : AppColors.surface.withValues(
                                                alpha: 0.65,
                                              ),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: selected
                                              ? Colors.white.withValues(
                                                  alpha: 0.22,
                                                )
                                              : AppColors.border,
                                        ),
                                      ),
                                      child: Icon(
                                        icon,
                                        size: math.min(
                                          box.maxHeight * 0.24,
                                          52,
                                        ),
                                        color: ink,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 10),
                        _texts(24, center: true),
                      ],
                    ),
                  );
                }
                if (!check) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _texts(20, center: true),
                      ),
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: 26,
                        color: selected
                            ? AppColors.textPrimary
                            : AppColors.textHint,
                      ),
                      const SizedBox(width: 12),
                      if (image != null) ...[
                        SizedBox(width: 72, child: Image.asset(image!)),
                        const SizedBox(width: 12),
                      ] else if (icon != null) ...[
                        Icon(icon, size: 28, color: ink),
                        const SizedBox(width: 12),
                      ],
                      Expanded(child: _texts(20)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Pulsanti grandi a [columns] colonne. [fill]: uno sotto l'altro, si
/// dividono tutta l'altezza disponibile; se non ci stanno alti almeno 140 dp
/// si scorre.
class BigChoices extends StatelessWidget {
  const BigChoices({
    super.key,
    required this.children,
    this.columns = 2,
    this.fill = false,
  });

  final List<Widget> children;
  final int columns;
  final bool fill;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 12.0;
      final n = children.length;
      if (fill &&
          box.maxHeight.isFinite &&
          (box.maxHeight - gap * (n - 1)) / n >= 140) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(height: gap),
              Expanded(child: children[i]),
            ],
          ],
        );
      }
      final cols = fill ? 1 : columns;
      final w = (box.maxWidth - gap * (cols - 1)) / cols;
      final wrap = Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final c in children) SizedBox(width: w, child: c)],
      );
      return fill ? SingleChildScrollView(child: wrap) : wrap;
    },
  );
}

/// Giorno: «Oggi» grande e sotto il calendario già aperto, a celle grandi che
/// riempiono lo spazio. Niente giorni futuri né prima di [first].
class DayPicker extends StatefulWidget {
  const DayPicker({
    super.key,
    required this.date,
    required this.onChanged,
    this.first,
  });

  final DateTime? date;
  final ValueChanged<DateTime> onChanged;
  final DateTime? first;

  @override
  State<DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<DayPicker> {
  static DateTime _monthOf(DateTime d) => DateTime(d.year, d.month);

  late DateTime _month = _monthOf(widget.date ?? DateTime.now());

  @override
  void didUpdateWidget(DayPicker old) {
    super.didUpdateWidget(old);
    if (widget.date != null && widget.date != old.date) {
      _month = _monthOf(widget.date!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final first = DateUtils.dateOnly(widget.first ?? DateTime(2020));
    final d = widget.date == null ? null : DateUtils.dateOnly(widget.date!);
    final lead = _month.weekday - 1; // settimana da lunedì
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final rows = ((lead + days) / 7).ceil();
    final title = DateFormat('MMMM yyyy', 'it').format(_month);

    void moveMonth(int by) =>
        setState(() => _month = DateTime(_month.year, _month.month + by));

    Widget cell(int i) {
      final n = i - lead + 1;
      if (n < 1 || n > days) return const SizedBox();
      final day = DateTime(_month.year, _month.month, n);
      final on = !day.isAfter(today) && !day.isBefore(first);
      final sel = day == d;
      final isToday = day == today;
      final radius = BorderRadius.circular(12);
      return Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              gradient: sel
                  ? LinearGradient(
                      colors: [
                        AppColors.accent,
                        Color.lerp(AppColors.accent, AppColors.surface, 0.35)!,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: sel
                  ? null
                  : on
                  ? AppColors.surfaceVariant
                  : Colors.transparent,
              borderRadius: radius,
              border: sel
                  ? Border.all(
                      color: AppColors.accentGlow.withValues(alpha: 0.75),
                      width: 1.5,
                    )
                  : isToday
                  ? Border.all(
                      color: AppColors.accentGlow.withValues(alpha: 0.7),
                      width: 1.5,
                    )
                  : on
                  ? Border.all(color: AppColors.border)
                  : null,
            ),
            child: InkWell(
              onTap: on ? () => widget.onChanged(day) : null,
              borderRadius: radius,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$n',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: sel ? FontWeight.w700 : FontWeight.w600,
                      color: on
                          ? AppColors.textPrimary
                          : AppColors.textHint.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        // sotto i 460 dp il calendario resta a 460 e si scorre
        final fits = box.maxHeight.isFinite && box.maxHeight >= 460;
        final content = SizedBox(
          height: fits ? box.maxHeight : 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 76,
                child: BigChoice(
                  label: 'Oggi',
                  sub: DateFormat('EEEE d MMMM', 'it').format(today),
                  check: false,
                  selected: d == today,
                  onTap: () => widget.onChanged(today),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color.lerp(
                          AppColors.surface,
                          AppColors.surfaceVariant,
                          0.35,
                        )!,
                        AppColors.surface,
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            iconSize: 32,
                            color: AppColors.textPrimary,
                            disabledColor: AppColors.textHint.withValues(
                              alpha: 0.4,
                            ),
                            tooltip: 'Mese prima',
                            onPressed: _month.isAfter(_monthOf(first))
                                ? () => moveMonth(-1)
                                : null,
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                          Expanded(
                            child: Text(
                              title[0].toUpperCase() + title.substring(1),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            iconSize: 32,
                            color: AppColors.textPrimary,
                            disabledColor: AppColors.textHint.withValues(
                              alpha: 0.4,
                            ),
                            tooltip: 'Mese dopo',
                            onPressed: _month.isBefore(_monthOf(today))
                                ? () => moveMonth(1)
                                : null,
                            icon: const Icon(Icons.chevron_right_rounded),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          for (final w in const [
                            'L',
                            'M',
                            'M',
                            'G',
                            'V',
                            'S',
                            'D',
                          ])
                            Expanded(
                              child: Text(
                                w,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        child: Divider(height: 1, color: AppColors.divider),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            for (var r = 0; r < rows; r++)
                              Expanded(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (var c = 0; c < 7; c++)
                                      Expanded(child: cell(r * 7 + c)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
        return fits ? content : SingleChildScrollView(child: content);
      },
    );
  }
}

/// Ore di volo con due rotelle alte quanto lo spazio libero (ore 0-12,
/// minuti a 5) oppure, con «Scrivi con la tastiera», due campi grandi a
/// tastierino numerico nello stesso posto (niente dialog). Scrive in
/// [controller] il formato di `formatHours`, vuoto a zero.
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          unit,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Expanded(child: child),
      ],
    ),
  );

  Widget _wheel(
    FixedExtentScrollController c,
    int count,
    String Function(int) text,
    ValueChanged<int> onChanged,
    double item,
  ) => Stack(
    alignment: Alignment.center,
    children: [
      Container(
        height: item,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColors.accent.withValues(alpha: 0.34),
              AppColors.accent.withValues(alpha: 0.2),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.accentGlow.withValues(alpha: 0.55),
            width: 1.5,
          ),
        ),
      ),
      ListWheelScrollView.useDelegate(
        controller: c,
        itemExtent: item,
        diameterRatio: 1.6,
        overAndUnderCenterOpacity: 0.4,
        physics: const FixedExtentScrollPhysics(),
        // circolari: sopra lo 0 c'è il 12, sopra lo 00 il 55 (niente vuoto)
        onSelectedItemChanged: (i) => onChanged(i % count),
        childDelegate: ListWheelChildLoopingListDelegate(
          children: [
            for (var i = 0; i < count; i++)
              Center(
                child: Text(
                  text(i),
                  style: TextStyle(
                    fontSize: item * 0.52,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _field(TextEditingController c, String hint, {bool first = false}) =>
      Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: 110,
          child: TextField(
            controller: c,
            autofocus: first,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w700),
            decoration: InputDecoration(hintText: hint),
            onChanged: _typed,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // rotelle alte quanto lo spazio che resta (minimo 240, poi si scorre);
      // in scrittura i campi stanno in alto, sopra la tastiera
      final free = box.maxHeight.isFinite ? box.maxHeight - 172 : 0.0;
      final wheelH = _keys ? 150.0 : math.max(free, 240.0);
      final item = (wheelH / 3.2).clamp(64.0, 110.0);
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 46,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _min == 0
                      ? (_keys ? 'Scrivi ore e minuti' : 'Gira le rotelle')
                      : describeHours(_min / 60),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: _min == 0
                        ? AppColors.textSecondary
                        : AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color.lerp(
                      AppColors.surface,
                      AppColors.surfaceVariant,
                      0.45,
                    )!,
                    AppColors.surface,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border),
              ),
              child: SizedBox(
                height: wheelH,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _column(
                      'ORE',
                      _keys
                          ? _field(_hText, '0', first: true)
                          : _wheel(
                              _h,
                              13,
                              (i) => '$i',
                              (i) => _set(i * 60 + _min % 60),
                              item,
                            ),
                    ),
                    const SizedBox(width: 12),
                    _column(
                      'MINUTI',
                      _keys
                          ? _field(_mText, '00')
                          : _wheel(
                              _m,
                              12,
                              (i) => (i * 5).toString().padLeft(2, '0'),
                              (i) => _set((_min ~/ 60) * 60 + i * 5),
                              item,
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: OutlinedButton.icon(
                onPressed: _toggle,
                icon: Icon(_keys ? Icons.tune_rounded : Icons.dialpad_rounded),
                label: Text(
                  _keys ? 'Usa le rotelle' : 'Scrivi con la tastiera',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Tessera di un tipo di attività: icona ed etichetta su gradiente come le
/// card della home. Nella fila della pagina d'inserimento e nel ventaglio del
/// "+" della home, così i due punti d'ingresso si somigliano.
class TypeTile extends StatelessWidget {
  const TypeTile({
    super.key,
    required this.icon,
    required this.label,
    this.enabled = true,
    this.selected = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;

  /// Tipo mostrato, in «Le mie attività».
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    final color = enabled ? AppColors.textPrimary : AppColors.textSecondary;
    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: enabled
                ? LinearGradient(
                    colors: [
                      selected
                          ? AppColors.accent.withValues(alpha: 0.55)
                          : AppColors.surfaceVariant,
                      AppColors.surface,
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  )
                : null,
            color: enabled ? null : AppColors.surface,
            borderRadius: radius,
            border: Border.all(
              color: selected ? AppColors.accentGlow : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Column(
                children: [
                  Icon(icon, size: 22, color: color),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
