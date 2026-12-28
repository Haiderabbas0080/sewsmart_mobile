import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/models/app_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/widgets/network_picture.dart';
import '../screens/customer_ai_recommendations_screen.dart';
import '../services/customer_service.dart';

// Rs 4,500 – 8,000
String designPrice(DesignModel design) {
  String money(double value) =>
      value.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return 'Rs ${money(design.priceMin)} – ${money(design.priceMax)}';
}

void openDesignPicture(BuildContext context, DesignModel design) =>
    showPictureViewer(context, design.imageUrl!, title: design.name);

// The picture of a design, or its name on a plain tile when it has none.
class DesignPicture extends StatelessWidget {
  final DesignModel design;
  final double radius;
  const DesignPicture({super.key, required this.design, this.radius = 14});

  @override
  Widget build(BuildContext context) {
    return NetworkPicture(
      url: design.imageUrl,
      radius: radius,
      placeholder: Container(
        color: AppColors.card,
        alignment: Alignment.center,
        child: Icon(Icons.checkroom_rounded, color: AppColors.textMuted, size: 44),
      ),
    );
  }
}

// Saves a design to the wishlist, or takes it out again.
class SaveDesignButton extends StatelessWidget {
  final DesignModel design;
  final bool saved;
  final ValueChanged<bool> onChanged;
  const SaveDesignButton({super.key, required this.design, required this.saved, required this.onChanged});

  Future<void> _toggle(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final wanted = !saved;
    final ok = wanted
        ? await CustomerService().addToWishlist(design.id)
        : await CustomerService().removeFromWishlist(design.id);
    if (ok) {
      if (context.mounted) onChanged(wanted);
      AppRefresh.wishlistChanged();
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
          !ok
              ? 'Could not update your saved designs'
              : wanted
                  ? '${design.name} saved'
                  : '${design.name} removed',
          style: GoogleFonts.poppins(),
        ),
        backgroundColor: ok ? AppColors.success : AppColors.error,
        duration: const Duration(seconds: 2),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: saved ? 'Remove ${design.name} from saved' : 'Save ${design.name}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _toggle(context),
        child: Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
          child: Icon(saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: saved ? const Color(0xFFFF5C7A) : Colors.white, size: 19),
        ),
      ),
    );
  }
}

// Pictures in two columns of uneven heights, as on a pin board.
class DesignGrid extends StatefulWidget {
  final List<DesignModel> designs;
  const DesignGrid({super.key, required this.designs});

  @override
  State<DesignGrid> createState() => _DesignGridState();
}

class _DesignGridState extends State<DesignGrid> {
  static const _shapes = [0.68, 0.82, 0.75];
  Set<String> _saved = {};

  @override
  void initState() {
    super.initState();
    _loadSaved();
    AppRefresh.wishlist.addListener(_loadSaved);
  }

  @override
  void dispose() {
    AppRefresh.wishlist.removeListener(_loadSaved);
    super.dispose();
  }

  Future<void> _loadSaved() async {
    final saved = await CustomerService().getWishlist();
    if (mounted) setState(() => _saved = {for (final d in saved) d.id});
  }

  @override
  Widget build(BuildContext context) {
    Widget column(int first) => Expanded(
          child: Column(
            children: [
              for (var i = first; i < widget.designs.length; i += 2) _tile(widget.designs[i], _shapes[i % _shapes.length]),
            ],
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [column(0), const SizedBox(width: 10), column(1)],
    );
  }

  Widget _tile(DesignModel design, double shape) {
    return Padding(
      key: ValueKey(design.id),
      padding: const EdgeInsets.only(bottom: 12),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          FocusScope.of(context).unfocus();
          Navigator.push(context, MaterialPageRoute(builder: (_) => DesignScreen(design: design)));
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                AspectRatio(aspectRatio: shape, child: DesignPicture(design: design)),
                Positioned(
                  top: 8,
                  right: 8,
                  child: SaveDesignButton(
                    design: design,
                    saved: _saved.contains(design.id),
                    onChanged: (saved) => setState(() => saved ? _saved.add(design.id) : _saved.remove(design.id)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(design.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 12)),
            Text(designPrice(design),
                style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
