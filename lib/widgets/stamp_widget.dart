import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Inchiostro del timbro disegnato (blu-nero da tampone).
const _ink = Color(0xFF1B2A4A);

/// Timbro personale tondo disegnato come quello vero: stesse proporzioni di
/// `disegna_timbri.py` (misure in decimi del diametro), «CAAE» sull'anello,
/// figura e numero al centro.
class StampMark extends StatelessWidget {
  const StampMark(this.code, {super.key, this.size = 48, this.color = _ink});

  /// Codice di `stampCode`, es. «B1 0435».
  final String code;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _StampPainter(code, color));
}

class _StampPainter extends CustomPainter {
  _StampPainter(this.code, this.color);

  final String code;
  final Color color;

  TextPainter _text(String s, double cap) => TextPainter(
    text: TextSpan(
      text: s,
      // Roboto: altezza delle maiuscole ≈ 0,71 del corpo
      style: TextStyle(
        color: color,
        fontSize: cap / 0.71,
        fontWeight: FontWeight.w700,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 10;
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final w = 0.32 * k;
    canvas.drawCircle(
      c,
      r - w / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..color = color,
    );

    // «CAAE» sull'anello, piede verso il centro
    final h = 1.25 * k, track = 0.16 * k;
    final rb = r - w - 0.30 * k - h;
    final letters = [for (final ch in 'CAAE'.split('')) _text(ch, h)];
    final arc =
        letters.fold<double>(0, (s, t) => s + t.width) +
        track * (letters.length - 1);
    var acc = 0.0;
    for (final t in letters) {
      final th = math.pi / 2 + arc / rb / 2 - (acc + t.width / 2) / rb;
      acc += t.width + track;
      canvas
        ..save()
        ..translate(c.dx + rb * math.cos(th), c.dy - rb * math.sin(th))
        ..rotate(math.pi / 2 - th);
      t.paint(
        canvas,
        Offset(
          -t.width / 2,
          -t.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        ),
      );
      canvas.restore();
    }

    // stelline a ore 3 e 9
    final star = Paint()..color = color;
    for (final x in [-(rb + h / 2), rb + h / 2]) {
      final p = Path();
      for (var i = 0; i < 10; i++) {
        final rr = i.isEven ? 0.42 * k : 0.17 * k;
        final a = math.pi / 2 + i * math.pi / 5;
        final o = Offset(
          c.dx + x + rr * math.cos(a),
          c.dy + 0.30 * k - rr * math.sin(a),
        );
        i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(p..close(), star);
    }

    // figura sopra, numero sotto, stretti in larghezza se non stanno
    final cut = code.lastIndexOf(' ');
    final lines = [
      (code.substring(0, cut), 1.95 * k, 0.05 * k, rb - 0.25 * k),
      (code.substring(cut + 1), 1.85 * k, -2.45 * k, r - w - 0.45 * k),
    ];
    for (final (s, cap, base, ri) in lines) {
      final t = _text(s, cap);
      final ymax = math.max(base.abs(), (base + cap).abs());
      final chord =
          2 * math.sqrt(math.max(ri * ri - ymax * ymax, 0)) - 0.35 * k;
      final sx = math.min(1.0, chord / t.width);
      canvas
        ..save()
        ..translate(c.dx, c.dy - base)
        ..scale(sx, 1);
      t.paint(
        canvas,
        Offset(
          -t.width / 2,
          -t.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_StampPainter old) =>
      old.code != code || old.color != color;
}

/// Pulsante tondo col timbro (dashboard utente, in basso a sinistra come la
/// MAML a destra): apre il timbro in grande.
class StampButton extends StatelessWidget {
  const StampButton({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context) => FloatingActionButton(
    heroTag: null,
    tooltip: 'Timbro personale $code',
    backgroundColor: Colors.white,
    onPressed: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Timbro personale'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: StampMark(code, size: 200),
            ),
            const SizedBox(height: 16),
            Text(
              code,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const SizedBox(
              width: 300,
              child: Text(
                'Tondo da 10 mm. Si appone accanto alla firma, solo su '
                'carta, e vale per i privilegi in corso nella Certifying '
                'Staff List (MdQ, P4-04).',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    ),
    child: StampMark(code, size: 44),
  );
}
