import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

// The area and city a phone is in, for the address form. The position itself
// is not saved or sent to SewSmart.
class CurrentPlace {
  final String area, city;
  const CurrentPlace({required this.area, required this.city});

  // The centres of the big cities. An iPhone can name a part of one as the
  // city, such as Gulberg, and leave Lahore out of the address altogether.
  static const _bigCities = {
    'Karachi': (24.8607, 67.0011),
    'Lahore': (31.5204, 74.3587),
    'Islamabad': (33.6938, 73.0652),
    'Rawalpindi': (33.5651, 73.0169),
    'Faisalabad': (31.4504, 73.1350),
    'Multan': (30.1575, 71.5249),
    'Peshawar': (34.0151, 71.5249),
    'Quetta': (30.1798, 66.9750),
    'Gujranwala': (32.1877, 74.1945),
    'Sialkot': (32.4945, 74.5229),
    'Hyderabad': (25.3960, 68.3578),
  };
  static const _cityRadius = 20000.0; // metres

  static String? _bigCityAt(double latitude, double longitude) {
    String? nearest;
    var shortest = _cityRadius;
    for (final MapEntry(key: name, value: (lat, lng)) in _bigCities.entries) {
      final distance = Geolocator.distanceBetween(latitude, longitude, lat, lng);
      if (distance < shortest) (nearest, shortest) = (name, distance);
    }
    return nearest;
  }

  // The names the phone found at a position. The area can be missing, and a
  // road is the next best then.
  factory CurrentPlace.from(Placemark place, double latitude, double longitude) {
    String first(List<String?> values) =>
        values.map((value) => (value ?? '').trim()).firstWhere((value) => value.isNotEmpty, orElse: () => '');
    final locality = first([place.locality]);
    final city = _bigCities.containsKey(locality)
        ? locality
        : _bigCityAt(latitude, longitude) ??
            first([locality, place.subAdministrativeArea, place.administrativeArea]);
    final area = {first([place.subLocality, place.thoroughfare]), locality}
        .where((part) => part.isNotEmpty && part != city)
        .join(', ');
    return CurrentPlace(area: area, city: city);
  }
}

class LocationProblem implements Exception {
  final String message;
  // Set when only the phone's settings can fix it.
  final Future<bool> Function()? openSettings;
  const LocationProblem(this.message, {this.openSettings});
}

class LocationService {
  // The phone's own address lookup is used, which browsers do not have.
  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  // Asks for the location permission when needed. Throws a LocationProblem.
  static Future<CurrentPlace> currentPlace() async {
    const notFound = LocationProblem('Could not find your location. Type the address instead.');
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const LocationProblem('Location is turned off on this phone', openSettings: Geolocator.openLocationSettings);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.deniedForever) {
        throw const LocationProblem(
          'SewSmart is not allowed to use your location',
          openSettings: Geolocator.openAppSettings,
        );
      }
      if (permission == LocationPermission.denied) {
        throw const LocationProblem('Allow the location to fill in your area, or type the address');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      final places = await Geocoding()
          .placemarkFromCoordinates(position.latitude, position.longitude)
          .timeout(const Duration(seconds: 15));
      final place = places.isEmpty ? null : CurrentPlace.from(places.first, position.latitude, position.longitude);
      if (place == null || (place.city.isEmpty && place.area.isEmpty)) throw notFound;
      return place;
    } on LocationProblem {
      rethrow;
    } catch (_) {
      // No signal in time, or no internet for the address lookup.
      throw notFound;
    }
  }
}
