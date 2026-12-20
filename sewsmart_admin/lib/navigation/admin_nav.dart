// ─── Admin Nav ────────────────────────────────────────────────────────────────
// The parts of the panel, and a way for any screen to open another one, such
// as View All on the dashboard opening Orders, or a search result opening
// Customers with the name already in the search box. AdminShell listens to
// [AdminNav.requests] and switches the page.

import 'package:flutter/material.dart';

enum AdminSection {
  dashboard('Dashboard', Icons.dashboard_rounded),
  customers('Customers', Icons.people_rounded),
  tailors('Tailors', Icons.design_services_rounded),
  orders('Orders', Icons.receipt_long_rounded),
  payments('Payments', Icons.payments_rounded),
  coupons('Coupons', Icons.local_offer_rounded),
  verifications('Verifications', Icons.verified_user_rounded),
  reports('Reports', Icons.bar_chart_rounded),
  disputes('Disputes', Icons.gavel_rounded),
  content('Content', Icons.article_rounded),
  settings('Settings', Icons.settings_rounded);

  const AdminSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

// One request to open a section. [search] goes into the section's search box,
// and [tab] picks a tab, such as the Payouts tab of Payments.
class AdminNavRequest {
  final AdminSection section;
  final String search;
  final int tab;

  const AdminNavRequest(this.section, {this.search = '', this.tab = 0});
}

class AdminNav {
  AdminNav._();

  // Every request is a new object, so opening the same section twice still
  // tells the listener.
  static final ValueNotifier<AdminNavRequest?> requests = ValueNotifier<AdminNavRequest?>(null);

  static void open(AdminSection section, {String search = '', int tab = 0}) {
    requests.value = AdminNavRequest(section, search: search, tab: tab);
  }
}
