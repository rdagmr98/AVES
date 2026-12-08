/// Timbri personali (MdQ, P4-04). Il numero è quello dell'autorizzazione
/// (AMC 145.A.35(j)), unico; la fascia dà categoria e forma. I numeri si
/// riassegnano: stanno in `users.json` (`timbri`) e li cambia l'admin CSL.
/// Stesse fasce di `assegna_timbri.py` (cartella `MdQ nuovo timbri\_timbri`).
library;

enum StampShape { hexagon, circle, octagon }

/// Un timbro per persona, forma della categoria più alta: 1-99 C, 100-899 B
/// (B1, B2 o entrambe: scorta intercambiabile), 900-999 solo A (la A3 con B o
/// C non conta).
(String, StampShape) stampKind(int n) => switch (n) {
  < 100 => ('C', StampShape.hexagon),
  < 900 => ('B', StampShape.circle),
  _ => ('A', StampShape.octagon),
};

String stampLabel(int n) => n.toString().padLeft(3, '0');

/// Numeri scritti dall'admin («117 517», «117, 517»); null se non validi.
List<int>? parseStamps(String text) {
  final parts = text.split(RegExp(r'[\s,;]+')).where((p) => p.isNotEmpty);
  final out = <int>[];
  for (final p in parts) {
    final n = int.tryParse(p);
    if (n == null || n < 1 || n > 999 || out.contains(n)) return null;
    out.add(n);
  }
  return out..sort();
}
