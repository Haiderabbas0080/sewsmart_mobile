'use strict';

// How the tailor search matches text and categories. The app's
// lib/core/utils/tailor_search.dart follows the same rules.

// true when the query starts the text or one of its words, so "s" finds
// "Sana's Couture" and "Zara Stitching" but not "Mehak Boutique, Islamabad".
function startsWord(text, query) {
  const tidy = (value) => String(value || '').toLowerCase().split(/[\s,.\-/&()]+/).filter(Boolean).join(' ');
  const wanted = tidy(query);
  return !wanted || ` ${tidy(text)}`.includes(` ${wanted}`);
}

// Words that tailors use for the same kind of clothes.
const SAME_CATEGORY = [['children', 'child', 'kids', 'kid', 'baby']];

// true when a tailor belongs in a category: it is their own category, or one
// of their specialties names it, "Kids" counting as Children.
function inCategory(tailor, category) {
  const wanted = category.toLowerCase();
  const words = SAME_CATEGORY.find((group) => group.includes(wanted)) || [wanted];
  return [tailor.category, ...tailor.specialties].some((value) => words.some((word) => startsWord(value, word)));
}

module.exports = { startsWord, inCategory };
