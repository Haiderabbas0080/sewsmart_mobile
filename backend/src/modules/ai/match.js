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
  lehnga: 'lehenga', nikah: 'nikkah', barat: 'baraat', salwar: 'shalwar', kid: 'kids',
  children: 'kids', bride: 'bridal', wedding: 'bridal', embroidery: 'embroidered', printed: 'print',
};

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
  const found = String(query).toLowerCase().split(/[^a-z0-9]+/);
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

module.exports = { categoryFor, score, rank, words };
