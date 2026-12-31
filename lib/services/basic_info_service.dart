import '../command/command_router.dart';
import '../core/messages.dart';
import 'location_service.dart';
import 'time_service.dart';

/// Menghasilkan kalimat jawaban (siap dibacakan) untuk layanan Mode Dasar.
abstract class InfoAnswerer {
  Future<String> answer(BasicIntent intent);
}

class BasicInfoService implements InfoAnswerer {
  BasicInfoService({
    required this._location,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LocationProvider _location;
  final DateTime Function() _clock;

  @override
  Future<String> answer(BasicIntent intent) {
    switch (intent) {
      case BasicIntent.time:
        return Future.value(const TimeService().time(_clock()));
      case BasicIntent.date:
        return Future.value(const TimeService().date(_clock()));
      case BasicIntent.location:
        return _locationAnswer();
    }
  }

  static String locationErrorMessage(LocationFailure failure) =>
      switch (failure) {
        LocationFailure.denied => Msg.locPermission,
        LocationFailure.deniedForever => Msg.locPermissionForever,
        LocationFailure.serviceOff => Msg.locServiceOff,
        LocationFailure.timeout => Msg.locTimeout,
        LocationFailure.networkError => Msg.locNetworkError,
        LocationFailure.failed => Msg.locFailed,
      };

  Future<String> _locationAnswer() async {
    final LocationFix fix;
    try {
      fix = await _location.currentFix(forceRefresh: true);
    } on LocationException catch (e) {
      return locationErrorMessage(e.failure);
    }

    final place = await _location.placeName(fix, forceRefresh: true);
    final accuracy = (!fix.isApproximateIp && fix.accuracyMeters > 150)
        ? ' Akurasi sekitar ${fix.accuracyMeters.round()} meter.'
        : '';

    if (place == null) {
      if (fix.isFromCache) {
        return 'Sinyal GPS terbaru belum didapat. Koordinat terakhir yang tercatat '
            '${_formatAge(_clock().difference(fix.timestamp))} berada di sekitar lintang '
            '${fix.latitude.toStringAsFixed(3)}, bujur '
            '${fix.longitude.toStringAsFixed(3)}.$accuracy';
      }
      return 'Lokasi Anda ditemukan, tetapi nama tempatnya belum dapat '
          'ditentukan. Koordinatnya sekitar lintang '
          '${fix.latitude.toStringAsFixed(3)}, bujur '
          '${fix.longitude.toStringAsFixed(3)}.$accuracy';
    }

    if (fix.isApproximateIp) {
      return 'Sinyal GPS tidak aktif, perkiraan lokasi dari jaringan internet Anda di '
          '${place.toSpokenString()}.';
    }

    final nearby = place.nearbySpokenString();
    final nearbyPart = nearby.isEmpty ? '' : ' $nearby';

    if (fix.isFromCache) {
      return 'Sinyal GPS terbaru belum didapat. Lokasi terakhir yang tercatat '
          '${_formatAge(_clock().difference(fix.timestamp))} di '
          '${place.toSpokenString()}.$nearbyPart$accuracy';
    }

    return 'Anda berada di ${place.toSpokenString()}.$nearbyPart$accuracy';
  }

  static String _formatAge(Duration age) {
    if (age.inMinutes < 1) return 'baru saja';
    if (age.inMinutes < 60) return '${age.inMinutes} menit yang lalu';
    if (age.inHours < 24) return '${age.inHours} jam yang lalu';
    return '${age.inDays} hari yang lalu';
  }
}
