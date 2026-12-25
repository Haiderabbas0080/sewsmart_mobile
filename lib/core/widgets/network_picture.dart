import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';

// A picture from the API, such as an uploaded portfolio sample, a chat photo
// or a design picture. The placeholder shows while it loads and when there is
// no picture or it cannot be loaded, such as a demo item without one.
class NetworkPicture extends StatelessWidget {
  final String? url;
  final double radius;
  final BoxFit fit;
  final Widget? placeholder;
  const NetworkPicture({
    super.key,
    required this.url,
    this.radius = 12,
    this.fit = BoxFit.cover,
    this.placeholder,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = placeholder ??
        Container(
          color: AppColors.card,
          child: Center(child: Icon(Icons.image_outlined, color: AppColors.textMuted, size: 28)),
        );
    final link = url;
    final (address, headers) = ApiClient().picture(link ?? '');
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: link == null || link.isEmpty
          ? fallback
          : Image.network(
              address,
              headers: headers,
              fit: fit,
              width: double.infinity,
              height: double.infinity,
              // In the browser, a picture the canvas cannot read is shown as a
              // plain web image instead.
              webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        fallback,
                        const Center(
                          child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                      ],
                    ),
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

// Shows a picture over the whole screen. Pinch or scroll to zoom.
void showPictureViewer(BuildContext context, String url, {String? title}) {
  final (address, headers) = ApiClient().picture(url);
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: title == null ? null : Text(title),
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.network(
            address,
            headers: headers,
            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
          ),
        ),
      ),
    ),
  ));
}
