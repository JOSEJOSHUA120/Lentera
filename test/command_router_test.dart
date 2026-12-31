import 'package:flutter_test/flutter_test.dart';
import 'package:lentera3/command/command_router.dart';
import 'package:lentera3/state/lentera_state.dart';

void main() {
  const router = CommandRouter();

  BasicIntent? basic(String s, AppMode m) {
    final c = router.parse(s, mode: m);
    return c is BasicCommand ? c.intent : null;
  }

  AppMode? mode(String s, AppMode m) {
    final c = router.parse(s, mode: m);
    return c is SwitchModeCommand ? c.target : null;
  }

  group('Mode Dasar', () {
    test('waktu', () {
      expect(basic('Jam berapa sekarang?', AppMode.basic), BasicIntent.time);
      expect(basic('Berapa waktu saat ini?', AppMode.basic), BasicIntent.time);
      expect(basic('pukul berapa', AppMode.basic), BasicIntent.time);
    });
    test('hari dan tanggal', () {
      expect(basic('Hari ini hari apa?', AppMode.basic), BasicIntent.date);
      expect(basic('Tanggal berapa sekarang?', AppMode.basic), BasicIntent.date);
    });
    test('lokasi', () {
      expect(basic('Di mana lokasi saya sekarang?', AppMode.basic),
          BasicIntent.location);
      expect(basic('dimana posisi saya', AppMode.basic), BasicIntent.location);
      expect(basic('lokasi', AppMode.basic), BasicIntent.location);
      expect(basic('cek lokasi sekarang', AppMode.basic), BasicIntent.location);
      expect(basic('saya sekarang di mana', AppMode.basic),
          BasicIntent.location);
      expect(basic('alamat sekarang', AppMode.basic), BasicIntent.location);
    });
    test('cuaca dijawab langsung di Mode Dasar', () {
      expect(router.parse('Bagaimana cuaca hari ini?', mode: AppMode.basic),
          isA<WeatherCommand>());
      expect(router.parse('berapa derajat', mode: AppMode.basic),
          isA<WeatherCommand>());
    });
    test('perintah tak dikenal / kosong', () {
      expect(router.parse('blablabla', mode: AppMode.basic),
          isA<UnknownCommand>());
      expect(router.parse('   ', mode: AppMode.basic), isA<UnknownCommand>());
    });
  });

  group('Pindah mode (kedua mode)', () {
    test('ke Mode AI', () {
      expect(mode('LENTERA, buka Mode AI', AppMode.basic), AppMode.ai);
      expect(mode('buka mode a i', AppMode.basic), AppMode.ai);
      expect(mode('Mode AI', AppMode.basic), AppMode.ai);
    });
    test('ke Mode Dasar dan alias mode utama', () {
      expect(mode('LENTERA, buka Mode Dasar.', AppMode.ai), AppMode.basic);
      expect(mode('mode utama', AppMode.ai), AppMode.basic);
      expect(mode('kembali ke mode dasar', AppMode.ai), AppMode.basic);
    });
  });

  group('Mode AI', () {
    test('pertanyaan bebas diteruskan ke AI (bukan cuaca)', () {
      final c = router.parse('Jelaskan apa itu kecerdasan buatan', mode: AppMode.ai);
      expect(c, isA<AiQuestionCommand>());
      expect(
          router.parse('Jelaskan apa itu kecerdasan buatan', mode: AppMode.ai),
          isA<AiQuestionCommand>());
    });
    test('cuaca di Mode AI → ke layanan cuaca', () {
      expect(router.parse('Bagaimana cuaca hari ini?', mode: AppMode.ai), isA<WeatherCommand>());
      expect(router.parse('Apakah sedang hujan?', mode: AppMode.ai), isA<WeatherCommand>());
    });
    test('waktu/lokasi tetap lokal di Mode AI', () {
      expect(basic('Jam berapa sekarang?', AppMode.ai), BasicIntent.time);
      expect(basic('Di mana saya?', AppMode.ai), BasicIntent.location);
      expect(basic('dimana saya sekarang', AppMode.ai), BasicIntent.location);
      expect(basic('saya sekarang di mana', AppMode.ai), BasicIntent.location);
      expect(basic('lokasi', AppMode.ai), BasicIntent.location);
      expect(router.parse('Apa itu lokasi GPS?', mode: AppMode.ai),
          isA<AiQuestionCommand>());
    });
  });

  group('Perintah aksesibilitas suara (kedua mode)', () {
    test('ulangi, bantuan, dan kecepatan bicara', () {
      expect(router.parse('ulangi', mode: AppMode.basic),
          isA<HistoryCommand>());
      expect(router.parse('AI', mode: AppMode.basic), isA<SwitchModeCommand>());
      expect(router.parse('lanjut', mode: AppMode.ai),
          isA<ScreenReaderCommand>());
      expect(
          router.parse('tolong baca ulang', mode: AppMode.ai),
          isA<RepeatCommand>());
      expect(router.parse('bantuan', mode: AppMode.basic), isA<HelpCommand>());
      expect(
          router.parse('daftar perintah', mode: AppMode.ai), isA<HelpCommand>());

      final slower = router.parse('baca lebih pelan', mode: AppMode.ai);
      expect(slower, isA<SpeechRateCommand>());
      expect((slower as SpeechRateCommand).faster, isFalse);

      final faster = router.parse('lebih cepat', mode: AppMode.basic);
      expect(faster, isA<SpeechRateCommand>());
      expect((faster as SpeechRateCommand).faster, isTrue);
    });
  });
}
