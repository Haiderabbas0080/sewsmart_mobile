'use strict';

// The recommendation model on its own (docs/RECOMMENDATIONS.md).

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const { train, textVectors, interactions, dot } = require('../src/modules/ai/model');

const designs = [
  { id: 'A', name: 'Bridal Lehenga', category: 'Bridal' },
  { id: 'B', name: 'Golden Nikkah Dress', category: 'Bridal' },
  { id: 'C', name: 'Denim Jacket Set', category: 'Western' },
  { id: 'D', name: 'Lawn Summer Suit', category: 'Casual' },
];

describe('matrix factorization', () => {
  // u1 and u2 both like A. u2 also likes C, so u1 should be offered C before D.
  const list = [
    ['u1', 'A'], ['u2', 'A'], ['u2', 'C'], ['u3', 'A'], ['u3', 'C'], ['u4', 'D'],
  ].map(([customer_id, design_id]) => ({ customer_id, design_id, weight: 3 }));
  const ids = designs.map((d) => d.id);

  it('learns from what similar customers did', () => {
    const model = train(list, ids);
    assert.ok(model.score('u1', 'C') > model.score('u1', 'D'));
    assert.ok(model.score('u1', 'A') > 0.7, 'fits what the customer did');
  });

  it('gives the same result for the same data', () => {
    assert.equal(train(list, ids).score('u1', 'C'), train(list, ids).score('u1', 'C'));
  });

  it('scores nothing for an unknown customer', () => {
    assert.equal(train(list, ids).score('nobody', 'A'), 0);
  });
});

describe('text similarity and signals', () => {
  it('puts designs of the same kind closer', () => {
    const { items } = textVectors(designs);
    assert.ok(dot(items.get('A'), items.get('B')) > dot(items.get('A'), items.get('C')));
  });

  it('weighs a recent order above an old search and skips cancelled orders', () => {
    const now = Date.parse('2026-12-01T00:00:00Z');
    const list = interactions({
      designs,
      orders: [
        { customer_id: 'u1', garment_type: 'Bridal Lehenga', status: 'completed', created_at: '2026-11-30T00:00:00Z' },
        { customer_id: 'u1', garment_type: 'Denim Jacket', status: 'cancelled', created_at: '2026-11-30T00:00:00Z' },
      ],
      searches: [{ customer_id: 'u1', query: 'lawn suit', created_at: '2026-06-01T00:00:00Z' }],
    }, now);
    const weight = (id) => list.find((item) => item.design_id === id)?.weight ?? 0;
    assert.ok(weight('A') > weight('D'));
    assert.equal(weight('C'), 0);
  });
});
