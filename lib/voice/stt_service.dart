import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/app_config.dart';
import '../core/app_log.dart';
import 'speech_ports.dart';

class SttService implements SpeechInput {
  final SpeechToText _stt = SpeechToText();
  bool _initialized = false;
  String? _localeId;
  bool _shortenedPause = false;
  bool _speechSignaled = false;
  Duration? _targetPauseFor;

  void Function(String, bool)? _onResult;
  void Function(SttEnd)? _onEnd;
  void Function()? _onSpeechDetected;

  @override
  Future<SttReadiness> ensureReady() async {
    if (_initialized && !await _stt.hasPermission) {
      // Izin mungkin dicabut setelah inisialisasi awal; izinkan cek ulang.
      _initialized = false;
    }
    if (!_initialized) {
      // initialize() meminta izin mikrofon (dan pengenalan suara di iOS).
      _initialized = await _stt.initialize(
        onStatus: _handleStatus,
        onError: _handleError,
      );
      if (_initialized) _localeId = await _pickIndonesianLocale();
    }
    if (_initialized) return SttReadiness.ready;

    if (!await _stt.hasPermission) {
      try {
        if (await Permission.microphone.isPermanentlyDenied) {
          return SttReadiness.permanentlyDenied;
        }
      } catch (_) {}
      return SttReadiness.denied;
    }
    return SttReadiness.unavailable;
  }

  Future<String> _pickIndonesianLocale() async {
    try {
      final locales = await _stt.locales().timeout(const Duration(seconds: 2));
      for (final l in locales) {
        final id = l.localeId.toLowerCase().replaceAll('-', '_');
        if (id == 'id_id') return l.localeId;
      }
      for (final l in locales) {
        if (l.localeId.toLowerCase().startsWith(AppConfig.sttLocalePrefix)) {
          return l.localeId;
        }
      }
    } catch (_) {}
    // Fallback eksplisit ke Bahasa Indonesia agar recognizer online Android 13+
    // tidak jatuh ke bahasa default sistem (mis. en-US).
    return AppConfig.ttsLanguage;
  }

  @override
  Future<void> start({
    required void Function(String words, bool isFinal) onResult,
    required void Function(SttEnd reason) onEnd,
    required Duration listenFor,
    required Duration pauseFor,
    void Function()? onSpeechDetected,
  }) async {
    _onResult = onResult;
    _onEnd = onEnd;
    _onSpeechDetected = onSpeechDetected;
    _shortenedPause = false;
    _speechSignaled = false;
    _targetPauseFor = pauseFor;

    // Gunakan pauseFor = listenFor di awal agar plugin speech_to_text tidak
    // memutus sesi setiap 3 detik sebelum pengguna mulai berbicara. Setelah kata
    // pertama terdeteksi, changePauseFor memperpendek ke pauseFor target.
    await _stt.listen(
      onResult: (r) {
        if (!_shortenedPause &&
            r.recognizedWords.trim().isNotEmpty &&
            _targetPauseFor != null &&
            _stt.isListening) {
          _shortenedPause = true;
          try {
            _stt.changePauseFor(_targetPauseFor!);
          } catch (_) {}
        }
        _onResult?.call(r.recognizedWords, r.finalResult);
      },
      onSoundLevelChange: (level) {
        if (!_speechSignaled && level >= 3.5) {
          _speechSignaled = true;
          _onSpeechDetected?.call();
        }
      },
      listenOptions: SpeechListenOptions(
        localeId: _localeId,
        listenFor: listenFor,
        pauseFor: listenFor,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
      ),
    );
  }

  void _fire(SttEnd reason) {
    final cb = _onEnd;
    _onEnd = null; // paling banyak sekali per sesi
    cb?.call(reason);
  }

  void _handleStatus(String status) {
    // 'done' dikirim setelah hasil akhir/kesalahan.
    if (status == SpeechToText.doneStatus) _fire(SttEnd.done);
  }

  void _handleError(SpeechRecognitionError e) {
    AppLog.d('STT', 'error: ${e.errorMsg}');
    switch (e.errorMsg) {
      case 'error_no_match':
        _fire(SttEnd.noMatch);
      case 'error_speech_timeout':
        _fire(SttEnd.speechTimeout);
      case 'error_permission':
        _fire(SttEnd.permission);
      case 'error_network':
      case 'error_network_timeout':
      case 'error_server':
      case 'error_server_disconnected':
        _fire(SttEnd.network);
      case 'error_language_not_supported':
      case 'error_language_unavailable':
        _localeId = null;
        _fire(SttEnd.unavailable);
      default:
        _fire(SttEnd.error);
    }
  }

  @override
  Future<void> cancel() async {
    final wasListening = _stt.isListening;
    _onEnd = null;
    _onResult = null;
    _onSpeechDetected = null;
    try {
      await _stt.cancel();
    } catch (_) {}
    if (wasListening) {
      // Beri jeda singkat agar AudioRecord & beep OS selesai sebelum TTS mulai.
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
  }
}
