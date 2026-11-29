# Docker PHP Stack dengan Apache

Proyek ini adalah contoh konfigurasi untuk menjalankan berbagai aplikasi PHP menggunakan Apache sebagai web server, dengan dukungan untuk beberapa versi PHP (7.4 dan 8.3).

## Daftar Isi

- [Prasyarat](#prasyarat)
- [Instalasi](#instalasi)
- [Menjalankan Aplikasi](#menjalankan-aplikasi)
- [Struktur Direktori](#struktur-direktori)
- [Menjalankan Proyek Baru](#menjalankan-proyek-baru)
- [Konfigurasi Apache](#konfigurasi-apache)
- [Konfigurasi Environment](#konfigurasi-environment)
- [Docker Compose](#docker-compose)
- [Perintah Umum](#perintah-umum)
- [Penyelesaian Masalah](#penyelesaian-masalah)
- [Mengatasi Disk Host Penuh (VHDX Compact)](#mengatasi-disk-windows-drive-c-penuh--shrink-virtual-disk-docker-vhdx)
- [Lisensi](#lisensi)

## Prasyarat

Sebelum memulai, pastikan Anda telah menginstal:

- Docker
- Docker Compose

## Instalasi

1. Clone repository ini ke direktori lokal Anda:
   ```bash
   git clone https://github.com/ierfanfahruddin/docker-php-stack
   cd docker-php-stack
   ```

2. Siapkan file environment, lalu isi password database (lihat [Konfigurasi Environment](#konfigurasi-environment)):
   ```bash
   cp .env.example .env
   ```

## Menjalankan Aplikasi

1. Jalankan layanan dengan salah satu cara berikut:
   - Dari WSL/Linux: `bash start-docker.sh` (menunggu Docker aktif, lalu `down` dan `up -d`)
   - Dari Windows: klik dua kali `start-docker-wsl.bat` (project harus berada di `~/projects/docker-php-stack`)
   - Manual:
     ```bash
     docker compose -f docker-compose-apache.yml up -d
     ```

   Jika file `set-permission-simrs.sh` ada (script lokal, tidak di-commit), `start-docker.sh` ikut menjalankannya.

2. Akses aplikasi di browser Anda melalui:

   | URL | Folder | PHP |
   |---|---|---|
   | `http://localhost:8080/` atau `http://php7.localhost:8080/` | `www/php7/` | 7.4 |
   | `http://php8.localhost:8080/` | `www/php8/` | 8.3 |
   | `http://laravel.localhost:8080/` | `www/laravel/public/` | 8.3 |
   | `http://my-new-app.localhost:8080/` | `www/my-new-app/public/` | 8.3 |

   Folder `www/php7/`, `www/php8/`, dan aplikasi di dalamnya tidak ikut di repository, jadi buat sendiri sesuai kebutuhan.
   `www/project_a/` dan `www/project_b/` adalah contoh yang belum memiliki virtual host.

3. Untuk menghentikan layanan:
   ```bash
   docker compose -f docker-compose-apache.yml down
   ```

## Struktur Direktori

```
.
├── apache/
│   ├── httpd.conf                       # Konfigurasi utama Apache
│   └── vhosts/
│       ├── contoh_new_app_laravel.conf  # Contoh vhost aplikasi Laravel baru
│       ├── laravel.conf                 # Virtual host untuk aplikasi Laravel
│       ├── php7.conf                    # Virtual host untuk proyek PHP 7.4
│       └── php8.conf                    # Virtual host untuk proyek PHP 8.3
├── php-74-fpm/                          # Dockerfile dan custom.ini PHP 7.4 FPM
├── php-83-fpm/                          # Dockerfile dan custom.ini PHP 8.3 FPM
├── scripts/
│   ├── db/
│   │   ├── clone_slim_db.sh             # Clone database besar menjadi dump ramping
│   │   └── cleanup_old_rows.sh          # Hapus baris lama (default dry run)
│   └── windows/
│       ├── compact-disk.bat             # Compact VHDX Docker/WSL
│       └── compact-disk.ps1             # Dipanggil oleh compact-disk.bat
├── www/                                 # Source aplikasi (hanya contoh yang di-commit)
├── .env.example                         # Template environment
├── docker-compose-apache.yml            # Konfigurasi Docker Compose
├── set-permission-contoh.sh             # Contoh script permission
├── start-docker.sh                      # Startup dari WSL/Linux
└── start-docker-wsl.bat                 # Startup dari Windows
```

## Menjalankan Proyek Baru

Untuk menambahkan proyek baru:

1. **Untuk proyek yang membutuhkan PHP 7.4**:
   - Letakkan file proyek Anda di direktori `www/php7/nama-proyek/`
   - Akses proyek melalui `http://php7.localhost:8080/nama-proyek/`

2. **Untuk proyek yang membutuhkan PHP 8.3**:
   - Letakkan file proyek Anda di direktori `www/php8/nama-proyek/`
   - Akses proyek melalui `http://php8.localhost:8080/nama-proyek/`

3. **Untuk proyek khusus (seperti Laravel Filament)**:
   - Buat direktori baru di `www/` dengan nama proyek Anda
   - Salin `apache/vhosts/contoh_new_app_laravel.conf` menjadi file baru, lalu ubah `ServerName` dan path-nya
   - Restart Apache: `docker compose -f docker-compose-apache.yml restart apache`
   - Akses proyek melalui URL yang telah dikonfigurasi

   File vhost baru hanya tersimpan lokal (diabaikan Git).

## Konfigurasi Apache

- Satu virtual host per aplikasi di `apache/vhosts/`
- Versi PHP dipilih per virtual host lewat `SetHandler` ke `php-83-fpm:9000` atau `php-74-fpm:9000`
- Virtual host Laravel sudah berisi rewrite rules, termasuk pengaturan direktori Livewire dan Filament
- Nama host yang tidak cocok dengan virtual host mana pun dilayani oleh virtual host pertama menurut urutan nama file

## Konfigurasi Environment

Pengaturan lokal ada di file `.env`. Gunakan [`.env.example`](.env.example) sebagai template.

| Variabel | Keterangan |
|---|---|
| `MYSQL_DATABASE`, `MYSQL_ROOT_PASSWORD` | Database awal dan password root MySQL |
| `MYSQL_USER`, `MYSQL_PASSWORD` | Opsional, user tambahan selain `root` |
| `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD` | Database dan akun PostgreSQL |
| `BACKUP_PATH` | Folder host yang di-mount ke `/backup` di container PostgreSQL (default `./backup`) |
| `DB_BIND` | Alamat bind port 3306 dan 5432. Default `127.0.0.1` (hanya komputer ini); isi `0.0.0.0` jika database perlu diakses perangkat lain |

Pastikan untuk mengganti password dengan yang lebih aman sebelum menjalankan aplikasi di lingkungan produksi.

## Docker Compose

File `docker-compose-apache.yml` mendefinisikan layanan berikut:

- **apache**: Web server Apache 2.4 (port 8080)
- **php-83-fpm**: PHP 8.3 FPM
- **php-74-fpm**: PHP 7.4 FPM
- **db-mysql**: Database MySQL 8.0 (port 3306)
- **db-postgre**: Database PostgreSQL 15 (port 5432)

Service PHP berjalan sebagai UID:GID `1000:1000`. Sesuaikan jika UID user WSL Anda berbeda (cek dengan `id -u && id -g`).

## Perintah Umum

### Masuk ke container PHP FPM:

```bash
# Untuk PHP 8.3
docker compose -f docker-compose-apache.yml exec php-83-fpm sh

# Untuk PHP 7.4
docker compose -f docker-compose-apache.yml exec php-74-fpm sh
```

### Backup dan Restore Database PostgreSQL:

Proses ini terdiri dari dua langkah utama: menyalin file backup ke dalam kontainer, lalu menjalankan restore.

Catatan performa penting (Windows + WSL):

- Jika file dump berada di path Windows (contoh: `/mnt/c/...`) dan diakses dari container Linux, proses import bisa jauh lebih lambat.
- Untuk import besar, simpan file backup di filesystem WSL (contoh: `/home/<user>/backup`) lalu lakukan restore dari sana.
- Hindari import langsung dari folder Windows saat kebutuhan utamanya adalah kecepatan.

**Jika file backup dalam format `.zip` dari Windows**, ikuti alur berikut sebelum langkah 1:

1. Salin file `.zip` dari Windows ke filesystem WSL terlebih dahulu:
   ```bash
   cp /mnt/c/Users/<user>/Downloads/nama_file.zip ~/backup/nama_file.zip
   ```

2. Ekstrak file `.zip` di dalam WSL:
   ```bash
   cd ~/backup
   unzip nama_file.zip
   # Pastikan file .sql hasil ekstrak ada di direktori ini
   ls -lh ~/backup/
   ```

   > Jika `unzip` belum tersedia: `sudo apt install unzip`

Setelah file `.sql` tersedia di filesystem WSL, lanjutkan ke langkah 1 di bawah seperti biasa.

1. **Salin file backup ke dalam kontainer**:
   Gunakan `docker cp` untuk menyalin file `.sql` atau `.backup` dari komputer Anda ke direktori `/tmp` di dalam kontainer.
   ```bash
   # Ganti /path/to/your/nama_file.sql dengan lokasi file Anda
   docker cp /path/to/your/nama_file.sql db-postgre-15:/tmp/nama_file.sql
   ```

2. **Jalankan perintah restore**:
   Gunakan `docker exec` untuk menjalankan `psql` di dalam kontainer, menunjuk ke file yang baru saja Anda salin.
   ```bash
   # Pastikan database 'nama_db' sudah dibuat sebelumnya
   docker exec -it db-postgre-15 psql -U postgres -d nama_db -f /tmp/nama_file.sql
   ```

   **Jika file export berupa `.sql.gz` (mis. sangat besar dan gagal upload lewat aplikasi web):**
   ```bash
   docker cp /path/to/export_sql.sql.gz db-postgre-15:/tmp/export_sql.sql.gz
   docker exec db-postgre-15 sh -c "gzip -dc /tmp/export_sql.sql.gz | psql -U postgres -d nama_db -q -1 -v ON_ERROR_STOP=1"
   docker exec db-postgre-15 rm -f /tmp/export_sql.sql.gz
   ```
   *(Flag `-1` membungkus seluruh import dalam satu transaksi sehingga otomatis rollback jika ada satu statement yang gagal.)*

3. **(Opsional) Hapus file backup dari kontainer**:
   Setelah proses restore selesai, hapus file backup dari direktori `/tmp` di dalam kontainer untuk menghemat ruang.
   ```bash
   docker exec -it db-postgre-15 rm /tmp/nama_file.sql
   ```

### Mengambil DB RS Baru Berukuran Ratusan GB ke Lokal (`clone_slim_db.sh`)

Untuk mengambil database RS baru yang berukuran puluhan–ratusan GB tanpa membuat `docker_data.vhdx` lokal ikut membengkak, gunakan [`clone_slim_db.sh`](scripts/db/clone_slim_db.sh) (lebih aman dan konsisten daripada Export SQL web):

- Mengambil **schema penuh** via `pg_dump` (`pre-data` + `post-data`, termasuk index, PK, sequence, view, function).
- Mengambil **master & konfigurasi 100% utuh** (`app_*`, `mst_*`, `inv_stok*`) memakai protokol **`COPY`** — dan otomatis mengosongkan kolom blob foto/TTD/sidik jari pada `mst_pasien` serta string Base64 gambar/canvas `> 2 KB` pada tabel `dat_*`.
- Menyaring tabel transaksi (`dat_*`, `inv_*` non-stok) memakai **cutoff hari yang seragam** (`--days 14` atau `--since YYYY-MM-DD`), serta hanya mengambil struktur kosong untuk `rme_old`, `smartclaim_log`, `dpy_*`, dan `log_*`.
- Koneksi ke server sumber selalu bersifat **`read_only` + `statement_timeout`**.

```bash
# 1. (Opsional) Cek tabel >= 100 MB yang belum ber-index created_at di sumber (0 data diambil)
docker cp scripts/db/clone_slim_db.sh db-postgre-15:/tmp/clone_slim_db.sh
docker exec -e SRC_PGPASSWORD='pass_rs' db-postgre-15 sh /tmp/clone_slim_db.sh \
  --src-host 10.x.x.x --src-db tm_rs_simrs --src-user readonly --check-indexes

# 2. Tarik dump ramping 14 hari terakhir ke .sql.gz dan langsung restore ke DB lokal baru
docker exec -e SRC_PGPASSWORD='pass_rs' db-postgre-15 sh /tmp/clone_slim_db.sh \
  --src-host 10.x.x.x --src-db tm_rs_simrs --src-user readonly \
  --days 14 --out /backup/tm_rs_slim.sql.gz --dst-db tm_rs_simrs --create-dst
```

File di `/backup` tersimpan di folder host sesuai `BACKUP_PATH`.

### Melihat log container:

```bash
# Melihat log Apache
docker compose -f docker-compose-apache.yml logs apache

# Melihat log PHP FPM
docker compose -f docker-compose-apache.yml logs php-83-fpm

# Melihat log database
docker compose -f docker-compose-apache.yml logs db-mysql
docker compose -f docker-compose-apache.yml logs db-postgre
```

## Penyelesaian Masalah

Jika project di WSL tiba-tiba menampilkan ribuan file berubah (permission/filemode):

Masalah ini terjadi karena Git melacak perubahan permission file di WSL. Penyebabnya adalah config `core.filemode=true` di level **lokal repo** yang meng-override config global.

1. Cek config yang aktif di repo:
   ```bash
   git config --list | grep filemode
   ```
   Jika muncul dua baris dan salah satunya `core.filemode=true`, lanjut ke langkah berikut.

2. Set `core.filemode=false` di level **lokal repo** (jalankan di dalam direktori project):
   ```bash
   git config core.filemode false
   ```

3. Verifikasi — semua perubahan permission seharusnya hilang dari Source Control:
   ```bash
   git status
   ```

> **Catatan:** Jangan gunakan `git config --global core.filemode false` saja, karena config lokal repo akan tetap override-nya. Perintah harus dijalankan di dalam direktori project masing-masing.

Jika `git pull` error `Permission denied` / `unable to unlink old`:

Masalah ini terjadi karena file di dalam project **dimiliki oleh user Docker container** (biasanya UID `82` milik PHP-FPM), bukan user WSL. Akibatnya Git tidak bisa menghapus/replace file saat pull.

1. Cek owner file yang bermasalah:
   ```bash
   ls -la path/ke/file/yang/error
   ```
   Jika terlihat angka (misal `82 82`) bukan nama user Anda, lanjut ke langkah berikut.

2. Ganti ownership seluruh folder project ke user WSL Anda (jalankan di direktori project):
   ```bash
   sudo chown -R namauser:namauser /path/ke/project
   # Contoh:
   sudo chown -R ierfan:ierfan /home/ierfan/projects/docker-php-stack/www/php7/simrs/simrs_slawi
   ```

3. Jalankan git pull lagi:
   ```bash
   git pull
   ```

> **Pencegahan:** Service PHP-FPM di `docker-compose-apache.yml` sudah memakai `user: "1000:1000"`. Jika UID user WSL Anda berbeda (cek dengan `id -u`), sesuaikan nilainya.

Jika mengalami error 405 Method Not Allowed:

1. Pastikan file `.env` di direktori aplikasi Laravel sudah dikonfigurasi dengan benar
2. Periksa konfigurasi session di `config/session.php`
3. Verifikasi bahwa CSRF token disertakan dalam request POST/PUT/PATCH/DELETE
4. Cek log Apache untuk informasi lebih detail tentang error

Jika mengalami masalah koneksi seperti "refused to connect":

1. Pastikan semua layanan Docker berjalan dengan perintah `docker compose -f docker-compose-apache.yml up -d`
2. Gunakan format URL yang benar: `http://[nama-virtual-host]:8080/` karena semua layanan dijalankan melalui port 8080
3. Periksa file hosts sistem Anda jika perlu menambahkan entri untuk virtual host

### Mengatasi Disk Windows (Drive C:) Penuh / Shrink Virtual Disk Docker (VHDX)

Saat menggunakan Docker Desktop dengan WSL 2 di Windows, Anda mungkin mendapati kapasitas **Drive C: Windows tetap penuh atau tidak bertambah lega** meskipun sudah menghapus container/images, atau membersihkan data database (DELETE/VACUUM).

#### Penyebab:
Docker menyimpan seluruh data container dan volume di dalam virtual hard disk:
`C:\Users\<user>\AppData\Local\Docker\wsl\disk\docker_data.vhdx`

File `.vhdx` bersifat *dynamically expanding*:
- File akan **membesar otomatis** saat ada penulisan data baru.
- Namun file **TIDAK AKAN PERNAH mengecil otomatis** ketika data di dalamnya dihapus (ruang kosong hanya tersimpan sebagai *free space* internal di dalam disk virtual).
- Selain itu, pada WSL2 Docker Desktop, partisi `/mnt/docker-desktop-disk` di dalam distro `docker-desktop` ter-mount tanpa opsi `discard` (`rw,relatime`). Tanpa menjalankan `fstrim` **saat Docker masih menyala** serta `attach vdisk readonly` sebelum `compact vdisk` di `diskpart`, proses compact akan melewati blok bekas data terhapus (`Hemat 0 GB`).

#### Solusi 1: Menggunakan Script Otomatis (Rekomendasi)
Pastikan **Docker Desktop sedang menyala** (agar `fstrim` bisa dijalankan ke `docker_data.vhdx` sebelum Docker dimatikan), lalu jalankan [`scripts/windows/compact-disk.bat`](scripts/windows/compact-disk.bat):
1. Klik dua kali (double-click) file `compact-disk.bat` dari File Explorer Windows.
2. Klik **Yes** saat muncul jendela izin Administrator (UAC).
3. Script akan otomatis:
   - Menjalankan `/sbin/fstrim` di `docker-desktop` (`/mnt/docker-desktop-disk`) dan distro WSL aktif lainnya.
   - Menutup proses Docker Desktop & menjalankan `wsl --shutdown`.
   - Menjalankan `diskpart` (`attach vdisk readonly` → `compact vdisk` → `detach vdisk`) pada `docker_data.vhdx` dan `ext4.vhdx` WSL.
4. *(Catatan untuk `ext4.vhdx` Ubuntu)*: Jika `diskpart` menampilkan error *"being used by another process"*, tutup dulu semua IDE/VS Code/Explorer yang membuka `\\wsl.localhost\Ubuntu\...` karena akses file ke folder WSL otomatis membangunkan distro sesaat setelah `wsl --shutdown`.

#### Solusi 2: Melalui Command Prompt / Diskpart Manual
Jika ingin menjalankan manual:
1. Saat Docker Desktop **masih menyala**, jalankan `fstrim` ke mount disk Docker:
   ```cmd
   wsl --cd C:\ -d docker-desktop -u root -- /sbin/fstrim -v /mnt/docker-desktop-disk
   ```
   *(Opsional untuk Ubuntu)*: `wsl --cd C:\ -d Ubuntu -u root -- /sbin/fstrim -v /`
2. Tutup Docker Desktop lalu matikan WSL:
   ```cmd
   wsl --shutdown
   ```
3. Buka Command Prompt / PowerShell sebagai **Administrator**, lalu jalankan `diskpart`:
   ```cmd
   diskpart
   ```
4. Pilih file VHDX Docker, attach read-only, compact, lalu detach:
   ```text
   select vdisk file="%LOCALAPPDATA%\Docker\wsl\disk\docker_data.vhdx"
   attach vdisk readonly
   compact vdisk
   detach vdisk
   exit
   ```

#### Solusi 3: Lewat Menu Docker Desktop
Buka aplikasi **Docker Desktop** -> Klik ikon **Troubleshoot (ikon serangga/bug di pojok kanan atas)** -> Pilih opsi **Clean / Purge data** atau **Virtual disk compaction / trim**.

> **Tips Pembersihan Database (PostgreSQL):**
> Jika database PostgreSQL di `db-postgre-15` membengkak belasan/puluhan GB (mis. tabel `dat_*`, `log_*`, `rme_old`, `smartclaim_log`, serta kolom Base64 gambar/TTD di TOAST):
> 1. Cek tabel terbesar dulu lewat `pg_total_relation_size(c.oid)`.
> 2. `TRUNCATE` tabel non-esensial (`rme_old`, `smartclaim_log`, `dpy_antrean_karcis`) dan tabel transaksi/log lama yang tidak punya data baru, lalu `DELETE` baris lama berdasarkan `created_at` pada tabel yang masih dipakai (hindari menyentuh `mst_*`, `app_*`, dan `inv_stok`). Untuk `mst_pasien` lama, kolom blob (`photo`, `ttd`, `fingerprint_*`, dsb.) dapat di-`NULL`-kan agar master pasien tetap utuh tapi TOAST menyusut.
> 3. Setelah `TRUNCATE`/`DELETE`/`UPDATE`, wajib jalankan **`VACUUM FULL;`** lalu **`ANALYZE;`** agar ukuran file PostgreSQL benar-benar menyusut.
> 4. Terakhir, jalankan `compact-disk.bat` saat Docker menyala (agar `fstrim` → `wsl --shutdown` → `diskpart attach vdisk readonly` + `compact vdisk` mengembalikan ruang bebas ke Drive `C:`).

## Lisensi

Proyek ini dilisensikan di bawah MIT License.
