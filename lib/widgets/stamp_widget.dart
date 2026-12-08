import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/timbro.dart';

/// Inchiostro blu scuro, come prescrive il MdQ (P4-04); sempre su fondo bianco.
const _ink = Color(0xFF1A3A8F);

/// Timbro personale disegnato come quello vero: forma della categoria,
/// «CAAE» e numero. Proporzioni di `disegna_timbri.py` in decimi del lato.
class StampMark extends StatelessWidget {
  const StampMark(this.number, {super.key, this.size = 48, this.color = _ink});

  final int number;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _StampPainter(number, color),
  );
}

/// Metà larghezza del pentagono (punta in alto, centrato in altezza, raggio
/// [r]) all'altezza [y], in mm con l'asse y verso l'alto: lato destro.
double _pentagonHalf(double y, double r) {
  final dy = r * (1 - math.cos(math.pi / 5)) / 2;
  final v = [
    for (var i = 0; i < 5; i++)
      (
        r * math.cos(math.pi / 2 + i * 2 * math.pi / 5),
        r * math.sin(math.pi / 2 + i * 2 * math.pi / 5) - dy,
      ),
  ];
  var best = 0.0;
  for (var i = 0; i < 5; i++) {
    final (x1, y1) = v[i];
    final (x2, y2) = v[(i + 1) % 5];
    if (y1 == y2 || y < math.min(y1, y2) || y > math.max(y1, y2)) continue;
    best = math.max(best, x1 + (y - y1) * (x2 - x1) / (y2 - y1));
  }
  return best;
}

class _StampPainter extends CustomPainter {
  _StampPainter(this.number, this.color);

  final int number;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 10;
    final c = size.center(Offset.zero);
    final shape = stampKind(number).$2;
    final w = 0.45 * k, r = 5 * k - w / 2;
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.miter
      ..color = color;
    Path polygon(int sides, double start) {
      final q = shape == StampShape.octagon ? r / math.cos(math.pi / 8) : r;
      final p = Path();
      for (var i = 0; i < sides; i++) {
        final a = start + i * 2 * math.pi / sides;
        // pentagono: centrato in altezza (la punta in alto è più lontana)
        final dy = sides == 5 ? q * (1 - math.cos(math.pi / 5)) / 2 : 0.0;
        final o = c + Offset(q * math.cos(a), -q * math.sin(a) + dy);
        i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      }
      return p..close();
    }

    switch (shape) {
      case StampShape.circle:
        canvas.drawCircle(c, r, ink);
      case StampShape.square:
        canvas.drawRect(Rect.fromCircle(center: c, radius: r), ink);
      case StampShape.hexagon:
        canvas.drawPath(polygon(6, 0), ink);
      case StampShape.pentagon:
        canvas.drawPath(polygon(5, math.pi / 2), ink);
      case StampShape.octagon:
        canvas.drawPath(polygon(8, math.pi / 8), ink);
    }

    // metà larghezza utile all'altezza y (in mm su 10), dentro il bordo
    double half(double y) {
      const m = 0.9;
      return switch (shape) {
        StampShape.circle => math.sqrt(math.max(math.pow(5 - m, 2) - y * y, 0)),
        StampShape.square => 5 - m,
        StampShape.hexagon => 5 - y.abs() / math.sqrt(3) - m * 2 / math.sqrt(3),
        StampShape.pentagon => _pentagonHalf(y, 5 - m / math.cos(math.pi / 5)),
        StampShape.octagon => math.min(
          5 - m,
          5 + 5 * math.tan(math.pi / 8) - y.abs() - m * math.sqrt2,
        ),
      };
    }

    final lines = switch (shape) {
      StampShape.hexagon => [
        ('CAAE', 1.25, 1.25),
        (stampLabel(number), 2.9, -2.3),
      ],
      StampShape.pentagon => [
        ('CAAE', 1.15, 0.75),
        (stampLabel(number), 2.8, -3.05),
      ],
      _ => [('CAAE', 1.35, 1.45), (stampLabel(number), 3.4, -2.6)],
    };
    for (final (s, cap, base) in lines) {
      final t = TextPainter(
        text: TextSpan(
          text: s,
          // Roboto: altezza delle maiuscole ≈ 0,71 del corpo
          style: TextStyle(
            color: color,
            fontSize: cap * k / 0.71,
            fontWeight: FontWeight.w700,
            letterSpacing: (s == 'CAAE' ? 0.22 : 0.10) * k,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final avail = 2 * math.min(half(base), half(base + cap)) * k;
      final sx = math.min(1.0, avail / t.width);
      canvas
        ..save()
        ..translate(c.dx, c.dy - base * k)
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
      old.number != number || old.color != color;
}

/// Timbri della persona in grande, su carta bianca come l'impronta vera.
void showStamps(BuildContext context, List<int> stamps, {String? name}) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${stamps.length > 1 ? 'Timbri personali' : 'Timbro personale'}'
          '${name == null ? '' : ' · $name'}',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 16,
              alignment: WrapAlignment.center,
              children: [
                for (final n in stamps)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StampMark(n, size: stamps.length > 1 ? 120 : 170),
                        const SizedBox(height: 8),
                        Text(
                          'Categoria ${stampKind(n).$1}',
                          style: const TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const SizedBox(
              width: 320,
              child: Text(
                'Si appone accanto alla firma, solo su carta, e vale per i '
                'privilegi in corso nella Certifying Staff List. Si '
                'restituisce al Quality Manager alla revoca, al '
                'trasferimento o al congedo; lo smarrimento si segnala '
                'subito (MdQ, P4-04).',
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
    );

/// Pulsante col timbro: tondo bianco nella dashboard utente (in basso a
/// sinistra, come la MAML a destra), icona nelle schede admin. Senza timbri
/// non compare.
class StampButton extends StatelessWidget {
  const StampButton({
    super.key,
    required this.stamps,
    this.name,
    this.fab = false,
  });

  final List<int> stamps;
  final String? name;
  final bool fab;

  @override
  Widget build(BuildContext context) {
    if (stamps.isEmpty) return const SizedBox.shrink();
    void open() => showStamps(context, stamps, name: name);
    final tooltip = stamps.length > 1 ? 'Timbri personali' : 'Timbro personale';
    if (fab) {
      return FloatingActionButton(
        heroTag: null,
        tooltip: tooltip,
        backgroundColor: Colors.white,
        onPressed: open,
        child: StampMark(stamps.first, size: 42),
      );
    }
    return IconButton(
      tooltip: tooltip,
      iconSize: 40,
      onPressed: open,
      icon: Container(
        padding: const EdgeInsets.all(1),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.all(Radius.circular(4)),
        ),
        child: StampMark(stamps.first, size: 34),
      ),
    );
  }
}
