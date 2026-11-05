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


