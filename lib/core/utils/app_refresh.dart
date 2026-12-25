import 'package:flutter/foundation.dart';

// Tells open screens that orders, saved designs or chats changed, so they load
// their data again.
//
// The bottom navigation keeps every tab alive in an IndexedStack. A tab that
// loads its list once in initState would otherwise keep showing old data after
// an order is placed, accepted or delivered on another screen.
class AppRefresh {
  AppRefresh._();

  static final ValueNotifier<int> orders = ValueNotifier<int>(0);

  static void ordersChanged() => orders.value++;

  // A design or a tailor was saved, or removed from the saved ones.
  static final ValueNotifier<int> wishlist = ValueNotifier<int>(0);

  static void wishlistChanged() => wishlist.value++;

  // A chat got a new message or was read, so the chat lists' last messages and
  // new-message counts change.
  static final ValueNotifier<int> chats = ValueNotifier<int>(0);

  static void chatsChanged() => chats.value++;

  // The signed-in user's name or photo changed.
  static final ValueNotifier<int> profile = ValueNotifier<int>(0);

  static void profileChanged() => profile.value++;
}
