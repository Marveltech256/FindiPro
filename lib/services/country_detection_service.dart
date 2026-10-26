import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/config/country_config.dart';
import '../models/country_profile.dart';
import 'location_service.dart';

enum DetectionSource { gps, ipGeo, systemLocale, cachedPreference, fallback }

@immutable
class DetectionSignal {
  final String countryCode;
  final String? countryName;
  final String? city;
  final String? region;
  final String? district;
  final String? neighborhood;
  final DetectionSource source;
  final double confidence;
  final DateTime detectedAt;
  const DetectionSignal(
      {required this.countryCode,
      this.countryName,
      this.city,
      this.region,
      this.district,
      this.neighborhood,
      required this.source,
      required this.confidence,
      required this.detectedAt});
  String get areaLabel => [neighborhood, city, district, region]
      .whereType<String>()
      .where((v) => v.trim().isNotEmpty)
      .toSet()
      .join(', ');
  Map<String, dynamic> toMap() => {
        'country_code': countryCode,
        'country_name': countryName,
        'city': city,
        'region': region,
        'district': district,
        'neighborhood': neighborhood,
        'source': source.name,
        'confidence': confidence,
        'detected_at': detectedAt.toIso8601String()
      };
  factory DetectionSignal.fromMap(Map<String, dynamic> m) => DetectionSignal(
      countryCode: (m['country_code'] ?? '').toString().trim().toUpperCase(),
      countryName: m['country_name']?.toString(),
      city: m['city']?.toString(),
      region: m['region']?.toString(),
      district: m['district']?.toString(),
      neighborhood: m['neighborhood']?.toString(),
      source: DetectionSource.values.firstWhere((s) => s.name == m['source'],
          orElse: () => DetectionSource.cachedPreference),
      confidence: (m['confidence'] as num?)?.toDouble() ?? 0,
      detectedAt: DateTime.tryParse(m['detected_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0));
}

/// GPS wins; IP supplies country context, never service-radius coordinates.
/// Discovery country is independent of the billing/display fallback country.
class CountryDetectionService extends ChangeNotifier {
  static final CountryDetectionService _instance = CountryDetectionService._();
  factory CountryDetectionService() => _instance;
  CountryDetectionService._() : this._withDependencies();
  CountryDetectionService.forTesting(
      {LocationService? locationService,
      http.Client? client,
      Future<List<Placemark>> Function(double, double)? geocode,
      String? Function()? localeCountry,
      DateTime Function()? clock})
      : this._withDependencies(
            locationService: locationService,
            client: client,
            geocode: geocode,
            localeCountry: localeCountry,
            clock: clock);
  CountryDetectionService._withDependencies(
      {LocationService? locationService,
      http.Client? client,
      Future<List<Placemark>> Function(double, double)? geocode,
      String? Function()? localeCountry,
      DateTime Function()? clock})
      : _location = locationService ?? LocationService(),
        _http = client ?? http.Client(),
        _geocode = geocode ?? placemarkFromCoordinates,
        _localeCountry = localeCountry ??
            (() => PlatformDispatcher.instance.locale.countryCode),
        _clock = clock ?? DateTime.now {
    _ready = _loadCache();
  }
  final LocationService _location;
  final http.Client _http;
  final Future<List<Placemark>> Function(double, double) _geocode;
  final String? Function() _localeCountry;
  final DateTime Function() _clock;
  late final Future<void> _ready;
  Future<DetectionSignal>? _pending;
  DetectionSignal? _latest;
  DetectionSignal? _lastGps;
  Position? _position;
  bool _disposed = false;
  bool get isDetecting => _pending != null;
  DetectionSignal? get latestSignal => _latest;
  CountryProfile get detectedCountry =>
      CountryConfig.getCountry(detectedCountryCode);
  String get detectedCountryCode => _latest?.countryCode ?? '';
  String? get detectedCity => _latest?.city;
  String? get detectedRegion => _latest?.region;
  Position? get currentPosition =>
      LocationService.usable(_position, now: _clock()) ? _position : null;
  static String? cleanCode(String? value) {
    final code = value?.trim().toUpperCase();
    return code != null && RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
  }

  bool _recent(DetectionSignal? s, Duration age) {
    if (s == null) return false;
    final elapsed = _clock().difference(s.detectedAt);
    return !elapsed.isNegative && elapsed <= age;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final gpsRaw = prefs.getString('findipro_last_gps_signal');
      if (gpsRaw != null) {
        final gps = DetectionSignal.fromMap(
            Map<String, dynamic>.from(jsonDecode(gpsRaw) as Map));
        if (gps.source == DetectionSource.gps &&
            _recent(gps, const Duration(hours: 24))) {
          _lastGps = gps;
        }
      }
      final raw = prefs.getString('findipro_location_signal_v2');
      if (raw != null) {
        final s = DetectionSignal.fromMap(
            Map<String, dynamic>.from(jsonDecode(raw) as Map));
        if (cleanCode(s.countryCode) != null &&
            _recent(s, const Duration(hours: 24))) {
          _latest = s;
        }
      } else {
        final code =
            cleanCode(prefs.getString('findipro_detected_country_code'));
        final at = DateTime.tryParse(
            prefs.getString('findipro_detected_at_timestamp') ?? '');
        if (code != null && at != null) {
          final s = DetectionSignal(
              countryCode: code,
              source: DetectionSource.cachedPreference,
              confidence: 0.4,
              detectedAt: at);
          if (_recent(s, const Duration(hours: 24))) _latest = s;
        }
      }
    } catch (_) {/* Corrupt cache cannot choose a market. */}
    _notify();
  }

  Future<DetectionSignal> detectCountry(
      {bool forceRefresh = false, bool requestPermission = true}) {
    if (_pending != null) return _pending!;
    _pending = _detect(forceRefresh, requestPermission).whenComplete(() {
      _pending = null;
      _notify();
    });
    _notify();
    return _pending!;
  }

  Future<DetectionSignal> _detect(
      bool forceRefresh, bool requestPermission) async {
    await _ready;
    if (!forceRefresh && _recent(_latest, const Duration(minutes: 5))) {
      return _latest!;
    }
    _position = null;
    final position = await _location.getCurrentLocation(
        forceRefresh: forceRefresh, requestPermission: requestPermission);
    if (position != null) {
      final gps = await describePosition(position);
      if (gps != null) {
        _position = position;
        return _apply(gps);
      }
    }
    final ip = await _detectIp();
    // VPN/roaming IP cannot override recent GPS evidence. Without that evidence,
    // IP is tentative country context, never proof of exact proximity.
    if (ip != null &&
        !(_lastGps != null &&
            _recent(_lastGps, const Duration(hours: 6)) &&
            ip.countryCode != _lastGps!.countryCode)) {
      return _apply(ip);
    }
    if (_recent(_latest, const Duration(hours: 24))) return _latest!;
    final locale = cleanCode(_localeCountry());
    if (locale != null && CountryConfig.isSupported(locale)) {
      return _apply(DetectionSignal(
          countryCode: locale,
          source: DetectionSource.systemLocale,
          confidence: 0.3,
          detectedAt: _clock()));
    }
    return _apply(DetectionSignal(
        countryCode: '',
        source: DetectionSource.fallback,
        confidence: 0,
        detectedAt: _clock()));
  }

  /// Describe a captured provider base without moving the saved business base.
  Future<DetectionSignal?> describePosition(Position position) async {
    if (!LocationService.usable(position, now: _clock())) return null;
    try {
      final places = await _geocode(position.latitude, position.longitude)
          .timeout(const Duration(seconds: 4));
      for (final place in places) {
        final code = cleanCode(place.isoCountryCode);
        if (code == null) continue;
        String? text(String? v) =>
            v?.trim().isNotEmpty == true ? v!.trim() : null;
        return DetectionSignal(
            countryCode: code,
            countryName: text(place.country),
            neighborhood: text(place.subLocality),
            city: text(place.locality) ?? text(place.subAdministrativeArea),
            region: text(place.administrativeArea),
            district: text(place.subAdministrativeArea),
            source: DetectionSource.gps,
            confidence: 0.95,
            detectedAt: _clock());
      }
    } catch (_) {/* Rural/offline geocoding may be unavailable. */}
    return null;
  }

  Future<DetectionSignal?> _detectIp() async {
    try {
      final res = await _http
          .get(Uri.parse('https://ipapi.co/json/'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return null;
      final m = jsonDecode(res.body);
      if (m is! Map || m['error'] == true) return null;
      final code = cleanCode(m['country_code']?.toString());
      if (code == null) return null;
      return DetectionSignal(
          countryCode: code,
          countryName: m['country_name']?.toString(),
          city: m['city']?.toString(),
          region: m['region']?.toString(),
          source: DetectionSource.ipGeo,
          confidence: 0.6,
          detectedAt: _clock());
    } catch (_) {
      return null;
    }
  }

  Future<DetectionSignal> _apply(DetectionSignal s) async {
    _latest = s;
    if (s.source == DetectionSource.gps) _lastGps = s;
    _notify();
    try {
      final prefs = await SharedPreferences.getInstance();
      // Precise customer coordinates are not persisted.
      await prefs.setString(
          'findipro_location_signal_v2', jsonEncode(s.toMap()));
      if (s.source == DetectionSource.gps) {
        await prefs.setString(
            'findipro_last_gps_signal', jsonEncode(s.toMap()));
      }
    } catch (_) {}
    return s;
  }

  @override
  void dispose() {
    _disposed = true;
    _http.close();
    super.dispose();
  }
}
