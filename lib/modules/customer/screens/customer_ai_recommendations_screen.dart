import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/models/app_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../services/customer_service.dart';
import '../widgets/design_grid.dart';
import 'browse_tailors_screen.dart';
import 'saved_designs_screen.dart';

// Design ideas to scroll through and search, as pictures. A tap opens the
// design with more like it below.
class CustomerAiRecommendationsScreen extends StatefulWidget {
  const CustomerAiRecommendationsScreen({super.key});

  @override
  State<CustomerAiRecommendationsScreen> createState() => _CustomerAiRecommendationsScreenState();
}

class _CustomerAiRecommendationsScreenState extends State<CustomerAiRecommendationsScreen> {
  static const _ideas = [
    'Shalwar Kameez', 'Frock', 'Bridal', 'Lehenga', 'Kurta', 'Sherwani', 'Maxi', 'Sharara', 'Western', 'Kids',
  ];

  final _searchCtrl = TextEditingController();
  String _query = '';
  // What the grid shows: the customer's feed, or the results of the search.
  List<DesignModel> _feed = [];
  List<DesignModel> _results = [];
  List<String> _recent = [];
  bool _loading = true;
  bool _searching = false;
  // Why the last load failed, so an empty grid does not read as "no designs".
  String? _error;
  Timer? _resultsTimer;
  Timer? _recordTimer;

  @override
  void initState() {
    super.initState();
    _loadFeed();
    _loadRecent();
  }

  @override
  void dispose() {
    _resultsTimer?.cancel();
    _recordTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFeed() async {
    final designs = await CustomerService().getRecommendations(limit: 100);
    if (!mounted) return;
    setState(() {
      _error = CustomerService().lastError;
      _feed = designs;
      _loading = false;
    });
  }

  Future<void> _loadRecent() async {
    final searches = await CustomerService().getMySearches();
    if (!mounted) return;
    final seen = <String>{};
    setState(() => _recent = [
          for (final s in searches)
            if (seen.add(s.query.trim().toLowerCase())) s.query.trim(),
        ].take(4).toList());
  }

  // The grid follows the words as they are typed. A search is kept in the
  // history (3+ letters) when it is submitted, or once typing stops.
  void _onSearch(String text, {bool save = false}) {
    final query = text.trim();
    _resultsTimer?.cancel();
    _recordTimer?.cancel();
    setState(() {
      _query = query;
      _searching = query.isNotEmpty;
      if (query.isEmpty) _results = [];
    });
    if (query.isEmpty) return;
    _resultsTimer = Timer(const Duration(milliseconds: 300), () => _loadResults(query));
    if (query.length < 3) return;
    if (save) {
      _record(query);
    } else {
      _recordTimer = Timer(const Duration(milliseconds: 1500), () => _record(query));
    }
  }

  Future<void> _loadResults(String query) async {
    final designs = await CustomerService().getRecommendations(query: query, limit: 100);
    if (!mounted || _query != query) return;
    setState(() {
      _error = CustomerService().lastError;
      _results = designs;
      _searching = false;
    });
  }

  Future<void> _record(String query) async {
    await CustomerService().recordSearch(query);
    if (!mounted) return;
    await _loadRecent();
  }

  void _pick(String term) {
    _searchCtrl.text = term;
    FocusScope.of(context).unfocus();
    _onSearch(term, save: true);
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    final designs = searching ? _results : _feed;
    final busy = searching ? _searching && _results.isEmpty : _loading;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              SewAppBar(
                title: 'AI Recommendations',
                subtitle: 'Search any design you have in mind',
                actions: [
                  IconButton(
                    tooltip: 'Saved designs',
                    icon: Icon(Icons.bookmark_border_rounded, color: AppColors.textPrimary),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SavedDesignsScreen())),
                  ),
                ],
              ),
              _buildSearchBar(),
              _buildChips(),
              Expanded(
                child: busy
                    ? Center(child: CircularProgressIndicator(color: AppColors.primaryLight, strokeWidth: 2))
                    : designs.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(32),
                            child: EmptyState(
                              icon: Icons.search_off_rounded,
                              title: _error != null
                                  ? 'Could not load designs'
                                  : searching
                                      ? 'No designs for "$_query"'
                                      : 'No designs to show',
                              subtitle: _error ?? (searching ? 'Try "shalwar kameez" or "frock"' : null),
                            ),
                          )
                        : SingleChildScrollView(
                            // Scrolling the pictures puts the keyboard away.
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                            child: DesignGrid(designs: designs),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: TextField(
        controller: _searchCtrl,
        onChanged: _onSearch,
        onSubmitted: (text) => _onSearch(text, save: true),
        textInputAction: TextInputAction.search,
        style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 13),
        decoration: InputDecoration(
          hintText: 'Search "shalwar kameez", "frock"…',
          prefixIcon: Icon(Icons.search_rounded, color: AppColors.textMuted, size: 20),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: Icon(Icons.close_rounded, color: AppColors.textMuted, size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    _onSearch('');
                  },
                ),
        ),
      ),
    );
  }

  // The latest searches first, then ideas to start from.
  Widget _buildChips() {
    final seen = <String>{};
    final terms = [..._recent, ..._ideas].where((term) => seen.add(term.toLowerCase())).toList();
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(48),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        itemCount: terms.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final term = terms[i];
          final selected = term.toLowerCase() == _query.toLowerCase();
          return GestureDetector(
            onTap: () => _pick(term),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: selected ? AppColors.primary : AppColors.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: selected ? AppColors.primary : AppColors.divider),
              ),
              child: Text(term,
                  style: GoogleFonts.poppins(
                      color: selected ? Colors.white : AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600)),
            ),
          );
        },
      ),
    );
  }
}

// One design: the picture, its price, the tailors for it, and more like it.
class DesignScreen extends StatefulWidget {
  final DesignModel design;
  const DesignScreen({super.key, required this.design});

  @override
  State<DesignScreen> createState() => _DesignScreenState();
}

class _DesignScreenState extends State<DesignScreen> {
  List<DesignModel> _similar = [];
  bool _saved = false;

  DesignModel get design => widget.design;

  @override
  void initState() {
    super.initState();
    _loadSaved();
    _loadSimilar();
    AppRefresh.wishlist.addListener(_loadSaved);
  }

  @override
  void dispose() {
    AppRefresh.wishlist.removeListener(_loadSaved);
    super.dispose();
  }

  Future<void> _loadSaved() async {
    final saved = await CustomerService().getWishlist();
    if (mounted) setState(() => _saved = saved.any((d) => d.id == design.id));
  }

  Future<void> _loadSimilar() async {
    final similar = await CustomerService().getRecommendations(like: design.id, limit: 20);
    if (mounted) setState(() => _similar = similar);
  }

  // Browse Tailors filters by tailor category. General designs have none.
  void _findTailors() {
    final category = design.category == 'General' ? 'All' : design.category;
    Navigator.push(context, MaterialPageRoute(builder: (_) => BrowseTailorsScreen(initialCategory: category)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              SewAppBar(title: design.name),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  children: [
                    GestureDetector(
                      onTap: design.imageUrl == null
                          ? null
                          : () => openDesignPicture(context, design),
                      child: AspectRatio(aspectRatio: 0.75, child: DesignPicture(design: design, radius: 18)),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(design.name,
                                  style: GoogleFonts.poppins(
                                      color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17)),
                              Text('${design.category} · ${designPrice(design)}',
                                  style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
                            ],
                          ),
                        ),
                        SaveDesignButton(design: design, saved: _saved, onChanged: (saved) => setState(() => _saved = saved)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    GradientButton(text: 'Find Tailors for this Design', onTap: _findTailors),
                    if (_similar.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text('More like this',
                          style: GoogleFonts.poppins(
                              color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 14)),
                      const SizedBox(height: 10),
                      DesignGrid(designs: _similar),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
