'use strict';

// M2 Dashboard (docs/API.md 4.3) and M10 Reports (4.9).

const validate = require('../../common/validate');
const figures = require('./figures');

// GET /api/admin/stats
async function getStats(req, res) {
  res.json(await figures.stats());
}

// GET /api/admin/revenue/monthly?months=6
async function getMonthlyRevenue(req, res) {
  const months = validate.integer(req.query.months, 'months', { min: 1, max: 24, fallback: 6 });
  res.json(await figures.monthlyRevenue({ months }));
}

// GET /api/admin/tailors/top?limit=5
async function getTopTailors(req, res) {
  const limit = validate.integer(req.query.limit, 'limit', { min: 1, max: 50, fallback: 5 });
  res.json(await figures.topTailors({ limit }));
}

// GET /api/admin/reports?range=thisMonth
// For a custom range: ?range=custom&from=2026-11-01&to=2026-11-30
async function getReports(req, res) {
  const range = figures.reportRange(req.query);
  const [stats, monthlyRevenue, revenueByCategory, topTailors, statusDistribution] = await Promise.all([
    figures.stats({ range }),
    figures.monthlyRevenue({ months: 6 }),
    figures.revenueByCategory(range),
    figures.topTailors({ limit: 5, range }),
    figures.orderStatusDistribution(range),
  ]);

  res.json({
    range: range.name,
    from: range.from.toISOString(),
    to: range.to.toISOString(),
    stats,
    monthly_revenue: monthlyRevenue,
    revenue_by_category: revenueByCategory,
    top_tailors: topTailors,
    order_status_distribution: statusDistribution,
  });
}

module.exports = { getStats, getMonthlyRevenue, getTopTailors, getReports };
