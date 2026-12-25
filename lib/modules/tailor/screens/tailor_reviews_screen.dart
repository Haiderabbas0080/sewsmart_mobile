import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/models/app_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../services/tailor_service.dart';
import 'order_detail_screen.dart';

// The reviews customers left for the signed-in tailor, opened from the rating.
class TailorReviewsScreen extends StatefulWidget {
  const TailorReviewsScreen({super.key});

  @override
  State<TailorReviewsScreen> createState() => _TailorReviewsScreenState();
}

class _TailorReviewsScreenState extends State<TailorReviewsScreen> {
  List<ReviewModel> _reviews = const [];
  double _rating = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = TailorService();
    final profile = await service.getMyProfile();
    final reviews = await service.getMyReviews();
    final error = service.lastError;
    if (!mounted) return;
    setState(() {
      _reviews = reviews;
      _rating = profile?.rating ?? 0;
      _error = error;
      _loading = false;
    });
  }

  // A review belongs to an order, which has what was made.
  Future<void> _openOrder(ReviewModel review) async {
    final id = review.orderId;
    if (id == null) return;
    final order = await TailorService().getOrder(id);
    if (order == null || !mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: Column(
            children: [
              SewAppBar(
                title: 'Ratings & Reviews',
                subtitle: _loading ? null : '${_reviews.length} ${_reviews.length == 1 ? 'review' : 'reviews'}',
              ),
              Expanded(
                child: _loading
                    ? Center(child: CircularProgressIndicator(color: AppColors.tealLight, strokeWidth: 2))
                    : _reviews.isEmpty
                        ? EmptyState(
                            icon: Icons.star_outline_rounded,
                            title: _error == null ? 'No reviews yet' : 'Could not load your reviews',
                            subtitle: _error ?? 'Customers can review you after their order is delivered',
                          )
                        : RefreshIndicator(
                            color: AppColors.tealLight,
                            backgroundColor: AppColors.card,
                            onRefresh: _load,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                              children: [
                                _buildSummary(),
                                const SizedBox(height: 14),
                                for (final review in _reviews) _buildReview(review),
                              ],
                            ),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The average, and how many gave each number of stars.
  Widget _buildSummary() {
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Column(
            children: [
              Text(_rating > 0 ? _rating.toStringAsFixed(1) : 'New',
                  style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 34)),
              Icon(Icons.star_rounded, color: AppColors.gold, size: 22),
            ],
          ),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              children: [
                for (var stars = 5; stars >= 1; stars--)
                  Builder(builder: (_) {
                    final count = _reviews.where((r) => r.rating.round() == stars).length;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 12,
                            child: Text('$stars', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11)),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: count / _reviews.length,
                                minHeight: 7,
                                color: AppColors.gold,
                                backgroundColor: AppColors.divider,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 26,
                            child: Text('$count',
                                textAlign: TextAlign.right,
                                style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReview(ReviewModel review) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        onTap: review.orderId == null ? null : () => _openOrder(review),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(review.customerName,
                          style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                      Text('${review.orderId ?? ''}  ·  ${formatDate(review.createdAt)}',
                          style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10)),
                    ],
                  ),
                ),
                StarRating(rating: review.rating),
              ],
            ),
            if (review.comment.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(review.comment, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}
