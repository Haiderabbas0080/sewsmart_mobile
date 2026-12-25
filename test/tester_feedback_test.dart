import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:sewsmart_mobile/core/models/app_models.dart';
import 'package:sewsmart_mobile/core/services/location_service.dart';
import 'package:sewsmart_mobile/core/utils/tailor_search.dart';
import 'package:sewsmart_mobile/modules/tailor/screens/tailor_earnings_lists.dart';

TailorModel tailor(String id, String name, String city, String category, List<String> specialties) =>
    TailorModel.fromJson({
      'id': id, 'name': name, 'city': city, 'category': category, 'specialties': specialties,
      'avatar': '', 'bio': '', 'rating': 4, 'review_count': 0, 'total_orders': 0, 'price_from': 1000,
      'is_verified': true, 'portfolio': const [], 'experience_years': 1,
    });

void main() {
  final all = [
    tailor('T1', 'Ali Stitching', 'Lahore', 'Casual', ['Shirts']),
    tailor('T2', 'Farah Fashion', 'Multan', 'Casual', ['Kids', 'Uniforms']),
    tailor('T3', "Sana's Couture", 'Lahore', 'Bridal', ['Lehenga']),
    tailor('T4', 'Mehak Boutique', 'Islamabad', 'Eastern', ['Lawn']),
    tailor('T5', 'Noor Tailors', 'Sialkot', 'Eastern', ['Lawn']),
  ];
  List<String> ids(String query, [String category = 'All']) =>
      searchTailors(all, query: query, category: category).map((t) => t.id).toList();

  test('search matches the start of words, names first', () {
    expect(ids('s'), ['T3', 'T1', 'T5']);
    expect(ids('sana'), ['T3']);
    expect(ids('ana'), isEmpty);
    expect(ids('  '), ['T1', 'T2', 'T3', 'T4', 'T5']);
  });

  test('Kids tailors are in the Children category', () {
    expect(ids('', 'Children'), ['T2']);
    expect(ids('', 'Bridal'), ['T3']);
  });

  test('a place gives the area and the city', () {
    final android = CurrentPlace.from(const Placemark(locality: 'Lahore', subLocality: 'Gulberg III'), 31.51, 74.34);
    expect((android.area, android.city), ('Gulberg III', 'Lahore'));
    final ios = CurrentPlace.from(const Placemark(locality: 'Gulberg', thoroughfare: 'Liberty Market'), 31.51, 74.34);
    expect((ios.area, ios.city), ('Liberty Market, Gulberg', 'Lahore'));
    final town = CurrentPlace.from(const Placemark(locality: 'Muridke', thoroughfare: 'Grand Trunk Road'), 31.802, 74.255);
    expect((town.area, town.city), ('Grand Trunk Road', 'Muridke'));
    final village = CurrentPlace.from(const Placemark(locality: '', subAdministrativeArea: 'Kasur'), 31.0, 74.6);
    expect((village.area, village.city), ('', 'Kasur'));
  });

  test('a message keeps the order it is about', () {
    final json = {
      'id': 'M1', 'sender_id': 'C001', 'receiver_id': 'T001', 'text': 'Hi', 'type': 'text',
      'created_at': '2026-12-26T10:00:00.000Z',
    };
    expect(MessageModel.fromJson({...json, 'order_id': null}).orderId, isNull);
    expect(MessageModel.fromJson({...json, 'order_id': 'ORD-1'}).orderId, 'ORD-1');
  });

  test('repeat customers have more than one paid order', () {
    OrderModel order(String id, String customer, {String status = 'completed', String payment = 'paid'}) =>
        OrderModel.fromJson({
          'id': id, 'customer_id': customer, 'tailor_id': 'T1', 'customer_name': customer, 'tailor_name': 'Sana',
          'garment_type': 'Lehenga', 'status': status, 'payment_status': payment, 'amount': 1000, 'measurements': '',
          'created_at': '2026-12-0${id}T00:00:00.000Z', 'delivery_date': '2026-12-20T00:00:00.000Z',
        });
    final repeat = repeatCustomers([
      order('1', 'Ayesha'),
      order('2', 'Ayesha', status: 'inProgress'),
      order('3', 'Bilal'),
      order('4', 'Bilal', status: 'cancelled', payment: 'refunded'),
      order('5', 'Hina'), order('6', 'Hina'), order('7', 'Hina'),
      order('8', 'Zara', payment: 'unpaid'), order('9', 'Zara'),
    ]);
    expect(repeat.map((c) => c.name), ['Hina', 'Ayesha']);
    expect(repeat.last.orders.map((o) => o.id), ['2', '1']);
  });

  test('a stream has several pinned items, or one from an older server', () {
    LiveStream stream(Map<String, dynamic> pins) => LiveStream.fromJson({
          'id': 'L1', 'tailor_id': 'T1', 'title': 'Live', 'category': 'Bridal Work', 'status': 'live',
          'started_at': '2026-12-26T00:00:00.000Z', ...pins,
        });
    final one = {'id': 'G1', 'garment': 'Lehenga', 'price': 18500};
    expect(stream({'pinned_garments': [{...one, 'id': 'G2'}, one]}).pinned.map((g) => g.id), ['G2', 'G1']);
    expect(stream({'pinned_garment': one}).pinned.single.garment, 'Lehenga');
    expect(stream({'pinned_garment': null}).pinned, isEmpty);
  });
}
