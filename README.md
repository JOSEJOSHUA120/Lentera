# LENTERA
Layanan Informasi Harian Ramah Akses bagi Tunanetra (Flutter, Android).

> **Jangan commit `.env` / `.env.old` ke Git. Jangan paste API key ke chat atau screenshot.**
> Key Gemini lama pernah tertulis di `.env.example`: **cabut (revoke)** di Google AI Studio.
> `.env` ikut terbungkus di dalam APK (asset), jadi jangan bagikan APK berisi key Anda.

## Menjalankan
1. Ekstrak ke folder baru. Rename `.env` lama (berisi key Gemini) menjadi `.env.old` bila masih ingin disimpan.
2. Di ZIP ini `.env` sudah disalin dari `.env.example`.
3. Isi `NVIDIA_API_KEY` di `.env` (dari build.nvidia.com).
4. Verifikasi key dan model (opsional, sebelum `flutter run`):
```
curl -X POST https://integrate.api.nvidia.com/v1/chat/completions \
  -H "Authorization: Bearer KEY_ANDA" -H "Content-Type: application/json" \
  -d '{"model":"nvidia/nemotron-3.5-lightning-30b-a3b","messages":[{"role":"user","content":"10 + 10"}],"chat_template_kwargs":{"enable_thinking":false}}'
```
   Jawaban berisi `20` = valid. 401/403 = key salah. 404/410 = model salah atau sudah dihentikan. Timeout = jaringan.
5. `flutter clean`
6. `flutter pub get`
7. `flutter run` (hot reload tidak membaca ulang `.env`)
8. Di Mode AI ucapkan "10 tambah 10" → dijawab "20".
9. Jika gagal, lihat log `[NVIDIA] status=... body=...`.

Daftar model yang tersedia: `curl https://integrate.api.nvidia.com/v1/models -H "Authorization: Bearer KEY_ANDA"`

Membuat .rar: WinRAR → klik kanan folder `Lentera3` → Add to archive → RAR. Hapus `.env` dan `.env.old` dulu jika akan dibagikan.

## Perintah suara
jam berapa · hari apa · tanggal berapa · lokasi saya · cuaca hari ini · AI · mode dasar ·
sebelumnya · berikutnya · ulangi · yang kedua · baca · berhenti · lanjut · kembali satu kalimat ·
perlambat · percepat · coba lagi / muat ulang · batalkan · buka pengaturan lokasi · bantuan

Mikrofon tidak aktif saat aplikasi berbicara: ketuk layar untuk menyela, lalu ucapkan perintah.

## Perbedaan dari spesifikasi
- Nama file/class mengikuti kode asli (`command/command_router.dart`, `VoiceStatus`, `VoiceOrb`, dll).
- UI tidak diubah, sehingga **tidak ada** tombol Coba Lagi/Batalkan/Muat Ulang/Pilih Lokasi/Pengaturan Lokasi, state `disabled` (ikon mic_off), ikon loading 50×40, atau kutipan baru. Fungsinya lewat ketuk/suara ("pilih lokasi" belum ada).
- Ukuran loading tetap seperti asli (44 px; ikon 52 px di Mode AI).
- Branding "Gemini" di layar Mode AI masih ada (bagian UI).
- Model default diganti karena `meta/llama-3.1-8b-instruct` sudah dihentikan di API NVIDIA. Model pengganti tidak mencantumkan bahasa Indonesia sebagai bahasa resmi; jika jawabannya kurang baik, ganti `NVIDIA_LLM_MODEL`.
- STT/TTS memakai `speech_to_text` dan `flutter_tts`. `transcribe()` tersedia tetapi belum dihubungkan ke mikrofon (tidak ada perekam), dan TTS remote tidak diimplementasikan.
- Error diumumkan setelah 2 percobaan, jadi timeout bisa memakan ±31 detik.
- Nama lokasi diambil dari OpenStreetMap Nominatim (koordinat dikirim ke layanan itu); gagal → koordinat disebutkan.
- Pengenalan suara offline bergantung pada paket bahasa di HP.
- `google_generative_ai` dihapus dari `pubspec.yaml`; `provider` dan `intl` ditambahkan.
- `AndroidManifest.xml` tidak diubah: permission dan `<queries>` sudah lengkap.
