import '../state/lentera_state.dart';

enum BasicIntent { time, date, location }

sealed class Command {
  const Command();
}

class SwitchModeCommand extends Command {
  const SwitchModeCommand(this.target);
  final AppMode target;
}

class BasicCommand extends Command {
  const BasicCommand(this.intent);
  final BasicIntent intent;
}

class AiQuestionCommand extends Command {
  const AiQuestionCommand(this.question);
  final String question;
}

class WeatherCommand extends Command {
  const WeatherCommand(this.question);
  final String question;
}

class RepeatCommand extends Command {
  const RepeatCommand();
}

class HelpCommand extends Command {
  const HelpCommand();
}

class SpeechRateCommand extends Command {
  const SpeechRateCommand({required this.faster});
  final bool faster;
}

enum HistoryAction { previous, redo, next, second }

class HistoryCommand extends Command {
  const HistoryCommand(this.action);
  final HistoryAction action;
}

enum ReaderAction { read, stop, resume, back }

class ScreenReaderCommand extends Command {
  const ScreenReaderCommand(this.action);
  final ReaderAction action;
}

/// Pengganti tombol "Coba Lagi" / "Muat Ulang".
class RetryCommand extends Command {
  const RetryCommand();
}

class CancelCommand extends Command {
  const CancelCommand();
}

class LocationSettingsCommand extends Command {
  const LocationSettingsCommand();
}

class UnknownCommand extends Command {
  const UnknownCommand();
}

/// Mengenali maksud ucapan. Murni (tanpa efek samping) sehingga mudah diuji.
///
/// Aturan:
///  * Perintah pindah mode berlaku di kedua mode.
///  * Mode Dasar: pola longgar untuk waktu/tanggal/lokasi; selain itu
///    perintah tidak dikenali.
///  * Mode AI: bentuk pendek persis ("jam berapa sekarang") dijawab locally,
///    sisanya dikirim ke provider AI aktif.
class CommandRouter {
  const CommandRouter();

  static final _wakePrefix =
      RegExp(r'^(?:(?:hai|halo|hei|hey|ok|oke)\s+)?l[ae]nt[ae]ra\s+');
  static final _wakeSuffix = RegExp(r'\s+l[ae]nt[ae]ra$');

  static const _verbs = r'(?:(?:tolong|silakan|coba)\s+)?';
  static final _toAi = RegExp(
      '^$_verbs(?:(?:buka|masuk|pindah|ganti|beralih|aktifkan)\\s+)?(?:ke\\s+)?mode ai\$');
  static final _toBasic = RegExp(
      '^$_verbs(?:(?:buka|masuk|pindah|ganti|beralih|aktifkan|kembali)\\s+)?(?:ke\\s+)?mode (?:dasar|utama)\$');
  static final _help = RegExp(
      '^$_verbs(?:bantuan|daftar\\s+perintah|perintah\\s+apa\\s+saja|bisa\\s+apa\\s+saja|cara\\s+pakai|panduan)\$');
  static final _slower = RegExp(
      '^$_verbs(?:(?:baca|bicara|suara)\\s+)?(?:lebih\\s+pelan|perlambat(?:\\s+suara)?|pelan\\s+sedikit)\$');
  static final _faster = RegExp(
      '^$_verbs(?:(?:baca|bicara|suara)\\s+)?(?:lebih\\s+cepat|percepat(?:\\s+suara)?|cepat\\s+sedikit)\$');

  static final _weather = RegExp(
      r'\b(?:cuaca|hujan|banjir|angin|suhu|berapa derajat|weather)\b');

  /// Pertanyaan pengetahuan ("mengapa hujan terjadi") bukan laporan cuaca.
  static final _knowledge = RegExp(
      r'^(?:mengapa|kenapa|jelaskan|apa itu|apa penyebab|bagaimana (?:proses|cara|terjadinya))\b');

  /// Pencarian tempat/tujuan (bukan "lokasi saya") agar diteruskan ke AI.
  static final _placeSearch = RegExp(
    r'\b(?:restoran|rumah makan|warung|kafe|cafe|kedai|hotel|penginapan|'
    r'rumah sakit|klinik|apotek|apotek|masjid|mushola|gereja|sekolah|kampus|'
    r'universitas|kantor|bank|atm|spbu|pom bensin|minimarket|supermarket|'
    r'toko|mall|pasar|bandara|stasiun|terminal|halte|parkir|wisata|'
    r'terdekat|di sekitar|sekitar sini|arah ke|rute ke|jalan ke|tujuan)\b',
  );

  static bool _looksLikePlaceSearch(String t) {
    // "lokasi/posisi/alamat saya" tetap diperlakukan sebagai lokasi sendiri.
    final self = RegExp(r'\b(?:saya|aku|kita|gue|gw)\b').hasMatch(t);
    if (_placeSearch.hasMatch(t)) return !self || RegExp(r'\bterdekat\b').hasMatch(t);
    // "cari lokasi ..." tanpa kata diri biasanya mencari tempat.
    if (RegExp(r'^(?:cari|carikan|temukan)\b').hasMatch(t) && !self) return true;
    return false;
  }

  /// Perintah pendek yang harus persis sama.
  static const _exact = <String, Command>{
    'ai': SwitchModeCommand(AppMode.ai),
    'mode dasar': SwitchModeCommand(AppMode.basic),
    'sebelumnya': HistoryCommand(HistoryAction.previous),
    'yang tadi': HistoryCommand(HistoryAction.previous),
    'ulangi': HistoryCommand(HistoryAction.redo),
    'berikutnya': HistoryCommand(HistoryAction.next),
    'selanjutnya': HistoryCommand(HistoryAction.next),
    'yang kedua': HistoryCommand(HistoryAction.second),
    'ulang': RepeatCommand(),
    'ulangi jawaban': RepeatCommand(),
    'ulangi jawabannya': RepeatCommand(),
    'baca ulang': RepeatCommand(),
    'tolong baca ulang': RepeatCommand(),
    'sebutkan ulang': RepeatCommand(),
    'baca': ScreenReaderCommand(ReaderAction.read),
    'berhenti': ScreenReaderCommand(ReaderAction.stop),
    'stop': ScreenReaderCommand(ReaderAction.stop),
    'lanjut': ScreenReaderCommand(ReaderAction.resume),
    'lanjutkan': ScreenReaderCommand(ReaderAction.resume),
    'kembali satu kalimat': ScreenReaderCommand(ReaderAction.back),
    'coba lagi': RetryCommand(),
    'muat ulang': RetryCommand(),
    'batal': CancelCommand(),
    'batalkan': CancelCommand(),
    'buka pengaturan lokasi': LocationSettingsCommand(),
  };

  /// Huruf kecil, tanda baca dibuang, variasi pengejaan "AI" disatukan,
  /// kata panggil "LENTERA" dibuang.
  static String normalize(String raw) {
    var t = raw.toLowerCase();
    t = t.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceAllMapped(
        RegExp(r'\bmode (?:a i|ei ai|e ai|ay ai|a ay|ei ay|ay|ei)\b'), (_) => 'mode ai');
    t = t.replaceFirst(_wakePrefix, '');
    t = t.replaceFirst(_wakeSuffix, '');
    return t.trim();
  }

  Command parse(String raw, {required AppMode mode}) {
    final t = normalize(raw);
    if (t.isEmpty) return const UnknownCommand();

    // Pindah mode via suara
    if (_toAi.hasMatch(t)) return const SwitchModeCommand(AppMode.ai);
    if (_toBasic.hasMatch(t)) return const SwitchModeCommand(AppMode.basic);
    final exact = _exact[t] ??
        _exact[t.replaceFirst(RegExp(r'^(?:tolong|silakan|coba) '), '')];
    if (exact != null) return exact;
    if (_help.hasMatch(t)) return const HelpCommand();
    if (_slower.hasMatch(t)) return const SpeechRateCommand(faster: false);
    if (_faster.hasMatch(t)) return const SpeechRateCommand(faster: true);

    final table = mode == AppMode.basic ? _basicLoose : _basicStrict;
    for (final entry in table.entries) {
      for (final re in entry.value) {
        if (re.hasMatch(t)) {
          // Jangan tangkap pencarian tempat (restoran/lokasi tujuan) sebagai
          // "lokasi saya" — teruskan ke AI agar bisa menjawab bebas.
          if (entry.key == BasicIntent.location && _looksLikePlaceSearch(t)) {
            break;
          }
          return BasicCommand(entry.key);
        }
      }
    }

    // Cuaca dijawab langsung dari Open-Meteo di kedua mode.
    if (_weather.hasMatch(t) && !_knowledge.hasMatch(t)) {
      return WeatherCommand(raw.trim());
    }
    if (mode == AppMode.ai) return AiQuestionCommand(raw.trim());
    return const UnknownCommand();
  }

  // ────────────────────────────────────────────────────────────────────────────
  //  BASIC INTENT REGEX TABLES
  // ────────────────────────────────────────────────────────────────────────────

  static final _basicLoose = <BasicIntent, List<RegExp>>{
    BasicIntent.time: [
      RegExp(r'\b(?:jam|pukul)\s+berapa\b'),
      RegExp(r'\bberapa\s+waktu\b'),
      RegExp(r'\bwaktu\s+(?:saat ini|sekarang|setempat)\b'),
      RegExp(r'\bjam\s+(?:sekarang|saat ini)\b'),
    ],
    BasicIntent.date: [
      RegExp(r'\bhari\s+apa\b'),
      RegExp(r'\btanggal\s+berapa\b'),
      RegExp(r'\btanggal\s+(?:sekarang|hari ini|saat ini)\b'),
      RegExp(r'\bhari\s+dan\s+tanggal\b'),
      RegExp(r'\bhari ini tanggal\b'),
    ],
    BasicIntent.location: [
      RegExp(r'^(?:lokasi|posisi|alamat)$'),
      RegExp(
        r'\b(?:cek|info|lihat|beritahu|tahu)\s+(?:lokasi|posisi|alamat)\b',
      ),
      RegExp(
        r'\bcari\s+(?:lokasi|posisi|alamat)\s+(?:saya|aku|kita|saat ini|sekarang|terkini)\b',
      ),
      RegExp(
        r'\b(?:di\s*mana|dimana)\s+(?:lokasi|posisi|letak|tempat)?\s*(?:saya|aku|kita)\b',
      ),
      RegExp(r'\b(?:di\s*mana|dimana)\s+(?:ini|sekarang)\b'),
      RegExp(
        r'\b(?:lokasi|posisi|alamat)\s+(?:saya|aku|saat ini|sekarang|terkini)\b',
      ),
      RegExp(
        r'\b(?:saya|aku|kita)\s+(?:(?:sekarang|saat ini)\s+)?(?:sedang\s+|lagi\s+)?(?:ada\s+|berada\s+)?di\s*mana\b',
      ),
      RegExp(r'\b(?:ini|sekarang)\s+(?:ada\s+)?di\s*mana\b'),
      RegExp(r'\b(?:ini\s+)?(?:di\s+)?(?:jalan|daerah|wilayah)\s+apa\b'),
    ],
  };

  static const _pre = r'^(?:(?:sekarang|hari ini) )?';
  static const _post = r'(?: sekarang| saat ini| hari ini| ini)?$';

  static final _basicStrict = <BasicIntent, List<RegExp>>{
    BasicIntent.time: [
      RegExp('$_pre(?:jam|pukul) berapa$_post'),
      RegExp(r'^(?:berapa )?waktu(?: saat ini| sekarang)$'),
    ],
    BasicIntent.date: [
      RegExp('$_pre(?:hari apa|tanggal berapa)$_post'),
    ],
    BasicIntent.location: [
      RegExp('^(?:cek |info |lihat |beritahu )?(?:lokasi|posisi|alamat)(?: (?:saya|aku))?$_post'),
      RegExp('$_pre(?:ada )?(?:di mana|dimana) (?:lokasi |posisi |letak |tempat )?(?:saya|aku|kita)(?: berada)?$_post'),
      RegExp('$_pre(?:saya|aku|kita) (?:(?:sekarang|saat ini) )?(?:sedang |lagi )?(?:ada |berada )?(?:di mana|dimana)$_post'),
      RegExp('$_pre(?:lokasi|posisi|alamat) (?:saya|aku) (?:ada )?(?:di mana|dimana)$_post'),
      RegExp(r'^(?:di mana|dimana) (?:ini|sekarang)$'),
      RegExp(r'^(?:ini )?(?:di )?(?:jalan|daerah|wilayah) apa(?: ini| sekarang)?$'),
    ],
  };
}
