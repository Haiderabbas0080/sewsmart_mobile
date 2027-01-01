'use strict';

// How the recommendations decide what is similar, issue #21 (docs/API.md 3.9).
// No outside AI service is used: a search is turned into words, the words are
// matched with the design names, and the garment category of the search counts
// most. Everything here is plain functions, so it is easy to test and explain.

// Words that point to a category. The category with the most matching words
// wins, and a tie goes to the one listed first.
const CATEGORY_WORDS = [
  ['Bridal', ['bridal', 'bride', 'wedding', 'lehenga', 'lehnga', 'nikkah', 'nikah', 'baraat', 'barat', 'walima', 'mehndi', 'gharara']],
  ['Formal', ['formal', 'shalwar', 'salwar', 'kameez', 'kurta', 'sherwani', 'waistcoat', 'office', 'executive']],
  ['Casual', ['casual', 'lawn', 'summer', 'cotton', 'kids', 'kid', 'children', 'daily', 'lounge', 'loungewear']],
  ['Eastern', ['eastern', 'anarkali', 'suit', 'maxi', 'frock', 'georgette', 'palazzo', 'chiffon', 'silk', 'dupatta']],
  ['Western', ['western', 'party', 'dress', 'short', 'gown', 'midi', 'blazer', 'jacket', 'denim', 'trousers', 'jeans']],
];

// Words that mean the same thing for matching.
const SAME_WORD = {
  lehnga: 'lehenga', lahnga: 'lehenga', lengha: 'lehenga', nikah: 'nikkah', barat: 'baraat', salwar: 'shalwar', kid: 'kids',
  children: 'kids', bride: 'bridal', wedding: 'bridal', embroidery: 'embroidered', printed: 'print',
  // Other spellings and plurals.
  qameez: 'kameez', qamees: 'kameez', kamiz: 'kameez', kamees: 'kameez', shalwaar: 'shalwar',
  frocks: 'frock', suits: 'suit', lehengas: 'lehenga', kurtas: 'kurta', kurtis: 'kurti', sherwanis: 'sherwani',
  ghararas: 'gharara', shararas: 'sharara', maxis: 'maxi', gowns: 'gown', dresses: 'dress',
};

// Words that name a kind of clothing.
const GARMENTS = ['shalwar', 'kameez', 'frock', 'anarkali', 'lehenga', 'gharara', 'sharara', 'maxi', 'gown',
  'sherwani', 'kurta', 'kurti', 'waistcoat', 'blazer', 'jacket', 'palazzo', 'dress'];

const IGNORED = new Set(['a', 'an', 'and', 'for', 'in', 'of', 'on', 'the', 'with', 'set', 'dress', 'outfit']);

// "Heavy Bridal Lehenga!" -> ['heavy', 'bridal', 'lehenga']
function words(text) {
  return String(text)
    .toLowerCase()
    .split(/[^a-z0-9]+/)
    .filter((word) => word.length > 1)
    .map((word) => SAME_WORD[word] || word);
}

// The category of a search, or General when no word points to one.
function categoryFor(query) {
  const found = String(query).toLowerCase().split(/[^a-z0-9]+/).map((word) => SAME_WORD[word] || word);
  let best = 'General';
  let bestCount = 0;
  for (const [category, list] of CATEGORY_WORDS) {
    const count = found.filter((word) => list.includes(word)).length;
    if (count > bestCount) {
      best = category;
      bestCount = count;
    }
  }
  return best;
}

// How close a design is to a search. 0 means not related.
//   3 for the same category (General does not count),
//   2 for each word the search and the design name share,
//   1 for each word that starts the same, such as embroid and embroidered.
function score(query, design) {
  const category = categoryFor(query);
  const queryWords = words(query).filter((word) => !IGNORED.has(word));
  const nameWords = words(design.name);
  let total = category !== 'General' && category === design.category ? 3 : 0;
  for (const word of queryWords) {
    if (nameWords.includes(word)) total += 2;
    else if (word.length >= 4 && nameWords.some((name) => name.startsWith(word) || word.startsWith(name))) total += 1;
  }
  return total;
}

// The designs most like the search, best first. Ties keep catalogue order.
function rank(query, designs) {
  return designs
    .map((design, index) => ({ design, index, points: score(query, design) }))
    .filter((item) => item.points > 0)
    .sort((a, b) => b.points - a.points || a.index - b.index)
    .map((item) => item.design);
}

// The designs a search shows. A word counts from its first letters, so "s"
// already finds shalwar and sherwani. Designs with every word come first; when
// none has them all, such as a colour a frock does not come in, the kind of
// clothing decides.
function search(query, designs) {
  const typed = String(query).toLowerCase().split(/[^a-z0-9]+/).filter(Boolean).map((word) => SAME_WORD[word] || word);
  const useful = typed.filter((word) => !['a', 'an', 'and', 'for', 'in', 'of', 'on', 'the', 'with'].includes(word));
  const terms = useful.length ? useful : typed;
  if (!terms.length) return [];
  const about = new Map(designs.map((design) => [design, words(`${design.name} ${design.category} ${design.tags ?? ''}`)]));
  const has = (design, term) => about.get(design).some((word) => word.startsWith(term));

  const all = designs.filter((design) => terms.every((term) => has(design, term)));
  if (all.length) return all;
  const garments = terms.filter((term) => GARMENTS.includes(term));
  const wanted = garments.length ? garments : terms.filter((term) => term.length > 2);
  const some = designs.filter((design) => wanted.some((term) => has(design, term)));
  return some.length ? some : rank(query, designs);
}

// The designs closest to one design: the same kind of clothing counts most,
// then the other shared words and the category.
function similar(design, designs) {
  const about = (item) => new Set(words(`${item.name} ${item.tags ?? ''}`));
  const own = about(design);
  const points = (item) => [...about(item)].filter((word) => own.has(word))
    .reduce((sum, word) => sum + (GARMENTS.includes(word) ? 3 : 1), item.category === design.category ? 2 : 0);
  return designs
    .filter((item) => item.id !== design.id && points(item) > 0)
    .sort((a, b) => points(b) - points(a));
}

module.exports = { categoryFor, score, rank, search, similar, words };
