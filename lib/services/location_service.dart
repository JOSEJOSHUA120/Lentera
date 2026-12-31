import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_log.dart';

// ──────────────────────────────────────────────────────────────────────────────
//  ENUM & EXCEPTION
// ──────────────────────────────────────────────────────────────────────────────

enum LocationFailure {
  denied,
  deniedForever,
  serviceOff,
  timeout,
  networkError,
  failed,
}

class LocationException implements Exception {
  const LocationException(this.failure, [this.message]);
  final LocationFailure failure;
  final String? message;

  @override
  String toString() =>
      'LocationException(${failure.name}${message != null ? ': $message' : ''})';
}

// ──────────────────────────────────────────────────────────────────────────────
//  DATA MODELS
// ──────────────────────────────────────────────────────────────────────────────

/// Koordinat GPS mentah beserta metadata akurasi dan kesegaran data.
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.timestamp,
    this.isFromCache = false,
    this.isApproximateIp = false,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime timestamp;
  final bool isFromCache;
  final bool isApproximateIp;

  /// Usia pembacaan lokasi dari sekarang.
  Duration get age => DateTime.now().difference(timestamp);

  /// Apakah fix ini sudah terlalu tua (> 2 menit) atau berasal dari fallback.
  bool get isStale => isFromCache || age > const Duration(minutes: 2);

  LocationFix copyWith({bool? isFromCache, bool? isApproximateIp}) =>
      LocationFix(
        latitude: latitude,
        longitude: longitude,
        accuracyMeters: accuracyMeters,
        timestamp: timestamp,
        isFromCache: isFromCache ?? this.isFromCache,
        isApproximateIp: isApproximateIp ?? this.isApproximateIp,
      );

  Map<String, dynamic> toJson() => {
        'lat': latitude,
        'lon': longitude,
        'acc': accuracyMeters,
        'ts': timestamp.millisecondsSinceEpoch,
        'cached': isFromCache,
        'ip': isApproximateIp,
      };

  factory LocationFix.fromJson(Map<String, dynamic> json) => LocationFix(
        latitude: (json['lat'] as num).toDouble(),
        longitude: (json['lon'] as num).toDouble(),
        accuracyMeters: (json['acc'] as num).toDouble(),
        timestamp:
            DateTime.fromMillisecondsSinceEpoch((json['ts'] as num).toInt()),
        isFromCache: json['cached'] as bool? ?? false,
        isApproximateIp: json['ip'] as bool? ?? false,
      );
}

/// Tempat atau landmark terdekat dari posisi pengguna.
class NearbyPlace {
  const NearbyPlace({
    required this.name,
    required this.distanceMeters,
    required this.direction,
  });

  final String name;
  final int distanceMeters;
  final String direction;

  String toSpokenString() {
    if (distanceMeters < 10) {
      return '$name tepat di dekat Anda';
    }
    return '$name sekitar $distanceMeters meter di arah $direction';
  }
}

/// Informasi tempat hasil reverse geocoding + landmark terdekat.
class PlaceInfo {
  const PlaceInfo({
    this.building,
    this.road,
    this.subDistrict,
    this.city,
    this.province,
    this.country,
    this.displayName,
    this.nearbyPlaces = const [],
    required this.timestamp,
  });

  /// Nama gedung / kompleks (bila tersedia).
  final String? building;

  /// Nama jalan atau lingkungan terdekat.
  final String? road;

  /// Kelurahan / desa / kecamatan.
  final String? subDistrict;

  /// Kota / kabupaten.
  final String? city;

  /// Provinsi.
  final String? province;

  /// Negara.
  final String? country;

  /// Alamat lengkap dari API.
  final String? displayName;

  /// Landmark/POI terdekat (dari Overpass OpenStreetMap).
  final List<NearbyPlace> nearbyPlaces;

  /// Kapan data ini diperoleh.
  final DateTime timestamp;

  bool get isEmpty =>
      _isBlank(building) &&
      _isBlank(road) &&
      _isBlank(subDistrict) &&
      _isBlank(city) &&
      _isBlank(province) &&
      nearbyPlaces.isEmpty;

  static bool _isBlank(String? s) => s == null || s.trim().isEmpty;

  /// Format ringkas siap-baca untuk TTS dengan deduplikasi antarbagian.
  String toSpokenString() {
    final candidates = [
      building,
      road,
      subDistrict,
      city,
      province,
      country,
    ];
    final parts = <String>[];
    final seen = <String>{};
    for (final raw in candidates) {
      if (_isBlank(raw)) continue;
      for (final segment in raw!.split(',')) {
        final s = segment.trim();
        if (s.isEmpty) continue;
        if (seen.add(s.toLowerCase())) {
          parts.add(s);
        }
      }
    }
    if (parts.isNotEmpty) return parts.join(', ');
    if (!_isBlank(displayName)) return displayName!.trim();
    return 'Lokasi tidak diketahui';
  }

  /// Kalimat landmark terdekat untuk TTS (kosong bila tidak ditemukan).
  String nearbySpokenString() {
    if (nearbyPlaces.isEmpty) return '';
    if (nearbyPlaces.length == 1) {
      return 'Di sekitar Anda ada ${nearbyPlaces.first.toSpokenString()}.';
    }
    return 'Di sekitar Anda ada ${nearbyPlaces[0].toSpokenString()}, '
        'dan ${nearbyPlaces[1].toSpokenString()}.';
  }

  /// Nama singkat (kelurahan/kecamatan/kota) untuk label cuaca.
  String get shortName {
    if (!_isBlank(subDistrict)) {
      return subDistrict!.split(',').first.trim();
    }
    if (!_isBlank(city)) return city!.trim();
    if (!_isBlank(province)) return province!.trim();
    return 'lokasi Anda';
  }

  Map<String, dynamic> toJson() => {
        'building': building,
        'road': road,
        'subDistrict': subDistrict,
        'city': city,
        'province': province,
        'country': country,
        'displayName': displayName,
        'ts': timestamp.millisecondsSinceEpoch,
      };

  factory PlaceInfo.fromJson(Map<String, dynamic> json) => PlaceInfo(
        building: json['building'] as String?,
        road: json['road'] as String?,
        subDistrict: json['subDistrict'] as String?,
        city: json['city'] as String?,
        province: json['province'] as String?,
        country: json['country'] as String?,
        displayName: json['displayName'] as String?,
        timestamp:
            DateTime.fromMillisecondsSinceEpoch((json['ts'] as num).toInt()),
      );
}

/// Hasil lengkap lokasi (koordinat + informasi tempat).
class LocationResult {
  const LocationResult({
    required this.fix,
    this.place,
    this.isFromCache = false,
  });

  final LocationFix fix;
  final PlaceInfo? place;
  final bool isFromCache;
}

// ──────────────────────────────────────────────────────────────────────────────
//  ABSTRACT INTERFACE (agar bisa di-mock di test)
// ──────────────────────────────────────────────────────────────────────────────

abstract class LocationProvider {
  /// Ambil koordinat GPS terkini. Set [forceRefresh] = true untuk permintaan
  /// lokasi eksplisit agar tidak memakai cache lama.
  Future<LocationFix> currentFix({bool forceRefresh = false});

  /// Reverse geocoding dari koordinat ke nama tempat & landmark terdekat.
  Future<PlaceInfo?> placeName(LocationFix fix, {bool forceRefresh = false});
}

/// Penyimpanan cache lokasi lokal (untuk mode offline).
abstract class LocationCacheStore {
  Future<void> saveFix(LocationFix fix);
  Future<LocationFix?> loadFix();
  Future<void> savePlace(LocationFix fix, PlaceInfo place);
  Future<({LocationFix fix, PlaceInfo place})?> loadPlace();
}

class SharedPrefsLocationCacheStore implements LocationCacheStore {
  static const _fixKey = 'lentera_last_fix_v1';
  static const _placeKey = 'lentera_last_place_v1';
  static const _placeFixKey = 'lentera_last_place_fix_v1';

  @override
  Future<void> saveFix(LocationFix fix) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_fixKey, jsonEncode(fix.toJson()));
  }

  @override
  Future<LocationFix?> loadFix() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_fixKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return LocationFix.fromJson(json).copyWith(isFromCache: true);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> savePlace(LocationFix fix, PlaceInfo place) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_placeKey, jsonEncode(place.toJson()));
    await prefs.setString(_placeFixKey, jsonEncode(fix.toJson()));
  }

  @override
  Future<({LocationFix fix, PlaceInfo place})?> loadPlace() async {
    final prefs = await SharedPreferences.getInstance();
    final rawPlace = prefs.getString(_placeKey);
    final rawFix = prefs.getString(_placeFixKey);
    if (rawPlace == null || rawFix == null) return null;
    try {
      final place = PlaceInfo.fromJson(
        jsonDecode(rawPlace) as Map<String, dynamic>,
      );
      final fix = LocationFix.fromJson(
        jsonDecode(rawFix) as Map<String, dynamic>,
      ).copyWith(isFromCache: true);
      return (fix: fix, place: place);
    } catch (_) {
      return null;
    }
  }
}

// ──────────────────────────────────────────────────────────────────────────────
//  IMPLEMENTATION (Pure Dart, Gratis, Tanpa API Key)
// ──────────────────────────────────────────────────────────────────────────────

class DeviceLocationService implements LocationProvider {
  DeviceLocationService({
    http.Client Function()? httpFactory,
    this._gpsTimeout = const Duration(seconds: 15),
    this._geocodeTimeout = const Duration(seconds: 8),
    this._refinementWindow = const Duration(seconds: 3),
    DateTime Function()? clock,
    bool? fallbackIpOnEmulatorDefault,
    LocationCacheStore? cacheStore,
  })  : _httpFactory = httpFactory ?? http.Client.new,
        _clock = clock ?? DateTime.now,
        _fallbackIpOnEmulatorDefault =
            fallbackIpOnEmulatorDefault ?? kDebugMode,
        // ignore: prefer_initializing_formals
        _cacheStore = cacheStore;

  static const _freshCacheMaxAge = Duration(seconds: 60);
  static const _maxFreshCacheAccuracyMeters = 100.0;
  static const _targetAccuracyMeters = 25.0;
  static const _refinementThresholdMeters = 120.0;
  static const _maxAcceptedReadingAge = Duration(minutes: 2);
  static const _indoorProbeDelay = Duration(seconds: 4);

  final http.Client Function() _httpFactory;
  final Duration _gpsTimeout;
  final Duration _geocodeTimeout;
  final Duration _refinementWindow;
  final DateTime Function() _clock;
  final bool _fallbackIpOnEmulatorDefault;
  final LocationCacheStore? _cacheStore;
  Future<void>? _restoreFuture;

  // Cache in-memory (juga dipersist ke disk untuk mode offline).
  LocationFix? _cachedFix;
  PlaceInfo? _cachedPlace;
  LocationFix? _cachedPlaceFix;

  /// Akses cache lokasi terakhir tanpa request baru.
  LocationFix? get lastKnownFix => _cachedFix;
  PlaceInfo? get lastKnownPlace => _cachedPlace;

  Future<void> _ensureRestored() {
    final store = _cacheStore;
    if (store == null) return Future.value();
    return _restoreFuture ??= () async {
      try {
        final savedFix = await store.loadFix();
        if (savedFix != null && _cachedFix == null) _cachedFix = savedFix;
        final savedPlace = await store.loadPlace();
        if (savedPlace != null && _cachedPlace == null) {
          _cachedPlace = savedPlace.place;
          _cachedPlaceFix = savedPlace.fix;
        }
      } catch (e) {
        AppLog.d('Location', 'Gagal memuat cache lokasi: ${e.runtimeType}');
      }
    }();
  }

  Future<void> _persistFix(LocationFix fix) async {
    final store = _cacheStore;
    if (store == null || fix.isApproximateIp) return;
    try {
      await store.saveFix(fix);
    } catch (e) {
      AppLog.d('Location', 'Gagal simpan cache lokasi: ${e.runtimeType}');
    }
  }

  Future<void> _persistPlace(LocationFix fix, PlaceInfo place) async {
    final store = _cacheStore;
    if (store == null) return;
    try {
      await store.savePlace(fix, place);
    } catch (e) {
      AppLog.d('Location', 'Gagal simpan cache tempat: ${e.runtimeType}');
    }
  }

  // ────────────────────────────────────────────────────────────────────────────
  //  GPS FIX
  // ────────────────────────────────────────────────────────────────────────────

  @override
  Future<LocationFix> currentFix({bool forceRefresh = false}) async {
    await _ensureRestored();
    await _ensurePermission();

    if (!forceRefresh &&
        _cachedFix != null &&
        !_cachedFix!.isFromCache &&
        _cachedFix!.accuracyMeters <= _maxFreshCacheAccuracyMeters &&
        _clock().difference(_cachedFix!.timestamp) <= _freshCacheMaxAge) {
      AppLog.d('Location', 'Menggunakan cache lokasi segar');
      return _cachedFix!;
    }

    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException(
        LocationFailure.serviceOff,
        'Layanan lokasi perangkat sedang mati.',
      );
    }

    try {
      var fix = await _acquireBestFix();
      if (_fallbackIpOnEmulatorDefault &&
          isEmulatorDefault(fix.latitude, fix.longitude)) {
        AppLog.d('Location', 'Koordinat default emulator terdeteksi, coba IP');
        final ipFix = await fetchIpLocationFallback();
        if (ipFix != null) {
          fix = ipFix;
        }
      }
      if (!fix.isApproximateIp) {
        _cachedFix = fix;
        await _persistFix(fix);
      }
      AppLog.d('Location', 'GPS fix diperoleh (${fix.accuracyMeters.round()}m)');
      return fix;
    } on TimeoutException {
      final ipFix = await fetchIpLocationFallback();
      if (ipFix != null) return ipFix;
      return _fallbackToLastKnown(
        const LocationException(
          LocationFailure.timeout,
          'Waktu habis saat mencari lokasi GPS.',
        ),
      );
    } on LocationServiceDisabledException {
      return _fallbackToLastKnown(
        const LocationException(
          LocationFailure.serviceOff,
          'Layanan lokasi perangkat mati.',
        ),
      );
    } on PermissionDeniedException {
      throw const LocationException(
        LocationFailure.denied,
        'Izin lokasi ditolak.',
      );
    } catch (e) {
      AppLog.d('Location', 'GPS error: ${e.runtimeType}');
      final ipFix = await fetchIpLocationFallback();
      if (ipFix != null) return ipFix;
      return _fallbackToLastKnown(
        const LocationException(
          LocationFailure.failed,
          'Tidak dapat menentukan lokasi saat ini.',
        ),
      );
    }
  }

  /// Mendeteksi koordinat bawaan Android Emulator (Mountain View, CA).
  static bool isEmulatorDefault(double lat, double lon) =>
      (lat - 37.4219983).abs() < 0.02 && (lon - (-122.0840575)).abs() < 0.02;

  /// Estimasi lokasi berdasarkan alamat IP publik (berguna pada emulator atau
  /// saat sinyal GPS tidak tersedia sama sekali).
  Future<LocationFix?> fetchIpLocationFallback() async {
    final client = _httpFactory();
    try {
      final res = await client
          .get(Uri.https('ipwho.is', '/'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
        if (data['success'] == true) {
          final lat = (data['latitude'] as num?)?.toDouble();
          final lon = (data['longitude'] as num?)?.toDouble();
          if (lat != null && lon != null) {
            return LocationFix(
              latitude: lat,
              longitude: lon,
              accuracyMeters: 2000,
              timestamp: _clock(),
              isApproximateIp: true,
            );
          }
        }
      }
    } catch (e) {
      AppLog.d('Location', 'ipwho.is gagal: ${e.runtimeType}');
    } finally {
      client.close();
    }

    final client2 = _httpFactory();
    try {
      final res = await client2
          .get(Uri.https('ipinfo.io', '/json'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
        final loc = (data['loc'] as String?)?.split(',');
        if (loc != null && loc.length == 2) {
          final lat = double.tryParse(loc[0].trim());
          final lon = double.tryParse(loc[1].trim());
          if (lat != null && lon != null) {
            return LocationFix(
              latitude: lat,
              longitude: lon,
              accuracyMeters: 2000,
              timestamp: _clock(),
              isApproximateIp: true,
            );
          }
        }
      }
    } catch (e) {
      AppLog.d('Location', 'ipinfo.io gagal: ${e.runtimeType}');
    } finally {
      client2.close();
    }
    return null;
  }

  /// Mengumpulkan pembaruan posisi sebentar agar cepat saat di luar ruangan
  /// dan tetap berhasil mendapatkan lokasi Wi-Fi/seluler saat di dalam ruangan.
  Future<LocationFix> _acquireBestFix() async {
    final settings = (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        ? AndroidSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 1),
          )
        : const LocationSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 0,
          );

    final completer = Completer<Position>();
    Position? best;
    StreamSubscription<Position>? sub;
    Timer? totalTimer;
    Timer? refineTimer;
    Timer? indoorTimer;

    void finishWith(Position? pos, [Object? error]) {
      totalTimer?.cancel();
      refineTimer?.cancel();
      indoorTimer?.cancel();
      if (completer.isCompleted) return;
      if (pos != null) {
        completer.complete(pos);
      } else {
        completer.completeError(
          error ?? TimeoutException('Waktu habis saat mencari lokasi GPS.'),
        );
      }
    }

    void considerPosition(Position pos) {
      if (!_isUsablePosition(pos)) return;
      final age = _clock().toUtc().difference(pos.timestamp.toUtc());
      final isFresh = age <= _maxAcceptedReadingAge;

      // Jangan timpa bacaan segar dengan bacaan tua; pilih akurasi terbaik.
      if (best == null) {
        best = pos;
      } else {
        final bestAge = _clock().toUtc().difference(best!.timestamp.toUtc());
        final bestIsFresh = bestAge <= _maxAcceptedReadingAge;
        if ((isFresh && !bestIsFresh) ||
            (isFresh == bestIsFresh && pos.accuracy <= best!.accuracy)) {
          best = pos;
        }
      }

      if (isFresh && pos.accuracy <= _targetAccuracyMeters) {
        finishWith(best);
        return;
      }
      if (isFresh &&
          pos.accuracy <= _refinementThresholdMeters &&
          refineTimer == null) {
        refineTimer = Timer(_refinementWindow, () => finishWith(best));
      }
    }

    // Jika di dalam ruangan stream GPS belum mengirim apa-apa setelah 4 detik,
    // minta posisi Wi-Fi/seluler aktif agar tidak jatuh ke lokasi lama.
    indoorTimer = Timer(_indoorProbeDelay, () async {
      if (completer.isCompleted || best != null) return;
      try {
        final networkSettings =
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                ? AndroidSettings(
                    accuracy: LocationAccuracy.medium,
                    distanceFilter: 0,
                    timeLimit: const Duration(seconds: 5),
                  )
                : const LocationSettings(
                    accuracy: LocationAccuracy.medium,
                    timeLimit: Duration(seconds: 5),
                  );
        final networkPos = await Geolocator.getCurrentPosition(
          locationSettings: networkSettings,
        ).timeout(const Duration(seconds: 5));
        considerPosition(networkPos);
      } catch (_) {}
    });

    totalTimer = Timer(_gpsTimeout, () async {
      if (best != null) {
        finishWith(best);
        return;
      }
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          final fallbackPos = await Geolocator.getCurrentPosition(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
              forceLocationManager: true,
              timeLimit: const Duration(seconds: 4),
            ),
          ).timeout(const Duration(seconds: 4));
          if (_isUsablePosition(fallbackPos)) {
            finishWith(fallbackPos);
            return;
          }
        } catch (_) {}
      }
      finishWith(null);
    });

    try {
      sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        considerPosition,
        onError: (Object error) {
          if (best != null) {
            finishWith(best);
          } else if (error is PermissionDeniedException ||
              error is LocationServiceDisabledException) {
            finishWith(null, error);
          }
        },
      );

      // Pada Android (terutama emulator), FusedLocation bisa menyimpan cache
      // lama; query langsung ke LocationManager dan getCurrentPosition secara
      // paralel agar perubahan koordinat mock/GPS langsung terdeteksi.
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        unawaited(
          Geolocator.getCurrentPosition(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.best,
              distanceFilter: 0,
              forceLocationManager: true,
              timeLimit: const Duration(seconds: 6),
            ),
          ).then(considerPosition).catchError((_) {}),
        );
      }
      unawaited(
        Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
            timeLimit: Duration(seconds: 6),
          ),
        ).then(considerPosition).catchError((_) {}),
      );

      final position = await completer.future;
      final now = _clock();
      final posTime = position.timestamp.toLocal();
      final safeTime = posTime.isAfter(now) ? now : posTime;

      return LocationFix(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyMeters: position.accuracy,
        timestamp: safeTime,
        isFromCache: false,
      );
    } finally {
      totalTimer.cancel();
      refineTimer?.cancel();
      indoorTimer.cancel();
      await sub?.cancel();
    }
  }

  bool _isUsablePosition(Position pos) {
    if (pos.latitude == 0.0 && pos.longitude == 0.0 && pos.accuracy > 1000) {
      return false;
    }
    return true;
  }

  /// Fallback ke lokasi tersimpan terakhir dengan mempertahankan timestamp
  /// aslinya dan menandai [isFromCache] = true.
  Future<LocationFix> _fallbackToLastKnown(LocationException fallback) async {
    await _ensureRestored();
    LocationFix? candidate = _cachedFix?.copyWith(isFromCache: true);

    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) {
        final platformFix = LocationFix(
          latitude: last.latitude,
          longitude: last.longitude,
          accuracyMeters: last.accuracy,
          timestamp: last.timestamp.toLocal(),
          isFromCache: true,
        );
        if (candidate == null ||
            platformFix.timestamp.isAfter(candidate.timestamp)) {
          candidate = platformFix;
        }
      }
    } catch (e) {
      AppLog.d('Location', 'getLastKnownPosition gagal: ${e.runtimeType}');
    }

    if (candidate != null) {
      AppLog.d('Location', 'Fallback ke lokasi tersimpan terakhir');
      return candidate;
    }

    throw fallback;
  }

  // ────────────────────────────────────────────────────────────────────────────
  //  PERMISSION HANDLING
  // ────────────────────────────────────────────────────────────────────────────

  Future<void> _ensurePermission() async {
    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        LocationFailure.deniedForever,
        'Izin lokasi ditolak secara permanen. Buka Pengaturan untuk mengaktifkan.',
      );
    }

    if (permission == LocationPermission.denied) {
      throw const LocationException(
        LocationFailure.denied,
        'Izin lokasi diperlukan agar fitur ini berfungsi.',
      );
    }
  }

  // ────────────────────────────────────────────────────────────────────────────
  //  REVERSE GEOCODING (Nominatim + Photon + BigDataCloud + Overpass, gratis)
  // ────────────────────────────────────────────────────────────────────────────

  @override
  Future<PlaceInfo?> placeName(
    LocationFix fix, {
    bool forceRefresh = false,
  }) async {
    await _ensureRestored();
    if (!forceRefresh &&
        _cachedPlace != null &&
        _cachedPlaceFix != null &&
        _isNearby(fix, _cachedPlaceFix!)) {
      return _cachedPlace;
    }

    final results = await Future.wait([
      _reverseGeocodeNominatim(fix),
      _fetchNearbyLandmarks(fix),
    ]);

    var base = results[0] as PlaceInfo?;
    final nearby = results[1] as List<NearbyPlace>;

    // Jika Nominatim gagal atau belum lengkap, lengkapi dari Photon / BigDataCloud.
    if (base == null || _isBlank(base.road) || _isBlank(base.city)) {
      final photon = await _reverseGeocodePhoton(fix);
      base = _mergePlaces(base, photon);
    }
    if (base == null ||
        _isBlank(base.subDistrict) ||
        _isBlank(base.city) ||
        _isBlank(base.province)) {
      final bdc = await _reverseGeocodeBigDataCloud(fix);
      base = _mergePlaces(base, bdc);
    }

    // Hindari menyebut landmark yang namanya persis sama dengan nama gedung/jalan.
    final filteredNearby = nearby.where((n) {
      final lower = n.name.toLowerCase();
      return lower != base?.building?.toLowerCase() &&
          lower != base?.road?.toLowerCase();
    }).toList(growable: false);

    if (base == null && filteredNearby.isEmpty) {
      return null;
    }

    final combined = PlaceInfo(
      building: base?.building,
      road: base?.road,
      subDistrict: base?.subDistrict,
      city: base?.city,
      province: base?.province,
      country: base?.country,
      displayName: base?.displayName,
      nearbyPlaces: filteredNearby,
      timestamp: _clock(),
    );

    if (combined.isEmpty) {
      // Offline/fail: pakai cache tersimpan bila masih di area yang sama.
      if (_cachedPlace != null &&
          _cachedPlaceFix != null &&
          _isNearby(fix, _cachedPlaceFix!)) {
        return _cachedPlace;
      }
      return null;
    }
    _cachedPlace = combined;
    _cachedPlaceFix = fix;
    await _persistPlace(fix, combined);
    return combined;
  }

  PlaceInfo? _mergePlaces(PlaceInfo? primary, PlaceInfo? secondary) {
    if (primary == null) return secondary;
    if (secondary == null) return primary;
    return PlaceInfo(
      building: primary.building ?? secondary.building,
      road: primary.road ?? secondary.road,
      subDistrict: primary.subDistrict ?? secondary.subDistrict,
      city: primary.city ?? secondary.city,
      province: primary.province ?? secondary.province,
      country: primary.country ?? secondary.country,
      displayName: primary.displayName ?? secondary.displayName,
      timestamp: _clock(),
    );
  }

  Future<PlaceInfo?> _reverseGeocodeNominatim(LocationFix fix) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': fix.latitude.toStringAsFixed(6),
      'lon': fix.longitude.toStringAsFixed(6),
      'addressdetails': '1',
      'zoom': '18',
      'accept-language': 'id',
    });

    final client = _httpFactory();
    try {
      final res = await client.get(uri, headers: {
        'User-Agent': 'LENTERA/1.0 (aplikasi aksesibilitas mahasiswa)',
      }).timeout(_geocodeTimeout);

      if (res.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final a = data['address'] as Map?;
      if (a == null) return null;

      final roadName = _pick(a, [
        'road',
        'pedestrian',
        'footway',
        'path',
        'residential',
        'living_street',
        'neighbourhood',
        'quarter',
        'hamlet',
      ]);
      final houseNo = _pick(a, ['house_number']);
      final road = _combineRoad(roadName, houseNo);

      final kelurahan = _pick(a, ['village', 'quarter', 'hamlet', 'suburb']);
      final cityCandidate = _pick(a, [
        'city',
        'town',
        'county',
        'regency',
        'state_district',
      ]);
      final kecamatan = _pick(a, [
        'city_district',
        'district',
        if (cityCandidate != null) 'municipality',
      ]);

      final subDistrict = _joinDistinct([
        kelurahan,
        kecamatan,
        if (kelurahan == null && kecamatan == null) _pick(a, ['neighbourhood']),
      ]);

      final city = cityCandidate ?? _pick(a, ['municipality']);
      final province = _pick(a, ['state', 'region']);
      final country = _pick(a, ['country']);

      final building = _pickBuilding(
        [
          _pick(a, [
            'amenity',
            'building',
            'shop',
            'office',
            'tourism',
            'leisure',
            'healthcare',
            'house_name',
          ]),
          _clean(data['name'] as String?),
        ],
        disallowed: {roadName, houseNo, kelurahan, kecamatan, city, province},
      );

      final place = PlaceInfo(
        building: building,
        road: road,
        subDistrict: subDistrict,
        city: city,
        province: province,
        country: country,
        displayName: _clean(data['display_name'] as String?),
        timestamp: _clock(),
      );
      return place.isEmpty ? null : place;
    } on TimeoutException {
      AppLog.d('Location', 'Nominatim timeout');
      return null;
    } on SocketException {
      AppLog.d('Location', 'Nominatim offline');
      return null;
    } catch (e) {
      AppLog.d('Location', 'Nominatim gagal: ${e.runtimeType}');
      return null;
    } finally {
      client.close();
    }
  }

  /// Fallback gratis 1: Photon (Komoot/OSM) dengan detail POI dan jalan.
  Future<PlaceInfo?> _reverseGeocodePhoton(LocationFix fix) async {
    final uri = Uri.https('photon.komoot.io', '/reverse', {
      'lat': fix.latitude.toStringAsFixed(6),
      'lon': fix.longitude.toStringAsFixed(6),
    });
    final client = _httpFactory();
    try {
      final res = await client.get(uri, headers: {
        'User-Agent': 'LENTERA/1.0 (aplikasi aksesibilitas mahasiswa)',
      }).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final features = data['features'] as List?;
      if (features == null || features.isEmpty) return null;
      final props = (features.first as Map)['properties'] as Map?;
      if (props == null) return null;

      final roadName = _clean(props['street'] as String?);
      final houseNo = _clean(props['housenumber'] as String?);
      final road = _combineRoad(roadName, houseNo);
      final district = _clean(props['district'] as String?);
      final locality = _clean(props['locality'] as String?);
      final subDistrict = _joinDistinct([locality, district]);
      final city =
          _clean(props['city'] as String?) ?? _clean(props['county'] as String?);
      final province = _clean(props['state'] as String?);
      final country = _clean(props['country'] as String?);
      final building = _pickBuilding(
        [_clean(props['name'] as String?)],
        disallowed: {roadName, houseNo, district, locality, city, province},
      );

      final place = PlaceInfo(
        building: building,
        road: road,
        subDistrict: subDistrict,
        city: city,
        province: province,
        country: country,
        timestamp: _clock(),
      );
      return place.isEmpty ? null : place;
    } catch (e) {
      AppLog.d('Location', 'Photon gagal: ${e.runtimeType}');
      return null;
    } finally {
      client.close();
    }
  }

  /// Fallback gratis 2: BigDataCloud client reverse geocode (kelurahan/kota/provinsi).
  Future<PlaceInfo?> _reverseGeocodeBigDataCloud(LocationFix fix) async {
    final uri = Uri.https('api.bigdatacloud.net', '/data/reverse-geocode-client', {
      'latitude': fix.latitude.toStringAsFixed(6),
      'longitude': fix.longitude.toStringAsFixed(6),
      'localityLanguage': 'id',
    });
    final client = _httpFactory();
    try {
      final res = await client.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final locality = _clean(data['locality'] as String?);
      final city = _clean(data['city'] as String?);
      final province = _clean(data['principalSubdivision'] as String?);
      final country = _clean(data['countryName'] as String?);

      final place = PlaceInfo(
        subDistrict: locality == city ? null : locality,
        city: city,
        province: province,
        country: country,
        timestamp: _clock(),
      );
      return place.isEmpty ? null : place;
    } catch (e) {
      AppLog.d('Location', 'BigDataCloud gagal: ${e.runtimeType}');
      return null;
    } finally {
      client.close();
    }
  }

  /// Mencari tempat/landmark terdekat dalam radius 100 meter lewat Overpass API.
  Future<List<NearbyPlace>> _fetchNearbyLandmarks(LocationFix fix) async {
    final lat = fix.latitude.toStringAsFixed(6);
    final lon = fix.longitude.toStringAsFixed(6);
    final query = '[out:json][timeout:5];'
        'nwr(around:100,$lat,$lon)[name]'
        '[~"^(amenity|shop|public_transport|highway|railway|building|tourism|office|healthcare)\$"~"."];'
        'out center 12;';

    final uri = Uri.https('overpass-api.de', '/api/interpreter');
    final client = _httpFactory();
    try {
      final res = await client
          .post(
            uri,
            headers: {
              'User-Agent': 'LENTERA/1.0 (aplikasi aksesibilitas mahasiswa)',
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 6));

      if (res.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final elements = data['elements'] as List?;
      if (elements == null || elements.isEmpty) return const [];

      final found = <NearbyPlace>[];
      final seen = <String>{};

      for (final rawEl in elements) {
        if (rawEl is! Map) continue;
        final tags = rawEl['tags'] as Map?;
        final name = _clean(tags?['name'] as String?);
        if (name == null) continue;
        if (!seen.add(name.toLowerCase())) continue;

        final center = rawEl['center'] as Map?;
        final elLat =
            (rawEl['lat'] as num?)?.toDouble() ?? (center?['lat'] as num?)?.toDouble();
        final elLon =
            (rawEl['lon'] as num?)?.toDouble() ?? (center?['lon'] as num?)?.toDouble();
        if (elLat == null || elLon == null) continue;

        final dist =
            Geolocator.distanceBetween(fix.latitude, fix.longitude, elLat, elLon)
                .round();
        final dir = _cardinalDirection(fix.latitude, fix.longitude, elLat, elLon);
        found.add(NearbyPlace(name: name, distanceMeters: dist, direction: dir));
      }

      found.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
      return found.take(2).toList(growable: false);
    } on TimeoutException {
      AppLog.d('Location', 'Overpass timeout');
      return const [];
    } on SocketException {
      AppLog.d('Location', 'Overpass offline');
      return const [];
    } catch (e) {
      AppLog.d('Location', 'Overpass gagal: ${e.runtimeType}');
      return const [];
    } finally {
      client.close();
    }
  }

  static String _cardinalDirection(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final phi1 = lat1 * math.pi / 180.0;
    final phi2 = lat2 * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final y = math.sin(dLon) * math.cos(phi2);
    final x = math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLon);
    final bearing = (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;

    const dirs = [
      'utara',
      'timur laut',
      'timur',
      'tenggara',
      'selatan',
      'barat daya',
      'barat',
      'barat laut',
    ];
    return dirs[((bearing + 22.5) ~/ 45) % 8];
  }

  static bool _isBlank(String? s) => s == null || s.trim().isEmpty;

  static String? _clean(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  static String? _pick(Map<dynamic, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  static String? _combineRoad(String? road, String? houseNumber) {
    if (road == null) return null;
    if (houseNumber == null) return road;
    if (road.toLowerCase().contains(houseNumber.toLowerCase())) return road;
    return '$road Nomor $houseNumber';
  }

  static String? _joinDistinct(List<String?> values) {
    final out = <String>[];
    final seen = <String>{};
    for (final v in values) {
      final clean = _clean(v);
      if (clean == null) continue;
      if (seen.add(clean.toLowerCase())) out.add(clean);
    }
    return out.isEmpty ? null : out.join(', ');
  }

  static String? _pickBuilding(
    List<String?> candidates, {
    required Set<String?> disallowed,
  }) {
    final blocked = disallowed
        .whereType<String>()
        .map((s) => s.trim().toLowerCase())
        .toSet();
    final pureNumberOrCode = RegExp(r'^[0-9\-/.\s]+$');
    for (final c in candidates) {
      final clean = _clean(c);
      if (clean == null) continue;
      if (pureNumberOrCode.hasMatch(clean)) continue;
      if (blocked.contains(clean.toLowerCase())) continue;
      return clean;
    }
    return null;
  }

  bool _isNearby(LocationFix a, LocationFix b) =>
      Geolocator.distanceBetween(
          a.latitude, a.longitude, b.latitude, b.longitude) <
      30;

  // ────────────────────────────────────────────────────────────────────────────
  //  FULL LOCATION RESULT
  // ────────────────────────────────────────────────────────────────────────────

  Future<LocationResult> getFullLocation({bool forceRefresh = false}) async {
    final fix = await currentFix(forceRefresh: forceRefresh);

    PlaceInfo? place;
    try {
      place = await placeName(fix, forceRefresh: forceRefresh);
    } catch (_) {}

    return LocationResult(
      fix: fix,
      place: place,
      isFromCache: fix.isFromCache,
    );
  }
}
