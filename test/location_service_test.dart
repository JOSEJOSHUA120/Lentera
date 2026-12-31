import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lentera3/command/command_router.dart';
import 'package:lentera3/core/messages.dart';
import 'package:lentera3/services/basic_info_service.dart';
import 'package:lentera3/services/location_service.dart';

void main() {
  final fixedNow = DateTime(2026, 12, 25, 1, 0);

  LocationFix sampleFix({
    double lat = -6.200000,
    double lon = 106.816666,
    double accuracy = 18,
    DateTime? timestamp,
    bool isFromCache = false,
  }) =>
      LocationFix(
        latitude: lat,
        longitude: lon,
        accuracyMeters: accuracy,
        timestamp: timestamp ?? fixedNow,
        isFromCache: isFromCache,
      );

  group('PlaceInfo & NearbyPlace', () {
    test('deduplikasi segmen berulang dan memformat landmark terdekat', () {
      final place = PlaceInfo(
        building: 'Stasiun Gambir',
        road: 'Jalan Medan Merdeka Timur',
        subDistrict: 'Gambir, Jakarta Pusat',
        city: 'Jakarta Pusat',
        province: 'DKI Jakarta',
        country: 'Indonesia',
        nearbyPlaces: const [
          NearbyPlace(name: 'Halte Gambir', distanceMeters: 20, direction: 'utara'),
          NearbyPlace(name: 'Apotek Sehat', distanceMeters: 55, direction: 'timur'),
        ],
        timestamp: fixedNow,
      );

      expect(
        place.toSpokenString(),
        'Stasiun Gambir, Jalan Medan Merdeka Timur, Gambir, Jakarta Pusat, DKI Jakarta, Indonesia',
      );
      expect(place.shortName, 'Gambir');
      expect(
        place.nearbySpokenString(),
        'Di sekitar Anda ada Halte Gambir sekitar 20 meter di arah utara, '
        'dan Apotek Sehat sekitar 55 meter di arah timur.',
      );
    });
  });

  group('DeviceLocationService Nominatim + Photon + BigDataCloud + Overpass',
      () {
    test('menggabungkan alamat Nominatim dan 2 landmark terdekat Overpass',
        () async {
      final service = DeviceLocationService(
        clock: () => fixedNow,
        httpFactory: () => MockClient((req) async {
          if (req.url.host == 'nominatim.openstreetmap.org') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'name': 'Perumahan Griya Asri',
                'display_name': 'Perumahan Griya Asri, Cibiru, Bandung',
                'address': {
                  'residential': 'Jl. Melati Blok B',
                  'house_number': '12',
                  'village': 'Pasir Biru',
                  'city_district': 'Cibiru',
                  'city': 'Bandung',
                  'state': 'Jawa Barat',
                  'country': 'Indonesia',
                },
              })),
              200,
            );
          }

          if (req.url.host == 'overpass-api.de') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'elements': [
                  {
                    'type': 'node',
                    'lat': -6.1995,
                    'lon': 106.816666,
                    'tags': {'name': 'Masjid Al-Ikhlas', 'amenity': 'place_of_worship'},
                  },
                  {
                    'type': 'node',
                    'lat': -6.2000,
                    'lon': 106.816866,
                    'tags': {'name': 'Indomaret Melati', 'shop': 'convenience'},
                  },
                  {
                    'type': 'way',
                    'center': {'lat': -6.1999, 'lon': 106.816666},
                    'tags': {'name': 'Halte Melati', 'highway': 'bus_stop'},
                  },
                ],
              })),
              200,
            );
          }

          return http.Response('{}', 404);
        }),
      );

      final place = await service.placeName(sampleFix());
      expect(place, isNotNull);
      expect(place!.building, 'Perumahan Griya Asri');
      expect(place.road, 'Jl. Melati Blok B Nomor 12');
      expect(place.subDistrict, 'Pasir Biru, Cibiru');
      expect(place.city, 'Bandung');
      expect(place.nearbyPlaces.length, 2);
      expect(place.nearbyPlaces[0].name, 'Halte Melati');
      expect(place.nearbyPlaces[1].name, 'Indomaret Melati');
    });

    test('fallback ke Photon & BigDataCloud bila Nominatim gagal/rate-limit',
        () async {
      final service = DeviceLocationService(
        clock: () => fixedNow,
        httpFactory: () => MockClient((req) async {
          if (req.url.host == 'nominatim.openstreetmap.org') {
            return http.Response('Too Many Requests', 429);
          }
          if (req.url.host == 'photon.komoot.io') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'features': [
                  {
                    'properties': {
                      'name': 'Klinik Harapan',
                      'street': 'Jl. Diponegoro',
                      'housenumber': '5',
                    },
                  }
                ],
              })),
              200,
            );
          }
          if (req.url.host == 'api.bigdatacloud.net') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'locality': 'Citarum',
                'city': 'Bandung',
                'principalSubdivision': 'Jawa Barat',
                'countryName': 'Indonesia',
              })),
              200,
            );
          }
          return http.Response('{}', 429);
        }),
      );

      final place = await service.placeName(sampleFix());
      expect(place, isNotNull);
      expect(place!.building, 'Klinik Harapan');
      expect(place.road, 'Jl. Diponegoro Nomor 5');
      expect(place.subDistrict, 'Citarum');
      expect(place.city, 'Bandung');
      expect(place.province, 'Jawa Barat');
    });

    test('forceRefresh=true memaksa geocoding ulang meski koordinat sama',
        () async {
      var calls = 0;
      final service = DeviceLocationService(
        clock: () => fixedNow,
        httpFactory: () => MockClient((req) async {
          if (req.url.host == 'nominatim.openstreetmap.org') {
            calls++;
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'address': {'road': 'Jl. Ke-$calls', 'city': 'Jakarta'},
              })),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final p1 = await service.placeName(sampleFix());
      final p2 = await service.placeName(sampleFix(), forceRefresh: true);
      expect(calls, 2);
      expect(p1!.road, 'Jl. Ke-1');
      expect(p2!.road, 'Jl. Ke-2');
    });
  });

  group('BasicInfoService lokasi', () {
    test('meminta forceRefresh=true pada GPS dan placeName serta menyebut landmark',
        () async {
      final provider = _FakeLocationProvider(
        fix: sampleFix(accuracy: 15),
        place: PlaceInfo(
          road: 'Jl. Merdeka',
          subDistrict: 'Cidadap',
          city: 'Bandung',
          nearbyPlaces: const [
            NearbyPlace(name: 'Apotek Merdeka', distanceMeters: 18, direction: 'barat'),
          ],
          timestamp: fixedNow,
        ),
      );
      final service = BasicInfoService(location: provider, clock: () => fixedNow);

      final answer = await service.answer(BasicIntent.location);
      expect(provider.lastFixForceRefresh, isTrue);
      expect(provider.lastPlaceForceRefresh, isTrue);
      expect(
        answer,
        'Anda berada di Jl. Merdeka, Cidadap, Bandung. '
        'Di sekitar Anda ada Apotek Merdeka sekitar 18 meter di arah barat.',
      );
    });

    test('memberi tahu usia data bila lokasi berasal dari cache fallback',
        () async {
      final provider = _FakeLocationProvider(
        fix: sampleFix(
          accuracy: 250,
          timestamp: fixedNow.subtract(const Duration(minutes: 12)),
          isFromCache: true,
        ),
        place: PlaceInfo(
          road: 'Jl. Sudirman',
          city: 'Jakarta',
          timestamp: fixedNow,
        ),
      );
      final service = BasicInfoService(location: provider, clock: () => fixedNow);

      final answer = await service.answer(BasicIntent.location);
      expect(answer, contains('12 menit yang lalu'));
      expect(answer, contains('Jl. Sudirman, Jakarta'));
      expect(answer, contains('Akurasi sekitar 250 meter'));
    });

    test('memetakan semua kegagalan lokasi ke pesan yang tepat', () async {
      for (final entry in {
        LocationFailure.denied: Msg.locPermission,
        LocationFailure.deniedForever: Msg.locPermissionForever,
        LocationFailure.serviceOff: Msg.locServiceOff,
        LocationFailure.timeout: Msg.locTimeout,
        LocationFailure.networkError: Msg.locNetworkError,
        LocationFailure.failed: Msg.locFailed,
      }.entries) {
        final service = BasicInfoService(
          location: _FakeLocationProvider(error: LocationException(entry.key)),
          clock: () => fixedNow,
        );
        expect(await service.answer(BasicIntent.location), entry.value);
      }
    });
  });
}

class _FakeLocationProvider implements LocationProvider {
  _FakeLocationProvider({this.fix, this.place, this.error});

  final LocationFix? fix;
  final PlaceInfo? place;
  final LocationException? error;
  bool? lastFixForceRefresh;
  bool? lastPlaceForceRefresh;

  @override
  Future<LocationFix> currentFix({bool forceRefresh = false}) async {
    lastFixForceRefresh = forceRefresh;
    if (error != null) throw error!;
    return fix!;
  }

  @override
  Future<PlaceInfo?> placeName(LocationFix fix, {bool forceRefresh = false}) async {
    lastPlaceForceRefresh = forceRefresh;
    return place;
  }
}
