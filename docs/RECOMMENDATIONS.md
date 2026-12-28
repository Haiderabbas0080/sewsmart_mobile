# Design recommendations

The app recommends designs on the AI Recommendations screen. The model is trained by this project, in Node, with no outside service.

## How it works

1. **Signals.** Each customer's orders (weight 4), saved designs (3) and searches (1) are turned into "customer acted on design" with a weight. Older actions count less (half after 30 days). Cancelled and rejected orders are skipped.
2. **Content part.** Each design name and category becomes a TF-IDF vector. A customer's profile is the weighted sum of the vectors of what they acted on and searched for, compared by cosine similarity.
3. **Collaborative part.** Matrix factorization, trained by gradient descent: every customer and design gets 6 learned numbers, so that customers with similar actions get similar designs.
4. **Blend.** Score = 0.6 x content + 0.4 x collaborative. A customer with no history gets the most popular designs. A search shows the designs that have every word typed, or else those of the same kind of clothing, ordered by text similarity and then taste.

The model is trained again when the data changes. A fixed random seed gives the same result for the same data.

| File | What it holds |
| --- | --- |
| `backend/src/modules/ai/model.js` | TF-IDF, matrix factorization, scoring |
| `backend/src/modules/ai/match.js` | Which words match which design |
| `backend/tests/recommendation-model.test.js` | Tests of the model alone |
| `backend/scripts/eval-recommendations.js` | Leave-one-out evaluation |

## How well it does

`node scripts/eval-recommendations.js` hides one design a customer acted on, trains on the rest and checks whether it is in the top 6.

On the demo data (26 December 2026): 41 hidden designs, model 83%, popularity alone 83%. **The demo data is too small to show the model doing better than popularity.** Run it again with real customer data before claiming an accuracy.

## Limits

- It is a small model, not deep learning, and it does not look at pictures.
- The design catalogue is demo data (API.md decision 10), not the tailors' portfolios.
- Training reads all orders, searches and saved designs. With tens of thousands of customers it should move to a scheduled job.
