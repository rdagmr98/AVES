/// Codice del timbro personale (MdQ, P4-04): figura dalle categorie in MAML
/// e ultime 4 cifre del numero di licenza (EI000435 → «B1 0435»).
/// Stessa regola di `assegna_timbri.py` (cartella `MdQ nuovo timbri\_timbri`):
/// C assorbe le altre; B1.x e B2 insieme danno «B1·B2»; A solo senza B e C.
/// Pura: la usano dashboard utente e Certifying Staff List.
String? stampCode(Iterable<String> categories, String? licenseNumber) {
  final cats = categories.toSet();
  final digits = (licenseNumber ?? '').replaceAll(RegExp(r'\D'), '');
  final b1 = cats.any((c) => c.startsWith('B1'));
  final b2 = cats.contains('B2');
  final figure = cats.contains('C')
      ? 'C'
      : b1 && b2
      ? 'B1·B2'
      : b1
      ? 'B1'
      : b2
      ? 'B2'
      : cats.any((c) => c.startsWith('A'))
      ? 'A'
      : null;
  if (figure == null || digits.isEmpty) return null;
  final n = digits.length > 4
      ? digits.substring(digits.length - 4)
      : digits.padLeft(4, '0');
  return '$figure $n';
}
