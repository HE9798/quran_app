import 'dart:convert';

import 'package:flutter/widgets.dart' show Locale;
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../qibla/qibla_math.dart';

class UserLocation {
  const UserLocation({
    required this.lat,
    required this.lng,
    required this.city,
    required this.country,
    required this.countryCode,
    this.cityAr = '',
    this.countryAr = '',
  });

  /// Saved when the phone could not name the place.
  static const unnamed = 'Your location';

  final double lat;
  final double lng;
  final String city; //        "Cairo"
  final String country; //     "Egypt"
  final String countryCode; // "EG" (may be empty if the lookup failed)
  final String cityAr; //      "القاهرة" (empty if not looked up in Arabic)
  final String countryAr; //   "مصر"

  /// The place name in the app's language.
  String cityFor(bool arabic) {
    if (city == unnamed) return arabic ? 'موقعك' : unnamed;
    return arabic && cityAr.isNotEmpty ? cityAr : city;
  }

  String labelFor(bool arabic) {
    final c = cityFor(arabic);
    final n = arabic && countryAr.isNotEmpty ? countryAr : country;
    return n.isEmpty ? c : (arabic ? '$c، $n' : '$c, $n');
  }

  bool sameNames(UserLocation other) =>
      city == other.city && cityAr == other.cityAr &&
      country == other.country && countryAr == other.countryAr;

  double distanceKmTo(UserLocation other) =>
      distanceKm(lat, lng, other.lat, other.lng);

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lng': lng,
        'city': city,
        'country': country,
        'cc': countryCode,
        'cityAr': cityAr,
        'countryAr': countryAr,
      };

  factory UserLocation.fromJson(Map<String, dynamic> json) => UserLocation(
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        city: (json['city'] ?? '') as String,
        country: (json['country'] ?? '') as String,
        countryCode: (json['cc'] ?? '') as String,
        cityAr: (json['cityAr'] ?? '') as String,
        countryAr: (json['countryAr'] ?? '') as String,
      );
}

enum LocationProblem { serviceOff, denied, deniedForever, unavailable }

class LocationException implements Exception {
  const LocationException(this.problem);
  final LocationProblem problem;

  @override
  String toString() => 'LocationException($problem)';
}

/// Finds where the phone is, and remembers the last place.
class LocationService {
  LocationService._();
  static final instance = LocationService._();

  static const _key = 'location_v1';

  /// The last place we found, or null on the very first launch.
  Future<UserLocation?> cached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return null;
      return UserLocation.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Asks for permission when needed, reads the GPS/network position and
  /// turns it into a city name. Throws [LocationException].
  Future<UserLocation> detect() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(LocationProblem.serviceOff);
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationException(LocationProblem.denied);
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(LocationProblem.deniedForever);
    }

    Position position;
    try {
      // City-level accuracy is plenty for prayer times and saves battery.
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } catch (_) {
      final last = await Geolocator.getLastKnownPosition();
      if (last == null) {
        throw const LocationException(LocationProblem.unavailable);
      }
      position = last;
    }

    // the name in English and in Arabic, so it follows the app's language
    final en = await _name(position, const Locale('en'));
    final ar = await _name(position, const Locale('ar'));
    var city = en?.$1 ?? ar?.$1 ?? '';
    if (city.isEmpty) city = UserLocation.unnamed;

    var location = UserLocation(
      lat: position.latitude,
      lng: position.longitude,
      city: city,
      country: en?.$2 ?? ar?.$2 ?? '',
      countryCode: en?.$3 ?? ar?.$3 ?? '',
      cityAr: ar?.$1 ?? '',
      countryAr: ar?.$2 ?? '',
    );
    // No names (no internet for the lookup): still the same place as last
    // time, so keep its names and country. The country picks the prayer
    // calculation method; without it the times would be off by minutes.
    if (location.countryCode.isEmpty) {
      final saved = await cached();
      if (saved != null &&
          saved.countryCode.isNotEmpty &&
          saved.distanceKmTo(location) < 50) {
        location = UserLocation(
          lat: location.lat,
          lng: location.lng,
          city: saved.city,
          country: saved.country,
          countryCode: saved.countryCode,
          cityAr: saved.cityAr,
          countryAr: saved.countryAr,
        );
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(location.toJson()));
    } catch (_) {}
    return location;
  }

  /// (city, country, country code) of [position] in [locale], or null.
  /// No name is not a problem: the times only need the coordinates.
  Future<(String, String, String)?> _name(Position position, Locale locale) async {
    try {
      final places = await Geocoding(locale: locale)
          .placemarkFromCoordinates(position.latitude, position.longitude)
          .timeout(const Duration(seconds: 8));
      if (places.isEmpty) return null;
      final p = places.first;
      final city = _firstNotEmpty([
        p.locality,
        p.subAdministrativeArea,
        p.administrativeArea,
      ]);
      if (city.isEmpty) return null;
      return (city, (p.country ?? '').trim(), (p.isoCountryCode ?? '').toUpperCase());
    } catch (_) {
      return null;
    }
  }

  /// Opens the phone's settings so the user can switch on what is missing.
  Future<void> openSettings(LocationProblem problem) async {
    if (problem == LocationProblem.serviceOff) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  static String _firstNotEmpty(List<String?> values) {
    for (final v in values) {
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }
}
