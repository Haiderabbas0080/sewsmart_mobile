'use strict';

// Leave-one-out check of the recommendation model: hide one design a customer
// acted on, train on the rest and see whether it is in the top 6. Popularity
// alone is the baseline. Runs on the demo data.
//   node scripts/eval-recommendations.js

process.env.MONGODB_URI = '';

const store = require('../src/db/store');
const { seed } = require('../src/db/seed');
const { build, train, personalScores, popularity } = require('../src/modules/ai/model');

const TOP = 6;

(async () => {
  await seed({ adminEmail: 'admin@sewsmart.com', adminPassword: 'evaluation-only', userPassword: 'evaluation-only', bcryptRounds: 4 });
  const [designs, wishlist, orders, searches] = await Promise.all(
    ['designs', 'wishlist', 'orders', 'searches'].map((name) => store.collection(name).find()),
  );
  const full = build({ designs, wishlist, orders, searches });
  const hits = { model: 0, popular: 0 };
  let cases = 0;
  for (const hidden of full.list) {
    if (full.list.filter((item) => item.customer_id === hidden.customer_id).length < 2) continue;
    const list = full.list.filter((item) => item !== hidden);
    const model = { list, text: full.text, factors: train(list, designs.map((d) => d.id)) };
    const own = personalScores(model, hidden.customer_id, designs);
    const popular = popularity(model);
    const tried = new Set(list.filter((i) => i.customer_id === hidden.customer_id).map((i) => i.design_id));
    const found = (score) => designs.filter((d) => !tried.has(d.id))
      .sort((a, b) => score(b.id) - score(a.id)).slice(0, TOP).some((d) => d.id === hidden.design_id);
    cases += 1;
    if (found((id) => own.get(id) || 0)) hits.model += 1;
    if (found((id) => popular.get(id) || 0)) hits.popular += 1;
  }
  const percent = (n) => `${Math.round((100 * n) / cases)}%`;
  console.log(`${cases} hidden designs, top ${TOP}: model ${percent(hits.model)}, popularity ${percent(hits.popular)}`);
})();
