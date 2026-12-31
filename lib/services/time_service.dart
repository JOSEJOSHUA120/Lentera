import 'package:intl/intl.dart';

import '../core/indonesian_speech.dart';

/// Kalimat waktu dan tanggal. Membutuhkan initializeDateFormatting('id_ID').
class TimeService {
  const TimeService();

  String time(DateTime t) => IndonesianSpeech.time(t);

  String date(DateTime t) =>
      'Hari ini hari ${DateFormat('EEEE', 'id_ID').format(t)}, '
      'tanggal ${DateFormat('d MMMM y', 'id_ID').format(t)}.';
}
