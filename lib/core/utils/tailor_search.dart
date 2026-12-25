import '../models/app_models.dart';

// How the tailor search matches text and categories. The API's
// backend/src/common/search.js follows the same rules.

String _tidy(String value) =>
    value.toLowerCase().split(RegExp(r'[\s,.\-/&()]+')).where((word) => word.isNotEmpty).join(' ');

// True when the query starts the text or one of its words, so "s" finds
// "Sana's Couture" and "Zara Stitching" but not "Mehak Boutique".
bool startsWord(String text, String query) {
  final wanted = _tidy(query);
  return wanted.isEmpty || ' ${_tidy(text)}'.contains(' $wanted');
}

// Words that tailors use for the same kind of clothes.
const _sameCategory = [
  ['children', 'child', 'kids', 'kid', 'baby'],
];

// True when a tailor belongs in a category: it is their own category, or one
// of their specialties names it, "Kids" counting as Children.
bool inCategory(TailorModel tailor, String category) {
  if (category == 'All') return true;
  final wanted = category.toLowerCase();
  final words = _sameCategory.where((group) => group.contains(wanted)).firstOrNull ?? [wanted];
  return [tailor.category, ...tailor.specialties].any((value) => words.any((word) => startsWord(value, word)));
}

// The tailors that match, best first: names that start with the query, then
// names with a later word that does, then matches on the city or a specialty.
// Tailors that match equally well keep their order.
List<TailorModel> searchTailors(List<TailorModel> tailors, {String query = '', String category = 'All'}) {
  final wanted = _tidy(query);
  final ranks = <List<TailorModel>>[[], [], []];
  for (final tailor in tailors) {
    if (!inCategory(tailor, category)) continue;
    if (_tidy(tailor.name).startsWith(wanted)) {
      ranks[0].add(tailor);
    } else if (startsWord(tailor.name, wanted)) {
      ranks[1].add(tailor);
    } else if ([tailor.city, ...tailor.specialties].any((value) => startsWord(value, wanted))) {
      ranks[2].add(tailor);
    }
  }
  return [for (final rank in ranks) ...rank];
}
