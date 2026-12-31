import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/app_config.dart';
import '../core/speech_text.dart';
import '../voice/speech_ports.dart';

enum AiError { network, timeout, auth, model, rateLimit, server, empty, config }

class AiException implements Exception {
  AiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

abstract class AiService {
  /// Tidak melempar: kegagalan dikembalikan sebagai string yang dapat
  /// diperiksa lewat [errorOf], agar controller bisa mencoba ulang.
  Future<String> ask(String question);
  Future<String> transcribe(String audioPath);
  Future<void> speak(String text, {bool assertive = false});

  AiError? errorOf(String result);
  String? cachedAnswer(String question);
  String get modelName;
  String get providerName;
  int get historyCount;

  /// 0 = jawaban terbaru, 1 = sebelumnya, dan seterusnya.
  String? getHistoryAnswer(int index);
  void clearHistory();
  void cancel();
  void startConnectionMonitoring(void Function(bool online) onChanged);
  void stopConnectionMonitoring();
  void enqueueOffline(String question);
  String? takeOffline();
  void dispose();
}

class NvidiaAiService implements AiService {
  NvidiaAiService({
    required this.output,
    http.Client Function()? clientFactory,
  }) : _factory = clientFactory ?? http.Client.new;

  static const _prefix = '__AI_ERROR__:';
  static const _maxPairs = 4;

  final SpeechOutput output;
  final http.Client Function() _factory;

  final List<({String question, String answer})> _history = [];
  final Map<String, String> _cache = {};
  final List<String> _offlineQueue = [];
  final Set<http.Client> _active = {};
  Timer? _checker;
  bool _online = true;
  int _generation = 0;

  @override
  String get providerName => 'NVIDIA NIM';
  @override
  String get modelName => AppConfig.nvidiaLlmModel;
  @override
  int get historyCount => _history.length;

  @override
  AiError? errorOf(String result) => result.startsWith(_prefix)
      ? AiError.values.byName(result.substring(_prefix.length))
      : null;

  String _fail(AiError e) => '$_prefix${e.name}';

  Map<String, String> get _auth =>
      {'Authorization': 'Bearer ${AppConfig.nvidiaApiKey}'};

  @override
  String? cachedAnswer(String question) =>
      _cache[question.trim().toLowerCase()];

  @override
  Future<String> ask(String question) async {
    final q = question.trim();
    if (q.isEmpty) return _fail(AiError.empty);
    if (!AppConfig.isAiConfigured) return _fail(AiError.config);

    final key = q.toLowerCase();
    final cached = _cache[key];
    if (cached != null) {
      _remember(q, cached);
      return cached;
    }

    final url = Uri.parse('${AppConfig.nvidiaBaseUrl}/chat/completions');
    final body = <String, Object>{
      'model': modelName,
      'messages': [
        {'role': 'system', 'content': AppConfig.aiSystemPrompt},
        for (final h in _history) ...[
          {'role': 'user', 'content': h.question},
          {'role': 'assistant', 'content': h.answer},
        ],
        {'role': 'user', 'content': q},
      ],
      'temperature': 0.3,
      'max_tokens': 512,
      // Matikan "berpikir" Nemotron agar jawaban cepat dan tidak kosong.
      // Hanya untuk NVIDIA; provider lain menolak field ini.
      if (url.host.endsWith('nvidia.com') && modelName.contains('nemotron'))
        'chat_template_kwargs': {'enable_thinking': false},
    };

    final generation = _generation;
    final client = _factory();
    _active.add(client);
    try {
      debugPrint('[NVIDIA] POST $url');
      final res = await client
          .post(url,
              headers: {..._auth, 'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(AppConfig.aiTimeout);
      _log(res.statusCode, res.bodyBytes);

      if (res.statusCode != 200) return _fail(_mapStatus(res.statusCode));
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final choices = data['choices'] as List?;
      final message = choices == null || choices.isEmpty
          ? null
          : (choices.first as Map)['message'] as Map?;
      final answer = _cleanTextForTTS(message?['content'] as String? ?? '');
      if (answer.isEmpty) return _fail(AiError.empty);
      if (generation == _generation) {
        _remember(q, answer);
        _cache[key] = answer;
      }
      return answer;
    } on TimeoutException {
      return _fail(AiError.timeout);
    } on SocketException {
      return _fail(AiError.network);
    } on http.ClientException {
      return _fail(AiError.network);
    } catch (e) {
      debugPrint('[NVIDIA] gagal: ${e.runtimeType}');
      return _fail(AiError.server);
    } finally {
      _active.remove(client);
      client.close();
    }
  }

  /// Isi body hanya dicetak pada build debug (dapat memuat jawaban pengguna).
  void _log(int status, List<int> bytes) {
    debugPrint('[NVIDIA] status=$status');
    if (kDebugMode) {
      debugPrint('[NVIDIA] body=${utf8.decode(bytes, allowMalformed: true)}');
    }
  }

  AiError _mapStatus(int s) => switch (s) {
        401 || 403 => AiError.auth,
        404 || 410 => AiError.model,
        429 => AiError.rateLimit,
        _ => AiError.server,
      };

  void _remember(String q, String a) {
    _history.add((question: q, answer: a));
    while (_history.length > _maxPairs) {
      _history.removeAt(0);
    }
  }

  String _cleanTextForTTS(String text) => SpeechText.forDisplay(text
      .replaceAll(RegExp(r'<think>.*?</think>', dotAll: true), '')
      .replaceAll(RegExp(r'\[[^\]]*\]'), ''));

  /// Untuk provider yang menyediakan REST transkripsi. Mengembalikan ''
  /// bila tidak dikonfigurasi atau gagal. Alur mikrofon bawaan memakai
  /// speech_to_text di perangkat.
  @override
  Future<String> transcribe(String audioPath) async {
    if (AppConfig.nvidiaSttModel.isEmpty || !AppConfig.isAiConfigured) return '';
    final url = Uri.parse('${AppConfig.nvidiaBaseUrl}/audio/transcriptions');
    final client = _factory();
    try {
      debugPrint('[NVIDIA] POST $url');
      final request = http.MultipartRequest('POST', url)
        ..headers.addAll(_auth)
        ..fields['model'] = AppConfig.nvidiaSttModel
        ..files.add(await http.MultipartFile.fromPath('file', audioPath));
      final res = await http.Response.fromStream(
              await client.send(request).timeout(AppConfig.httpTimeout))
          .timeout(AppConfig.httpTimeout);
      _log(res.statusCode, res.bodyBytes);
      if (res.statusCode != 200) return '';
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      return (data['text'] as String? ?? '').trim();
    } catch (e) {
      debugPrint('[NVIDIA] transkripsi gagal: ${e.runtimeType}');
      return '';
    } finally {
      client.close();
    }
  }

  @override
  Future<void> speak(String text, {bool assertive = false}) =>
      output.speak(text, assertive: assertive);

  @override
  String? getHistoryAnswer(int index) =>
      index >= 0 && index < _history.length
          ? _history[_history.length - 1 - index].answer
          : null;

  @override
  void clearHistory() => _history.clear();

  /// Menutup hanya request yang sedang berjalan.
  @override
  void cancel() {
    _generation++;
    for (final c in _active.toList()) {
      c.close();
    }
    _active.clear();
  }

  @override
  void startConnectionMonitoring(void Function(bool online) onChanged) {
    _checker?.cancel();
    Future<void> check() async {
      final client = _factory();
      var online = true;
      try {
        // Status HTTP apa pun berarti server terjangkau.
        await client
            .get(Uri.parse('${AppConfig.nvidiaBaseUrl}/models'), headers: _auth)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        online = false;
      } finally {
        client.close();
      }
      if (_checker != null && online != _online) {
        _online = online;
        onChanged(online);
      }
    }

    _checker = Timer.periodic(
        AppConfig.connectionCheckInterval, (_) => unawaited(check()));
    unawaited(check());
  }

  @override
  void stopConnectionMonitoring() {
    _checker?.cancel();
    _checker = null;
  }

  @override
  void enqueueOffline(String question) {
    if (!_offlineQueue.contains(question)) _offlineQueue.add(question);
  }

  @override
  String? takeOffline() =>
      _offlineQueue.isEmpty ? null : _offlineQueue.removeAt(0);

  @override
  void dispose() {
    stopConnectionMonitoring();
    cancel();
  }
}
