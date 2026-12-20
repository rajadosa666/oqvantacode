# Oqvanta — Product Brief & Draft PRD

**Status:** Konsep produk awal  
**Nama:** Oqvanta (nama ciptaan; makna brand ditetapkan di bawah)  
**Kategori:** Coding agent lokal dengan aplikasi desktop dan TUI  
**Bahasa implementasi utama:** Zig  
**Janji produk:** **“Tugas masuk, perubahan teruji keluar.”**

## Makna nama & identitas visual

**Oqvanta** adalah nama ciptaan, bukan kata dari bahasa tertentu dan bukan akronim. Makna brand-nya: **mengubah intent developer menjadi kemajuan coding yang terlihat dan terverifikasi**—dari tugas, ke perubahan, sampai bukti bahwa pemeriksaan benar-benar dijalankan. Nama ini diasosiasikan dengan orientasi, gerak maju, dan hasil yang bisa dipercaya.

**Logo resmi:** simbol abstrak tiga-loop dengan titik tengah hangat, dipasangkan dengan wordmark lowercase `oqvanta` berhuruf tebal. Simbol tanpa teks menjadi versi ikon mandiri; lockup horizontal simbol+wordmark menjadi versi utama. File master SVG berada di `oqvanta-brand/`: `oqvanta-logo-only.svg`, `oqvanta-lockup.svg`, dan `oqvanta-wordmark.svg`. Bentuk final ditrace dari kandidat visual yang dipilih pengguna; konsep dan draft sebelumnya tetap eksplorasi, bukan identitas resmi.


---

## 1. Ringkasan produk

**Oqvanta** adalah coding agent yang membantu developer menuntaskan pekerjaan di repository mereka—bukan sekadar menghasilkan potongan kode. Pengguna memberi tugas; Oqvanta memahami konteks repository, menyusun pendekatan, mengubah kode, menjalankan pemeriksaan yang relevan, lalu menyajikan perubahan beserta bukti hasilnya.

Oqvanta hadir lewat dua antarmuka:

1. **Desktop** untuk menjalankan dan memantau tugas, meninjau rencana/diff, melihat proses, dan mengatur workspace maupun model.
2. **TUI** untuk pengalaman terminal yang interaktif dan berorientasi keyboard—bukan CLI dengan sekumpulan subcommand untuk menjalankan task atau otomasi script.

Keduanya memakai **satu implementasi core agent berbasis Zig** dan kontrak Command/Event yang sama. Pada versi awal, binary desktop dan TUI menjalankan instance core masing-masing dengan sesi terpisah; belum ada sinkronisasi sesi live atau daemon bersama.

### Posisi produk

> **Oqvanta membawa tugas coding dari instruksi sampai perubahan yang sudah diperiksa—dengan langkah dan buktinya terlihat.**

Pembeda utama bukan klaim bahwa AI “selalu benar”, melainkan status pekerjaan yang transparan: apa yang diminta, file apa yang berubah, perintah apa yang dijalankan, mana yang lolos/gagal, dan apa yang masih perlu perhatian developer.

---

## 2. Masalah yang ingin diselesaikan

Coding agent sering dapat mengedit kode, tetapi developer masih harus:

- memberi konteks repository dan aturan proyek berulang kali;
- memastikan agent membuat rencana yang masuk akal sebelum mengubah file;
- mencari tahu apa saja yang berubah setelah agent selesai;
- menjalankan test, lint, build, atau pemeriksaan lain sendiri;
- memilah antara pekerjaan selesai, pemeriksaan yang gagal, dan klaim agent yang belum dibuktikan;
- memulihkan pekerjaan ketika agent berhenti, gagal, atau menghasilkan perubahan yang tidak diinginkan.

**Oqvanta mengikat siklus kerja tersebut dalam satu alur yang bisa ditinjau:** task → plan → implementasi → pemeriksaan → bukti → keputusan developer.

---

## 3. Pengguna sasaran

### Pengguna utama
- Developer solo yang ingin mendelegasikan bug kecil, fitur, refactor, dan pekerjaan rutin.
- Developer yang bekerja di terminal dan menginginkan kontrol yang jelas atas perubahan agent.
- Tim kecil yang perlu melihat apa yang dikerjakan agent tanpa mengadopsi platform pengembangan baru.

### Bukan fokus awal
- Pengguna nonteknis yang meminta Oqvanta membangun dan meng-host aplikasi penuh tanpa memahami repository.
- Otomasi produksi tanpa pengawasan atau tanpa batas izin.
- Pengganti Git, editor, sistem CI, atau code review manusia.

---

## 4. Prinsip produk

1. **Selesai berarti ada hasil yang bisa diperiksa.** Agent tidak boleh menyamakan “saya sudah selesai” dengan test yang benar-benar lolos.
2. **Bukti di atas klaim.** Tampilkan perintah, exit code, ringkasan output, file berubah, dan diff yang relevan.
3. **Fleksibel tanpa memperketat sistem atau menambah friksi.** Oqvanta harus capable dan extensible, bukan dibatasi oleh allowlist/approval berlebihan. Penambahan fitur tidak boleh diam-diam mempersempit akses, menambah approval untuk operasi rutin, atau mengubah default izin yang sudah dipilih pengguna. Instruksi eksplisit pengguna menjadi intent untuk pekerjaan yang diminta; tanya atau minta otorisasi hanya saat scope ambigu, ada secret/consent eksternal, atau tindakan berisiko tinggi yang belum jelas. Kontrol/permission tambahan bersifat opsional dan tidak boleh menggantikan perilaku sederhana yang sudah disepakati.
4. **Transparan dan bisa dipulihkan.** Tampilkan progres, simpan checkpoint, dan jelaskan cara melanjutkan atau membatalkan.
5. **Bekerja di repository pengguna.** Kode dan perintah dijalankan lokal; kirim konteks ke model hanya sesuai provider dan konfigurasi pengguna.
6. **Satu engine, satu kontrak, dua client.** Desktop dan TUI memakai implementasi core serta definisi Command/Event yang sama; sesi aktif terpisah di versi awal.
7. **Satu sesi yang tahan lama.** Jangan memaksa pengguna membuka sesi baru hanya karena konteks model penuh atau model berganti; pertahankan transcript dan state sesi, lalu susun ulang active context secara terkontrol. Sesi ini berumur panjang, bukan klaim bahwa jendela konteks model benar-benar tak terbatas.

---

## 5. Alur kerja inti

### 5.1 Memulai tugas
Pengguna memilih repository/workspace dan menulis permintaan, misalnya: “Tambahkan validasi email di endpoint signup dan buat test untuk input yang tidak valid.” Oqvanta membaca aturan proyek dari format instruksi umum yang diverifikasi serta `.oqvanta/` rules sendiri, menampilkan file/sumber aturan yang diterapkan, dan memeriksa status Git sebelum mulai. Oqvanta tidak membuat atau mengubah rules proyek diam-diam.

### 5.2 Memahami dan merencanakan
Agent menginspeksi file yang relevan, lalu membuat rencana singkat yang memuat:
- pemahaman tugas dan kriteria selesai;
- area/file yang mungkin disentuh;
- langkah implementasi;
- pemeriksaan yang akan dijalankan;
- risiko atau pertanyaan yang belum terjawab.

Pada roadmap P1, jika informasi teknis perlu diverifikasi, agent dapat melakukan web/docs research read-only: mencari dokumentasi resmi, membaca halaman, dan menautkan sumber di jawaban/timeline. Web research tidak memberi izin untuk mengubah layanan eksternal.

Untuk pekerjaan yang ambigu atau berisiko, agent bertanya sebelum melakukan tindakan yang bergantung pada jawaban. Gunakan **panel/kartu klarifikasi terstruktur** di timeline task: agent dapat menawarkan pilihan tunggal atau ganda, opsi “lainnya”, dan kolom jawaban bebas agar pengguna bisa mengetik sendiri. Pertanyaan bukan approval—tujuannya memperoleh konteks/keputusan; approval tetap khusus untuk persetujuan tindakan. Jawaban masuk ke transcript dan active context task utama, lalu agent melanjutkan pada session ID yang sama tanpa meminta pengguna mengulang instruksi. Tahan langkah yang bergantung pada jawaban dan tampilkan status menunggu; jangan meneruskan tindakan yang memerlukan asumsi yang belum dikonfirmasi. Untuk task sederhana, produk dapat menawarkan mode cepat dengan ringkasan rencana dan opsi persetujuan.

### 5.3 Mengimplementasikan
Setelah rencana disetujui sesuai mode yang dipilih, agent membaca dan mengedit file, menambah atau memperbarui test, serta menggunakan terminal sesuai izin. Setiap tindakan ditampilkan sebagai event pada timeline.

### 5.4 Memverifikasi
Oqvanta memeriksa diff dan memilih pemeriksaan berdasarkan konfigurasi repository atau rekomendasi agent. Pemeriksaan dapat mencakup test terarah, test suite, lint, format, typecheck, dan build. Agent tidak boleh menandai pemeriksaan sebagai lulus jika perintah tidak benar-benar berjalan dan keluar dengan sukses.

### 5.5 Menyerahkan hasil
Ringkasan akhir menyebut:
- apa yang diubah dan alasannya;
- file yang berubah;
- pemeriksaan yang dijalankan dan statusnya;
- pemeriksaan yang tidak dijalankan beserta alasannya;
- risiko, keterbatasan, atau pekerjaan lanjutan;
- tombol/aksi untuk meninjau diff, mencoba ulang pemeriksaan, melanjutkan, atau membuang perubahan.

**Status akhir minimum:** `Selesai terverifikasi`, `Selesai dengan pemeriksaan gagal`, `Perlu perhatian`, atau `Dibatalkan`. Tidak ada status hijau jika kriteria verifikasi belum terpenuhi.

### 5.6 Mengembangkan Oqvanta lewat chat
Pengguna dapat meminta Oqvanta mengubah konfigurasi atau menambahkan kemampuan dengan bahasa biasa, misalnya: “Tambahkan provider ini”, “Pasang MCP server untuk Linear”, “Tambahkan skill dari repository ini”, atau “Hubungkan akun GitHub saya.” Agent menjelaskan langkah, mengumpulkan input yang dibutuhkan lewat secure UI/OAuth bila perlu, menjalankan setup yang diminta, menguji koneksi, lalu merangkum perubahan. Pengguna tidak harus mencari format config atau membuka Settings untuk menyelesaikan setup; Settings tetap tersedia untuk inspeksi dan kontrol manual.

---

## 6. Mode kerja dan kontrol

### Mode agent
- **Compass:** agent mengeksplorasi workspace dengan read/search tools Oqvanta dan menyusun rencana. Direct file-write tools dan shell dinonaktifkan; pengguna meninjau rencana lalu dapat beralih ke Foundry. Ini menghindari mutasi saat Compass aktif tanpa memakai OS sandbox.
- **Foundry:** agent mengimplementasikan tugas memakai file tools Oqvanta dan shell/terminal native sebagai subprocess lokal di workspace, menjalankan pemeriksaan, dan menyajikan diff/evidence. Shell mewarisi hak akses akun OS pengguna; ia tidak dikurung oleh sandbox OS.

### Access profiles dan approval
Mode agent (**Compass/Foundry**) terpisah dari access profile. Inspirasi DeepSeek Harness hanya pada pemisahan batas akses dan approval; Oqvanta mencatat keduanya secara terpisah agar pengguna tahu mana yang membatasi tool Oqvanta dan mana yang meminta persetujuan.
- **Lookout:** direct file-write tools dan shell dinonaktifkan; pembatasan di tingkat aplikasi, bukan OS sandbox.
- **Workshop (default Foundry):** direct file tools dibatasi ke root workspace, sementara shell berjalan native dengan cwd workspace dan hak akses OS pengguna. Shell tetap dapat mengakses file/jaringan di luar workspace; ini batas kerja/control aplikasi, bukan containment OS. Jelaskan dengan jelas dan gunakan approval untuk perintah berisiko/di luar scope tanpa mengulang konfirmasi untuk operasi rutin yang diminta.
- **Open Gate:** mengizinkan direct file tools di luar workspace dan akses shell penuh; bukan default, dipilih secara eksplisit dengan penjelasan yang jelas.
- **Tidak memakai OS sandbox/container/VM untuk menjalankan shell.** Oqvanta menggunakan shell/terminal native pengguna. Perizinan Oqvanta tidak boleh mengklaim mencegah proses shell yang diizinkan dari membaca/menulis di luar workspace atau mengakses jaringan bila akun OS mengizinkannya.
- Permintaan akses ke lokasi lain dapat diberikan sebagai grant aplikasi yang sempit dan tercatat untuk direct file tools; grant itu tidak membatasi shell native. Tampilkan batas ini dengan jelas.
- **Balanced / Auto-run** adalah preferensi tingkat otonomi/approval, bukan pengganti Compass/Foundry atau access profile. Auto-run tidak mengubah hak OS, dan tidak menonaktifkan pembatasan direct file tools.
- Tidak merencanakan matriks konfigurasi allow/ask/block terpisah untuk setiap tool; access profiles dan approval policy yang sudah ada menjadi kontrol utama agar pengaturan tidak terlalu rumit atau penuh friksi.


### Batas izin yang tidak menghambat
- Workspace adalah batas default untuk direct file tools dan cwd kerja shell; bukan batas OS untuk shell native. Pengguna dapat memberi grant tambahan untuk direct file tools lewat chat; Oqvanta mencatat cakupan grant dan tidak meminta izin berulang untuk grant yang sama. Setiap UI/summary harus membedakan batas aplikasi dari akses shell yang mengikuti akun OS.
- Tampilkan perintah dan aktivitas terminal secara live; jangan mewajibkan konfirmasi untuk setiap operasi rutin atau setiap command yang jelas diperlukan oleh task.
- Minta konfirmasi bila operasi destruktif/irreversible atau berdampak eksternal, scope belum disetujui, atau permintaan pengguna ambigu. Instruksi eksplisit seperti “pasang package ini” atau “hubungkan GitHub” menjadi persetujuan untuk memulai alur tersebut.
- Credential tidak diketik atau dicatat dalam transcript biasa. Gunakan secure input/keychain atau alur OAuth/device authorization; pengguna tetap menyetujui akses pada halaman provider bila diwajibkan.
- Integrasi, provider, MCP server, skills, dan koneksi GitHub harus dapat dikonfigurasi lewat chat—bukan hanya lewat halaman Settings atau edit file config manual. Settings tetap menjadi tempat memeriksa/mengelola hasilnya.
- Oqvanta menargetkan workflow Git/GitHub lengkap secara bertahap: branch, stage/review, commit, push, sign-in, membuat/melihat pull request, mencari/mengimpor issue, dan mengelola issue atas instruksi pengguna. Agent dapat meninjau PR, membaca checks/review comments, menyiapkan perbaikan, dan memperbarui PR; merge hanya atas permintaan eksplisit. Komentar, assign/label, perubahan status/close issue, push, merge, dan deploy tidak otomatis: tampilkan target/preview, jalankan hanya sesuai instruksi eksplisit, dan konfirmasi hanya di boundary eksternal/berisiko yang belum tercakup.

### Git dan pemulihan
- Deteksi branch dan perubahan yang sudah ada sebelum task.
- Jangan menimpa perubahan pengguna yang belum di-commit.
- Tawarkan checkpoint melalui patch/snapshot sebelum implementasi.
- Perlihatkan diff sebelum pengguna menerima atau membuang pekerjaan.
- Opsi isolasi memakai Git worktree dapat menjadi fitur tahap berikutnya; MVP harus aman ketika bekerja langsung pada working tree yang dipilih.

---

## 7. Antarmuka desktop

> **Status UI/UX: eksploratif, belum dikunci.** Susunan layar, pola interaksi, styling, serta motion di bagian ini adalah hipotesis awal untuk prototipe—bukan spesifikasi permanen. Revisi atau hapus berdasarkan uji pakai, keterbacaan, performa, aksesibilitas, dan feedback pengguna.

### Navigasi utama
1. **Workspace** — daftar repository dan status Git.
2. **Task** — input tugas, mode kerja, pilihan model, dan izin.
3. **Run** — timeline langkah agent, status, dan kontrol pause/stop.
4. **Review** — diff per file, hasil pemeriksaan, dan ringkasan akhir.
5. **Settings** — provider/model, aturan proyek, izin, tema, dan data lokal.

### Layar utama task
- Kolom kiri: daftar task/sesi dengan status.
- Area tengah: percakapan dan timeline proses.
- Panel kanan: plan, file yang berubah, verifikasi, dan izin aktif.
- Aksi yang selalu mudah ditemukan: **Pause**, **Stop**, **Review changes**, dan **Run checks**.

### Persyaratan pengalaman
- Bisa membuka kembali task yang sudah berjalan/berhenti.
- Status verifikasi mudah dibedakan; gagal tidak disamarkan sebagai selesai.
- Diff dapat dibaca tanpa kehilangan konteks file.
- Perubahan yang belum diterima tetap terlihat dan tidak diam-diam dibuang.
- Pertanyaan klarifikasi agent tampil sebagai kartu/panel interaktif di timeline, terpisah secara visual dan semantik dari kartu approval. Dukung pilihan tunggal/ganda, opsi jawaban lain, dan input bebas; tampilkan status menunggu sampai pengguna mengirim jawaban, lalu lanjutkan task di sesi yang sama.
- Antarmuka mendukung keyboard, skala teks yang nyaman, dan tema gelap/terang.
- **Arah pengalaman desktop:** jadikan aplikasi desktop terasa nyaman dipakai lama, kaya karakter visual, dan menyenangkan untuk ditunggu—bukan panel chat statis yang membosankan. Gunakan motion yang lebih ekspresif dan berlapis saat agent bekerja, tetapi jaga hierarki informasi, fokus pada task, dan kenyamanan mata; UI/UX detail tetap eksploratif sampai diuji.
- Manfaatkan motion nanoui pada transisi panel/tab, pesan dan tool card baru, perubahan status, approval, toast, hover/press, dan indikator menunggu. Untuk waiting state, gunakan kombinasi indikator hidup, animasi progres/aktivitas, perubahan fase kerja, dan micro-interactions yang memberi rasa agent benar-benar bergerak; hindari spinner monoton sebagai satu-satunya feedback. Motion boleh kaya dan punya personality, tetapi harus singkat/responsif, hemat CPU, tidak mengganggu aksi, serta tidak menimbulkan kesan progres palsu.
- **Saat tool sedang berjalan, UI tidak boleh tampak diam atau macet:** tampilkan tool/aksi yang sedang dikerjakan, status fase (mis. memulai, menjalankan, membaca output, menyelesaikan), elapsed time, dan indikator animasi aktif selama proses benar-benar hidup—meski model belum mengirim token baru. Jika ada output/progress nyata, tampilkan pembaruannya; jika belum ada, gunakan animasi indeterminate dan teks jujur seperti “masih berjalan, belum ada output”, bukan persen progres karangan. Setelah **30 detik tanpa output**, tampilkan notice halus “belum ada output” beserta elapsed time, tetapi tetap label `running` selama proses hidup; ambang ini bukan deteksi macet dan tidak boleh auto-stop. Bedakan tegas `running`, `waiting for approval/input`, `no recent output`, `completed`, `failed`, dan `cancelled`; berikan Pause/Stop yang mudah ditemukan. Jika heartbeat/proses hilang atau timeout nyata, tampilkan peringatan/stalled state dan pilihan retry/stop, jangan membiarkan spinner seolah semuanya normal.
- Fokuskan area aktivitas pada tool yang sedang aktif; kartu yang selesai diringkas, sementara tool paralel dikelompokkan agar status tiap proses tetap terbaca. Kartu aktif menampilkan fase, durasi, dan ringkasan/output terbaru; log lengkap dapat dibuka dan di-scroll.
- Saat menunggu model, tampilkan status yang berubah dan indikator hidup; render token segera saat diterima, jangan menunda streaming demi efek ketikan atau animasi. Animasi harus tetap berjalan/berhenti dengan baik saat tab tidak aktif, request pause/cancel, atau task gagal.
- Sediakan **Reduce motion / Animasi mati** dan, bila sesuai, tingkat intensitas motion. Informasi penting harus tetap terbaca tanpa warna atau animasi; hormati preferensi reduced-motion sistem.

---

## 8. Antarmuka TUI

> **Status UI/UX: eksploratif, belum dikunci.** Layout, shortcut, glyph, redraw, dan animasi di bagian ini adalah arah awal yang boleh berubah setelah prototipe dan pengujian. Jangan menganggap detail visual/motion sebagai komitmen permanen.

TUI adalah pengalaman terminal interaktif Oqvanta—bukan antarmuka command-line berbasis subcommand, dan bukan target otomasi script/CI pada MVP. Pengguna meluncurkan Oqvanta lalu bekerja di dalam antarmuka terminal penuh.

### Struktur TUI
- Panel workspace dan task/sesi dengan status yang mudah dipindai.
- Area percakapan dan timeline aktivitas agent.
- Panel plan, file yang berubah, izin aktif, dan status verifikasi.
- Tampilan diff serta output pemeriksaan yang bisa dibuka tanpa meninggalkan sesi.
- Status provider/model dan kontrol task yang selalu terlihat.

### Interaksi
- Navigasi keyboard yang konsisten dengan shortcut yang terlihat dan dapat dipelajari.
- Streaming respons dan event proses secara langsung.
- Buat task, tinjau plan, setujui tindakan, pause/lanjut/stop, tinjau diff, serta jalankan ulang pemeriksaan dari dalam TUI.
- Dialog interaktif untuk memilih workspace, mengatur provider, dan mengubah izin.
- TUI dan desktop memakai kontrak state/event dan aturan task yang sama; sesi aktif dibuat terpisah pada versi awal.
- Di terminal, gunakan spinner/glyph berganti, indikator progress, elapsed time, serta highlight perubahan. Batasi redraw agar nyaman di terminal lambat/SSH; status penting tetap jelas tanpa animasi.
- Sediakan opsi konfigurasi untuk mematikan animasi.

### Batas produk
- Tidak menyediakan subcommand seperti `run`, `plan`, `status`, `review`, atau `checks` sebagai antarmuka produk.
- Tidak menyediakan mode headless, exit code workflow, atau output JSON untuk CI/script pada MVP.
- TUI tetap memerlukan cara untuk meluncurkan aplikasi dari terminal; peluncuran itu bukan berarti Oqvanta menyediakan CLI task-management.

---

## 9. Spesifikasi teknis awal

### Arah arsitektur

```text
`oqvanta-desktop` (nanoui) ─┐
                             ├── shared Zig core implementation
`oqvanta` (libvaxis/vxfw) ──┘   ├── Agent runtime / task state / policy
                                 ├── Workspace/projects & Git
                                 ├── Tools: file, search, shell, tests
                                 ├── Attachments, usage/budget tracking, backup/restore (roadmap)
                                 ├── Extension/catalog manager + managed DSH runtime (roadmap)
                                 ├── Task board, diagnostics, web/docs research (roadmap)
                                 ├── Chat-driven setup: providers, MCP, skills, GitHub
                                 ├── Credential/OAuth handoff
                                 ├── Model/provider adapters
                                 ├── Verification & evidence
                                 └── Local session store (sessions separate initially)
```

Kedua executable mengimpor modul core yang sama; bukan berarti harus ada satu proses/daemon yang selalu berjalan. Untuk MVP, tidak perlu HTTP server atau IPC: masing-masing client menjalankan instance core sendiri dan membuat sesi sendiri. Data sesi boleh disimpan di storage lokal yang sama, tetapi sesi memiliki ID dan sumber client yang jelas. Pada roadmap background tasks setelah MVP, task yang dipilih pengguna untuk terus berjalan setelah window ditutup mungkin memerlukan supervisor/core service lokal serta IPC/event replay; desainnya harus menjaga satu pemilik task yang jelas, recovery checkpoint, dan tidak mengulang tool yang sudah selesai. Kolaborasi multi-user P2 memerlukan server coordination self-hosted tersendiri dengan autentikasi/invite, role, event sync, dan workspace yang dimiliki host; hal ini tidak mengubah model sesi lokal pada MVP.

### Kontrak Command/Event

Di versi pertama, kontrak cukup berupa tipe Zig yang dipakai bersama dalam satu proses. Makna event dan aturan izin harus sama di kedua client.

Contoh command UI ke core: `CreateSession`, `SendPrompt`, `CancelTurn`, `SubmitClarificationAnswer`, `ApproveTool`, `DenyTool`, `ChangeModel`, `AddProvider`, `InstallMCP`, `AddSkill`, `ConnectGitHub`.

Contoh event core ke UI: `SessionCreated`, `AssistantTextDelta`, `ToolStarted`, `ToolOutput`, `ClarificationRequired`, `ClarificationAnswered`, `ApprovalRequired`, `SetupProgress`, `CredentialRequired`, `IntegrationConnected`, `ToolFinished`, `TurnFinished`, `AgentError`. Klarifikasi dan approval adalah event/flow berbeda; jawaban klarifikasi menjadi bagian transcript/task context yang melanjutkan sesi.

Nanoui dan libvaxis hanya mengirim command serta menyajikan event. Agent loop, keputusan izin, dan pencatatan bukti tetap dimiliki core. Handoff atau sesi live lintas client ditunda sampai benar-benar dibutuhkan; fitur itu kelak memerlukan IPC/event replay dan aturan siapa yang boleh mengendalikan sesi.

### Prinsip implementasi Zig
- Core, aturan izin, pengelolaan proses, task state, TUI, dan desktop app ditulis dalam Zig.
- Pin compiler Zig stabil dan versi/commit dependency di konfigurasi build; baseline awal yang disarankan adalah Zig 0.17.1, setelah build kedua UI berhasil diverifikasi.
- Pisahkan modul core dari frontend nanoui/libvaxis; core tidak mengimpor library UI.
- Gunakan modul kecil dengan batas interface yang jelas; hindari mengikat seluruh produk ke satu provider.
- Interaksi dengan sistem operasi, Git, shell, dan provider dibungkus di belakang interface agar dapat diuji dan dipindah-platform.
- Kelola proses child secara eksplisit: timeout, pembatalan, exit status, stdout/stderr, dan penghentian proses turunan.
- Data task disimpan lokal dengan format berversi agar sesi dapat dibuka kembali setelah aplikasi diperbarui.
- Sediakan logging diagnostik yang dapat dibagikan pengguna secara sadar; jangan menyimpan secret dalam log.

### Model dan provider
Oqvanta adalah agent runtime sendiri, bukan sekadar tampilan untuk coding agent lain. Core mengatur siklus tool-use, pembacaan/penulisan file, batas izin, dan pemeriksaan. Provider dipisahkan lewat adapter agar model/provider dapat diganti tanpa mengubah perilaku workspace.

**Pilihan provider — katalog, bukan ketergantungan tunggal:** pada layar pemilihan provider, sediakan katalog beberapa pilihan yang bisa dibandingkan. Jalur awal yang diprioritaskan: **OpenCode melalui ACP, API endpoint OpenAI-compatible dengan API key, dan model lokal**; OpenCode bukan satu-satunya pilihan. Tambahkan adapter khusus provider lain dan sumber model gratis lintas provider secara bertahap, setelah jalur akses/adapter terverifikasi. Katalog menandai dengan jelas mana yang siap dipakai, memerlukan setup eksternal, atau masih direncanakan; tampilkan metode autentikasi, status gratis/berbayar hanya bila terverifikasi, batas penggunaan yang diketahui, dan kebijakan data. Jangan mengklaim akses free-tier OpenCode melalui ACP eksternal sudah terverifikasi, jangan memanggil endpoint free-tier OpenCode langsung, dan jangan hardcode daftar model gratis yang berubah. Model/opsi ditampilkan dari katalog/provider yang aktif dan diperbarui; tandai status serta tanggal verifikasi bila relevan.

**Integrasi awal yang sudah dipilih:** OpenCode dijalankan melalui ACP (`opencode acp`) sebagai satu opsi hosted awal; Oqvanta tidak memerlukan OpenCode Desktop dan sebaiknya dapat mendeteksi/menawarkan pengelolaan CLI serta autentikasi resmi OpenCode. Pada saat setup/pemilihan provider, berikan beberapa alternatif yang benar-benar didukung atau jelaskan dengan jujur jika adapter/provider tersebut masih menyusul—jangan menjebak pengguna pada OpenCode saja. Provider/harness gratis tambahan (mis. Freebuff) bukan otomatis kompatibel; verifikasi jalur integrasinya sebelum menjanjikan dukungan.

**Rancangan provider credentials:** satu provider dapat menyimpan beberapa API key terpisah, dengan label/status, uji koneksi, pemilihan manual, cooldown, serta rotasi otomatis default hanya untuk kegagalan retryable yang aman (mis. rate limit, gangguan jaringan sementara, atau 5xx) dan sebelum jawaban mulai di-stream. Jangan memutar key tanpa batas untuk semua error; invalid credential/konfigurasi dilaporkan dengan jelas. Jika streaming jawaban sudah dimulai, jangan failover diam-diam di tengah respons; laporkan kegagalan. Catat key yang dicoba dan alasan failover secara transparan. Jangan menyiratkan beberapa key menambah kuota—key dari akun yang sama dapat berbagi limit. Simpan tiap secret melalui secure storage, jangan sebagai satu string gabungan atau dalam transcript/log.

**Rancangan MVP/provider roadmap:** pertahankan provider interface agar katalog dapat memuat pilihan dari adapter yang tersedia, dengan status jelas untuk integrasi yang belum siap. Integrasi OpenCode ACP tetap menjadi adapter hosted pertama; endpoint kompatibel API dan model lokal adalah jalur awal katalog, sementara provider khusus/harness gratis lain ditambahkan setelah jalur masing-masing terverifikasi. Fallback lintas model/provider tersedia sebagai kebijakan yang dapat diatur pengguna dengan mode `Off` (default), `Ask before switching`, atau `Auto with visible notice`. Pengguna memilih/menyusun urutan fallback dan kondisi error yang boleh memicu perpindahan; saat diaktifkan, setiap perpindahan menampilkan provider/model asal, tujuan, dan alasan—tidak pernah fallback diam-diam. Gagal setelah output/stream mulai tidak memicu failover di tengah jawaban; laporkan error. Fallback tidak mengubah model pilihan utama sesi secara permanen. Ini berbeda dari rotasi multi-key retryable di dalam provider yang sama.

### Library UI
- **Desktop:** [nanoui](https://github.com/justrach/nanoui) untuk antarmuka desktop native yang ditulis dalam Zig.
- **TUI:** [libvaxis](https://github.com/rockorager/libvaxis) untuk rendering terminal dan input; gunakan framework widget `vxfw` sebagai titik awal, lalu validasi kesesuaiannya dengan kebutuhan layout Oqvanta.
- **Core:** tetap satu library/core Zig bersama; kedua UI menjadi frontend tipis yang memakai task state, agent runtime, izin, dan bukti verifikasi yang sama.
- **Referensi UI:** gunakan `nanoterm` sebagai contoh aplikasi terminal desktop berbasis nanoui dan pola integrasi agent/terminal; jadikan referensi desain/implementasi, bukan dependency runtime Oqvanta.
- Jangan menaruh logika agent atau aturan keamanan di dalam komponen UI. UI hanya mengirim aksi ke core dan menampilkan state/event.

**Baseline versi:** gunakan rilis Zig stabil, dengan Zig 0.17.1 sebagai kandidat awal, lalu pin versi compiler serta commit nanoui/libvaxis di `build.zig.zon`. Sebelum mengunci, lakukan spike integrasi: bangun kedua frontend dalam satu build graph dan uji terminal resize/input, streaming panjang, diff besar, serta shutdown/cancel. Referensi upstream yang diperiksa mencantumkan nanoui pada Zig 0.17.x dan libvaxis pada Zig 0.17.1; kompatibilitas tetap harus dibuktikan lewat build dan test.

### Platform awal yang disarankan
- Prioritas rilis awal: Linux dan macOS, dengan Windows dinilai melalui spike proses/shell serta packaging.
- Jangan menjanjikan kesetaraan platform sebelum proses, terminal, path, dan tool Git diuji pada masing-masing OS.

---

## 10. Data dan privasi

- Secara default, kode, konfigurasi repository, dan riwayat task disimpan lokal.
- Konteks yang dikirim ke provider dijelaskan secara ringkas; pengguna dapat melihat provider aktif.
- Secret dan file sensitif dikecualikan melalui aturan default dan konfigurasi proyek.
- Pengguna dapat menghapus riwayat/sesi lokal.
- Backup/restore (roadmap P1): pilih sesi, lampiran, dan pengaturan/konfigurasi yang akan disimpan, tampilkan preview, dan simpan ke file/folder lokal yang dipilih pengguna; tidak ada cloud sync otomatis. API keys/credential dikecualikan default dan hanya masuk lewat pilihan eksplisit yang aman.
- Lampiran (roadmap P1) diproses lokal sejauh mungkin; sebelum kirim, UI menunjukkan lampiran dan status dukungan. Hanya kirim konten yang provider/model aktif dukung, gunakan OCR gambar bila tersedia atau jelaskan kebutuhan model vision; jangan membuang lampiran diam-diam.
- Catatan token/estimasi biaya/budget disimpan lokal dan dibedakan dari angka billing resmi provider; estimasi hanya ditampilkan bila metadata harga tersedia dan diberi label.
- Telemetri non-esensial harus opt-in; crash report tidak menyertakan isi source code atau prompt secara default.
- Provider eksternal memiliki kebijakan retensi dan penggunaan data sendiri; UI harus mengingatkan pengguna untuk memeriksanya.

---

## 11. MVP

**Keputusan scope — core-first:** MVP memprioritaskan coding loop yang dapat diandalkan (task → plan → implementasi → verifikasi → review), panel klarifikasi, pilihan provider dasar, serta desktop activity/status/animasi tool yang jelas. Fitur parity tambahan dari referensi tetap dicatat di P1/P2; jangan memasukkan semuanya ke MVP sekaligus.

### Wajib untuk MVP
- Dua executable dari satu codebase: `oqvanta` membuka TUI, `oqvanta-desktop` membuka desktop app; tidak ada subcommand CLI untuk task.
- Desktop app dengan workspace, task, timeline, diff, dan status pemeriksaan.
- Core agent Zig yang dapat membaca/mencari file, mengedit file, menjalankan perintah yang diizinkan, dan mempertahankan konteks sesi.
- Memuat instruksi proyek dari format umum yang didukung dan `.oqvanta/` rules; tampilkan file/sumber yang berlaku dan jangan mengubah aturan repo diam-diam.
- Panel klarifikasi interaktif untuk pertanyaan agent: pilihan tunggal/ganda, jawaban bebas, status menunggu, dan melanjutkan task yang sama setelah jawaban; flow ini terpisah dari approval tindakan.
- Desktop frontend berbasis nanoui dan TUI berbasis libvaxis (uji `vxfw`); keduanya memakai implementasi core dan kontrak Command/Event yang sama, tetapi sesi terpisah di MVP.
- Katalog pemilihan provider dengan beberapa jalur awal yang diprioritaskan: OpenCode melalui ACP (`opencode acp`), API key ke endpoint OpenAI-compatible, serta model lokal. Katalog membedakan integrasi siap pakai, yang memerlukan setup eksternal, dan yang direncanakan; hanya opsi dengan adapter yang tersedia dan teruji boleh diaktifkan. OpenCode ACP adalah adapter hosted awal, bukan satu-satunya pilihan; Oqvanta dapat mendeteksi/mengelola instalasi CLI dan memulai autentikasi resmi, tanpa mensyaratkan OpenCode Desktop. Provider khusus serta sumber model gratis lintas provider ditambahkan bertahap setelah akses/adapter diverifikasi; tampilkan biaya/free status, metode login, batas penggunaan, dan kebijakan data secara jujur. Jangan mengklaim free-tier eksternal via ACP atau provider/harness lain kompatibel sebelum diverifikasi. Adapter/harness tetap terpisah dari core Oqvanta.
- Setup provider pertama dapat dimulai dan diselesaikan lewat chat dengan secure credential input. Provider API langsung mendukung beberapa key terpisah per provider (label, tes, pemilihan manual); rotasi otomatis hanya untuk error retryable sebelum stream dimulai. Fallback lintas model/provider **Off** pada MVP; konfigurasi fallback chain menjadi roadmap, dengan default tetap Off dan perpindahan terlihat jika kelak diaktifkan. API integrasi dirancang agar MCP, skills, GitHub login, dan capability lain juga dapat ditambahkan lewat pola percakapan yang sama.
- Mode Compass/Foundry yang berbeda di tingkat aplikasi: Compass menonaktifkan mutasi dan shell; Foundry memakai file tools Oqvanta serta shell/terminal native. Sediakan access profiles Lookout, Workshop, dan Open Gate dengan approval yang jelas, tanpa OS sandbox; jelaskan bahwa shell berjalan dengan hak akses OS pengguna.
- Deteksi perubahan Git yang sudah ada dan perlindungan terhadap overwrite.
- Menjalankan test/lint/build secara eksplisit, mencatat perintah, exit code, dan ringkasan output.
- Ringkasan akhir berbasis bukti; kegagalan pemeriksaan ditampilkan dengan jelas.
- Pause/stop, timeout, konfigurasi lokal, dan log yang tidak membocorkan secret.
- Dokumentasi instalasi, konfigurasi provider, dan contoh penggunaan.

### Sengaja tidak masuk MVP
- Subagents dan multi-agent orchestration; fitur ini masuk roadmap setelah core single-agent stabil.
- Eksekusi cloud dan SSH/remote workspaces pada MVP; SSH workspace menjadi kandidat P2 setelah alur lokal stabil.
- Auto-commit, auto-push, auto-merge, dan auto-deploy.
- Integrasi Jira/Linear issue tracker pada MVP; GitHub issue workflows (search/import/context/mutasi eksplisit) dan PR review masuk P1.
- Marketplace publik pihak ketiga yang terbuka tanpa kurasi/validasi. Katalog provider untuk opsi yang benar-benar didukung masuk onboarding; katalog searchable in-app untuk MCP/skills dan plugin Oqvanta masuk roadmap setelah core, extension API, dan threat model siap.
- Kolaborasi realtime multi-user pada MVP; self-hosted remote collaboration masuk P2 setelah task/session persistence dan izin stabil.
- Klaim verifikasi formal atau jaminan bug-free.

---

## 12. Kriteria penerimaan MVP

MVP dapat dianggap siap diuji oleh pengguna ketika:

1. Pengguna dapat membuka repository, menulis task, meninjau plan, dan meminta implementasi.
2. Agent dapat mengubah lebih dari satu file tanpa kehilangan perubahan pengguna yang sudah ada.
3. Pengguna dapat melihat diff yang dihasilkan dan menghentikan proses agent.
4. Test atau perintah pemeriksaan dapat dijalankan dan direkam bersama exit code-nya.
5. UI tidak menampilkan status “terverifikasi” ketika test gagal, tidak tersedia, atau tidak dijalankan.
6. Task yang terputus dapat dibuka kembali atau memberi penjelasan yang jelas bahwa task tidak bisa dilanjutkan.
7. Operasi di luar scope yang sudah diminta/diizinkan pengguna atau tindakan irreversible yang tak terduga harus meminta persetujuan; aksi yang jelas diminta tidak memicu approval berulang.
8. TUI dan desktop mengikuti semantik Command/Event yang sama; sesi aktifnya tetap terpisah pada MVP.
9. Log tidak menyertakan nilai secret yang terdeteksi dalam output standar.
10. Ada automated tests untuk izin, state transition, pembatalan proses, pencatatan bukti, dan status akhir.
11. Compass menonaktifkan file-write tools dan shell, termasuk untuk subagent. Workshop membatasi direct file tools ke root/grant aplikasi aktif; dokumentasi/UI menyatakan bahwa shell native tidak diisolasi dan dapat mengakses resource sesuai hak OS pengguna.
12. UI membedakan direct-file access controls dari approval policy, memberi preview/approval yang sesuai untuk command berisiko, dan tidak menyebutnya OS sandbox atau menjanjikan containment filesystem/network/proses.
13. Ketika agent membutuhkan keputusan/konteks, UI menampilkan kartu klarifikasi dengan pilihan dan input bebas; pengguna dapat menjawab, jawaban tercatat di task context, dan task melanjutkan pada sesi yang sama. Klarifikasi tidak disalahartikan sebagai approval dan tindakan yang bergantung pada jawaban tidak dijalankan sebelum dijawab.

---

## 13. Metrik keberhasilan

### Metrik produk
- Persentase task yang berakhir dengan status final yang jujur dan memiliki ringkasan pemeriksaan.
- Persentase task yang pengguna terima setelah meninjau diff.
- Waktu dari task dimulai sampai hasil pertama siap ditinjau.
- Frekuensi pengguna harus mengulang instruksi karena konteks/aturan proyek tidak terbaca.
- Rasio task gagal karena masalah produk (crash, kehilangan sesi, izin salah) dibanding kegagalan task sebenarnya.

### Metrik kepercayaan
- Insiden perubahan tak diinginkan atau overwrite: target **nol** pada rilis awal.
- Verifikasi yang dilaporkan lulus tetapi tidak pernah dijalankan: target **nol**.
- Pengguna dapat menemukan perintah dan alasan di balik status akhir tanpa membaca log mentah.

Jangan mengoptimalkan jumlah baris kode atau jumlah task yang dijalankan sebagai metrik utama.

---

## 14. Risiko dan mitigasi

- **Kualitas provider/tool calling berbeda-beda.** Mulai dengan provider yang stabil; adapter dan tes kontrak mencegah ketergantungan melebar.
- **Perintah shell berisiko.** Balanced mode, scope workspace yang bisa diperluas lewat chat, konfirmasi hanya untuk aksi yang benar-benar berisiko/ambigu, timeout, dan log eksekusi.
- **Agent merusak perubahan lokal.** Pemeriksaan status Git, checkpoint, diff, dan larangan overwrite diam-diam.
- **Integrasi dua library UI atau dukungan platform belum sesuai kebutuhan.** Pertahankan core Zig independen dari nanoui/libvaxis, pin versi yang kompatibel, dan uji build serta perilaku UI pada tiap OS sebelum menjanjikan dukungan.
- **Build lintas OS dan terminal berbeda.** Uji platform secara terpisah dan nyatakan batas dukungan dengan jujur.
- **Biaya atau privasi provider tidak jelas.** Tampilkan provider/model aktif dan informasi bahwa kebijakan data/billing provider berlaku.
- **“Verified” disalahpahami sebagai bebas bug.** Definisikan sebagai pemeriksaan yang benar-benar berjalan dan lolos, bukan jaminan kebenaran menyeluruh.

---

## 15. Rencana pengembangan bertahap

### Tahap 0 — Validasi teknis
- Pin compiler Zig stabil dan versi dependency; kandidat baseline Zig 0.17.1.
- Buat dua executable kosong (`oqvanta` dan `oqvanta-desktop`) yang mengimpor modul core yang sama.
- Spike proses child, streaming stdout/stderr, cancellation, timeout, file watcher, dan packaging.
- Pilih provider pertama dan uji streaming/tool calling.
- Buat prototipe satu alur task sampai pemeriksaan selesai.
- Validasi integrasi nanoui + libvaxis/vxfw dalam satu build graph; jalankan build/test pada OS sasaran.

### Tahap 1 — TUI MVP
- Workspace, konfigurasi, plan, izin, edit, pemeriksaan, status akhir, sesi lokal.
- Fokus membuktikan kualitas core agent dan safety sebelum memperluas UI.

### Tahap 2 — Desktop MVP
- UI desktop pada core dan format sesi yang sama.
- Review diff, timeline, task list, dan pengelolaan konfigurasi.

### Tahap 3 — Kematangan produk
- P1 setelah core stabil: usage/cost dashboard, backup/restore lokal, lampiran, terminal PTY dan editor ringan desktop, workflow Git/GitHub sampai issue/PR review, task board, background recovery/notifikasi, multi-workspace projects, indeks simbol lokal, project memory, diagnostics, web/docs research, dual planning, command palette/slash commands, aturan proyek, dan image generation untuk aset proyek yang user-initiated.
- Worktree isolation, provider tambahan dan fallback-chain settings (default Off), pencarian sesi, project checks, integrated GitHub issue workflows, PR review/fix, serta integrasi CI.
- P2 sesudah fondasi lokal matang: session fork/branch, quick launcher global, anotasi visual browser/screenshot, custom agent profiles, agent teams dengan shared notes/messaging/file-change notifications, hooks opt-in, local schedules, SSH workspace, browser automation, Computer Use eksperimen, voice, video analysis, user-initiated deployment, dan self-hosted multi-user collaboration.

### Fitur opsional — backlog tanpa jadwal atau urutan wajib
- **Self-development dan personalisasi Oqvanta:** pengguna dapat meminta AI mengedit source code Oqvanta sendiri, menjalankan build dan pemeriksaan lokal, lalu memilih apakah akan memakai build hasilnya. Tujuannya memberi kebebasan membentuk build lokal sendiri: menambah kemampuan yang belum tersedia secara resmi, atau menghapus/menonaktifkan kemampuan/plugin opsional yang tidak diinginkan (misalnya plugin dari DeepSeek), tanpa menunggu pemilik Oqvanta merilis perubahan upstream. Jika tersedia, gunakan extension/plugin point; jika tidak, perubahan dapat dibuat langsung pada source lokal. Tidak memerlukan VPS atau rilis publik—cukup checkout repository serta toolchain/dependensi build yang sesuai. Ini fitur opsional, bukan scope MVP/P1/P2, blocker, atau prasyarat fitur lain; boleh diambil kapan saja bila pengguna memilih dan kapasitas tersedia. User-initiated; tampilkan diff dan hasil build/test, hormati access profile yang dipilih, dan jangan mengubah izin/default atau mengganti build aktif diam-diam. Perubahan lokal dapat memerlukan penyesuaian saat mengambil update upstream.

---

## 16. Hal yang masih perlu diputuskan

Keputusan ini sengaja belum dikunci oleh product brief:

1. Detail implementasi katalog provider dan UX pengelolaan CLI/auth OpenCode. Pilihan awal yang diprioritaskan ialah OpenCode ACP, API OpenAI-compatible, dan model lokal; khusus provider/free models lain perlu verifikasi akses. Rotasi multi-key otomatis hanya untuk error retryable sebelum stream dimulai; klasifikasi error, retry limit, dan cooldown perlu diuji teknis. Kebijakan fallback lintas provider/model sudah dipilih: configurable, default Off, dan tidak boleh diam-diam; uji klasifikasi error, notifikasi, serta mode Ask/Auto.
2. Konfirmasi dan pin baseline Zig 0.17.1 serta versi/commit nanoui/libvaxis setelah spike build.
3. Urutan peluncuran: TUI lebih dulu, desktop lebih dulu, atau keduanya bersama.
4. Pola interaksi keyboard, konfigurasi file final, dan cara aplikasi TUI diluncurkan/dipasang.
5. Strategi distribusi: binary per OS, package manager, atau keduanya.
6. Aturan file instruksi proyek yang dibaca (misalnya format spesifik Oqvanta atau kompatibilitas dengan format yang sudah umum).
7. Validasi teknis adapter/bridge semua kategori plugin DSH secara bertahap: pemetaan capability, UI-only/DSH-only, runtime managed, lifecycle, versi, performa, dan keamanan. Arah produk sudah dipilih: runtime DSH dikelola Oqvanta, capability yang kompatibel dijembatani ke Oqvanta, dan plugin yang tidak dapat dijembatani diberi label DSH-only.

**Rekomendasi produk:** kunci provider pertama dan versi dependency yang kompatibel melalui spike kecil; pertahankan core, kebijakan keamanan, task state, dan format bukti tetap independen dari provider maupun kedua UI.

---

## 17. Ringkasan satu kalimat

**Oqvanta adalah coding agent lokal berbasis Zig—tersedia sebagai desktop app dan TUI—yang mengubah permintaan developer menjadi perubahan kode yang bisa ditinjau, menjalankan pemeriksaan nyata, dan menyerahkan hasil beserta buktinya.**

---

## 18. Parity terhadap coding agent lain

Dari referensi produk lain, target Oqvanta adalah **parity pada alur coding yang penting**, bukan mengejar semua permukaan dan fitur pesaing.

### Persyaratan interaksi extensibility
Provider, model, MCP, skills, login GitHub, dan integrasi lain harus bisa ditambahkan atau diatur melalui percakapan dengan agent. Chat adalah jalur utama untuk memulai setup; Settings menjadi jalur inspeksi/opsional, bukan satu-satunya cara. Jangan menambahkan approval berulang yang tidak perlu; minta user hanya untuk credential/OAuth consent atau efek samping yang nyata.

Sediakan **katalog MCP dan skills di dalam Oqvanta** agar pengguna dapat mencari, menelusuri, dan memeriksa opsi tanpa berpindah-pindah aplikasi untuk discovery. Katalog memberi sumber/link asal, deskripsi, pembuat, versi/update, kompatibilitas, lisensi jika tersedia, status verifikasi/trust, serta ringkasan tool/izin dan data yang dapat diakses. Pengguna dapat memulai pemasangan dari katalog atau meminta lewat chat; sebelum aktivasi, tampilkan konfigurasi dan efek akses yang relevan, gunakan secure input untuk credential, uji koneksi MCP, dan sediakan cara meninjau, memperbarui, menonaktifkan, atau menghapus integrasi. Katalog in-app bukan persetujuan otomatis atas konten pihak ketiga; entri yang belum diverifikasi diberi label jelas.

Tambahkan **sistem ekstensi/plugin Oqvanta** yang terinspirasi dari pendekatan DeepSeek Harness “everything is a plugin”: ekstensi dapat menambahkan capability melalui interface stabil (mis. provider/model adapter, tools, skills/workflows, serta extension points UI yang disetujui), sementara core Oqvanta tetap mengontrol sesi, izin, audit, dan lifecycle. Sediakan katalog plugin di dalam Oqvanta—bisa menjadi bagian dari satu area **Catalog/Extensions** bersama Provider, MCP, dan Skills—dengan pencarian teks, kategori/filter, detail plugin, sumber/repository, versi, kompatibilitas dengan versi Oqvanta, aktivitas pembaruan, status verifikasi, serta install/update/disable/uninstall yang terlihat progres dan hasilnya. Tampilkan preview capability/izin dan sumber kode sebelum install atau enable; sediakan riwayat operasi dan cara rollback/uninstall.

[DSH Plugin Hub](https://dsh-plugin.org/) menjadi salah satu feed katalog plugin DSH yang ditampilkan dengan label **katalog komunitas pihak ketiga**, bukan katalog resmi DeepSeek. Oqvanta mempertahankan tautan ke sumber/repository asli dan menjalankan pemeriksaan kompatibilitasnya sendiri terhadap versi runtime Oqvanta/DSH; badge verifikasi komunitas bukan jaminan keamanan atau kompatibilitas Oqvanta.

**Arah kompatibilitas plugin DSH yang dipilih pengguna:** target jangka panjang adalah mendukung seluruh kategori katalog DSH melalui adapter/bridge. Oqvanta mengelola runtime DSH lokal (instalasi, peluncuran, versi kompatibel yang dipin, pembaruan/rollback) sehingga pengguna tidak perlu menjalankan CLI manual. Oqvanta tetap menjadi UI dan agent utama; capability plugin yang bisa dijembatani diekspos ke Oqvanta, sementara plugin yang hanya mengubah UI DSH diberi label **DSH-only** dan tidak mengubah UI Oqvanta secara diam-diam. Ini adalah target kompatibilitas bertahap, bukan klaim bahwa semua plugin langsung berfungsi saat rilis awal.

Instalasi plugin tidak otomatis mengaktifkannya. Pengguna meninjau sumber, versi, kompatibilitas, serta capability/izin yang dideklarasikan, lalu mengaktifkan secara eksplisit. Jelaskan bahwa plugin pihak ketiga berjalan lokal dengan hak akun OS pengguna; deklarasi izin dan access profile Oqvanta bukan OS sandbox atau containment. Uji kelayakan runtime, lifecycle, pemetaan API/capability, versi, dan keamanan sebelum mengiklankan plugin tertentu sebagai kompatibel.

### P0 — parity inti
- Streaming respons serta aktivitas tool; task status yang jelas dan dapat dipulihkan.
- Mode Compass/Foundry dan access profiles Lookout/Workshop/Open Gate di tingkat aplikasi; Compass menonaktifkan shell/write, direct file tools mematuhi root/grant, serta approval policy dan pause/cancel terlihat. Nyatakan bahwa shell native tidak memakai OS sandbox dan mengikuti hak akun OS.
- Diff, test/build/lint yang benar-benar dijalankan, exit code, dan ringkasan bukti.
- Sesi persisten, dengan sesi desktop/TUI terpisah pada rilis awal.
- Queue/steer prompt yang terlihat ketika agent sedang bekerja.
- Katalog pilihan provider/model dengan status integrasi dan onboarding yang jujur; pengelolaan credential aman. Untuk provider API langsung, dukung beberapa key tersimpan per provider (label, tes, pemilihan manual, status/cooldown) dan rotasi otomatis hanya untuk error retryable sebelum stream dimulai (mis. rate limit, gangguan jaringan sementara, 5xx); jangan mengganti key di tengah stream atau mencoba ulang semua error tanpa klasifikasi.
- Desktop yang nyaman dipakai lama dengan visual berkarakter dan waiting states yang hidup/ekspresif agar menunggu agent tidak terasa membosankan. Ketika tool berjalan, UI menunjukkan tool/fase, elapsed time, status proses dan aktivitas/output yang tersedia; animasi aktif tetap terlihat walau model belum mengirim token. Bedakan running dari menunggu approval, belum ada output, selesai, gagal, atau batal; gunakan indeterminate motion bila progress tidak diketahui, tanpa persen palsu, dan tandai stalled/timeout bila proses/heartbeat hilang. Motion mencerminkan aktivitas nyata, bukan progres palsu. Output/token tidak ditunda; performa, hierarki informasi, aksesibilitas, penghormatan reduced-motion sistem, dan kontrol Reduce motion/intensitas dijaga. Detail dan cakupan animasi tetap eksploratif dan difinalisasi setelah prototipe/uji pakai.

### P1 — setelah core stabil
- Project checks otomatis yang bisa dikonfigurasi.
- Fallback chain lintas model/provider yang dapat diatur: `Off` (default), `Ask before switching`, atau `Auto with visible notice`; pengguna memilih urutan dan jenis error pemicu. Tidak ada perpindahan diam-diam, fallback di tengah stream, atau perubahan permanen pada model utama sesi.
- Usage dashboard per turn/task/provider: token input/output, biaya perkiraan jika provider price metadata tersedia, serta budget dan peringatan yang dapat diatur. Biaya perkiraan diberi label jelas; budget bersifat soft-warning secara default dan task tetap berjalan kecuali pengguna memilih batas keras.
- Backup/restore selektif ke file/folder lokal: pilih sesi, lampiran, dan pengaturan, preview isi, restore; credentials/API keys dikecualikan default dan hanya disertakan lewat opt-in eksplisit. Tidak ada cloud sync otomatis.
- Lampiran multi-format (gambar, dokumen, teks/log dan format lain yang dapat dikenali) dengan tray/preview serta status ready/unsupported/failed. Kirim hanya konten yang didukung model/provider; tawarkan OCR bila tersedia atau jelaskan kebutuhan model vision; jangan abaikan lampiran diam-diam.
- Desktop workspace tooling: file explorer, preview, editor ringan (bukan IDE penuh), dan terminal interaktif native berbasis PTY. Sesi terminal pengguna terpisah dari command agent; attach ke proses agent hanya lewat aksi eksplisit. Terminal mewarisi hak akun OS dan tidak menggunakan OS sandbox.
- Workflow Git/GitHub: branch, stage/review, commit, push, autentikasi, mencari/mengimpor issue, membaca konteks issue, membuat/melihat pull request, serta review PR dan menyiapkan/mengirim perbaikan. Mutasi issue (komentar, assign/label, perubahan status/close) hanya atas instruksi eksplisit dan setelah preview target/perubahan; jangan otomatis memberi komentar atau menutup issue. Merge PR hanya atas permintaan eksplisit. Tidak ada auto-commit/push; preview target/diff, dan konfirmasi pada boundary eksternal/berisiko yang belum tercakup oleh instruksi eksplisit.
- Task background dan recovery: task berlanjut saat app diminimalkan; saat ditutup, tanya keep running/stop/cancel; beri notifikasi lokal untuk approval/selesai/gagal. Setelah crash/restart, pulihkan checkpoint/status dan tawarkan Resume, jangan mengulang tool yang sudah selesai.
- Project dapat mengelompokkan beberapa workspace/repository. Untuk tiap task, pengguna memilih/meninjau root aktif; tampilkan scope read/write dan minta grant tambahan bila perlu, tanpa approval berulang untuk operasi dalam scope yang disetujui.
- Indeks kode lokal incremental untuk symbol search/reference/impact map, dimulai dari indeks ringan, bukan wajib di setiap repo.
- Memory per project: agent mengusulkan fakta/aturan yang berguna, pengguna meninjau sebelum disimpan; entry dapat dilihat/diedit/dihapus. Task baru mengambil hanya memory relevan dan menunjukkan entry/sumber yang digunakan; tidak ada global user memory pada tahap ini.
- Preset tampilan desktop: tema, accent, density, dan intensitas motion yang dapat dipilih; pertahankan Reduce Motion dan hindari background/effects yang mengganggu task.
- Task board untuk melihat task aktif/queued/selesai dan status tim; searchable command palette serta slash commands untuk aksi/navigasi yang dapat ditemukan.
- Planning/execution/review dapat memilih model secara terpisah; tampilkan peran/model yang dipakai. Setup diagnostics memeriksa konfigurasi/runtime/koneksi yang relevan, menjelaskan temuan dan menyarankan perbaikan tanpa mengubahnya diam-diam.
- Web/docs research read-only untuk coding task: cari/baca sumber yang dapat diakses, utamakan dokumentasi resmi, dan cantumkan tautan sumber pada hasil/timeline; tidak boleh mengubah layanan eksternal.
- **Image generation untuk aset proyek:** P1 setelah core stabil; hanya bila model/provider mendukung dan pengguna meminta. Simpan hasil sebagai file baru di lokasi yang dipilih, tampilkan preview/lokasi, jangan menimpa aset atau memasukkan ke repo tanpa review/instruksi eksplisit.
- Git worktree isolation, task paralel terbatas, dan deteksi konflik.
- **Subagents dengan delegasi berbatas:** agent utama dapat memberi tugas kecil dan jelas ke helper—misalnya eksplorasi repo, penelusuran bug, mencari/menulis test, atau review diff. Setiap subagent punya konteks dan hasil terpisah; progres, tool calls, izin, dan hasilnya terlihat di bawah task induk. Mulai dari tugas read-only. Jika kelak subagent boleh mengedit, worktree dapat memisahkan checkout untuk review tetapi bukan OS security boundary; terapkan kontrol direct file tools Oqvanta, batas waktu/token/concurrency, dan pembatalan bersama task induk. Subagent memakai shell native dengan hak OS pengguna yang sama, sehingga UI harus menyatakan risiko ini.
- Context meter dan compaction: tampilkan perkiraan pemakaian context serta breakdown; sediakan compact manual dengan arahan yang ingin dipertahankan dan auto-compact pada threshold yang dapat diatur per task/workspace (atau dimatikan). Prinsip defaultnya **preserve context**: jangan compact hanya karena sesi panjang atau turn lama; manfaatkan kapasitas model besar yang tersedia. Compact hanya atas permintaan pengguna atau saat mencapai threshold/budget aman model aktif, termasuk ketika pindah ke model yang lebih kecil. Bangun setiap prompt dari model yang sedang dipilih dan context limit/response reserve-nya—bukan dari satu angka global.
- **Auto-resize saat ganti model ke context window lebih kecil:** sebelum request berikutnya, hitung ulang effective input budget untuk model target (termasuk overhead instruksi/tools dan ruang output). Ini menghitung ulang batas dan jumlah token dengan tokenizer/metadata model target—bukan mereset sesi atau mengosongkan context pack. Jika pack aktif tidak muat, pertahankan state penting/recent context dan resize sesuai kebijakan Context & Compact: `Auto with visible notice` melakukan resize dan mencatat event; `Ask before pruning` menunggu persetujuan; `Manual only` menahan request dan menawarkan aksi Compact. Token meter target menunjukkan isi yang dipertahankan/ringkasan, bukan 0 secara otomatis. Jangan pernah kirim prompt oversized atau memotongnya diam-diam.
- **Continuity tanpa sesi baru:** compaction, selective pruning, dan perpindahan model memperbarui context pack pada session ID yang sama. Bila mode manual membuat context target belum muat, pause request dalam sesi itu dan beri pilihan—jangan menjadikan “buat sesi baru” sebagai jalan keluar default. Sesi baru/handoff hanya opsi yang dipilih pengguna.
- Jangan andalkan satu ringkasan LLM besar sebagai satu-satunya jalan pindah model. Susun context pack target dari pinned items, state tugas terstruktur, recent turns, dan retrieval arsip; pangkas dulu tool output/turn lama yang sudah selesai atau tidak relevan. Bila perlu summary semantik, proses dalam chunk, cek bahwa tujuan/constraint/keputusan/error terbuka masih terwakili, dan simpan transcript penuh. Terapkan perubahan secara transaksional: jika summary/resize gagal atau percakapan berubah, rollback ke context pack lama dan jangan kirim request sampai pengguna memilih retry, edit pin, model lebih besar, atau batal. Simpan snapshot/context pack sebelumnya agar pergantian balik bisa memulihkan konteks lebih kaya.
- **Selective pruning, bukan reset total:** lakukan hanya bila diminta pengguna atau diperlukan oleh threshold/budget model target—jangan memangkas konteks yang masih muat hanya untuk mereduksi sesi secara agresif. Saat perlu, singkirkan/ringkas bagian bernilai rendah terlebih dahulu (mis. tool output besar yang sudah selesai, pencarian berulang, turn yang tak lagi relevan); pertahankan tujuan aktif, constraint, keputusan, fakta penting, error terbuka, file/temuan relevan, dan langkah berikutnya. Full transcript tetap diarsipkan lokal; pruning active context tidak menghapus chat. Tool output besar bisa dibaca ulang per bagian saat dibutuhkan.
- Sediakan pin untuk instruksi/keputusan penting dan retrieval dari transcript/arsip lama ketika konteks relevan dibutuhkan lagi. Tampilkan item yang akan dipangkas/ringkas, sumbernya, dan summary yang dihasilkan; izinkan inspect/edit/retry. Gunakan snapshot/transaksi: jangan terapkan summary stale bila percakapan berubah selama compaction, dan jangan mengganti state aktif sebelum summary valid tersedia.
- **Satu UI/UX `Context & Compact`, bukan halaman pengaturan terpisah:** panel yang sama dibuka dari context meter atau aksi Compact dan memuat pemakaian/limit model saat ini maupun target model (terutama saat pindah ke context window lebih kecil), estimasi fit setelah pruning, active context vs archived history, item yang dipin, Compact manual, pilihan `Manual only` / `Ask before pruning` / `Auto with visible notice`—dengan rekomendasi default `Auto with visible notice` yang hanya aktif ketika preflight memprediksi request berikutnya tidak muat pada effective budget model target—serta pengaturan threshold. Di panel yang sama pengguna dapat memeriksa/mengedit summary dan pruning log, melihat preview alasan serta bagian/sumber yang terdampak, membuka transcript asli, dan undo/restore. Auto-pruning selalu menghasilkan notifikasi/event yang terlihat; tidak ada pemangkasan diam-diam.
- Sisakan ruang untuk response dan tool calls. Jika compaction gagal, retry atau gunakan selective pruning yang aman; jika konteks tetap terlalu besar, jelaskan dan minta arahan—jangan diam-diam menghapus semua pesan atau mengaku konteksnya unlimited.
- Checkpoint/undo, pencarian/resume sesi, bounded goal mode dengan budget dan acceptance checks terpisah, provider tambahan, serta **Catalog/Extensions** in-app yang searchable untuk menemukan/meninjau provider, MCP server, skills, plugin Oqvanta, dan plugin DSH tanpa meninggalkan aplikasi. Katalog MCP/skills/plugin serta install/manage flow dibangun setelah extension API dan threat model siap; untuk MCP/skills, tampilkan sumber kurasi lebih dulu dan sediakan pencarian komunitas yang lebih luas dengan label asal/verifikasi. Katalog DSH memakai feed komunitas `dsh-plugin.org` dengan atribusi dan link ke repository; Oqvanta menambah status kompatibilitasnya sendiri.
- **Kompatibilitas plugin DSH:** target bertahap mencakup semua kategori. Oqvanta mengelola runtime DSH lokal—install, run, pin versi kompatibel, update dan rollback—tanpa CLI manual. Bridge capability yang kompatibel ke agent/UI Oqvanta; plugin yang hanya mengubah UI DSH ditandai `DSH-only`. Pasang tidak berarti enable: inspeksi metadata/sumber/capability, aktivasi eksplisit, dan jujur tentang plugin yang belum didukung. Plugin berjalan dengan hak akun OS; tidak ada klaim OS sandbox.
- Instal/update/disable/uninstall plugin menampilkan progres, hasil, dan riwayat.
- **Omong-omong (`/btw`) side thread saat task utama berjalan:** panel/overlay samping seperti referensi AndroidHarness, dengan task/tool timeline utama tetap terlihat dan terus berjalan. Sediakan satu side thread persisten per task; pertanyaan lanjutan memakai thread yang sama. Setiap pesan mengambil snapshot terbaru dari status/task/tool events dan konteks utama, tetapi Q&A/tool activity side thread tidak masuk ke transcript atau active context task utama dan tidak menginterupsi/mengubahnya. Default jawab dari snapshot/status yang tersedia; jika pertanyaan butuh inspeksi kode, tawarkan eksplorasi terpisah dengan tool read-only. Side thread dapat menyimpan/menampilkan rangkaian tanya-jawab dan menyediakan Copy; tombol tutup hanya menyembunyikan panel, sedangkan Hapus adalah aksi terpisah. Jika hasilnya perlu memengaruhi pekerjaan utama, sediakan handoff eksplisit seperti “Masukkan ke draft” atau “Kirim sebagai instruksi”; jangan auto-inject. Untuk MVP awal UI, satu side thread per task (bukan thread terpisah per topik) dengan pertanyaan lanjutan dan snapshot segar.

### P2 — ekspansi yang tidak menghambat MVP
- **Session fork/branch:** pengguna dapat membuat cabang opsional dari turn yang dipilih untuk mencoba pendekatan alternatif; sesi asal dan transcript-nya tetap utuh, dan cabang baru memiliki konteks/riwayat terpisah yang jelas. Tidak otomatis membuat sesi baru atau memindahkan task.
- **Quick launcher global:** shortcut sistem opsional untuk membuka task aktif atau memulai task baru dari luar jendela utama; P2 dan perlu evaluasi konflik shortcut/aksesibilitas. Tidak menggantikan command palette in-app.
- **Anotasi visual browser/screenshot:** pada preview/testing UI, pengguna dapat menandai area visual lalu mengirim screenshot beranotasi sebagai konteks task; P2 setelah alur browser preview/attachments siap. Jangan mengubah file atau mengirim lampiran tanpa aksi eksplisit pengguna.
- Custom agent profiles selain Compass/Foundry, dengan deskripsi, model dan tool/access boundaries yang terlihat serta tervalidasi.
- **Helper teams** (architect + beberapa worker) mengikuti pola PandaCode/jcode: shared task-scoped notes, direct messages dan broadcast, worker path scopes yang jelas, serta pemberitahuan ke worker bila file yang telah dibaca berubah. Notes berakhir bersama task/team; batas concurrency/budget, status/board, model per worker, dan review hasil oleh agent induk. Delegasi tidak melebihi izin efektif task induk.
- Hooks yang opt-in per project: tampilkan isi/sumber dan efeknya untuk ditinjau, lalu minta aktivasi eksplisit; tidak ada hook yang aktif atau berjalan diam-diam.
- Video analysis sebagai jenis lampiran hanya untuk model yang mendukung; tampilkan batas ukuran/durasi, dukungan dan status pemrosesan sebelum mengirim.
- **Computer Use untuk aplikasi desktop non-browser:** kandidat riset/eksperimen P2. Jika kelak diprototipekan, perlu persetujuan eksplisit per aplikasi, indikator aksi yang terlihat, stop/cancel yang jelas dan penjelasan hak akses OS; jangan mengklaim OS sandbox atau menjadikannya aktif default.
- Deployment hanya atas permintaan eksplisit pengguna, dengan preview target/artefak dan langkah yang akan dijalankan; tidak ada auto-deploy.
- **Self-hosted realtime collaboration** untuk workspace yang tetap berada di host: invite-based access dengan role terpisah, dan hanya satu controller yang dapat mengirim instruksi/mengubah task pada satu waktu; lainnya dapat melihat sesuai role. Bukan cloud-hosted collaboration.
- Otomasi terjadwal yang berjalan lokal (mis. pemeriksaan rutin) dengan scope/budget serta notifikasi; webhook dan remote triggers tidak termasuk pada tahap awal.
- SSH workspaces ke host milik pengguna, dengan kredensial dan target remote yang jelas; shell mengikuti hak akun pada host remote dan tidak memakai OS sandbox.
- Browser automation untuk preview aplikasi web lokal, screenshot, dan verifikasi UI setelah core coding loop stabil.
- Voice dictation dan opsi membacakan jawaban/status (voice input/output), setelah interaksi desktop keyboard-first matang.
- Memory/global profile yang lebih canggih, web/mobile/chat channels, cloud execution, dan marketplace plugin publik. Deployment user-initiated, hooks opt-in dengan review dan aktivasi eksplisit, serta helper-team collaboration adalah P2 sebagaimana batasan di atas.

Fitur subagent/team tetap tunduk pada izin Oqvanta yang ditegakkan core. Delegasi bukan persetujuan untuk melewati batas akses: tindakan tulis dan shell harus mengikuti izin efektif task induk. Prioritas, rincian protokol, dan UX fitur lanjutan ini masih dapat berubah setelah spike teknis dan evaluasi risiko.

Perincian sumber dan per proyek ada di [Oqvanta Competitive Reference Notes](oqvanta-competitive-references.md).
