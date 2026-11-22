# IF4040 Pemodelan Data Lanjut — Project III (Spatial Database & PostGIS)
### Sistem Informasi Geografis Terpadu: Fasilitas Pelayanan Kesehatan, Jaringan Jalan, dan Wilayah Administratif Indonesia

[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-blue.svg)](https://www.postgresql.org/)
[![PostGIS](https://img.shields.io/badge/PostGIS-3.7-green.svg)](https://postgis.net/)
[![QGIS](https://img.shields.io/badge/QGIS-3.28+-darkgreen.svg)](https://qgis.org/)
[![Python](https://img.shields.io/badge/Python-3.10+-yellow.svg)](https://www.python.org/)

---

## 1. Deskripsi Singkat

Basis data spasial ini memodelkan integrasi tiga tipe data spasial standar OGC (**Point**, **MultiLineString**, dan **MultiPolygon**) dengan proyeksi **EPSG:4326 (WGS 84)**:
1. **Point:** Lokasi 17.862 fasilitas kesehatan (`FASILITAS_KESEHATAN`) dan 557 pusat pemerintahan (`PUSAT_PEMERINTAHAN`).
2. **MultiLineString:** 257.812 ruas jaringan jalan nasional (`JARINGAN_JALAN`) dan 41.390 garis batas wilayah (`GARIS_BATAS_ADMIN`).
3. **MultiPolygon:** Wilayah hierarki administrasi 34 Provinsi (`PROVINSI`), 522 Kabupaten/Kota (`KABUPATEN_KOTA`), 7.069 Kecamatan (`KECAMATAN`), serta 10.414 poligon tapak bangunan faskes (`TAPAK_BANGUNAN_FASKES`).

---

## 2. Struktur Direktori

```text
Project-3-PDL/
├── README.md                              # Dokumentasi terpadu & panduan menjalankan program
├── connection.xml                         # Profil koneksi PostGIS siap import untuk QGIS
├── assets/
│   └── model_relasional.svg               # Diagram skema relasional 3NF
└── src/
    ├── IF4040_SemI2627_ProjectIII_3.sql.  # DDL dan SQL statement dalam 1 file
    ├── ddl_faskes_indonesia.sql           # Skema DDL tabel, constraint FK, dan spatial index GiST
    ├── queries.sql                        # Kumpulan 15 query spasial & analitik (5 kategori)
    ├── seed_data.py                       # Script otomatisasi ETL & seeding ke PostgreSQL
    ├── seed_data.sql                      # File SQL hasil generate seeding (306.515 baris data)
    └── zip/                               # Folder dataset mentah (GeoJSON, GeoPackage)
        ├── indonesia_hxl.geojson
        ├── hotosm_idn_roads_osm_gpkg/ (roads.gpkg)
        └── idn_admin_boundaries.geojson/
```

---

## 3. Prasyarat & Instalasi Software

### macOS (Homebrew)
Paket `postgis` (v3.7+) pada Homebrew dikompilasi untuk **PostgreSQL 18+**. Gunakan perintah berikut agar versi server, CLI (`psql`), dan ekstensi PostGIS selaras:

```bash
# 1. Instal PostgreSQL 18, PostGIS, GDAL, dan QGIS
brew install postgresql@18 postgis gdal
brew install --cask qgis

# 2. Arahkan perintah CLI (psql, createdb, dropdb) ke PostgreSQL 18
brew link --force --overwrite postgresql@18

# 3. Hentikan versi PostgreSQL lama (jika ada) dan jalankan PostgreSQL 18
brew services stop postgresql@17 2>/dev/null || true
brew services restart postgresql@18

# 4. Verifikasi versi aktif & buat superuser role 'postgres'
psql --version
createuser -s postgres 2>/dev/null || true
```

> **Catatan Troubleshooting (macOS):**
> - Jika muncul error `extension "postgis" is not available`, pastikan PostgreSQL versi lama (`@16`/`@17`) sudah dihentikan dan layanan aktif berada di `@18` (cek lokasi ekstensi via `find /opt/homebrew -name "postgis.control"`).
> - Jika muncul error `Symbol not found` pada `plpgsql.dylib` setelah pembaruan Homebrew, jalankan `brew services restart postgresql@18` agar proses server di memori memuat pustaka terbaru.

### Linux (Ubuntu / Debian)
```bash
sudo apt update && sudo apt install -y postgresql postgresql-contrib postgis gdal-bin python3 qgis
sudo systemctl enable --now postgresql
sudo -u postgres createuser -s postgres 2>/dev/null || true
```

### Windows
Instal **PostgreSQL 17/18** via [EnterpriseDB](https://www.enterprisedb.com/downloads/postgres-postgresql-downloads), centang opsi **PostGIS Bundle** di *Application Stack Builder*, dan unduh **QGIS** dari [qgis.org](https://qgis.org/).

---

## 4. Cara Menjalankan Program

Jalankan perintah berikut secara berurutan melalui terminal dari direktori utama (`Project-3-PDL/`):

### Langkah 1: Siapkan Database & Eksekusi DDL
```bash
# (Opsional) Hapus database lama jika ingin reset bersih dari awal
dropdb -U postgres --if-exists faskes_indonesia

# Buat database baru & jalankan skema DDL + ekstensi PostGIS
createdb -U postgres faskes_indonesia
psql -U postgres -d faskes_indonesia -f src/ddl_faskes_indonesia.sql
```

### Langkah 2 (Opsional): Unduh & Ekstrak Dataset/Unzip (Langkah ini bisa dilewati jika ukuran dataset terlalu besar. Semua dataset pada sumber telah diekstrak ke seed_data.sql sehingga langsung bisa dilanjutkan ke langkah 4)

> *Catatan 1: Karena ukuran dataset terlalu besar untuk disimpan di repositori Git, unduh kedua arsip dataset berikut dan letakkan di dalam folder `src/zip/`:*
> - **Batas Wilayah Administrasi (HDX GeoJSON):** https://data.humdata.org/dataset/84a1d98a-790b-4d66-9d14-bbfa48500802/resource/e1421da4-8f48-47d2-ac49-79ff5bfa4d24/download/idn_admin_boundaries.geojson.zip
> - **Jaringan Jalan OSM (HOTOSM GeoPackage):** https://production-raw-data-api.s3.amazonaws.com/ISO3/IDN/roads/hotosm_idn_roads_osm_gpkg.zip

Ekstrak kedua file tersebut di dalam folder `src/zip/`:
```bash
cd src/zip

# Ekstrak batas wilayah administrasi GeoJSON
unzip -q idn_admin_boundaries.geojson.zip -d idn_admin_boundaries.geojson

# Ekstrak jaringan jalan OpenStreetMap GeoPackage
unzip -q hotosm_idn_roads_osm_gpkg.zip -d hotosm_idn_roads_osm_gpkg

# Pindah ke direktori src/ untuk langkah berikutnya
cd ..
```
> *(Catatan 2: Script `seed_data.py` telah dilengkapi fitur auto-resolver yang otomatis mengenali file dataset baik yang diekstrak ke dalam subfolder `.geojson` / `.gpkg` maupun yang diekstrak langsung mendatar di dalam folder `zip/`).*

### Langkah 3 (Opsional): Jalankan Seeding Otomatis (Python) (Prasyarat: Menjalankan Langkah 2)
Pastikan posisi terminal berada di folder `src/`, lalu jalankan:
```bash
python3 seed_data.py
```
> **Catatan:** Script `seed_data.py` secara otomatis:
> 1. Membaca dataset spasial dari folder `zip/`.
> 2. Menghasilkan file SQL `seed_data.sql` berisi **100% data nasional tanpa batasan/limit** (memuat seluruh 257.812 ruas jalan, batas administrasi, 17.862 faskes, 10.414 tapak bangunan, dll).
> 3. Langsung mengeksekusinya ke database PostgreSQL `faskes_indonesia` via `psql`.

### Langkah 4: Seed Data
```bash
psql -U postgres -d faskes_indonesia -f seed_data.sql
```

---

## 5. Visualisasi & Eksekusi Query di QGIS (Spatial Viewer)

### A. Menghubungkan Database ke QGIS
1. Buka aplikasi **QGIS**.
2. Pada panel **Browser** (kiri atas), klik kanan pada menu **PostGIS** $\rightarrow$ pilih **Load Connections...**.
3. Pilih file [`connection.xml`](connection.xml) dari direktori utama proyek ini.
4. Klik ganda koneksi **IF4040 PostGIS** (database: `faskes_indonesia`, user: `postgres`, host: `localhost`).
5. *Drag & drop* layer tabel ke kanvas peta:
   - `provinsi` (MultiPolygon batas provinsi)
   - `kabupaten_kota` (MultiPolygon batas kab/kota)
   - `jaringan_jalan` (MultiLineString seluruh ruas jalan nasional)
   - `fasilitas_kesehatan` (Point sebaran faskes)
   - `tapak_bangunan_faskes` (MultiPolygon footprint gedung faskes)

### B. Menjalankan Query Spasial (`queries.sql`) & Menampilkan Hasil ke Peta
1. Pada panel **Browser**, klik kanan pada koneksi **IF4040 PostGIS** (atau skema `public`) $\rightarrow$ pilih **Execute SQL...**.
2. Tempel (*paste*) query dari `src/queries.sql`, lalu klik **Execute**.
3. Untuk memuat hasil query menjadi layer peta baru:
   - Centang **Load as new layer** di bagian bawah jendela SQL.
   - Pastikan **kedua kotak centang** di bawahnya ikut dicentang:
     - `[✓]` **Column(s) with unique values** (pilih kolom ID bertipe `integer`, misalnya `faskes_id` atau `ROW_NUMBER() OVER ()::int AS id` untuk query agregasi Kategori E).
     - `[✓]` **Geometry column** (pilih kolom `geom`; untuk hasil fungsi agregasi seperti `ST_Union`/`ST_Buffer`, gunakan *casting* eksplisit seperti `::geometry(MultiPolygon, 4326)` agar dirender sebagai peta, bukan tabel biasa).
   - Klik **Load Layer**, lalu klik kanan pada layer baru di panel **Layers** $\rightarrow$ **Zoom to Layer(s)**.
4. **Catatan Koordinat (Query Kategori D):** Bilah status QGIS menampilkan koordinat dalam format `Latitude, Longitude`, sedangkan fungsi PostGIS `ST_Point(lon, lat)` menggunakan urutan **`Longitude, Latitude`**.


---

## 6. Informasi Kelompok

- **Mata Kuliah:** IF4040 Pemodelan Data Lanjut
- **Institusi:** Institut Teknologi Bandung
- **Tahun Akademik:** Semester I 2026/2027
- **Kelompok:** 3
- **Anggota:**
  1. 13523068 - Muh Rusmin Nurwadin
  2. 13523072 - Sabilul Huda
  3. 13622076 - Ziyan Agil Nur Ramadhan
  4. 18223038 - Rafli Dwi Nugraha