import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../command/command_router.dart';
import '../core/app_config.dart';
import '../core/app_log.dart';
import '../core/messages.dart';
import '../core/speech_text.dart';
import '../services/ai_service.dart';
import '../services/basic_info_service.dart';
import '../services/location_service.dart';
import '../services/weather_codes.dart';
import '../services/weather_service.dart';
import '../voice/speech_ports.dart';
import 'lentera_state.dart';

enum HapticKind { listening, timeout, error }

void _systemHaptics(HapticKind kind) {
  switch (kind) {
    case HapticKind.listening:
      HapticFeedback.selectionClick();
    case HapticKind.timeout:
      HapticFeedback.mediumImpact();
    case HapticKind.error:
      HapticFeedback.heavyImpact();
  }
}

/// Orkestrator sesi suara dan mode aplikasi (tanpa dependensi ke widget).
///
/// Prinsip kendali konkurensi:
///
///  * [_epoch] naik setiap alur tingkat-atas baru dimulai (sentuhan, pindah
///    mode, interupsi, latar belakang). Setiap pekerjaan async memeriksa
///    epoch-nya sebelum bertindak, sehingga respons lama TIDAK PERNAH
///    dibacakan pada mode/sesi yang baru.
///  * [_listenToken] naik setiap jendela mendengar berakhir, sehingga
///    callback STT yang terlambat diabaikan.
///  * Mikrofon tidak pernah aktif saat TTS berbicara (alur selalu serial).
class LenteraController extends ChangeNotifier {
  LenteraController({
    required this._tts,
    required this._stt,
    required this._info,
    required this._ai,
    required this._weather,
    required this._location,
    this._router = const CommandRouter(),
    DateTime Function()? clock,
    Duration? listenWindow,
    Duration? speechToMicDelay,
    void Function(HapticKind)? haptics,
    Future<void> Function()? openSettings,
    Future<void> Function()? openLocationSettings,
    Duration? retryDelay,
  })  : _clock = clock ?? DateTime.now,
        _listenWindow = listenWindow ?? AppConfig.listenWindow,
        _speechToMicDelay =
            speechToMicDelay ?? const Duration(milliseconds: 450),
        _haptics = haptics ?? _systemHaptics,
        _openSettings = openSettings ?? (() async => openAppSettings()),
        _openLocationSettings = openLocationSettings ??
            (() async => Geolocator.openLocationSettings()),
        _retryDelay = retryDelay ?? AppConfig.retryDelay;

  final SpeechOutput _tts;
  final SpeechInput _stt;
  final InfoAnswerer _info;
  final AiService _ai;
  final WeatherProvider _weather;
  final LocationProvider _location;
  final CommandRouter _router;
  final DateTime Function() _clock;
  final Duration _listenWindow;
  final Duration _speechToMicDelay;
  final void Function(HapticKind) _haptics;
  final Future<void> Function() _openSettings;
  final Future<void> Function() _openLocationSettings;
  final Duration _retryDelay;

  AppMode _mode = AppMode.basic;
  VoiceStatus _status = VoiceStatus.idle;
  String _transcript = '';
  String _question = '';
  String _answer = '';

  int _epoch = 0;
  int _listenToken = 0;
  Timer? _deadline;
  Timer? _restartTimer;
  DateTime _deadlineAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastWords = '';
  int _restarts = 0;
  bool _heardSpeech = false;
  bool _started = false;
  bool _disposed = false;
  bool _wasBackgrounded = false;
  bool _awaitingPermission = false;
  bool _micPermanentlyDenied = false;
  DateTime? _lastSwitchAt;
  String _lastSpokenAnswer = '';
  double _speechRate = AppConfig.defaultSpeechRate;

  bool _isOnline = true;
  bool _connectionRestored = false;
  String _lastCommand = '';
  int _historyIndex = 0;
  List<String> _sentences = const [];
  int _sentenceIndex = 0;

  AppMode get mode => _mode;
  VoiceStatus get status => _status;
  String get transcript => _transcript;
  String get question => _question;
  String get answer => _answer;
  bool get isOnline => _isOnline;

  // ---------------------------------------------------------------- publik

  /// Dipanggil sekali saat Mode Dasar siap: sambutan, lalu mendengar.
  Future<void> onHomeReady() async {
    if (_started || _disposed) return;
    _started = true;
    _ai.startConnectionMonitoring(_onConnectionChanged);
    final e = await _begin();
    if (!await _say(e, Msg.welcome)) return;
    await _listen(e, afterSpeech: true);
  }

  /// Sentuhan pada area layar.
  Future<void> onTap() async {
    if (!_started || _disposed) return;
    if (_status == VoiceStatus.listening) return;
    if (_status == VoiceStatus.speaking || _status == VoiceStatus.processing) {
      _haptics(HapticKind.timeout);
      await interrupt();
      return;
    }
    final e = await _begin();
    if (_micPermanentlyDenied) {
      await _say(e, Msg.openingSettings);
      if (e != _epoch) return;
      _setStatus(VoiceStatus.idle);
      await _openSettings();
      return;
    }
    await _listen(e);
  }

  /// Tekan-tahan: hentikan pembacaan/pemrosesan lalu dengarkan lagi.
  Future<void> onLongPress() => interrupt();

  Future<void> interrupt() async {
    if (!_started || _disposed) return;
    if (_status != VoiceStatus.speaking && _status != VoiceStatus.processing) {
      return;
    }
    final e = await _begin();
    await _listen(e);
  }

  Future<void> onSwipeLeft() async {
    if (_mode == AppMode.basic) await switchMode(AppMode.ai);
  }

  Future<void> onSwipeRight() async {
    if (_mode == AppMode.ai) await switchMode(AppMode.basic);
  }

  Future<void> switchMode(AppMode target) async {
    if (!_started || _disposed || target == _mode) return;
    final now = _clock();
    final last = _lastSwitchAt;
    if (last != null && now.difference(last) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastSwitchAt = now;
    final e = await _begin();
    _mode = target;
    _transcript = '';
    _question = '';
    _answer = '';
    _lastSpokenAnswer = '';
    _lastCommand = '';
    _historyIndex = 0;
    _sentences = const [];
    _ai.clearHistory();
    notifyListeners();
    if (!await _say(e, target == AppMode.ai ? Msg.nowAi : Msg.nowBasic)) return;
    await _listen(e, afterSpeech: true);
  }

  void _onConnectionChanged(bool online) {
    if (_disposed) return;
    _isOnline = online;
    if (online) _connectionRestored = true;
    notifyListeners();
    // Sedang diam: langsung proses antrian tanpa menunggu ketukan.
    if (online && _started && !_wasBackgrounded && _status == VoiceStatus.idle) {
      unawaited(_begin().then(_processQueue));
    }
  }

  Future<void> onBackground() async {
    if (!_started || _disposed || _awaitingPermission) return;
    _wasBackgrounded = true;
    await _begin();
    _setStatus(VoiceStatus.idle);
  }

  Future<void> onResume() async {
    if (!_started || _disposed || _awaitingPermission || !_wasBackgrounded) {
      return;
    }
    _wasBackgrounded = false;
    final e = await _begin();
    await _listen(e);
  }

  // ----------------------------------------------------------- alur dalam

  bool _isStale(int epoch, [int? token]) =>
      _disposed || epoch != _epoch || (token != null && token != _listenToken);

  Future<int> _begin() async {
    final e = ++_epoch;
    _listenToken++;
    _deadline?.cancel();
    _restartTimer?.cancel();
    _ai.cancel();
    await _safe(_tts.stop());
    await _safe(_stt.cancel());
    return e;
  }

  Future<void> _safe(Future<void> f) async {
    try {
      await f;
    } catch (e) {
      AppLog.d('Controller', 'operasi gagal: ${e.runtimeType}');
    }
  }

  void _setStatus(VoiceStatus s) {
    if (_disposed) return;
    _status = s;
    notifyListeners();
  }

  Future<bool> _say(int epoch, String text, {bool assertive = false}) async {
    if (_isStale(epoch)) return false;
    _setStatus(VoiceStatus.speaking);
    try {
      await _tts.speak(text, assertive: assertive);
    } catch (e) {
      AppLog.d('Controller', 'TTS gagal: ${e.runtimeType}');
      _haptics(HapticKind.error);
    }
    return !_isStale(epoch);
  }

  Future<void> _listen(int epoch, {bool afterSpeech = false}) async {
    if (_isStale(epoch)) return;
    if (_connectionRestored) {
      if (await _processQueue(epoch)) return;
      if (_isStale(epoch)) return;
    }
    if (afterSpeech && _speechToMicDelay > Duration.zero) {
      await Future<void>.delayed(_speechToMicDelay);
      if (_isStale(epoch)) return;
    }
    _awaitingPermission = true;
    final SttReadiness readiness;
    try {
      readiness = await _stt.ensureReady();
    } finally {
      _awaitingPermission = false;
    }
    if (_isStale(epoch)) return;

    switch (readiness) {
      case SttReadiness.ready:
        break;
      case SttReadiness.denied:
        _micPermanentlyDenied = false;
        await _failAndIdle(epoch, Msg.micPermission);
        return;
      case SttReadiness.permanentlyDenied:
        _micPermanentlyDenied = true;
        await _failAndIdle(epoch, Msg.micPermissionForever);
        return;
      case SttReadiness.unavailable:
        await _failAndIdle(epoch, Msg.sttUnavailable);
        return;
    }
    _micPermanentlyDenied = false;

    _transcript = '';
    _lastWords = '';
    _restarts = 0;
    _heardSpeech = false;
    final token = ++_listenToken;
    _deadlineAt = _clock().add(_listenWindow);
    _setStatus(VoiceStatus.listening);
    _haptics(HapticKind.listening);
    _deadline?.cancel();
    _deadline = Timer(_listenWindow, () => _onTimeout(epoch, token));
    await _startRecognizer(epoch, token);
  }

  /// Memproses satu pertanyaan antrian. False bila antrian kosong.
  Future<bool> _processQueue(int epoch) async {
    if (_isStale(epoch)) return true;
    _connectionRestored = false;
    final queued = _ai.takeOffline();
    if (queued == null) return false;
    if (!await _say(epoch, Msg.backOnline)) {
      _ai.enqueueOffline(queued);
      return true;
    }
    _connectionRestored = true; // lanjutkan sisa antrian
    _mode = AppMode.ai;
    _setStatus(VoiceStatus.processing);
    await _askAi(epoch, queued);
    return true;
  }

  Future<void> _startRecognizer(int epoch, int token) async {
    if (_isStale(epoch, token)) return;
    try {
      await _stt.start(
        listenFor: AppConfig.recognizerListenFor,
        pauseFor: AppConfig.recognizerPauseFor,
        onResult: (words, isFinal) => _onResult(epoch, token, words, isFinal),
        onEnd: (reason) => _onEnd(epoch, token, reason),
        onSpeechDetected: () => _onSpeechDetected(epoch, token),
      );
    } catch (e) {
      AppLog.d('Controller', 'STT start gagal: ${e.runtimeType}');
      _onEnd(epoch, token, SttEnd.error);
    }
  }

  void _onSpeechDetected(int epoch, int token) {
    if (_isStale(epoch, token) || _status != VoiceStatus.listening) return;
    if (!_heardSpeech) {
      _heardSpeech = true;
      _deadline?.cancel();
      _deadline = Timer(
        AppConfig.recognizerListenFor,
        () => _onTimeout(epoch, token),
      );
    }
  }

  void _onResult(int epoch, int token, String words, bool isFinal) {
    if (_isStale(epoch, token) || _status != VoiceStatus.listening) return;
    final w = words.trim();
    if (w.isEmpty) return;
    _heardSpeech = true;
    _lastWords = w;
    _transcript = w;
    _deadline?.cancel();
    notifyListeners();
    if (isFinal) _finalize(epoch, w);
  }

  void _onEnd(int epoch, int token, SttEnd reason) {
    if (_isStale(epoch, token) || _status != VoiceStatus.listening) return;
    if (_lastWords.isNotEmpty) {
      _finalize(epoch, _lastWords);
      return;
    }
    switch (reason) {
      case SttEnd.permission:
        unawaited(_failAndIdle(epoch, Msg.micPermission));
        return;
      case SttEnd.unavailable:
        unawaited(_failAndIdle(epoch, Msg.sttUnavailable));
        return;
      case SttEnd.network:
        unawaited(_failAndIdle(epoch, Msg.sttNetwork));
        return;
      case SttEnd.error:
        if (_restarts < 1 && _clock().isBefore(_deadlineAt)) {
          _restarts++;
          _restartTimer?.cancel();
          _restartTimer = Timer(const Duration(milliseconds: 300), () {
            unawaited(_startRecognizer(epoch, token));
          });
          return;
        }
        unawaited(_failAndIdle(epoch, Msg.sttError));
        return;
      case SttEnd.noMatch:
        if (_heardSpeech) {
          unawaited(_failAndIdle(epoch, Msg.speechNotRecognized));
          return;
        }
        break;
      case SttEnd.done:
      case SttEnd.speechTimeout:
        break;
    }
    if (!_clock().isBefore(_deadlineAt) || ++_restarts > 2) {
      _onTimeout(epoch, token);
      return;
    }
    _restartTimer?.cancel();
    _restartTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_startRecognizer(epoch, token));
    });
  }

  void _finalize(int epoch, String words) {
    _listenToken++;
    _deadline?.cancel();
    _restartTimer?.cancel();
    unawaited(_safe(_stt.cancel()));
    _transcript = words;
    unawaited(_handle(epoch, words));
  }

  void _onTimeout(int epoch, int token) {
    if (_isStale(epoch, token) || _status != VoiceStatus.listening) return;
    unawaited(_timeoutFlow(epoch));
  }

  Future<void> _timeoutFlow(int epoch) async {
    _listenToken++;
    _restartTimer?.cancel();
    await _safe(_stt.cancel());
    if (_isStale(epoch)) return;
    _haptics(HapticKind.timeout);
    _answer = Msg.timeout;
    await _say(epoch, Msg.timeout);
    if (!_isStale(epoch)) _setStatus(VoiceStatus.idle);
  }

  Future<void> _failAndIdle(int epoch, String message) async {
    _listenToken++;
    _deadline?.cancel();
    _restartTimer?.cancel();
    await _safe(_stt.cancel());
    _haptics(HapticKind.error);
    if (_isStale(epoch)) return;
    _answer = message;
    await _say(epoch, message, assertive: true);
    if (!_isStale(epoch)) _setStatus(VoiceStatus.idle);
  }

  Future<void> _handle(int epoch, String words) async {
    if (_isStale(epoch)) return;
    _setStatus(VoiceStatus.processing);
    final cmd = _router.parse(words, mode: _mode);

    if (cmd is SwitchModeCommand) {
      if (cmd.target == _mode) {
        await _speakResult(
          epoch,
          cmd.target == AppMode.ai ? Msg.alreadyAi : Msg.alreadyBasic,
        );
      } else {
        _lastSwitchAt = null;
        await switchMode(cmd.target);
      }
      return;
    }

    if (cmd is RetryCommand) {
      if (_lastCommand.isEmpty) {
        await _speakResult(epoch, Msg.nothingToRepeat, recordAnswer: false);
      } else {
        await _handle(epoch, _lastCommand);
      }
      return;
    }

    if (cmd is CancelCommand) {
      await _speakResult(epoch, Msg.cancelled, recordAnswer: false);
      return;
    }

    if (cmd is LocationSettingsCommand) {
      if (!await _say(epoch, 'Membuka pengaturan lokasi.')) return;
      _setStatus(VoiceStatus.idle);
      await _safe(_openLocationSettings());
      return;
    }

    if (cmd is RepeatCommand) {
      await _repeatLast(epoch);
      return;
    }

    if (cmd is HistoryCommand) {
      await _history(epoch, cmd.action);
      return;
    }

    if (cmd is ScreenReaderCommand) {
      await _read(epoch, cmd.action);
      return;
    }

    if (cmd is HelpCommand) {
      await _speakResult(
        epoch,
        _mode == AppMode.ai ? Msg.helpAi : Msg.helpBasic,
        recordAnswer: false,
      );
      return;
    }

    if (cmd is SpeechRateCommand) {
      final before = _speechRate;
      _speechRate = await _tts.adjustSpeechRate(cmd.faster ? 0.1 : -0.1);
      if (_isStale(epoch)) return;
      final String msg;
      if (_speechRate == before) {
        msg = cmd.faster ? Msg.speechAtMax : Msg.speechAtMin;
      } else {
        msg = cmd.faster ? Msg.fasterSpeech : Msg.slowerSpeech;
      }
      await _speakResult(epoch, msg, recordAnswer: false);
      return;
    }

    if (cmd is! UnknownCommand) _lastCommand = words;

    if (cmd is BasicCommand) {
      if (cmd.intent == BasicIntent.location) {
        if (!await _say(epoch, Msg.checkingLocation)) return;
        _setStatus(VoiceStatus.processing);
      }

      String text;
      _awaitingPermission = cmd.intent == BasicIntent.location;
      try {
        text = await _info.answer(cmd.intent);
      } catch (_) {
        AppLog.d('Controller', 'layanan dasar gagal');
        text = Msg.genericError;
      } finally {
        _awaitingPermission = false;
      }
      final isLocError = text == Msg.gpsError ||
          text == Msg.locTimeout ||
          text == Msg.locPermission ||
          text == Msg.locPermissionForever ||
          text == Msg.locServiceOff ||
          text == Msg.locNetworkError ||
          text == Msg.locFailed;
      await _speakResult(epoch, text, assertive: isLocError);
      return;
    }

    if (cmd is WeatherCommand) {
      _question = cmd.question;
      notifyListeners();
      if (!await _say(epoch, Msg.checkingWeather)) return;
      _setStatus(VoiceStatus.processing);
      String text;
      var failed = false;
      _awaitingPermission = true; // dialog izin lokasi
      try {
        final fix = await _location.currentFix();
        _awaitingPermission = false;
        final weather = await _weather.fetch(fix.latitude, fix.longitude);
        final place = await _location.placeName(fix);
        final desc = WeatherCodes.get(weather.code);
        final tempRounded = weather.temperature.round();
        final location = place?.shortName ?? 'lokasi Anda';
        final isRainQuestion = cmd.question.toLowerCase().contains('hujan');
        if (isRainQuestion) {
          final isRaining = WeatherCodes.isRaining(weather.code);
          if (isRaining) {
            text = 'Ya, saat ini sedang $desc di $location. '
                   'Suhu $tempRounded derajat Celsius, kelembapan ${weather.humidity} persen.';
          } else {
            text = 'Tidak, cuaca di $location saat ini $desc. '
                   'Suhu $tempRounded derajat Celsius.';
          }
        } else {
          text = 'Cuaca di $location saat ini $desc. '
                 'Suhu $tempRounded derajat Celsius, kelembapan ${weather.humidity} persen';
          if (weather.windSpeed != null) {
            text += ', angin ${weather.windSpeed!.round()} kilometer per jam';
          }
          text += '.';
        }
      } on LocationException catch (e) {
        failed = true;
        text = BasicInfoService.locationErrorMessage(e.failure);
      } on WeatherException catch (e) {
        failed = true;
        text = _weatherMessage(e.failure);
      } catch (_) {
        AppLog.d('Controller', 'cuaca gagal');
        failed = true;
        text = Msg.weatherEmpty;
      } finally {
        _awaitingPermission = false;
      }
      await _speakResult(epoch, text, assertive: failed);
      return;
    }

    if (cmd is AiQuestionCommand) {
      await _askAi(epoch, cmd.question);
      return;
    }

    await _speakResult(epoch, Msg.unknownCommand, recordAnswer: false);
  }

  /// Coba sekali, tunggu 1 detik, coba sekali lagi, baru umumkan error.
  Future<void> _askAi(int epoch, String question) async {
    if (_isStale(epoch)) return;
    _question = question;
    _lastCommand = question;
    notifyListeners();

    if (!_isOnline && _ai.cachedAnswer(question) == null) {
      _ai.enqueueOffline(question);
      await _speakResult(epoch, Msg.offlineQueued, recordAnswer: false);
      return;
    }

    final announced =
        _safe(_tts.speak(Msg.processing)); // status tetap "memproses"
    var result = await _ai.ask(question);
    if (_isStale(epoch)) return;
    var error = _ai.errorOf(result);
    if (error != null && error != AiError.config && error != AiError.empty) {
      await Future<void>.delayed(_retryDelay);
      if (_isStale(epoch)) return;
      result = await _ai.ask(question);
      error = _ai.errorOf(result);
    }
    await announced;
    if (_isStale(epoch)) return;

    if (error != null) {
      await _speakResult(epoch, _aiMessage(error),
          recordAnswer: false, assertive: error != AiError.empty);
      return;
    }
    _historyIndex = 0;
    await _speakResult(epoch, result, speech: SpeechText.forSpeech(result));
  }

  String _aiMessage(AiError e) => switch (e) {
        AiError.network => Msg.networkError,
        AiError.timeout => Msg.aiTimeout,
        AiError.auth => Msg.aiAuth,
        AiError.model => Msg.aiModel,
        AiError.rateLimit => Msg.aiRateLimited,
        AiError.server => Msg.aiServer,
        AiError.empty => Msg.aiEmpty,
        AiError.config => Msg.aiNotConfigured,
      };

  Future<void> _repeatLast(int epoch) => _speakResult(
        epoch,
        _lastSpokenAnswer.isEmpty ? Msg.nothingToRepeat : _lastSpokenAnswer,
        recordAnswer: false,
      );

  Future<void> _history(int epoch, HistoryAction action) async {
    // "Ulangi" di luar riwayat AI = baca ulang jawaban terakhir.
    if (action == HistoryAction.redo && _historyIndex == 0) {
      await _repeatLast(epoch);
      return;
    }
    final target = switch (action) {
      HistoryAction.previous => _historyIndex + 1,
      HistoryAction.next => _historyIndex - 1,
      HistoryAction.second => 1,
      HistoryAction.redo => _historyIndex,
    };
    final answer = _ai.getHistoryAnswer(target);
    if (answer == null) {
      await _speakResult(epoch, Msg.noHistory, recordAnswer: false);
      return;
    }
    _historyIndex = target;
    await _speakResult(epoch, answer);
  }

  /// Membacakan jawaban terakhir per kalimat. Ketuk layar untuk
  /// menyela, lalu ucapkan "lanjut" atau "kembali satu kalimat".
  Future<void> _read(int epoch, ReaderAction action) async {
    switch (action) {
      case ReaderAction.stop:
        await _say(epoch, Msg.stopped);
        if (!_isStale(epoch)) _setStatus(VoiceStatus.idle);
        return;
      case ReaderAction.read:
        _sentences = SpeechText.sentences(_lastSpokenAnswer);
        _sentenceIndex = 0;
      case ReaderAction.back:
        if (_sentenceIndex > 0) _sentenceIndex--;
      case ReaderAction.resume:
        break;
    }
    if (_sentences.isEmpty) {
      await _speakResult(epoch, Msg.nothingToRead, recordAnswer: false);
      return;
    }
    if (_sentenceIndex >= _sentences.length) {
      await _speakResult(epoch, Msg.readingDone, recordAnswer: false);
      return;
    }
    while (_sentenceIndex < _sentences.length) {
      _answer = _sentences[_sentenceIndex];
      if (!await _say(epoch, _answer)) return; // disela: posisi disimpan
      _sentenceIndex++;
    }
    await _listen(epoch, afterSpeech: true);
  }

  String _weatherMessage(WeatherFailure f) {
    switch (f) {
      case WeatherFailure.offline:
        return Msg.networkError;
      case WeatherFailure.timeout:
        return Msg.aiTimeout;
      case WeatherFailure.invalidData:
      case WeatherFailure.server:
        return Msg.weatherEmpty;
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  //  KELUARAN SUARA
  // ──────────────────────────────────────────────────────────────────────────

  Future<void> _speakResult(
    int epoch,
    String display, {
    String? speech,
    bool recordAnswer = true,
    bool assertive = false,
  }) async {
    if (_isStale(epoch)) return;
    _answer = display;
    final spokenText = speech ?? display;
    if (recordAnswer) _lastSpokenAnswer = spokenText;
    if (!await _say(epoch, spokenText, assertive: assertive)) return;
    await _listen(epoch, afterSpeech: true);
  }

  @override
  void dispose() {
    _disposed = true;
    _deadline?.cancel();
    _restartTimer?.cancel();
    _ai.dispose();
    unawaited(_safe(_tts.stop()));
    unawaited(_safe(_stt.cancel()));
    super.dispose();
  }
}