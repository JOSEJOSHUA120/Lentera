import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/app_log.dart';
import 'services/ai_service.dart';
import 'services/basic_info_service.dart';
import 'services/location_service.dart';
import 'services/weather_service.dart';
import 'state/lentera_controller.dart';
import 'voice/stt_service.dart';
import 'voice/tts_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    AppLog.d('FlutterError', details.exceptionAsString());
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLog.d('PlatformError', error.runtimeType.toString());
    return true;
  };

  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // Tetap lanjut bila .env belum tersedia; fallback ke --dart-define.
  }
  await initializeDateFormatting('id_ID');
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final locationService = DeviceLocationService(
    cacheStore: SharedPrefsLocationCacheStore(),
  );

  final tts = TtsService();

  final controller = LenteraController(
    tts: tts,
    stt: SttService(),
    info: BasicInfoService(
      location: locationService,
    ),
    ai: NvidiaAiService(output: tts),
    weather: OpenMeteoService(),
    location: locationService,
  );

  runApp(ChangeNotifierProvider<LenteraController>.value(
    value: controller,
    child: LenteraApp(controller: controller),
  ));
}