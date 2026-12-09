import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'easy_input.dart';

/// "+" che apre a ventaglio le 5 tipologie di attività (indice = tab di
/// `AddActivityScreen`): tre in basso ad arco, due sopra. Il ventaglio è un
/// dialog con velo scuro a tutto schermo (timbro e MAML si scuriscono come il
/// resto): si chiude toccando fuori, con la X o col tasto indietro. Le voci
/// sono le stesse tessere della pagina d'inserimento.
class RadialAddButton extends StatelessWidget {
  const RadialAddButton({super.key, required this.onSelected});

  final ValueChanged<int> onSelected;

  /// Icona, etichetta e posizione del centro rispetto al "+" (dx, altezza).
  static const _options = [
    (Icons.build_outlined, 'Manutenzione', -112.0, 84.0),
    (Icons.flight, 'Volo', 0.0, 104.0),
    (Icons.groups_outlined, 'TOB', 112.0, 84.0),
    (Icons.school_outlined, 'Seminario', -58.0, 196.0),
    (Icons.menu_book_outlined, 'Altro', 58.0, 196.0),
  ];

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final c = box.localToGlobal(box.size.center(Offset.zero));
    final tab = await showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Chiudi',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => const SizedBox.shrink(),
      transitionBuilder: (context, anim, _, _) {
        final t = anim.status == AnimationStatus.reverse
            ? Curves.easeIn.transform(anim.value)
            : Curves.easeOutBack.transform(anim.value);
        return Stack(
          children: [
            for (var i = 0; i < _options.length; i++)
              Positioned(
                left: c.dx + _options[i].$3 * t - 50,
                top: c.dy - _options[i].$4 * t - 32,
                width: 100,
                child: Opacity(
                  opacity: anim.value,
                  child: TypeTile(
                    icon: _options[i].$1,
                    label: _options[i].$2,
                    onTap: () => Navigator.pop(context, i),
                  ),
                ),
              ),
            // la X al posto del "+", nello stesso punto
            Positioned(
              left: c.dx - 28,
              top: c.dy - 28,
              child: FloatingActionButton(
                heroTag: null,
                tooltip: 'Chiudi',
                onPressed: () => Navigator.pop(context),
                child: Transform.rotate(
                  angle: anim.value * math.pi / 4,
                  child: const Icon(Icons.add),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (tab != null) onSelected(tab);
  }

  @override
  Widget build(BuildContext context) => FloatingActionButton(
    tooltip: 'Inserisci Attività',
    onPressed: () => _open(context),
    child: const Icon(Icons.add),
  );
}
