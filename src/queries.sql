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

