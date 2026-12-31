/// Mapping weather code dari OpenMeteo API ke deskripsi Bahasa Indonesia.
///
/// OpenMeteo API mengembalikan numeric weather code (0-99).
/// Referensi: https://open-meteo.com/en/docs
class WeatherCodes {
  /// Map code cuaca ke deskripsi Indonesia (lowercase untuk TTS natural)
  static const Map<int, String> descriptions = {
    0: "cerah",
    1: "sebagian besar cerah",
    2: "berawan sebagian",
    3: "mendung",
    45: "berkabut",
    48: "kabut tebal",
    51: "gerimis ringan",
    53: "gerimis sedang",
    55: "gerimis lebat",
    56: "gerimis beku ringan",
    57: "gerimis beku lebat",
    61: "hujan ringan",
    63: "hujan sedang",
    65: "hujan lebat",
    66: "hujan beku ringan",
    67: "hujan beku lebat",
    71: "salju ringan",
    73: "salju sedang",
    75: "salju lebat",
    77: "butiran salju",
    80: "hujan rintik-rintik",
    81: "hujan deras sebentar",
    82: "hujan sangat deras",
    85: "salju rintik-rintik",
    86: "salju lebat sebentar",
    95: "badai petir",
    96: "badai petir dengan hujan es ringan",
    99: "badai petir dengan hujan es lebat",
  };

  /// Ambil deskripsi cuaca berdasarkan code
  static String get(int code) {
    return descriptions[code] ?? "tidak diketahui";
  }

  /// Cek apakah weather code menunjukkan hujan
  /// (termasuk gerimis, hujan biasa, badai)
  static bool isRaining(int code) {
    // 51-67: gerimis & hujan
    // 80-82: hujan shower
    // 95-99: badai petir
    return (code >= 51 && code <= 67) ||
        (code >= 80 && code <= 82) ||
        (code >= 95 && code <= 99);
  }

  /// Cek apakah cuaca buruk (butuh peringatan)
  static bool isSevere(int code) {
    // 65+: hujan lebat
    // 95+: badai
    return code >= 65 || code >= 95;
  }
}
