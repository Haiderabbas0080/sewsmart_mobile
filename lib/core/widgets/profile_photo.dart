import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/upload_picker.dart';
import '../theme/app_theme.dart';
import '../utils/app_refresh.dart';

// Lets the signed-in customer or tailor take or choose a profile photo, or
// remove the one they have. [busy] is called as the upload starts and ends.
Future<void> changeProfilePhoto(BuildContext context, {required ValueChanged<bool> busy}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text, Color color) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text, style: GoogleFonts.poppins()), backgroundColor: color));

  Widget choice(BuildContext ctx, String value, IconData icon, String label, {Color? color}) => ListTile(
        leading: Icon(icon, color: color ?? AppColors.primaryLight),
        title: Text(label, style: GoogleFonts.poppins(color: color ?? AppColors.textPrimary, fontSize: 14)),
        onTap: () => Navigator.pop(ctx, value),
      );

  final hasPhoto = (AuthService().currentUser?.avatar ?? '').isNotEmpty;
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (UploadPicker.hasCamera) choice(ctx, 'camera', Icons.photo_camera_rounded, 'Take a photo'),
          choice(ctx, 'gallery', Icons.photo_library_rounded, 'Choose a photo'),
          if (hasPhoto) choice(ctx, 'remove', Icons.delete_outline_rounded, 'Remove photo', color: AppColors.error),
        ],
      ),
    ),
  );
  if (action == null) return;

  UploadFile? picture;
  if (action != 'remove') {
    try {
      picture = await UploadPicker.pickPhoto(camera: action == 'camera');
    } on UploadProblem catch (problem) {
      say(problem.message, AppColors.error);
      return;
    }
    if (picture == null) return;
  }

  busy(true);
  final result = picture == null ? await AuthService().removeAvatar() : await AuthService().updateAvatar(picture);
  busy(false);
  if (result.success) {
    AppRefresh.profileChanged();
    say(picture == null ? 'Photo removed' : 'Profile photo updated', AppColors.success);
  } else {
    say(result.error ?? 'Could not change the photo', AppColors.error);
  }
}
