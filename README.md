# LENTERA

**Layanan Informasi Harian Ramah Akses bagi Tunanetra**  
Aplikasi asisten suara berbasis Flutter (Android) yang membantu penyandang tunanetra mengakses informasi harian secara mandiri melalui perintah suara Bahasa Indonesia.

---

## Ringkasan

LENTERA dirancang dengan prinsip *voice-first* dan aksesibilitas: antarmuka kontras tinggi, teks besar rata tengah, umpan balik suara (TTS), serta kendali mikrofon yang sederhana. Aplikasi menyediakan dua mode:

- **Mode Dasar** — informasi harian lokal/cepat (jam, tanggal, lokasi, cuaca) tanpa bergantung AI cloud.
- **Mode AI** — menjawab pertanyaan dalam cakupan terbatas melalui NVIDIA NIM, dengan respons singkat yang ramah dibacakan.

## Fitur Utama

- **Perintah suara Bahasa Indonesia** — jam, hari/tanggal/tahun, lokasi, cuaca, ganti mode, bantuan.
- **TTS & STT** — jawaban dibacakan otomatis (`flutter_tts`) dan perintah dikenali lewat `speech_to_text`.
- **Lokasi akurat** — izin lokasi diminta saat dibutuhkan, GPS presisi multi-sampel, reverse geocoding OpenGeocoding dengan fallback Nominatim, cache lokasi.
- **Cuaca real-time** — cuaca/suhu/peluang hujan berdasarkan koordinat pengguna (Open-Meteo).
- **Kontrol mikrofon suara** — “matikan/hidupkan mic/mikrofon/microfon”, *double-tap* untuk membatalkan dengar/proses.
- **Aksesibilitas** — teks rata tengah, kontras tinggi, target sentuh besar, haptik, status loading/error yang jelas.
- **Mode AI aman** — dibatasi 4 topik: cuaca/suhu hari ini, matematika dasar, informasi umum singkat, berita positif terbaru. Pertanyaan di luar topik ditolak sopan.

## Teknologi

| Komponen | Teknologi |
|---|---|
| Framework | Flutter (Dart), Android |
| STT / TTS | `speech_to_text`, `flutter_tts` |
| Lokasi | `geolocator`, `permission_handler`, OpenGeocoding + Nominatim (OSM) |
| Cuaca | Open-Meteo API |
| AI (opsional) | NVIDIA NIM API (`nvidia/nemotron-3-turbo`) |
| Konfigurasi | `.env` (di-load via `flutter_dotenv`) |

## Struktur Proyek (ringkas)

```text
lib/
  main.dart                 # Entry point, load .env, inisialisasi service
  app.dart                  # Root app
  core/                     # Konfigurasi, pesan, util teks/suara
  command/                  # Router & NLP perintah suara
  services/                 # Lokasi, cuaca, AI, waktu
  state/                    # Controller/state alur suara
  ui/                       # Layar & widget aksesibel
  voice/                    # STT/TTS adapter
assets/                     # Gambar, font, constraints AI
test/                       # Unit & widget tests
docs/                       # Presentasi/dokumen
```

## Prasyarat

- Flutter SDK (sesuai `environment` di `pubspec.yaml`)
- Android SDK / perangkat Android (minSdk sesuai konfigurasi proyek)
- API key (opsional sesuai fitur):
  - **NVIDIA API Key** untuk Mode AI
  - **OpenGeocoding API Key** untuk geocoding alamat presisi (ada fallback Nominatim)

## Mulai Cepat

### 1. Clone & pasang dependensi

```bash
git clone https://github.com/JOSEJOSHUA120/Lentera.git
cd Lentera
flutter pub get
```

### 2. Siapkan environment

Salin contoh env lalu isi nilai yang diperlukan:

```bash
copy .env.example .env
```

Isi `.env`:

```env
NVIDIA_API_KEY=isi_api_key_nvidia
NVIDIA_BASE_URL=https://integrate.api.nvidia.com/v1
NVIDIA_LLM_MODEL=nvidia/nemotron-3.5-lightning-30b-a3b
NVIDIA_STT_MODEL=
NVIDIA_TTS_MODEL=
AI_DAILY_LIMIT=200

OPENGEOCODING_API_KEY=isi_api_key_opengeocoding
```

> **Catatan:** `.env` tidak boleh di-commit. Jangan bagikan API key atau APK yang berisi `.env`.

### 3. Jalankan aplikasi

```bash
flutter clean
flutter pub get
flutter run
```

> Hot reload tidak memuat ulang `.env`. Jika mengubah `.env`, jalankan ulang aplikasi.

### 4. (Opsional) Verifikasi key NVIDIA

```bash
curl -X POST https://integrate.api.nvidia.com/v1/chat/completions \
  -H "Authorization: Bearer $NVIDIA_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"model":"nvidia/nemotron-3.5-lightning-30b-a3b","messages":[{"role":"user","content":"10 + 10"}]}'
```

Respons berisi `20` menandakan key/model valid.

## Contoh Perintah Suara

| Kebutuhan | Contoh ucapan |
|---|---|
| Waktu/tanggal | “Jam berapa sekarang?”, “Hari ini hari apa?”, “Tanggal berapa sekarang?” |
| Lokasi | “Di mana lokasi saya?”, “Alamat lengkap saya” |
| Cuaca | “Cuaca hari ini”, “Apakah hari ini hujan?” |
| Mode | “Ganti ke Mode AI”, “Ganti ke Mode Dasar” |
| Mikrofon | “Matikan mikrofon”, “Hidupkan mic”, “Matikan microfon” |
| Bantuan | “Bantuan” |

**Tips:** mikrofon tidak aktif saat aplikasi sedang berbicara. Ketuk layar dua kali untuk membatalkan, lalu ucapkan perintah.

## Pengujian

```bash
flutter analyze
flutter test
```

## Privasi & Keamanan

- Jangan commit `.env` / API key ke repository.
- `.env` dapat ikut terpaket sebagai asset aplikasi; **jangan membagikan APK** yang berisi key pribadi.
- Data lokasi/koordinat diproses untuk fitur lokasi & cuaca (geocoding/cuaca melalui layanan pihak ketiga sesuai fitur yang dipakai).
- Mode AI dibatasi topik dan memiliki batas harian (`AI_DAILY_LIMIT`).

## Kontribusi

1. Buat branch fitur dari `main`.
2. Pastikan `flutter analyze` dan `flutter test` lulus.
3. Buat Pull Request dengan deskripsi perubahan yang jelas.

## Lisensi

Belum ditentukan. Tambahkan file `LICENSE` sesuai kebutuhan proyek.
