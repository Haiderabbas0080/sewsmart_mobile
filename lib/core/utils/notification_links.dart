import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/app_models.dart';
import '../theme/app_theme.dart';
import 'date_format.dart';

// Where a tapped notification leads. Shared by the customer and tailor
// notification screens.

// The order the notification is about: its order_id, or an order number named
// in its text, for notifications saved before order_id was sent.
String? orderIdOf(NotificationModel n) =>
    n.orderId ?? RegExp(r'ORD-\d+').firstMatch('${n.title} ${n.body}')?.group(0);

bool isChatNotification(NotificationModel n) => n.type == 'chat' || n.type == 'message';

// The other person's name for the chat header: "New message from Sana's
// Couture" or "Sana's Couture sent you a message" -> "Sana's Couture".
String chatContactOf(NotificationModel n) {
  const prefix = 'New message from ';
  if (n.title.startsWith(prefix)) return n.title.substring(prefix.length);
  const suffix = ' sent you a message';
  if (n.body.endsWith(suffix)) return n.body.substring(0, n.body.length - suffix.length);
  return 'Chat';
}

// For a notice with nothing to open (a warning, a broadcast): the whole text,
// which the list cuts to two lines.
void showNotificationDetail(BuildContext context, NotificationModel n) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(n.title, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 16)),
            const SizedBox(height: 4),
            Text(formatDateTime(n.createdAt), style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
            const SizedBox(height: 12),
            Text(n.body, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13, height: 1.5)),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Close', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void showOrderGone(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text('This order could not be opened. Pull down to refresh and try again.', style: GoogleFonts.poppins(fontSize: 12)),
    backgroundColor: AppColors.error,
  ));
}
