import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Konfigurasi terpusat. Nilai AI dibaca dari `.env` (atau --dart-define).
/// Format API key tidak divalidasi; cukup tidak kosong.
class AppConfig {
  const AppConfig._();

  static String _env(String key, [String fallback = '']) {
    if (dotenv.isInitialized) {
      final v = dotenv.maybeGet(key)?.trim();
      if (v != null && v.isNotEmpty) return v;
    }
    return fallback;
  }

  static const _keyDefine = String.fromEnvironment('NVIDIA_API_KEY');

  static String get nvidiaApiKey => _env('NVIDIA_API_KEY', _keyDefine);
  static String get nvidiaBaseUrl =>
      _env('NVIDIA_BASE_URL', 'https://integrate.api.nvidia.com/v1')
          .replaceAll(RegExp(r'/+$'), '');
  static String get nvidiaLlmModel =>
      _env('NVIDIA_LLM_MODEL', 'nvidia/nemotron-3.5-lightning-30b-a3b');

  /// Kosong = pakai mesin suara di perangkat.
  static String get nvidiaSttModel => _env('NVIDIA_STT_MODEL');
  static String get nvidiaTtsModel => _env('NVIDIA_TTS_MODEL');

  static bool get isAiConfigured => nvidiaApiKey.isNotEmpty;

  static const String aiSystemPrompt =
      'Kamu adalah asisten suara untuk penyandang tunanetra di aplikasi LENTERA. '
      'Jawab dalam bahasa Indonesia yang jelas, ramah, dan ringkas (maksimal '
      'sekitar 120 kata) agar nyaman dibacakan. Kamu boleh membantu menjawab '
      'berbagai pertanyaan umum, informasi tempat, rekomendasi (misalnya '
      'restoran atau layanan terdekat), arah/lokasi secara umum, serta '
      'permintaan sehari-hari lainnya. Untuk hitungan, sebutkan hasilnya '
      'langsung. Jangan memakai markdown, tabel, emoji, tautan, atau penanda '
      'sitasi. Bila informasi tidak pasti atau butuh data lokasi real-time yang '
      'tidak kamu miliki, katakan dengan jujur secara singkat.';

  static const Duration splashDuration = Duration(seconds: 3);
  static const Duration listenWindow = Duration(seconds: 8);
  static const Duration recognizerListenFor = Duration(seconds: 20);
  static const Duration recognizerPauseFor = Duration(seconds: 3);
  static const Duration httpTimeout = Duration(seconds: 10);
  static const Duration aiTimeout = Duration(seconds: 15);
  static const Duration retryDelay = Duration(seconds: 1);
  static const Duration connectionCheckInterval = Duration(seconds: 30);

  static const String sttLocalePrefix = 'id';
  static const String ttsLanguage = 'id-ID';

  /// Laju polite (status/netral) dan assertive (error).
  static const double defaultSpeechRate = 0.45;
  static const double assertiveSpeechRate = 0.55;
  static const double minSpeechRate = 0.3;
  static const double maxSpeechRate = 0.8;
}
