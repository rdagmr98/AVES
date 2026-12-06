import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../constants/app_constants.dart';

/// "+" che apre a ventaglio le 5 tipologie di attività (indice = tab di
/// `AddActivityScreen`): tre in basso ad arco, due sopra, così le etichette
/// non si sovrappongono neanche a 360 px.
class RadialAddButton extends StatefulWidget {
  const RadialAddButton({super.key, required this.onSelected});

  final ValueChanged<int> onSelected;

  @override
  State<RadialAddButton> createState() => _RadialAddButtonState();
}

class _RadialAddButtonState extends State<RadialAddButton>
    with SingleTickerProviderStateMixin {
  /// Icona, etichetta e posizione del centro rispetto al "+" (dx, altezza).
  static const _options = [
    (Icons.build_outlined, 'Manutenzione', -112.0, 84.0),
    (Icons.flight, 'Volo', 0.0, 104.0),
    (Icons.groups_outlined, 'TOB', 112.0, 84.0),
    (Icons.school_outlined, 'Seminario', -58.0, 196.0),
    (Icons.menu_book_outlined, 'Altro', 58.0, 196.0),
  ];
  static const _width = 340.0;
  static const _height = 260.0;

  late final _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  late final _anim = CurvedAnimation(
    parent: _ctrl,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeIn,
  );

  bool get _open =>
      _ctrl.status == AnimationStatus.forward ||
      _ctrl.status == AnimationStatus.completed;

  void _toggle() => setState(() {
        _open ? _ctrl.reverse() : _ctrl.forward();
      });

  void _select(int tab) {
    _ctrl.reverse();
    widget.onSelected(tab);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _width,
      height: _height,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final t = _anim.value;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              // Alone scuro sfumato dietro il ventaglio: stacca le icone dallo sfondo.
              Positioned(
                left: _width / 2 - 260,
                top: _height - 28 - 260,
                width: 520,
                height: 520,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            AppColors.primary.withValues(alpha: 0.95),
                            AppColors.primary.withValues(alpha: 0.8),
                            AppColors.primary.withValues(alpha: 0),
                          ],
                          stops: const [0, 0.6, 1],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < _options.length; i++) _option(i, t),
              Positioned(
                left: _width / 2 - 28,
                bottom: 0,
                child: FloatingActionButton(
                  onPressed: _toggle,
                  tooltip: _open ? 'Chiudi' : 'Inserisci Attività',
                  child: Transform.rotate(
                    angle: t.clamp(0.0, 1.0) * math.pi / 4,
                    child: const Icon(Icons.add),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _option(int i, double t) {
    final (icon, label, dx, up) = _options[i];
    final cx = _width / 2 + dx * t;
    final cy = _height - 28 - up * t;
    return Positioned(
      left: cx - 55,
      top: cy - 28,
      width: 110,
      child: IgnorePointer(
        ignoring: !_open,
        child: Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accentGlow.withValues(alpha: 0.55),
                      blurRadius: 14,
                    ),
                  ],
                ),
                child: FloatingActionButton(
                  heroTag: null,
                  tooltip: label,
                  backgroundColor: AppColors.accentGlow,
                  foregroundColor: AppColors.primary,
                  onPressed: () => _select(i),
                  child: Icon(icon, size: 28),
                ),
              ),
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.accentGlow.withValues(alpha: 0.6),
                  ),
                  boxShadow: const [
                    BoxShadow(color: Colors.black54, blurRadius: 6),
                  ],
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
