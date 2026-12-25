import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/try_on_controller.dart';

// The previews over the whole screen, one cut per page. Swipe for the next
// cut, pinch to look closer.
class TryOnViewer extends StatefulWidget {
  final List<TryOnCard> cards;
  final int initial;
  final void Function(TryOnCard card) onShare;
  const TryOnViewer({super.key, required this.cards, required this.initial, required this.onShare});

  @override
  State<TryOnViewer> createState() => _TryOnViewerState();
}

class _TryOnViewerState extends State<TryOnViewer> {
  late final PageController _pages = PageController(initialPage: widget.initial);
  final _zoom = TransformationController();
  late int _index = widget.initial;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    // While zoomed in, a drag moves the picture and not the page.
    _zoom.addListener(() {
      final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _go(int index) => _pages.animateToPage(index, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final card = widget.cards[_index];
    final last = widget.cards.length - 1;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(card.style.label, style: GoogleFonts.poppins(color: Colors.white, fontSize: 16)),
        actions: [
          IconButton(tooltip: 'Send to tailor', icon: const Icon(Icons.send_rounded), onPressed: () => widget.onShare(card)),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView.builder(
              controller: _pages,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: widget.cards.length,
              onPageChanged: (index) {
                _zoom.value = Matrix4.identity();
                setState(() => _index = index);
              },
              itemBuilder: (_, index) => InteractiveViewer(
                transformationController: index == _index ? _zoom : null,
                maxScale: 5,
                child: Center(child: Image.memory(widget.cards[index].image!, fit: BoxFit.contain)),
              ),
            ),
          ),
          if (last > 0)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                tooltip: 'Previous cut',
                color: Colors.white,
                disabledColor: Colors.white24,
                onPressed: _index == 0 ? null : () => _go(_index - 1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text('${_index + 1} of ${last + 1}', style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12)),
              IconButton(
                tooltip: 'Next cut',
                color: Colors.white,
                disabledColor: Colors.white24,
                onPressed: _index == last ? null : () => _go(_index + 1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(
              'AI preview. Confirm fit, print placement and stitching details with your tailor.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(color: Colors.white70, fontSize: 11),
            ),
          ),
        ]),
      ),
    );
  }
}
