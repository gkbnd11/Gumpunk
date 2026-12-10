<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" alt="Gumpunk">
</p>

<h1 align="center">Gumpunk</h1>

<p align="center">
  Highlight teks di Preview → langsung diterjemahkan. 100% offline.<br>
  Highlight text in Preview → instantly translated. 100% offline.
</p>

<p align="center">
  <a href="#bahasa-indonesia">Bahasa Indonesia</a> · <a href="#english">English</a>
</p>

---

## Bahasa Indonesia

Gumpunk adalah app kecil untuk macOS yang menerjemahkan teks **begitu kamu highlight** di app **Preview**, tanpa klik kanan dan tanpa menyalin. Cocok untuk membaca jurnal, buku, atau dokumen PDF berbahasa asing.

### Fitur
- **Otomatis**: drag, double-click, atau triple-click teks di Preview, terjemahan langsung muncul.
- **Popup mengambang** di dekat teks, mirip *Look Up*. Bisa di-resize, digeser, dan tetap terbuka saat kamu scroll. Tutup dengan klik di luar popup atau tombol Esc.
- **Mode jendela** kalau kamu lebih suka terjemahan tetap terlihat di samping.
- **Offline dan privat**: memakai mesin terjemahan bawaan Apple (Translation framework). Teks kamu tidak pernah dikirim ke internet.
- Merapikan teks PDF: menyambung baris yang terpotong dan kata yang terpenggal tanda hubung.
- Ukuran huruf bisa diatur, ada ikon di menu bar, bisa dibuka otomatis saat login.
- **Alat anotasi (opsional)**: langsung dari popup kamu bisa highlight, garis bawah, coret, menempel terjemahan sebagai Note, menulis catatan sendiri, dan bookmark halaman. Semua memakai fitur anotasi bawaan Preview.
- Satu kata pun bisa diterjemahkan: untuk teks pendek, Gumpunk menebak bahasanya sendiri.
- Tampilan app dalam **Bahasa Indonesia atau English**.
- 15 bahasa terjemahan, termasuk Indonesia, Inggris, Jepang, Mandarin, Korea, Arab, Jerman, dan Prancis.

### Kebutuhan
- **macOS 15 Sequoia atau lebih baru**
- Mac **Apple Silicon** (M1 dan seterusnya) **atau Intel**

### Cara instal
1. Unduh `Gumpunk-x.y.z.zip` dari halaman [**Releases**](../../releases), lalu ekstrak.
2. Pindahkan `Gumpunk.app` ke folder **Applications**.
3. Buka Gumpunk. Karena app ini gratis dan belum dinotarisasi Apple, macOS akan menolak membukanya saat pertama kali:
   - Buka **System Settings → Privacy & Security**, scroll ke bawah, lalu klik **Open Anyway** di bagian Gumpunk.
   - Atau jalankan di Terminal:
     ```bash
     xattr -dr com.apple.quarantine /Applications/Gumpunk.app
     ```
4. Beri izin **Accessibility**: **System Settings → Privacy & Security → Accessibility → nyalakan Gumpunk**.
5. Saat pertama menerjemahkan, macOS akan meminta kamu mengunduh paket bahasa (cukup sekali).

### Kenapa butuh izin Accessibility?
Untuk **membaca teks yang kamu highlight di Preview**, dan (kalau alat anotasi dinyalakan) untuk menekan perintah menu anotasi Preview atas nama kamu. Gumpunk tidak merekam ketikan, tidak menyimpan isi dokumen, dan tidak terhubung ke internet. Kalau Preview tidak menyediakan teks terpilih secara langsung, Gumpunk menyalinnya sebentar (⌘C) lalu langsung mengembalikan isi clipboard kamu seperti semula.

### Cara pakai
- Buka PDF di Preview, lalu highlight sebuah paragraf.
- Ikon Gumpunk di menu bar (kanan atas) berisi: Aktif/Nonaktif, mode Popup/Jendela, bahasa tujuan, bahasa aplikasi, buka saat login, dan Keluar.
- Menutup jendela Gumpunk (tombol merah atau ⌘W) hanya menyembunyikannya. App tetap aktif sampai kamu memilih **Keluar** atau menekan ⌘Q.
- Popup: tarik pojok kanan bawah untuk resize, double-click pojok itu untuk kembali ke ukuran otomatis, dan tarik bagian judul untuk menggeser.
- **Alat anotasi**: nyalakan lewat tombol *Anotasi* di jendela utama atau menu bar. Arahkan kursor ke tiap tombol untuk melihat keterangannya. Ikon bookmark terisi kalau halaman itu sudah di-bookmark lewat Gumpunk; klik lagi untuk menghapus. Daftar catatan dan bookmark bisa dibuka dari popup.

### Build sendiri
Cukup **Command Line Tools** (`xcode-select --install`), tidak perlu Xcode.
```bash
./build.sh              # → build/Gumpunk.app
./build.sh --install    # build lalu pasang ke /Applications
./build.sh --release    # build lalu buat dist/Gumpunk-x.y.z.zip
```
Untuk membuat ulang ikon dari `Resources/logo.png` (butuh Python + Pillow): `python3 Resources/make_icon.py`.

### Masalah umum
- **Peringatan izin tetap muncul padahal sudah diizinkan**: hapus Gumpunk dari daftar Accessibility (tombol −), buka ulang app-nya, lalu izinkan lagi.
- **Log untuk debugging**:
  ```bash
  defaults write app.gumpunk debugLog -bool true
  ```
  Setelah itu, log tersimpan di `~/Library/Logs/Gumpunk.log`.

---

## English

Gumpunk is a small macOS app that translates text **as soon as you highlight it** in **Preview**, with no right-click and no copying. Made for reading papers, books, and PDFs in a foreign language.

### Features
- **Automatic**: drag-select, double-click, or triple-click text in Preview and the translation appears.
- **Floating popup** next to the text, similar to *Look Up*. It can be resized and moved, and stays open while you scroll. Close it by clicking outside or pressing Esc.
- **Window mode** if you prefer a translation panel on the side.
- **Offline and private**: uses Apple's built-in on-device Translation framework. Your text never leaves your Mac.
- Cleans up PDF text: joins broken lines and rejoins hyphenated words.
- Adjustable text size, a menu bar icon, and an option to open at login.
- **Annotation tools (optional)**: highlight, underline, strike through, add the translation as a Note, write your own note, and bookmark the page, right from the popup. Everything uses Preview's own annotation features.
- Even a single word translates: for short text, Gumpunk guesses the language itself.
- Interface in **English or Bahasa Indonesia**.
- 15 translation languages, including English, Indonesian, Japanese, Chinese, Korean, Arabic, German, and French.

### Requirements
- **macOS 15 Sequoia or later**
- **Apple Silicon or Intel** Mac (universal binary)

### Install
1. Download `Gumpunk-x.y.z.zip` from [**Releases**](../../releases) and unzip it.
2. Move `Gumpunk.app` to **Applications**.
3. Open it. Because the app is free and not notarized by Apple, macOS blocks it the first time:
   - Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Gumpunk.
   - Or run:
     ```bash
     xattr -dr com.apple.quarantine /Applications/Gumpunk.app
     ```
4. Grant **Accessibility**: **System Settings → Privacy & Security → Accessibility → turn on Gumpunk**.
5. The first time you translate, macOS asks you to download the language pack (only once).

### Why Accessibility?
To **read the text you highlight in Preview**, and (when annotation tools are on) to press Preview's annotation menu commands for you. Gumpunk does not log keystrokes, store documents, or connect to the internet. If Preview doesn't expose the selection directly, Gumpunk briefly copies it (⌘C) and then restores your clipboard exactly as it was.

### Usage
- Open a PDF in Preview and highlight a paragraph.
- The menu bar icon (top right) has: Enabled, Popup/Window mode, target language, app language, open at login, and Quit.
- Closing the window (red button or ⌘W) only hides it. Gumpunk keeps running until you choose **Quit** or press ⌘Q.
- In the popup, drag the bottom-right corner to resize, double-click that corner for automatic size, and drag the title area to move it.
- **Annotation tools**: turn them on with the *Annotate* switch in the main window or the menu bar. Hover a button to see what it does. The bookmark icon is filled when the page was bookmarked through Gumpunk; click again to remove it. The notes and bookmarks lists open from the popup.

### Build from source
Only the **Command Line Tools** are needed (`xcode-select --install`), not Xcode.
```bash
./build.sh              # → build/Gumpunk.app
./build.sh --install    # build and install to /Applications
./build.sh --release    # build and create dist/Gumpunk-x.y.z.zip
```
To regenerate the icons from `Resources/logo.png` (needs Python + Pillow), run `python3 Resources/make_icon.py`.

### Troubleshooting
- **Permission warning still shows after allowing it**: remove Gumpunk from the Accessibility list (− button), reopen the app, and allow it again.
- **Debug log**:
  ```bash
  defaults write app.gumpunk debugLog -bool true
  ```
  The log is then written to `~/Library/Logs/Gumpunk.log`.

---

## Lisensi / License
- **Kode sumber:** [MIT](LICENSE). Bebas dipakai, diubah, dan disebarkan. / Free to use, modify, and share.
- **Logo "petri retak"** dan ikon turunannya © petri retak, tidak termasuk lisensi MIT. / The logo and icons are © petri retak and not covered by the MIT license.

Gumpunk tidak berafiliasi dengan Apple. Preview dan macOS adalah merek dagang Apple Inc. / Gumpunk is not affiliated with Apple. Preview and macOS are trademarks of Apple Inc.
