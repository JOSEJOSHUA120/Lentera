import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_tts/flutter_tts.dart';

import '../core/app_config.dart';
import '../core/app_log.dart';
import '../core/speech_text.dart';
import 'speech_ports.dart';

class TtsService implements SpeechOutput {
  final FlutterTts _tts = FlutterTts();
  Completer<void>? _chunkDone;
  bool _ready = false;
  int _generation = 0;
  double _rateOffset = 0;

  Future<void> _init() async {
    if (_ready) return;
    _tts.setCompletionHandler(_finishChunk);
    _tts.setCancelHandler(_finishChunk);
    _tts.setErrorHandler((message) {
      AppLog.d('TTS', 'error');
      _finishChunk();
    });

    try {
      // Gunakan completionHandler + _chunkDone agar timeout tetap aman bila
      // engine Android error (awaitSpeakCompletion(true) dapat menggantung saat onError).
      await _tts.awaitSpeakCompletion(false);
      final available = await _tts.isLanguageAvailable(AppConfig.ttsLanguage);
      if (available == false) {
        AppLog.d('TTS', 'bahasa Indonesia (id-ID) belum terpasang di engine');
      } else {
        await _tts.setLanguage(AppConfig.ttsLanguage);
      }
      
      // Auto-select premium voice jika tersedia
      await _selectBestVoice();
      
      // Optimasi parameter untuk suara lebih natural
      await _tts.setSpeechRate(AppConfig.defaultSpeechRate);
      await _tts.setPitch(1.05);      // Sedikit lebih tinggi = hidup
      await _tts.setVolume(1.0);
      
      if (Platform.isAndroid) {
        await _tts.setAudioAttributesForNavigation();
      } else if (Platform.isIOS) {
        await _tts.setSharedInstance(true);
        // TTS dan STT bergantian pada sesi audio yang sama.
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playAndRecord,
          [
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          ],
          IosTextToSpeechAudioMode.defaultMode,
        );
      }
    } catch (e) {
      AppLog.d('TTS', 'init sebagian gagal: ${e.runtimeType}');
    }
    _ready = true;
  }

  /// Memilih voice premium otomatis dari device (Android/iOS)
  Future<void> _selectBestVoice() async {
    try {
      final voices = await _tts.getVoices;
      if (voices == null || voices.isEmpty) {
        AppLog.d('TTS', 'Tidak ada voice list tersedia');
        return;
      }

      // Prioritas voice Indonesia berkualitas tinggi
      final preferredVoices = [
        'id-id-x-idd-network',      // Google high quality network voice
        'id-id-x-idd-local',        // Google high quality local voice
        'id-ID-Wavenet-A',          // Google Wavenet (paling natural)
        'id-ID-Wavenet-B',
        'id-ID-Wavenet-C',
        'id-ID-Wavenet-D',
        'id-ID-Standard-A',         // Google Standard
        'id-ID-Standard-B',
        'id-ID-Standard-C',
        'id-ID-Standard-D',
        'com.apple.ttsbundle.Damayanti-compact', // iOS Premium
        'com.apple.voice.compact.id-ID.Damayanti',
      ];

      for (final preferred in preferredVoices) {
        final voice = voices.firstWhere(
          (v) {
            final name = v['name']?.toString() ?? '';
            final locale = v['locale']?.toString() ?? '';
            return name.contains(preferred) || 
                   (locale.startsWith('id') && name.contains('network')) ||
                   (locale.startsWith('id') && name.contains('Wavenet'));
          },
          orElse: () => <String, dynamic>{},
        );
        
        if (voice.isNotEmpty) {
          await _tts.setVoice({
            'name': voice['name'],
            'locale': voice['locale'],
          });
          AppLog.d('TTS', 'Voice premium dipilih: ${voice['name']}');
          return;
        }
      }
      
      AppLog.d('TTS', 'Voice premium tidak ditemukan, menggunakan default');
    } catch (e) {
      AppLog.d('TTS', 'Gagal memilih voice premium: ${e.runtimeType}');
    }
  }

  /// Menyimpan selisih dari laju dasar, sehingga "percepat/perlambat"
  /// berlaku untuk mode polite maupun assertive.
  @override
  Future<double> adjustSpeechRate(double delta) async {
    await _init();
    _rateOffset = (_rateOffset + delta).clamp(
      AppConfig.minSpeechRate - AppConfig.defaultSpeechRate,
      AppConfig.maxSpeechRate - AppConfig.defaultSpeechRate,
    );
    return AppConfig.defaultSpeechRate + _rateOffset;
  }

  void _finishChunk() {
    final c = _chunkDone;
    if (c != null && !c.isCompleted) c.complete();
  }

  @override
  Future<void> speak(String text, {bool assertive = false}) async {
    await _init();
    final generation = ++_generation;
    // Hentikan pembacaan sebelumnya agar tidak ada dua suara bersamaan.
    _finishChunk();
    await _tts.stop();
    final base = assertive
        ? AppConfig.assertiveSpeechRate
        : AppConfig.defaultSpeechRate;
    await _tts.setSpeechRate((base + _rateOffset)
        .clamp(AppConfig.minSpeechRate, AppConfig.maxSpeechRate));

    for (final chunk in SpeechText.split(text)) {
      if (generation != _generation) return;
      final done = Completer<void>();
      _chunkDone = done;
      final result = await _tts.speak(chunk, focus: true);
      if (generation != _generation) return;
      if (result != 1) {
        AppLog.d('TTS', 'speak ditolak engine');
        throw StateError('TTS gagal memulai');
      }
      await done.future.timeout(
        Duration(seconds: 20 + chunk.length ~/ 6),
        onTimeout: () async {
          AppLog.d('TTS', 'chunk timeout, menghentikan engine');
          try {
            await _tts.stop();
          } catch (_) {}
        },
      );
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    _finishChunk();
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
