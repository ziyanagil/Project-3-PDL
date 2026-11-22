-- BASIS DATA SPASIAL: faskes_indonesia
-- SKEMA BASIS DATA SPASIAL: FASILITAS KESEHATAN, JARINGAN JALAN, DAN WILAYAH ADMINISTRATIF INDONESIA
-- IF4040 PEMODELAN DATA LANJUT - PROJECT III

-- 1. AKTIFKAN EKSTENSI POSTGIS
CREATE EXTENSION IF NOT EXISTS postgis;

-- 2. HAPUS TABEL LAMA JIKA ADA (DROP DALAM URUTAN DEPENDENCY TERBALIK)
DROP TABLE IF EXISTS LAYANAN_SPESIALISASI CASCADE;
DROP TABLE IF EXISTS TAPAK_BANGUNAN_FASKES CASCADE;
DROP TABLE IF EXISTS FASILITAS_KESEHATAN CASCADE;
DROP TABLE IF EXISTS SPESIALISASI_MEDIS CASCADE;
DROP TABLE IF EXISTS TIPE_FASKES CASCADE;
DROP TABLE IF EXISTS JARINGAN_JALAN CASCADE;
DROP TABLE IF EXISTS KELAS_JALAN CASCADE;
DROP TABLE IF EXISTS GARIS_BATAS_ADMIN CASCADE;
DROP TABLE IF EXISTS PUSAT_PEMERINTAHAN CASCADE;
DROP TABLE IF EXISTS TINGKAT_ADMIN CASCADE;
DROP TABLE IF EXISTS KECAMATAN CASCADE;
DROP TABLE IF EXISTS KABUPATEN_KOTA CASCADE;
DROP TABLE IF EXISTS PROVINSI CASCADE;

-- A. TABEL HIERARKI WILAYAH ADMINISTRATIF (POLYGON / REGION)
-- Master Lookup Tingkat Administrasi Wilayah
CREATE TABLE TINGKAT_ADMIN (
    adm_level       INTEGER PRIMARY KEY,
    nama_tingkat    VARCHAR(50) NOT NULL,
    deskripsi       TEXT
);

-- Tabel PROVINSI (Tingkat Administrasi 1)
CREATE TABLE PROVINSI (
    adm1_pcode      VARCHAR(10) PRIMARY KEY,
    adm1_name       VARCHAR(100) NOT NULL,
    adm0_pcode      VARCHAR(10) DEFAULT 'ID',
    adm0_name       VARCHAR(100) DEFAULT 'Indonesia',
    area_sqkm       NUMERIC(12, 2),
    center_lat      NUMERIC(10, 6),
    center_lon      NUMERIC(10, 6),
    geom            GEOMETRY(MultiPolygon, 4326) NOT NULL
);

-- Tabel KABUPATEN_KOTA (Tingkat Administrasi 2)
CREATE TABLE KABUPATEN_KOTA (
    adm2_pcode      VARCHAR(15) PRIMARY KEY,
    adm1_pcode      VARCHAR(10) NOT NULL,
    adm2_name       VARCHAR(100) NOT NULL,
    adm2_type       VARCHAR(20), -- 'Kabupaten' atau 'Kota'
    area_sqkm       NUMERIC(12, 2),
    center_lat      NUMERIC(10, 6),
    center_lon      NUMERIC(10, 6),
    geom            GEOMETRY(MultiPolygon, 4326) NOT NULL,
    CONSTRAINT fk_kabupaten_provinsi FOREIGN KEY (adm1_pcode)
        REFERENCES PROVINSI(adm1_pcode) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- Tabel KECAMATAN (Tingkat Administrasi 3)
CREATE TABLE KECAMATAN (
    adm3_pcode      VARCHAR(20) PRIMARY KEY,
    adm2_pcode      VARCHAR(15) NOT NULL,
    adm3_name       VARCHAR(100) NOT NULL,
    area_sqkm       NUMERIC(12, 2),
    center_lat      NUMERIC(10, 6),
    center_lon      NUMERIC(10, 6),
    geom            GEOMETRY(MultiPolygon, 4326) NOT NULL,
    CONSTRAINT fk_kecamatan_kabupaten FOREIGN KEY (adm2_pcode)
        REFERENCES KABUPATEN_KOTA(adm2_pcode) ON UPDATE CASCADE ON DELETE RESTRICT
);


-- B. TABEL FASILITAS KESEHATAN DAN SPESIALISASI MEDIS (POINT & POLYGON)
-- Tabel Master TIPE_FASKES (Domain / Lookup)
CREATE TABLE TIPE_FASKES (
    id_tipe         VARCHAR(30) PRIMARY KEY, -- e.g. 'hospital', 'clinic', 'pharmacy', 'doctors', 'dentist'
    nama_tipe       VARCHAR(100) NOT NULL,   -- e.g. 'Rumah Sakit', 'Puskesmas/Klinik', 'Apotek'
    kategori        VARCHAR(50)              -- e.g. 'Pelayanan Rujukan', 'Pelayanan Tingkat Pertama', 'Farmasi'
);

-- Tabel Master SPESIALISASI_MEDIS (Lookup Spesialisasi Layanan)
CREATE TABLE SPESIALISASI_MEDIS (
    id_spesialisasi VARCHAR(50) PRIMARY KEY, -- e.g. 'general', 'maternity', 'pediatrics', 'dentistry'
    nama_spesialisasi VARCHAR(100) NOT NULL,
    deskripsi       TEXT
);

-- Tabel FASILITAS_KESEHATAN (Point)
CREATE TABLE FASILITAS_KESEHATAN (
    faskes_id       BIGINT PRIMARY KEY, -- OSM ID
    id_tipe         VARCHAR(30) NOT NULL,
    adm2_pcode      VARCHAR(15),        -- Referensi wilayah administrasi Kab/Kota
    nama_faskes     VARCHAR(255) NOT NULL,
    operator        VARCHAR(255),       -- e.g. 'Kementerian Kesehatan', 'Swasta', 'Dinas Kesehatan'
    operator_type   VARCHAR(50),        -- 'government', 'private', 'community', 'public'
    no_telepon      VARCHAR(100),
    status_operasional VARCHAR(50),     -- 'operational', 'temporary_closure', dll.
    jam_operasional VARCHAR(255),
    kapasitas_tempat_tidur INTEGER DEFAULT 0,
    jumlah_staf     INTEGER DEFAULT 0,
    layanan_darurat BOOLEAN DEFAULT FALSE,
    akses_kursi_roda BOOLEAN DEFAULT FALSE,
    alamat_jalan    VARCHAR(255),
    kota            VARCHAR(255),
    kode_pos        VARCHAR(20),
    geom            GEOMETRY(Point, 4326) NOT NULL,
    CONSTRAINT fk_faskes_tipe FOREIGN KEY (id_tipe)
        REFERENCES TIPE_FASKES(id_tipe) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_faskes_kabupaten FOREIGN KEY (adm2_pcode)
        REFERENCES KABUPATEN_KOTA(adm2_pcode) ON UPDATE CASCADE ON DELETE SET NULL
);

-- Tabel Asosiasi LAYANAN_SPESIALISASI (Junction Table M:N antara Faskes & Spesialisasi)
CREATE TABLE LAYANAN_SPESIALISASI (
    faskes_id       BIGINT NOT NULL,
    id_spesialisasi VARCHAR(50) NOT NULL,
    ketersediaan_dokter BOOLEAN DEFAULT TRUE,
    jadwal_layanan  VARCHAR(100),
    PRIMARY KEY (faskes_id, id_spesialisasi),
    CONSTRAINT fk_ls_faskes FOREIGN KEY (faskes_id)
        REFERENCES FASILITAS_KESEHATAN(faskes_id) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_ls_spesialisasi FOREIGN KEY (id_spesialisasi)
        REFERENCES SPESIALISASI_MEDIS(id_spesialisasi) ON UPDATE CASCADE ON DELETE CASCADE
);

-- Tabel TAPAK_BANGUNAN_FASKES (Polygon footprint dari objek way di HXL)
CREATE TABLE TAPAK_BANGUNAN_FASKES (
    footprint_id    BIGINT PRIMARY KEY,
    faskes_id       BIGINT,
    luas_bangunan_m2 NUMERIC(12, 2),
    geom            GEOMETRY(MultiPolygon, 4326) NOT NULL,
    CONSTRAINT fk_footprint_faskes FOREIGN KEY (faskes_id)
        REFERENCES FASILITAS_KESEHATAN(faskes_id) ON UPDATE CASCADE ON DELETE SET NULL
);


-- C. TABEL JARINGAN TRANSPORTASI JALAN (POLYLINE / LINESTRING)
-- Tabel Master KELAS_JALAN (Lookup Kategori Jalan)
CREATE TABLE KELAS_JALAN (
    highway_type    VARCHAR(30) PRIMARY KEY, -- 'motorway', 'primary', 'secondary', 'tertiary', dll.
    nama_kelas      VARCHAR(100) NOT NULL,   -- 'Jalan Tol', 'Arteri Primer', 'Kolektor', dll.
    deskripsi       TEXT,
    kecepatan_standar_kmh INTEGER
);

-- Tabel JARINGAN_JALAN (Polyline / MultiLineString)
CREATE TABLE JARINGAN_JALAN (
    road_id         BIGSERIAL PRIMARY KEY,
    osm_road_id     VARCHAR(50),
    highway_type    VARCHAR(30) NOT NULL,
    adm2_pcode      VARCHAR(15),             -- P-Code Kab/Kota tempat jalan melintas
    nama_jalan      VARCHAR(255),
    tipe_permukaan  VARCHAR(100),            -- 'asphalt', 'paved', 'unpaved', 'concrete'
    lebar_jalan_m   NUMERIC(6, 2),
    jumlah_lajur    INTEGER DEFAULT 1,
    satu_arah       BOOLEAN DEFAULT FALSE,
    jembatan        BOOLEAN DEFAULT FALSE,
    panjang_km      NUMERIC(10, 3),
    geom            GEOMETRY(MultiLineString, 4326) NOT NULL,
    CONSTRAINT fk_jalan_kelas FOREIGN KEY (highway_type)
        REFERENCES KELAS_JALAN(highway_type) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_jalan_kabupaten FOREIGN KEY (adm2_pcode)
        REFERENCES KABUPATEN_KOTA(adm2_pcode) ON UPDATE CASCADE ON DELETE SET NULL
);


-- D. TABEL GARIS BATAS & PUSAT PEMERINTAHAN (POLYLINE & POINT)
-- Tabel GARIS_BATAS_ADMIN (Line batas wilayah dari idn_adminlines)
-- Terhubung ke TINGKAT_ADMIN (Level batas) dan dua wilayah yang dipisahkannya (Kiri & Kanan)
CREATE TABLE GARIS_BATAS_ADMIN (
    line_id         SERIAL PRIMARY KEY,
    adm_level       INTEGER NOT NULL,       -- FK ke TINGKAT_ADMIN
    adm2_pcode_kiri VARCHAR(15),            -- Wilayah kabupaten/kota di sisi kiri batas
    adm2_pcode_kanan VARCHAR(15),           -- Wilayah kabupaten/kota di sisi kanan batas
    nama_batas      VARCHAR(100),
    geom            GEOMETRY(MultiLineString, 4326) NOT NULL,
    CONSTRAINT fk_garis_tingkat FOREIGN KEY (adm_level)
        REFERENCES TINGKAT_ADMIN(adm_level) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_garis_kiri FOREIGN KEY (adm2_pcode_kiri)
        REFERENCES KABUPATEN_KOTA(adm2_pcode) ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT fk_garis_kanan FOREIGN KEY (adm2_pcode_kanan)
        REFERENCES KABUPATEN_KOTA(adm2_pcode) ON UPDATE CASCADE ON DELETE SET NULL
);

-- Tabel PUSAT_PEMERINTAHAN (Point ibukota/pusat adm dari idn_adminpoints)
CREATE TABLE PUSAT_PEMERINTAHAN (
    point_id        SERIAL PRIMARY KEY,
    adm1_pcode      VARCHAR(10),            -- FK ke PROVINSI
    adm_level       INTEGER NOT NULL,       -- FK ke TINGKAT_ADMIN
    nama_pusat      VARCHAR(150) NOT NULL,
    koordinat_x     NUMERIC(10, 6),
    koordinat_y     NUMERIC(10, 6),
    geom            GEOMETRY(Point, 4326) NOT NULL,
    CONSTRAINT fk_pusat_provinsi FOREIGN KEY (adm1_pcode)
        REFERENCES PROVINSI(adm1_pcode) ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT fk_pusat_tingkat FOREIGN KEY (adm_level)
        REFERENCES TINGKAT_ADMIN(adm_level) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- E. SPATIAL INDEX (GIST) PADA SEMUA KOLOM GEOMETRI
CREATE INDEX idx_provinsi_geom           ON PROVINSI USING GIST (geom);
CREATE INDEX idx_kabupaten_geom          ON KABUPATEN_KOTA USING GIST (geom);
CREATE INDEX idx_kecamatan_geom          ON KECAMATAN USING GIST (geom);
CREATE INDEX idx_faskes_geom             ON FASILITAS_KESEHATAN USING GIST (geom);
CREATE INDEX idx_footprint_geom          ON TAPAK_BANGUNAN_FASKES USING GIST (geom);
CREATE INDEX idx_jalan_geom              ON JARINGAN_JALAN USING GIST (geom);
CREATE INDEX idx_garis_batas_geom        ON GARIS_BATAS_ADMIN USING GIST (geom);
CREATE INDEX idx_pusat_pemerintahan_geom ON PUSAT_PEMERINTAHAN USING GIST (geom);

-- F. REGULAR B-TREE INDEX UNTUK OPTIMASI FOREIGN KEY & PENCARIAN
CREATE INDEX idx_kabupaten_adm1          ON KABUPATEN_KOTA (adm1_pcode);
CREATE INDEX idx_kecamatan_adm2          ON KECAMATAN (adm2_pcode);
CREATE INDEX idx_faskes_tipe             ON FASILITAS_KESEHATAN (id_tipe);
CREATE INDEX idx_faskes_adm2             ON FASILITAS_KESEHATAN (adm2_pcode);
CREATE INDEX idx_jalan_highway           ON JARINGAN_JALAN (highway_type);
CREATE INDEX idx_jalan_adm2              ON JARINGAN_JALAN (adm2_pcode);
CREATE INDEX idx_ls_faskes               ON LAYANAN_SPESIALISASI (faskes_id);
CREATE INDEX idx_ls_spesialisasi         ON LAYANAN_SPESIALISASI (id_spesialisasi);
CREATE INDEX idx_garis_level             ON GARIS_BATAS_ADMIN (adm_level);
CREATE INDEX idx_garis_kiri              ON GARIS_BATAS_ADMIN (adm2_pcode_kiri);
CREATE INDEX idx_garis_kanan             ON GARIS_BATAS_ADMIN (adm2_pcode_kanan);
CREATE INDEX idx_pusat_level             ON PUSAT_PEMERINTAHAN (adm_level);


-- BASIS DATA SPASIAL: faskes_indonesia
-- KUMPULAN QUERY SPASIAL & DESKRIPTIF

-- KATEGORI A: HANYA MELIBATKAN ATRIBUT DESKRIPTIF
-- Pertanyaan A.1:
-- Tampilkan 10 Kabupaten/Kota yang memiliki jumlah fasilitas kesehatan terbanyak beserta total kapasitas tempat tidurnya!
SELECT 
    k.adm2_name AS nama_kabupaten_kota,
    k.adm2_type AS tipe_wilayah,
    COUNT(f.faskes_id) AS total_faskes,
    COALESCE(SUM(f.kapasitas_tempat_tidur), 0) AS total_tempat_tidur
FROM KABUPATEN_KOTA k
LEFT JOIN FASILITAS_KESEHATAN f ON k.adm2_pcode = f.adm2_pcode
GROUP BY k.adm2_pcode, k.adm2_name, k.adm2_type
ORDER BY total_faskes DESC
LIMIT 10;

-- Pertanyaan A.2:
-- Hitung perbandingan jumlah fasilitas kesehatan berdasarkan jenis pengelola (operator_type) beserta rata-rata jumlah staf medis!
SELECT 
    COALESCE(NULLIF(f.operator_type, ''), 'unspecified') AS tipe_pengelola,
    COUNT(f.faskes_id) AS jumlah_faskes,
    ROUND(AVG(f.jumlah_staf), 2) AS rata_rata_staf,
    MAX(f.kapasitas_tempat_tidur) AS kapasitas_maksimal_bed
FROM FASILITAS_KESEHATAN f
GROUP BY f.operator_type
ORDER BY jumlah_faskes DESC;

-- Pertanyaan A.3:
-- Tampilkan daftar rumah sakit yang beroperasi 24 jam dengan layanan darurat (emergency = TRUE) dan akses kursi roda (wheelchair = TRUE) dengan kapasitas tempat tidur di atas 50 unit!
SELECT 
    f.faskes_id,
    f.nama_faskes,
    t.nama_tipe,
    f.operator,
    f.kapasitas_tempat_tidur,
    f.no_telepon,
    f.alamat_jalan
FROM FASILITAS_KESEHATAN f
JOIN TIPE_FASKES t ON f.id_tipe = t.id_tipe
WHERE t.id_tipe = 'hospital'
  AND f.layanan_darurat = TRUE
  AND f.akses_kursi_roda = TRUE
  AND f.kapasitas_tempat_tidur > 50
ORDER BY f.kapasitas_tempat_tidur DESC;



-- KATEGORI B: HANYA MELIBATKAN ATRIBUT SPASIAL
-- (Tidak termasuk agregat terhadap data spasial)
-- Pertanyaan B.1:
-- Tentukan kabupaten/kota mana saja yang berbatasan langsung (saling bertetangga secara spasial / ST_Touches) dengan Kota Jakarta Pusat (atau Kota Bandung)!
SELECT 
    tetangga.adm2_pcode,
    tetangga.adm2_name AS nama_wilayah_tetangga
FROM KABUPATEN_KOTA asal, KABUPATEN_KOTA tetangga
WHERE asal.adm2_name IN ('Kota Jakarta Pusat', 'Kota Bandung')
  AND asal.adm2_pcode != tetangga.adm2_pcode
  AND ST_Touches(asal.geom, tetangga.geom);

-- Pertanyaan B.2:
-- Hitung panjang geometri ruas jalan (dalam kilometer) dan tentukan ruas jalan mana saja yang memotong batas administrasi kabupaten (ST_Crosses / ST_Intersects)!
SELECT 
    j.road_id,
    j.osm_road_id,
    ROUND((ST_Length(j.geom::geography) / 1000.0)::numeric, 3) AS panjang_jalan_geometri_km,
    k.adm2_name AS wilayah_berpotongan
FROM JARINGAN_JALAN j
JOIN KABUPATEN_KOTA k ON ST_Intersects(j.geom, k.geom)
WHERE ST_Crosses(j.geom, ST_Boundary(k.geom))
LIMIT 20;

-- Pertanyaan B.3:
-- Cari semua titik fasilitas kesehatan yang berada tepat di dalam batas spasial polygon (ST_Within) suatu wilayah kabupaten tertentu tanpa menggunakan relasi kunci adm2_pcode!
SELECT 
    f.faskes_id,
    f.nama_faskes,
    ST_AsText(f.geom) AS koordinat_point
FROM FASILITAS_KESEHATAN f, KABUPATEN_KOTA k
WHERE k.adm2_name = 'Kota Jakarta Selatan'
  AND ST_Within(f.geom, k.geom);



-- KATEGORI C: MELIBATKAN ATRIBUT DESKRIPTIF DAN SPASIAL
-- (Tidak termasuk agregat terhadap data spasial)
-- Pertanyaan C.1:
-- Temukan rumah sakit (tipe = 'hospital') yang terletak dalam radius 500 meter dari ruas jalan arteri primer (highway_type = 'primary')!
WITH rs AS (
    SELECT faskes_id, nama_faskes, kapasitas_tempat_tidur, geom
    FROM FASILITAS_KESEHATAN
    WHERE id_tipe = 'hospital'
),
jalan_arteri AS (
    SELECT nama_jalan, geom
    FROM JARINGAN_JALAN
    WHERE highway_type = 'primary'
)
SELECT DISTINCT
    rs.faskes_id,
    rs.nama_faskes,
    rs.kapasitas_tempat_tidur,
    j.nama_jalan AS nama_jalan_arteri_terdekat,
    ROUND(ST_Distance(rs.geom::geography, j.geom::geography)::numeric, 2) AS jarak_meter
FROM rs
JOIN jalan_arteri j 
  ON ST_DWithin(rs.geom, j.geom, 0.005) -- Memaksa PostGIS memakai GiST index (0.005° ≈ 550m di ekuator)
 AND ST_DWithin(rs.geom::geography, j.geom::geography, 500) -- Penyaringan presisi 500 meter
ORDER BY jarak_meter ASC
LIMIT 50;

-- Pertanyaan C.2:
-- Hitung rasio kepadatan fasilitas kesehatan per 100 km² luas wilayah aktual (ST_Area) untuk masing-masing Kabupaten/Kota di Provinsi target (DKI Jakarta atau Jawa Barat)!
SELECT 
    k.adm2_pcode,
    k.adm2_name,
    COUNT(f.faskes_id) AS jumlah_faskes,
    ROUND((ST_Area(k.geom::geography) / 1000000.0)::numeric, 2) AS luas_wilayah_sqkm,
    ROUND((COUNT(f.faskes_id) / (ST_Area(k.geom::geography) / 100000000.0))::numeric, 2) AS densitas_faskes_per_100_sqkm
FROM KABUPATEN_KOTA k
JOIN PROVINSI p ON k.adm1_pcode = p.adm1_pcode
LEFT JOIN FASILITAS_KESEHATAN f ON ST_Within(f.geom, k.geom)
WHERE p.adm1_name IN ('DKI Jakarta', 'Jawa Barat')
GROUP BY k.adm2_pcode, k.adm2_name, k.geom
ORDER BY densitas_faskes_per_100_sqkm DESC;

-- Pertanyaan C.3:
-- Tampilkan ruas jalan berpermukaan aspal ('asphalt') yang memiliki lebar > 7 meter dan melintasi kawasan dengan fasilitas kesehatan berkategori rujukan lanjutan!
SELECT DISTINCT
    j.road_id,
    j.nama_jalan,
    j.lebar_jalan_m,
    j.tipe_permukaan,
    f.nama_faskes,
    t.kategori AS kategori_faskes
FROM JARINGAN_JALAN j
JOIN FASILITAS_KESEHATAN f ON ST_DWithin(j.geom::geography, f.geom::geography, 300)
JOIN TIPE_FASKES t ON f.id_tipe = t.id_tipe
WHERE j.tipe_permukaan = 'asphalt'
  AND j.lebar_jalan_m >= 7.0
  AND t.kategori = 'Pelayanan Rujukan Lanjutan'
LIMIT 20;



-- KATEGORI D: PERTANYAAN INTERAKTIF / USER-PICK
-- (Mensimulasikan titik koordinat yang diklik/dipilih pengguna pada viewer)
-- Titik uji koordinat simulasi: Longitude = 106.827153, Latitude = -6.175392 (Area Monas, Jakarta)
-- Pertanyaan D.1:
-- Pengguna mengklik suatu titik di peta: Cari 3 fasilitas kesehatan terdekat dari titik klik beserta estimasi jaraknya!
SELECT 
    f.faskes_id,
    f.nama_faskes,
    t.nama_tipe,
    f.alamat_jalan,
    ROUND(ST_Distance(f.geom::geography, ST_SetSRID(ST_Point(106.827153, -6.175392), 4326)::geography)::numeric, 2) AS jarak_ke_faskes_meter
FROM FASILITAS_KESEHATAN f
JOIN TIPE_FASKES t ON f.id_tipe = t.id_tipe
ORDER BY f.geom <-> ST_SetSRID(ST_Point(106.827153, -6.175392), 4326)
LIMIT 3;

-- Pertanyaan D.2:
-- Pengguna mengklik suatu titik di peta: Identifikasi informasi wilayah administrasi lengkap (Provinsi, Kabupaten/Kota, dan Kecamatan) yang mencakup titik tersebut!
SELECT 
    p.adm1_name AS provinsi,
    k.adm2_name AS kabupaten_kota,
    k.adm2_type AS tipe_wilayah,
    kc.adm3_name AS kecamatan,
    ST_AsText(ST_SetSRID(ST_Point(106.827153, -6.175392), 4326)) AS titik_klik
FROM PROVINSI p
JOIN KABUPATEN_KOTA k ON p.adm1_pcode = k.adm1_pcode
LEFT JOIN KECAMATAN kc ON k.adm2_pcode = kc.adm2_pcode AND ST_Contains(kc.geom, ST_SetSRID(ST_Point(106.827153, -6.175392), 4326))
WHERE ST_Contains(k.geom, ST_SetSRID(ST_Point(106.827153, -6.175392), 4326))
LIMIT 1;

-- Pertanyaan D.3:
-- Pengguna mengklik suatu titik di peta: Ruas jalan manakah yang paling dekat dari posisi pengguna, apa fungsinya, dan berapa jarak tegak lurusnya?
SELECT 
    j.road_id,
    COALESCE(j.nama_jalan, 'Jalan Tanpa Nama') AS nama_jalan,
    kj.nama_kelas,
    j.tipe_permukaan,
    ROUND(ST_Distance(j.geom::geography, ST_SetSRID(ST_Point(106.827153, -6.175392), 4326)::geography)::numeric, 2) AS jarak_tegak_lurus_meter
FROM JARINGAN_JALAN j
JOIN KELAS_JALAN kj ON j.highway_type = kj.highway_type
ORDER BY j.geom <-> ST_SetSRID(ST_Point(106.827153, -6.175392), 4326)
LIMIT 1;



-- KATEGORI E: AGREGASI PADA DATA SPASIAL
-- (Melibatkan operasi ST_Union, ST_Collect, ST_Buffer)
-- Pertanyaan E.1:
-- Gabungkan seluruh polygon wilayah kabupaten/kota di suatu provinsi (ST_Union) untuk membentuk satu kesatuan geometri polygon batas provinsi tunggal!
SELECT 
    ROW_NUMBER() OVER ()::int AS id,
    p.adm1_name,
    COUNT(k.adm2_pcode) AS jumlah_kabupaten_tergabung,
    ST_SetSRID(ST_Multi(ST_Union(k.geom)), 4326)::geometry(MultiPolygon, 4326) AS geom
FROM PROVINSI p
JOIN KABUPATEN_KOTA k ON p.adm1_pcode = k.adm1_pcode
WHERE p.adm1_pcode = 'ID31'
   OR p.adm1_name ILIKE '%Jakarta%'
GROUP BY p.adm1_pcode, p.adm1_name;

-- Pertanyaan E.2:
-- Buat zona jangkauan layanan (service area buffer 2 km) di sekitar seluruh rumah sakit rujukan, lalu gabungkan poligon-poligon penyangga tersebut (ST_Union) untuk menganalisis total wilayah jangkauan layanan tanpa tumpang-tindih (dissolved buffer)!
SELECT 
    ROW_NUMBER() OVER ()::int AS id,
    'Zona Jangkauan Rumah Sakit Rujukan (2 KM)' AS label_analisis,
    COUNT(f.faskes_id) AS jumlah_rumah_sakit,
    ST_SetSRID(
        ST_Multi(ST_Union(ST_Buffer(f.geom::geography, 2000)::geometry)), 
        4326
    )::geometry(MultiPolygon, 4326) AS geom
FROM FASILITAS_KESEHATAN f
WHERE f.id_tipe = 'hospital'
  AND f.adm2_pcode ILIKE 'ID31%';

-- Pertanyaan E.3:
-- Gabungkan seluruh segmen jalan arteri primer ('primary') menjadi satu kesatuan multi-geometry (ST_Collect / ST_LineMerge) per kabupaten untuk pemodelan koridor transportasi terpadu!
SELECT 
    ROW_NUMBER() OVER ()::int AS id,
    k.adm2_name,
    COUNT(j.road_id) AS jumlah_ruas_arteri,
    ROUND((SUM(ST_Length(j.geom::geography)) / 1000.0)::numeric, 2) AS total_panjang_arteri_km,
    ST_SetSRID(
        ST_Multi(ST_LineMerge(ST_Collect(j.geom))), 
        4326
    )::geometry(MultiLineString, 4326) AS geom
FROM KABUPATEN_KOTA k
JOIN JARINGAN_JALAN j ON k.adm2_pcode = j.adm2_pcode
WHERE j.highway_type = 'primary'
GROUP BY k.adm2_pcode, k.adm2_name
HAVING COUNT(j.road_id) > 0
ORDER BY total_panjang_arteri_km DESC;