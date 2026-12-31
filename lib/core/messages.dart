/// Seluruh kalimat yang diucapkan sistem, terpusat agar mudah diuji/diubah.
class Msg {
  const Msg._();

  static const welcome =
      'Selamat datang di LENTERA. Silakan ucapkan perintah Anda.';
  static const nowAi =
      'Anda sekarang berada di Mode AI. Silakan ajukan pertanyaan.';
  static const nowBasic =
      'Anda sekarang berada di Mode Dasar. Silakan ucapkan perintah.';
  static const alreadyAi = 'Anda sudah berada di Mode AI.';
  static const alreadyBasic = 'Anda sudah berada di Mode Dasar.';

  static const unknownCommand = 'Maaf, perintah belum dikenali. Silakan ulangi.';
  static const speechNotRecognized =
      'Maaf, saya belum menangkap ucapan Anda. Ketuk mikrofon lalu coba lagi.';
  static const sttError =
      'Maaf, mikrofon sedang mengalami kendala. Sentuh layar untuk mencoba lagi.';
  static const timeout =
      'Saya menunggu. Ketuk mikrofon untuk bicara lagi.';
  static const genericError = 'Maaf, terjadi kendala. Silakan coba lagi.';

  static const micPermission =
      'Izin mikrofon diperlukan agar LENTERA dapat mendengarkan Anda. '
      'Sentuh layar untuk memberikan izin.';
  static const micPermissionForever =
      'Izin mikrofon ditolak. Sentuh layar untuk membuka pengaturan aplikasi, '
      'lalu aktifkan izin mikrofon.';
  static const openingSettings =
      'Membuka pengaturan aplikasi. Aktifkan izin mikrofon, lalu kembali ke LENTERA.';
  static const sttUnavailable =
      'Pengenalan suara tidak tersedia di perangkat ini.';
  static const sttNetwork =
      'Layanan pengenalan suara tidak dapat dijangkau. Periksa koneksi internet, '
      'lalu sentuh layar untuk mencoba lagi.';

  static const offline =
      'Tidak dapat terhubung ke internet. Periksa koneksi Anda, lalu coba lagi.';

  static const aiNotConfigured =
      'Layanan AI belum dikonfigurasi pada aplikasi ini.';
  static const aiTimeout =
      'Server terlalu lama merespons. Coba lagi sebentar lagi.';
  static const aiRateLimited =
      'Batas penggunaan layanan AI sedang tercapai. Silakan coba beberapa saat lagi.';
  static const aiServer = 'Layanan AI sedang bermasalah. Silakan coba lagi nanti.';
  static const aiEmpty =
      'Belum ada jawaban saat ini.';
  static const aiTooLong =
      'Pertanyaan terlalu panjang. Coba persingkat pertanyaan Anda.';

  // ──────────────────────────────────────────────────────────────────────────
  //  PESAN BARU: RESPONSI SUARA & PENGENALAN
  // ──────────────────────────────────────────────────────────────────────────



  static const checkingLocation = 'Sebentar, sedang memeriksa lokasi Anda.';
  static const checkingWeather =
      'Sebentar, sedang memeriksa cuaca di lokasi Anda.';

  static const nothingToRepeat = 'Belum ada jawaban yang dapat diulangi.';
  static const slowerSpeech = 'Kecepatan suara diperlambat.';
  static const fasterSpeech = 'Kecepatan suara dipercepat.';
  static const speechAtMin = 'Kecepatan suara sudah paling pelan.';
  static const speechAtMax = 'Kecepatan suara sudah paling cepat.';

  static const helpBasic =
      'Anda berada di Mode Dasar. Anda bisa menanyakan jam berapa, hari dan tanggal, lokasi saya, cuaca, ulangi, baca lebih pelan, atau katakan buka Mode AI.';
  static const helpAi =
      'Anda berada di Mode AI. Ajukan pertanyaan apa saja, atau katakan ulangi, baca lebih pelan, lebih cepat, atau kembali ke Mode Dasar.';

  static const locPermission =
      'Izin lokasi belum diberikan, sehingga lokasi Anda tidak dapat diketahui.';
  static const locPermissionForever =
      'Izin lokasi ditolak. Aktifkan izin lokasi di pengaturan aplikasi untuk memakai fitur ini.';
  static const locServiceOff =
      'Layanan lokasi di perangkat sedang mati. Nyalakan lokasi, lalu coba lagi.';
  static const locTimeout =
      'Waktu habis saat mencari lokasi Anda. Pastikan GPS aktif, lalu coba lagi.';
  static const locNetworkError =
      'Tidak dapat menghubungi layanan lokasi. Periksa koneksi internet Anda.';
  static const locFailed =
      'Lokasi Anda belum dapat ditentukan saat ini. Silakan coba lagi.';
  static const weatherFailed =
      'Maaf, informasi cuaca belum dapat diambil saat ini. Silakan coba lagi.';
  static const weatherTimeout =
      'Waktu habis saat mengambil data cuaca. Silakan coba lagi.';

  static const networkError = 'Terjadi kesalahan jaringan. Coba lagi nanti.';
  static const gpsError =
      'Lokasi belum tersedia. Aktifkan GPS dan izinkan akses lokasi.';
  static const weatherEmpty = 'Data cuaca belum tersedia untuk lokasi ini.';
  static const processing = 'Sedang memproses...';
  static const offlineQueued =
      'Sedang offline (tanpa sinyal). Pertanyaan disimpan antrian dan akan '
      'dijawab saat koneksi kembali.';
  static const backOnline = 'Koneksi kembali. Memproses pertanyaan dalam antrian.';
  static const aiAuth = 'API key ditolak. Periksa NVIDIA API key pada aplikasi.';
  static const aiModel = 'Model AI tidak tersedia. Periksa nama model pada aplikasi.';
  static const noHistory = 'Belum ada jawaban sebelumnya.';
  static const nothingToRead = 'Belum ada teks untuk dibaca.';
  static const readingDone = 'Sudah di akhir teks.';
  static const stopped = 'Pembacaan dihentikan.';
  static const cancelled = 'Dibatalkan.';
}
