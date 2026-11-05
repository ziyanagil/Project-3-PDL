# IF4040 Pemodelan Data Lanjut — Project III (Spatial Database & PostGIS)
### Sistem Informasi Geografis Terpadu: Fasilitas Pelayanan Kesehatan, Jaringan Jalan, dan Wilayah Administratif Indonesia

[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17-blue.svg)](https://www.postgresql.org/)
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
├── README.md                      # Dokumentasi terpadu & panduan cepat
├── connection.xml                 # Profil koneksi PostGIS siap import untuk QGIS
└── src/
    ├── ddl_faskes_indonesia.sql   # Skema DDL tabel, constraint FK, dan spatial index GiST
    ├── ddl_postgis_project3.sql   # Salinan sinkronisasi DDL
    ├── faskes_indonesia.sql       # Gabungan DDL + 15 Query Spasial siap kumpul
    ├── queries.sql                # Kumpulan 15 query spasial & analitik (5 kategori)
    ├── seed_data.py               # Script otomatisasi ETL & seeding ke PostgreSQL
    ├── seed_data.sql              # File SQL hasil generate seeding (306.515 baris data)
    └── zip/                       # Folder dataset mentah (GeoJSON, GeoPackage)
        ├── indonesia_hxl.geojson
        ├── hotosm_idn_roads_osm_gpkg/ (roads.gpkg)
        └── idn_admin_boundaries.geojson/
```

---

## 3. Prasyarat & Instalasi Software

### macOS (Homebrew)
```bash
# Instal PostgreSQL, PostGIS, GDAL, dan QGIS
brew install postgresql@17 postgis gdal
brew install --cask qgis

# Jalankan service PostgreSQL & buat role postgres
brew services start postgresql@17
createuser -s postgres
```

### Linux (Ubuntu / Debian)
```bash
sudo apt update && sudo apt install -y postgresql postgresql-contrib postgis gdal-bin python3 qgis
sudo systemctl enable --now postgresql
```

### Windows
Instal **PostgreSQL 16/17** via [EnterpriseDB](https://www.enterprisedb.com/downloads/postgres-postgresql-downloads), centang opsi **PostGIS Bundle** di Application Stack Builder, dan unduh **QGIS** dari [qgis.org](https://qgis.org/).

---

## 4. Cara Menjalankan Program

Jalankan perintah berikut secara berurutan melalui terminal:

### Langkah 1: Siapkan Database & Eksekusi DDL
```bash
# (Opsional) Hapus database lama jika ingin reset bersih dari awal
dropdb -U postgres --if-exists faskes_indonesia

# Buat database baru & jalankan DDL
createdb -U postgres faskes_indonesia
psql -U postgres -d faskes_indonesia -f src/ddl_faskes_indonesia.sql
```

### Langkah 2: Ekstrak Dataset (Unzip)

> *Catatan 1: Karena ukuran dataset terlalu besar, untuk mengekstrak batas wilayah administrasi GeoJSON dan jaringan jalan OpenStreetMap GeoPackage, unduh file zip pada tautan di bawah, kemudian letakkan file zip pada folder zip:*

#### https://data.humdata.org/dataset/84a1d98a-790b-4d66-9d14-bbfa48500802/resource/e1421da4-8f48-47d2-ac49-79ff5bfa4d24/download/idn_admin_boundaries.geojson.zip 
#### https://production-raw-data-api.s3.amazonaws.com/ISO3/IDN/roads/hotosm_idn_roads_osm_gpkg.zip

Sebelum menjalankan proses seeding, pastikan file dataset spasial di dalam folder `src/zip/` telah diekstrak:
```bash
cd src/zip

# Ekstrak batas wilayah administrasi GeoJSON
unzip -q idn_admin_boundaries.geojson.zip -d idn_admin_boundaries.geojson

# Ekstrak jaringan jalan OpenStreetMap GeoPackage
unzip -q hotosm_idn_roads_osm_gpkg.zip -d hotosm_idn_roads_osm_gpkg

cd ..
```
> *(Catatan 2: Script `seed_data.py` telah dilengkapi fitur auto-resolver yang otomatis mengenali file dataset baik yang diekstrak ke dalam subfolder `.geojson` / `.gpkg` maupun yang diekstrak langsung mendatar di dalam folder `zip/`).*

### Langkah 3: Jalankan Seeding Otomatis (Python)
Jalankan script python untuk memproses dan memasukkan seluruh data spasial nasional ke database PostgreSQL:
```bash
python3 seed_data.py
```
> **Catatan:** Script `seed_data.py` secara otomatis:
> 1. Membaca dataset spasial dari folder `zip/`.
> 2. Menghasilkan file SQL `seed_data.sql` berisi **100% data nasional tanpa batasan/limit** (memuat seluruh 257.812 ruas jalan, seluruh batas administrasi, 17.862 faskes, 10.414 tapak bangunan, dll).
> 3. Langsung mengeksekusinya ke database PostgreSQL `faskes_indonesia` via `psql`.

*(Alternatif jika file `seed_data.sql` sudah di-generate sebelumnya dan ingin langsung di-load ulang):*
```bash
psql -U postgres -d faskes_indonesia -f seed_data.sql
```

### Langkah 4: Eksekusi Query Analisis Spasial
```bash
psql -U postgres -d faskes_indonesia -f queries.sql
```

---

## 5. Visualisasi di QGIS (Spatial Viewer)

1. Buka aplikasi **QGIS**.
2. Pada panel **Browser**, klik kanan pada menu **PostGIS** $\rightarrow$ pilih **Load Connections...**.
3. Pilih file [`connection.xml`](connection.xml) dari proyek ini.
4. Klik ganda koneksi **IF4040 PostGIS** (koneksi ke `faskes_indonesia`, user: `postgres`, host: `localhost`).
5. Drag & drop layer tabel ke kanvas peta:
   - `provinsi` (MultiPolygon batas provinsi)
   - `kabupaten_kota` (MultiPolygon batas kab/kota)
   - `jaringan_jalan` (MultiLineString seluruh ruas jalan nasional)
   - `fasilitas_kesehatan` (Point sebaran faskes)
   - `tapak_bangunan_faskes` (MultiPolygon footprint gedung faskes)

---

## 6. Model Relasional Spasial

Basis data dinormalisasi (3NF) dan menghubungkan 12 entitas tabel:

![Model Relasional 3NF](./assets/model_relasional.svg)

---

## 7. Rekapitulasi Data Tersimpan di Database

Hasil eksekusi seeding memuat **100% data riil nasional** ke dalam database `faskes_indonesia`:

| Tabel | Tipe Spasial | Jumlah Baris | Keterangan |
| :--- | :--- | :---: | :--- |
| **`JARINGAN_JALAN`** | `MultiLineString` | **257.812** | Seluruh Tol, Jalan Nasional, Arteri, Kolektor, Lokal se-Indonesia |
| **`FASILITAS_KESEHATAN`** | `Point` | **17.862** | 100% RS, Puskesmas, Klinik, Apotek seluruh Indonesia |
| **`TAPAK_BANGUNAN_FASKES`** | `MultiPolygon` | **10.414** | Poligon footprint tapak gedung faskes |
| **`GARIS_BATAS_ADMIN`** | `MultiLineString` | **41.390** | Seluruh batas negara, provinsi, kab/kota, dan garis pantai |
| **`KECAMATAN`** | `MultiPolygon` | **7.069** | Seluruh kecamatan di Indonesia |
| **`LAYANAN_SPESIALISASI`** | Junction Table | **2.014** | Relasi faskes dengan keahlian spesialisasi medis |
| **`PUSAT_PEMERINTAHAN`** | `Point` | **557** | Ibukota negara, provinsi, dan kabupaten/kota |
| **`KABUPATEN_KOTA`** | `MultiPolygon` | **522** | Seluruh kabupaten/kota di Indonesia |
| **`SPESIALISASI_MEDIS`** | Master Lookup | **193** | Layanan spesialisasi medis |
| **`PROVINSI`** | `MultiPolygon` | **34** | Seluruh provinsi di Indonesia |
| **`KELAS_JALAN`** | Master Lookup | **14** | Klasifikasi fungsional jalan |
| **`TIPE_FASKES`** | Master Lookup | **7** | Kategori fasilitas kesehatan |
| **`TINGKAT_ADMIN`** | Master Lookup | **6** | Tingkat hierarki wilayah administrasi |
| **TOTAL** | | **337.890** | **100% Data Nasional Terverifikasi (Tanpa Batasan)** |

---

## 8. Ringkasan 15 Query Analisis Spasial ([`queries.sql`](src/queries.sql))

| Kategori | No | Analisis Query | Fungsi Utama PostGIS |
| :--- | :---: | :--- | :--- |
| **A. Deskriptif** | A.1 | 10 Kab/Kota dengan faskes & kapasitas bed terbanyak | `COUNT()`, `SUM()`, `GROUP BY` |
| | A.2 | Distribusi pengelola faskes & rata-rata staf | `AVG()`, `COUNT()` |
| | A.3 | Daftar RS rujukan IGD 24 jam & akses kursi roda bed > 50 | Filter bersyarat deskriptif |
| **B. Spasial Murni** | B.1 | Kabupaten/Kota yang berbatasan langsung dengan Kota Bandung | `ST_Touches()` |
| | B.2 | Menghitung panjang jalan & jalan yang memotong batas kabupaten | `ST_Length()`, `ST_Crosses()` |
| | B.3 | Faskes di dalam batas wilayah tanpa join kunci relasi | `ST_Within()` |
| **C. Deskriptif & Spasial** | C.1 | Rumah sakit rujukan dalam radius 500m dari jalan arteri primer | `ST_DWithin()`, `ST_Distance()` |
| | C.2 | Rasio kepadatan faskes per 100 km² luas wilayah Jawa Barat | `ST_Area()`, `ST_Within()` |
| | C.3 | Ruas jalan aspal lebar > 7m yang melintasi area pelayanan faskes | `ST_DWithin()` |
| **D. Interaktif (User Click)** | D.1 | Mencari 3 faskes terdekat dari titik klik pointer peta | Operator KNN `<->`, `ST_Distance()` |
| | D.2 | Identifikasi hierarki wilayah (Prov, Kab, Kec) titik klik pengguna | `ST_Contains()` |
| | D.3 | Menentukan ruas jalan terdekat & jarak tegak lurus dari posisi klik | Operator KNN `<->` |
| **E. Agregasi Spasial** | E.1 | Menggabungkan poligon seluruh kab/kota menjadi batas provinsi utuh | `ST_Union()` |
| | E.2 | Zona jangkauan layanan kesehatan (dissolved buffer 2 km seluruh RS) | `ST_Buffer()`, `ST_Union()` |
| | E.3 | Koridor multigeometri jalan arteri per wilayah | `ST_LineMerge()`, `ST_Collect()` |

---

## 9. Deliverables Pengumpulan

1. **Laporan Tugas (PDF):** `IF4040_SemI2627_ProjectIII_3.pdf` memuat deskripsi kasus, model relasional, DDL, SQL, dan visualisasi QGIS.
2. **File SQL Terpadu:** [`src/faskes_indonesia.sql`](src/faskes_indonesia.sql) (gabungan DDL + 15 Query Spasial).
3. **File Data & Seeding:** Terarsip di [`src/zip/`](src/zip/) dan dapat dijalankan otomatis via `python3 seed_data.py`.

---

## 10. Informasi Kelompok

- **Mata Kuliah:** IF4040 Pemodelan Data Lanjut
- **Institusi:** Institut Teknologi Bandung
- **Tahun Akademik:** Semester I 2026/2027
- **Kelompok:** 3
- **Anggota:**
  1. 13523068 -	Muh Rusmin Nurwadin
  2. 13523072 -	Sabilul Huda
  3. 13622076	- Ziyan Agil Nur Ramadhan
  4. 18223038	- Rafli Dwi Nugraha