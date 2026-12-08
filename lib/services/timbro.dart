/// Timbri personali (MdQ, P4-04). Il numero è quello dell'autorizzazione
/// (AMC 145.A.35(j)), unico; la fascia dà categoria e forma. I numeri si
/// riassegnano: stanno in `users.json` (`timbri`) e li cambia l'admin CSL.
/// Stesse fasce di `assegna_timbri.py` (cartella `MdQ nuovo timbri\_timbri`).
library;

enum StampShape { hexagon, circle, square, octagon }

/// Categoria e forma dalla fascia: 1-99 C, 100-499 B1, 500-899 B2, 900-999 A.
(String, StampShape) stampKind(int n) => switch (n) {
  < 100 => ('C', StampShape.hexagon),
  < 500 => ('B1', StampShape.circle),
  < 900 => ('B2', StampShape.square),
  _ => ('A', StampShape.octagon),
};

String stampLabel(int n) => n.toString().padLeft(3, '0');

/// Timbri di una riga della CSL: quelli della sua categoria, tutti se la
/// riga unisce più categorie.
List<int> stampsFor(List<int> stamps, String category) {
  final want = switch (category) {
    _ when category.contains(',') => null,
    'Ufficiale Tecnico' => 'C',
    'B2' => 'B2',
    _ when category.startsWith('B1') => 'B1',
    _ when category.startsWith('A') => 'A',
    _ => null,
  };
  return [
    for (final n in stamps)
      if (want == null || stampKind(n).$1 == want) n,
  ];
}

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
