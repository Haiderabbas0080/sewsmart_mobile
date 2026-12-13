'use strict';

// Lists are sent newest first (docs/API.md section 1).
//   rows.sort(newestFirst())             by created_at
//   rows.sort(newestFirst('submitted_at'))

function newestFirst(field = 'created_at') {
  return (a, b) => Date.parse(b[field]) - Date.parse(a[field]);
}

// Sum of a numeric field.
function sumOf(items, field = 'amount') {
  return items.reduce((total, item) => total + (Number(item[field]) || 0), 0);
}

module.exports = { newestFirst, sumOf };
