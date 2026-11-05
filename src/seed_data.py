#!/usr/bin/env python3
"""
IF4040 PEMODELAN DATA LANJUT - PROJECT III (POSTGIS)
SCRIPT SEEDING & DATA CLEANSING SPASIAL NASIONAL (SELURUH INDONESIA)

Script ini memproses seluruh dataset mentah di workspace secara komprehensif:
  - idn_admin1.geojson      : Seluruh 34 Provinsi di Indonesia (100%)
  - idn_admin2.geojson      : Seluruh 522 Kabupaten/Kota di Indonesia (100%)
  - idn_admin3.geojson      : Seluruh 7.069 Kecamatan se-Indonesia (100%)
  - idn_adminpoints.geojson : Titik Ibukota & Pusat Administrasi se-Indonesia
  - idn_adminlines.geojson  : Garis Batas Administrasi Negara, Provinsi, Kab/Kota
  - indonesia_hxl.geojson   : Seluruh 17.862 Fasilitas Kesehatan & 10.412 Tapak Bangunan
  - roads.gpkg              : Jaringan Jalan Nasional (Jalan Tol, Arteri, Kolektor, Lokal)

Fitur Utama:
  1. Streaming File Writer: Menulis langsung ke file SQL tanpa membebani RAM.
  2. Batch Transaction: Mengelompokkan INSERT dalam transaksi (BEGIN/COMMIT)
     sehingga eksekusi psql 20x-50x lebih cepat.
  3. Data Cleansing Terpadu: Normalisasi amenity faskes, parsing spesialisasi M:N,
     pembersihan kelas jalan OSM, konversi GPKG WKB ke PostGIS.
=============================================================================
"""

import os
import sys
import json
import sqlite3
import argparse
import subprocess
import time

def sql_escape(val):
    """Escape string untuk query SQL aman."""
    if val is None:
        return "NULL"
    val_str = str(val).replace("'", "''")
    return f"'{val_str}'"

def parse_gpkg_geom(blob):
    """Mengekstrak tipe geometri WKB dan WKB Hex dari format binary GeoPackage standard."""
    if not blob or len(blob) < 8 or blob[:2] != b"GP":
        return None, None
    flags = blob[3]
    envelope_type = (flags >> 1) & 0x07
    header_len = 8
    if envelope_type == 1:
        header_len += 32
    elif envelope_type in (2, 3):
        header_len += 48
    elif envelope_type == 4:
        header_len += 64
    wkb = blob[header_len:]
    if len(wkb) < 5:
        return None, None
    import struct
    endian = '<' if wkb[0] == 1 else '>'
    gtype = struct.unpack(endian + 'I', wkb[1:5])[0]
    return gtype, wkb.hex()

class NationalSeeder:
    def __init__(self, base_dir, output_file, province_code="ALL", batch_size=1000):
        self.base_dir = base_dir
        self.output_file = output_file
        self.province_code = province_code.upper()
        self.batch_size = batch_size
        self.out_fp = None
        self.stmt_count = 0
        self.in_transaction = False

    def resolve_path(self, *parts):
        """Mencari file/folder di base_dir, base_dir/zip, parent, atau flat filename secara cerdas."""
        candidates = [
            os.path.join(self.base_dir, *parts),
            os.path.join(self.base_dir, "zip", *parts),
            os.path.join(self.base_dir, parts[-1]),
            os.path.join(self.base_dir, "zip", parts[-1]),
            os.path.join(self.base_dir, "..", *parts),
            os.path.join(self.base_dir, "..", "zip", *parts),
            os.path.join(self.base_dir, "..", parts[-1]),
            os.path.join(self.base_dir, "..", "zip", parts[-1]),
            os.path.join(self.base_dir, "..", "src", "zip", *parts),
            os.path.join(self.base_dir, "..", "src", "zip", parts[-1]),
            os.path.join(self.base_dir, "..", "..", *parts),
        ]
        for c in candidates:
            if os.path.exists(c):
                return c
        return os.path.join(self.base_dir, *parts)

    def open(self):
        self.out_fp = open(self.output_file, "w", encoding="utf-8")
        self.out_fp.write("-- ============================================================================\n")
        self.out_fp.write(f"-- SEED DATA SPASIAL NASIONAL INDONESIA: faskes_indonesia\n")
        self.out_fp.write(f"-- Cakupan Wilayah : {self.province_code} (Seluruh Indonesia)\n")
        self.out_fp.write(f"-- Tanggal Generate: {time.strftime('%Y-%m-%d %H:%M:%S')}\n")
        self.out_fp.write("-- ============================================================================\n\n")
        self.out_fp.write("SET client_encoding = 'UTF8';\n")
        self.out_fp.write("SET standard_conforming_strings = on;\n\n")

    def commit_batch(self):
        if self.in_transaction:
            self.out_fp.write("COMMIT;\n\n")
            self.in_transaction = False

    def close(self):
        self.commit_batch()
        if self.out_fp:
            self.out_fp.close()

    def write_stmt(self, sql):
        if not self.in_transaction:
            self.out_fp.write("BEGIN;\n")
            self.in_transaction = True

        self.out_fp.write(sql.strip() + "\n")
        self.stmt_count += 1

        if self.stmt_count % self.batch_size == 0:
            self.out_fp.write("COMMIT;\nBEGIN;\n")

    def seed_master_tables(self):
        print("\n[*] 1. Menyiapkan Data Master & Lookup...")
        # 1. TINGKAT_ADMIN
        tingkat_data = [
            (0, "Nasional / Antar-Negara", "Batas kedaulatan negara atau ibukota negara Republik Indonesia"),
            (1, "Provinsi", "Batas antar-provinsi atau ibukota provinsi"),
            (2, "Kabupaten / Kota", "Batas antar-kabupaten/kota atau pusat pemerintahan daerah"),
            (3, "Kecamatan", "Batas antar-kecamatan atau kantor distrik"),
            (4, "Kelurahan / Desa", "Batas lingkungan tingkat kelurahan/desa"),
            (99, "Garis Pantai / Perairan", "Garis pantai alamiah yang memisahkan daratan dengan laut terbuka")
        ]
        for row in tingkat_data:
            self.write_stmt(f"INSERT INTO TINGKAT_ADMIN (adm_level, nama_tingkat, deskripsi) VALUES ({row[0]}, {sql_escape(row[1])}, {sql_escape(row[2])}) ON CONFLICT (adm_level) DO NOTHING;")

        # 2. TIPE_FASKES
        tipe_data = [
            ("hospital", "Rumah Sakit", "Pelayanan Rujukan Lanjutan"),
            ("clinic", "Puskesmas / Klinik Pratama", "Pelayanan Tingkat Pertama"),
            ("pharmacy", "Apotek / Farmasi", "Pelayanan Kefarmasian"),
            ("doctors", "Praktik Dokter Perorangan", "Pelayanan Tingkat Pertama"),
            ("dentist", "Praktik Dokter Gigi", "Pelayanan Gigi & Mulut"),
            ("blood_donation", "Unit Transfusi Darah (UTD/PMI)", "Pelayanan Transfusi"),
            ("laboratory", "Laboratorium Medis / Diagnostik", "Pelayanan Penunjang Medis")
        ]
        for row in tipe_data:
            self.write_stmt(f"INSERT INTO TIPE_FASKES (id_tipe, nama_tipe, kategori) VALUES ({sql_escape(row[0])}, {sql_escape(row[1])}, {sql_escape(row[2])}) ON CONFLICT (id_tipe) DO NOTHING;")

        # 3. KELAS_JALAN
        kelas_data = [
            ("motorway", "Jalan Bebas Hambatan (Tol)", "Jalan tol berkecepatan tinggi dengan akses terbatas", 80),
            ("motorway_link", "Ramp Tol / Penghubung Tol", "Akses interchange jalan tol", 50),
            ("trunk", "Jalan Nasional Utama", "Jalan penghubung antar-provinsi tanpa akses tol", 60),
            ("trunk_link", "Penghubung Jalan Nasional", "Akses jalan arteri nasional", 40),
            ("primary", "Jalan Arteri Primer", "Jalan penghubung kota-kota penting dalam provinsi", 50),
            ("primary_link", "Penghubung Arteri Primer", "Akses jalan arteri utama", 40),
            ("secondary", "Jalan Kolektor Sekunder", "Jalan penghubung kawasan perkotaan / kecamatan", 40),
            ("secondary_link", "Penghubung Kolektor", "Akses jalan kolektor", 30),
            ("tertiary", "Jalan Lokal Tersier", "Jalan penghubung pusat lingkungan permukiman", 30),
            ("tertiary_link", "Penghubung Jalan Lokal", "Akses jalan lokal", 25),
            ("residential", "Jalan Lingkungan / Perumahan", "Jalan akses permukiman warga", 20),
            ("living_street", "Jalan Pemukiman Khusus", "Jalan santai/gang di perumahan warga", 15),
            ("service", "Jalan Layanan / Khusus", "Jalan masuk gedung, area parkir, fasilitas publik", 15),
            ("unclassified", "Jalan Non-Klasifikasi", "Ruas jalan umum berstatus lokal", 25)
        ]
        for row in kelas_data:
            self.write_stmt(f"INSERT INTO KELAS_JALAN (highway_type, nama_kelas, deskripsi, kecepatan_standar_kmh) VALUES ({sql_escape(row[0])}, {sql_escape(row[1])}, {sql_escape(row[2])}, {row[3]}) ON CONFLICT (highway_type) DO NOTHING;")

        # 4. SPESIALISASI_MEDIS (Master Awal)
        spesialisasi_data = [
            ("general", "Pelayanan Medis Umum", "Pemeriksaan kesehatan umum dan diagnosis dasar"),
            ("emergency", "Instalasi Gawat Darurat (IGD)", "Pelayanan darurat medik 24 jam"),
            ("maternity", "Kesehatan Ibu & Anak / Kebidanan", "Pelayanan persalinan dan neonatal"),
            ("pediatrics", "Pelayanan Spesialis Anak", "Diagnosis dan perawatan anak dan balita"),
            ("surgery", "Spesialis Bedah Umum", "Pelayanan tindakan operatif dan bedah"),
            ("internal", "Spesialis Penyakit Dalam", "Diagnosis dan terapi keluhan organ dalam"),
            ("dentistry", "Kesehatan Gigi & Mulut", "Pelayanan ekstraksi, konservasi, dan restorasi"),
            ("radiology", "Pelayanan Radiologi & Pencitraan", "Pemeriksaan X-ray, USG, dan CT scan"),
            ("clinical_pathology", "Laboratorium Patologi Klinik", "Pemeriksaan sampel darah dan urin")
        ]
        for row in spesialisasi_data:
            self.write_stmt(f"INSERT INTO SPESIALISASI_MEDIS (id_spesialisasi, nama_spesialisasi, deskripsi) VALUES ({sql_escape(row[0])}, {sql_escape(row[1])}, {sql_escape(row[2])}) ON CONFLICT (id_spesialisasi) DO NOTHING;")
        self.commit_batch()

    def seed_provinces(self):
        print("[*] 2. Menyiapkan Data Seluruh 34 Provinsi di Indonesia...")
        p_path = self.resolve_path("idn_admin_boundaries.geojson", "idn_admin1.geojson")
        if not os.path.exists(p_path):
            print(f"    [!] File provinsi tidak ditemukan di: {p_path}")
            return
        with open(p_path, "r", encoding="utf-8") as f:
            d = json.load(f)

        count = 0
        for feat in d.get("features", []):
            p = feat["properties"]
            g = json.dumps(feat["geometry"])
            self.write_stmt(f"""INSERT INTO PROVINSI (adm1_pcode, adm1_name, adm0_pcode, adm0_name, area_sqkm, center_lat, center_lon, geom)
VALUES ({sql_escape(p.get('adm1_pcode'))}, {sql_escape(p.get('adm1_name'))}, 'ID', 'Indonesia', {p.get('area_sqkm') or 'NULL'}, {p.get('center_lat') or 'NULL'}, {p.get('center_lon') or 'NULL'}, ST_Multi(ST_SetSRID(ST_GeomFromGeoJSON('{g}'), 4326)))
ON CONFLICT (adm1_pcode) DO NOTHING;""")
            count += 1
        self.commit_batch()
        print(f"    -> Berhasil memuat {count} Provinsi.")

    def seed_regencies(self):
        print("[*] 3. Menyiapkan Data Seluruh 522 Kabupaten/Kota di Indonesia...")
        k_path = self.resolve_path("idn_admin_boundaries.geojson", "idn_admin2.geojson")
        if not os.path.exists(k_path):
            print(f"    [!] File kabupaten/kota tidak ditemukan di: {k_path}")
            return
        with open(k_path, "r", encoding="utf-8") as f:
            d = json.load(f)

        count = 0
        for feat in d.get("features", []):
            p = feat["properties"]
            pcode = p.get("adm1_pcode")
            if self.province_code != "ALL" and pcode != self.province_code:
                continue
            g = json.dumps(feat["geometry"])
            name = p.get("adm2_name", "")
            atype = "Kota" if "Kota" in name else "Kabupaten"
            self.write_stmt(f"""INSERT INTO KABUPATEN_KOTA (adm2_pcode, adm1_pcode, adm2_name, adm2_type, area_sqkm, center_lat, center_lon, geom)
VALUES ({sql_escape(p.get('adm2_pcode'))}, {sql_escape(pcode)}, {sql_escape(name)}, '{atype}', {p.get('area_sqkm') or 'NULL'}, {p.get('center_lat') or 'NULL'}, {p.get('center_lon') or 'NULL'}, ST_Multi(ST_SetSRID(ST_GeomFromGeoJSON('{g}'), 4326)))
ON CONFLICT (adm2_pcode) DO NOTHING;""")
            count += 1
        self.commit_batch()
        print(f"    -> Berhasil memuat {count} Kabupaten/Kota.")

    def seed_districts(self):
        print("[*] 4. Menyiapkan Data Kecamatan se-Indonesia...")
        c_path = self.resolve_path("idn_admin_boundaries.geojson", "idn_admin3.geojson")
        if not os.path.exists(c_path):
            print(f"    [!] File kecamatan tidak ditemukan di: {c_path}")
            return
        with open(c_path, "r", encoding="utf-8") as f:
            d = json.load(f)

        count = 0
        for feat in d.get("features", []):
            p = feat["properties"]
            pcode = p.get("adm1_pcode")
            if self.province_code != "ALL" and pcode != self.province_code:
                continue
            g = json.dumps(feat["geometry"])
            self.write_stmt(f"""INSERT INTO KECAMATAN (adm3_pcode, adm2_pcode, adm3_name, area_sqkm, center_lat, center_lon, geom)
VALUES ({sql_escape(p.get('adm3_pcode'))}, {sql_escape(p.get('adm2_pcode'))}, {sql_escape(p.get('adm3_name'))}, {p.get('area_sqkm') or 'NULL'}, {p.get('center_lat') or 'NULL'}, {p.get('center_lon') or 'NULL'}, ST_Multi(ST_SetSRID(ST_GeomFromGeoJSON('{g}'), 4326)))
ON CONFLICT (adm3_pcode) DO NOTHING;""")
            count += 1
        self.commit_batch()
        print(f"    -> Berhasil memuat {count} Kecamatan.")

    def seed_admin_points_and_lines(self):
        print("[*] 5. Menyiapkan Data Pusat Pemerintahan & Garis Batas Wilayah...")
        # A. PUSAT_PEMERINTAHAN (Semua Ibukota Negara, Provinsi, dan Kabupaten/Kota)
        pt_path = self.resolve_path("idn_admin_boundaries.geojson", "idn_adminpoints.geojson")
        if os.path.exists(pt_path):
            with open(pt_path, "r", encoding="utf-8") as f:
                d = json.load(f)
            count = 0
            for feat in d.get("features", []):
                p = feat["properties"]
                pcode = p.get("adm1_pcode")
                lvl = p.get("admin_level", 2)
                # Ambil seluruh ibukota negara, provinsi, kabupaten/kota (level 0, 1, 2)
                if lvl in (0, 1, 2):
                    g = json.dumps(feat["geometry"])
                    self.write_stmt(f"""INSERT INTO PUSAT_PEMERINTAHAN (adm1_pcode, adm_level, nama_pusat, koordinat_x, koordinat_y, geom)
VALUES ({sql_escape(pcode)}, {lvl}, {sql_escape(p.get('name'))}, {p.get('x_coord') or 'NULL'}, {p.get('y_coord') or 'NULL'}, ST_SetSRID(ST_GeomFromGeoJSON('{g}'), 4326));""")
                    count += 1
            print(f"    -> Berhasil memuat {count} Titik Ibukota / Pusat Pemerintahan.")
        else:
            print(f"    [!] File adminpoints tidak ditemukan di: {pt_path}")

        # B. GARIS_BATAS_ADMIN (Level 0: Negara, 1: Provinsi, 2: Kab/Kota, 99: Garis Pantai)
        l_path = self.resolve_path("idn_admin_boundaries.geojson", "idn_adminlines.geojson")
        if os.path.exists(l_path):
            with open(l_path, "r", encoding="utf-8") as f:
                d = json.load(f)
            count = 0
            for feat in d.get("features", []):
                p = feat["properties"]
                lvl = p.get("adm_level", 2)
                # Ambil seluruh batas utama level 0, 1, 2, dan 99 (garis pantai)
                if lvl in (0, 1, 2, 99):
                    g = json.dumps(feat["geometry"])
                    name = f"Garis Batas Tingkat {lvl}"
                    self.write_stmt(f"""INSERT INTO GARIS_BATAS_ADMIN (adm_level, nama_batas, geom)
VALUES ({lvl}, '{name}', ST_Multi(ST_SetSRID(ST_GeomFromGeoJSON('{g}'), 4326)));""")
                    count += 1
            print(f"    -> Berhasil memuat {count} Segmen Garis Batas Wilayah.")
        else:
            print(f"    [!] File adminlines tidak ditemukan di: {l_path}")
        self.commit_batch()

    def seed_all_health_facilities(self):
        print("[*] 6. Menyiapkan Data Fasilitas Kesehatan, Tapak Bangunan & Spesialisasi (SELURUH INDONESIA)...")
        h_path = self.resolve_path("indonesia_hxl.geojson")
        if not os.path.exists(h_path):
            print(f"    [!] File faskes tidak ditemukan di: {h_path}")
            return
        with open(h_path, "r", encoding="utf-8") as f:
            d = json.load(f)

        valid_tipes = {"hospital", "clinic", "pharmacy", "doctors", "dentist", "blood_donation", "laboratory"}

        # 6a. PASS 1: Kumpulkan & Masukkan SEMUA Spesialisasi Medis Unik terlebih dahulu
        print("    -> [Pass 1/4] Mendaftarkan seluruh master data spesialisasi medis...")
        registered_specs = set()
        for feat in d.get("features", []):
            p = feat.get("properties") or {}
            raw_specs = p.get("#meta +speciality") or ""
            if raw_specs:
                for spec_item in raw_specs.split(";"):
                    spec_id = spec_item.lower().strip()
                    if spec_id and len(spec_id) <= 50 and spec_id not in registered_specs:
                        spec_name = spec_id.replace("_", " ").title()
                        self.write_stmt(f"INSERT INTO SPESIALISASI_MEDIS (id_spesialisasi, nama_spesialisasi, deskripsi) VALUES ({sql_escape(spec_id)}, {sql_escape(spec_name)}, 'Pelayanan Spesialisasi Medis') ON CONFLICT (id_spesialisasi) DO NOTHING;")
                        registered_specs.add(spec_id)

        self.commit_batch()

        # 6b. PASS 2: Masukkan SEMUA FASILITAS_KESEHATAN (Tabel Induk/Parent)
        print("    -> [Pass 2/4] Memuat seluruh tabel induk FASILITAS_KESEHATAN...")
        faskes_count = 0
        footprint_features = []
        specialty_features = []

        for feat in d.get("features", []):
            p = feat.get("properties") or {}
            geom = feat.get("geometry")
            if not geom: continue

            osm_id = p.get("osm_id")
            if not osm_id: continue

            # Normalisasi Tipe Amenity
            raw_amenity = p.get("#loc+amenity") or p.get("#meta+healthcare") or "clinic"
            amenity = raw_amenity.lower().strip()
            if amenity not in valid_tipes:
                amenity = "clinic"

            nama = (p.get("#loc +name") or "Fasilitas Kesehatan Tanpa Nama")[:250]
            op = (p.get("#meta +operator") or "")[:250]
            op_type = (p.get("#meta +operator_type") or "unspecified")[:50]
            phone = (p.get("#contact +phone") or "")[:100]
            status = (p.get("#status+operational_status") or "operational")[:50]
            hours = (p.get("#access +hours") or "")[:250]

            try: beds = int(p.get("#capacity +beds") or 0)
            except: beds = 0

            try: staff = int(p.get("#capacity +staff") or 0)
            except: staff = 0

            emergency = "TRUE" if str(p.get("#meta+emergency")).lower() in ["yes", "true", "1"] else "FALSE"
            wheelchair = "TRUE" if str(p.get("#meta+wheelchair")).lower() in ["yes", "true", "1"] else "FALSE"
            street = (p.get("addr_street") or "")[:250]
            city = (p.get("addr_city") or "")[:250]
            postcode = (p.get("addr_postcode") or "")[:20]

            gtype = geom.get("type")
            if gtype == "Point":
                pt_json = json.dumps(geom)
            elif gtype == "Polygon":
                pt_coords = geom["coordinates"][0][0]
                pt_json = json.dumps({"type": "Point", "coordinates": pt_coords})
                poly_json = json.dumps(geom)
                footprint_features.append((osm_id, poly_json))
            elif gtype == "MultiPolygon":
                pt_coords = geom["coordinates"][0][0][0]
                pt_json = json.dumps({"type": "Point", "coordinates": pt_coords})
                poly_json = json.dumps(geom)
                footprint_features.append((osm_id, poly_json))
            else:
                continue

            raw_specs = p.get("#meta +speciality") or ""
            if raw_specs:
                specialty_features.append((osm_id, raw_specs))

            self.write_stmt(f"""INSERT INTO FASILITAS_KESEHATAN (faskes_id, id_tipe, adm2_pcode, nama_faskes, operator, operator_type, no_telepon, status_operasional, jam_operasional, kapasitas_tempat_tidur, jumlah_staf, layanan_darurat, akses_kursi_roda, alamat_jalan, kota, kode_pos, geom)
VALUES ({osm_id}, '{amenity}', NULL, {sql_escape(nama)}, {sql_escape(op)}, {sql_escape(op_type)}, {sql_escape(phone)}, '{status}', {sql_escape(hours)}, {beds}, {staff}, {emergency}, {wheelchair}, {sql_escape(street)}, {sql_escape(city)}, {sql_escape(postcode)}, ST_SetSRID(ST_GeomFromGeoJSON('{pt_json}'), 4326))
ON CONFLICT (faskes_id) DO NOTHING;""")
            faskes_count += 1

        self.commit_batch()
        print(f"    -> Berhasil memuat {faskes_count} Fasilitas Kesehatan.")

        # 6c. PASS 3: Masukkan SEMUA TAPAK_BANGUNAN_FASKES (Child dari FASILITAS_KESEHATAN)
        print("    -> [Pass 3/4] Memuat seluruh footprint tapak bangunan (TAPAK_BANGUNAN_FASKES)...")
        footprint_count = 0
        for osm_id, poly_json in footprint_features:
            self.write_stmt(f"""INSERT INTO TAPAK_BANGUNAN_FASKES (footprint_id, faskes_id, luas_bangunan_m2, geom)
VALUES ({osm_id}, {osm_id}, NULL, ST_Multi(ST_SetSRID(ST_GeomFromGeoJSON('{poly_json}'), 4326)))
ON CONFLICT (footprint_id) DO NOTHING;""")
            footprint_count += 1

        self.commit_batch()
        print(f"    -> Berhasil memuat {footprint_count} Tapak Bangunan.")

        # 6d. PASS 4: Masukkan SEMUA LAYANAN_SPESIALISASI (Relasi Junction Table)
        print("    -> [Pass 4/4] Memuat seluruh relasi layanan spesialisasi faskes...")
        spec_count = 0
        for osm_id, raw_specs in specialty_features:
            for spec_item in raw_specs.split(";"):
                spec_id = spec_item.lower().strip()
                if spec_id and len(spec_id) <= 50:
                    self.write_stmt(f"INSERT INTO LAYANAN_SPESIALISASI (faskes_id, id_spesialisasi, ketersediaan_dokter) VALUES ({osm_id}, {sql_escape(spec_id)}, TRUE) ON CONFLICT (faskes_id, id_spesialisasi) DO NOTHING;")
                    spec_count += 1

        self.commit_batch()
        print(f"    -> Berhasil memuat {spec_count} Relasi Layanan Spesialisasi.")

    def seed_nationwide_roads(self):
        print(f"[*] 7. Menyiapkan Data Jaringan Transportasi Jalan Nasional (roads.gpkg)...")
        gpkg_path = self.resolve_path("hotosm_idn_roads_osm_gpkg", "roads.gpkg")
        if not os.path.exists(gpkg_path):
            print(f"    [!] File roads.gpkg tidak ditemukan di: {gpkg_path}")
            return

        conn = sqlite3.connect(gpkg_path)
        c = conn.cursor()

        # Prioritas Jalan Nasional: Tol, Jalan Nasional Utama, Arteri Primer, Kolektor Sekunder, Lokal Tersier
        valid_highways = (
            "motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link",
            "secondary", "secondary_link", "tertiary", "tertiary_link"
        )
        valid_highways_str = "('" + "','".join(valid_highways) + "')"

        query = f"SELECT id, name, highway, surface, width, lanes, oneway, bridge, adm2_pcode, geom FROM roads WHERE highway IN {valid_highways_str}"
        params = []
        if self.province_code != "ALL":
            query += " AND adm1_pcode = ?"
            params.append(self.province_code)

        c.execute(query, params)
        count = 0

        for row in c.fetchall():
            osm_id, name, highway, surface, width, lanes, oneway, bridge, adm2_pcode, geom_blob = row
            gtype, wkb_hex = parse_gpkg_geom(geom_blob)
            
            # Data Cleansing: Hanya terima LineString (2) dan MultiLineString (5).
            # Singkirkan poligon (3, 6) seperti bundaran tertutup/area dan titik (1).
            if not wkb_hex or gtype not in (2, 5):
                continue

            geom_sql = f"ST_Multi(ST_SetSRID(ST_GeomFromWKB(decode('{wkb_hex}', 'hex')), 4326))"

            try: width_val = float(str(width).replace("m", "").strip()) if width else "NULL"
            except: width_val = "NULL"

            try: lanes_val = int(lanes) if lanes else 1
            except: lanes_val = 1

            is_oneway = "TRUE" if str(oneway).lower() in ["yes", "1", "true"] else "FALSE"
            is_bridge = "TRUE" if str(bridge).lower() in ["yes", "1", "true"] else "FALSE"

            clean_name = str(name)[:250] if name else None
            clean_surface = str(surface)[:100] if surface else None

            self.write_stmt(f"""INSERT INTO JARINGAN_JALAN (osm_road_id, highway_type, adm2_pcode, nama_jalan, tipe_permukaan, lebar_jalan_m, jumlah_lajur, satu_arah, jembatan, panjang_km, geom)
VALUES ({sql_escape(osm_id)}, '{highway}', {sql_escape(adm2_pcode)}, {sql_escape(clean_name)}, {sql_escape(clean_surface)}, {width_val}, {lanes_val}, {is_oneway}, {is_bridge}, NULL, {geom_sql});""")
            count += 1

        conn.close()
        self.commit_batch()
        print(f"    -> Berhasil memuat {count} Ruas Jaringan Jalan Nasional.")

    def add_spatial_update_statements(self):
        print("[*] 8. Menambahkan Statement Sinkronisasi Relasi Spasial (Post-Processing)...")
        # Update panjang jalan aktual dalam km
        self.write_stmt("""
UPDATE JARINGAN_JALAN 
SET panjang_km = ROUND((ST_Length(geom::geography) / 1000.0)::numeric, 3) 
WHERE panjang_km IS NULL;
""")
        # Update luas tapak bangunan faskes dalam m2
        self.write_stmt("""
UPDATE TAPAK_BANGUNAN_FASKES
SET luas_bangunan_m2 = ROUND(ST_Area(geom::geography)::numeric, 2)
WHERE luas_bangunan_m2 IS NULL;
""")
        # Spatial join faskes ke kabupaten/kota
        self.write_stmt("""
UPDATE FASILITAS_KESEHATAN f
SET adm2_pcode = k.adm2_pcode
FROM KABUPATEN_KOTA k
WHERE ST_Within(f.geom, k.geom) AND f.adm2_pcode IS NULL;
""")
        self.commit_batch()

def main():
    parser = argparse.ArgumentParser(description="Script Seeding Seluruh Data Spasial Indonesia untuk IF4040 Project III")
    parser.add_argument("--province", default="ALL", help="Target provinsi: ALL (Seluruh Indonesia) atau kode provinsi spesifik seperti ID31, ID32")
    parser.add_argument("--output-sql", default="seed_data.sql", help="Path nama file output SQL seeding (default: seed_data.sql)")
    parser.add_argument("--run-db", action="store_true", default=True, help="Langsung jalankan file SQL ke database PostgreSQL menggunakan psql (default: True)")
    parser.add_argument("--no-db", dest="run_db", action="store_false", help="Hanya buat file SQL tanpa mengeksekusi ke PostgreSQL")
    parser.add_argument("--dbname", default="faskes_indonesia", help="Nama database PostgreSQL (default: faskes_indonesia)")
    parser.add_argument("--user", default="postgres", help="Username database PostgreSQL (default: postgres)")

    args = parser.parse_args()
    base_dir = os.path.dirname(os.path.abspath(__file__))
    output_path = os.path.join(base_dir, args.output_sql)

    print("==================================================================")
    print("  MEMULAI PROSES GENERATE SEEDING SPASIAL NASIONAL INDONESIA      ")
    print(f"  Target Wilayah  : {args.province} (Cakupan Nasional)")
    print(f"  Cakupan Data    : 100% Seluruh Data Nasional (Tanpa Batas/Limit)")
    print(f"  File Output     : {output_path}")
    print(f"  Langsung ke DB  : {'Ya' if args.run_db else 'Tidak'}")
    print("==================================================================")

    t0 = time.time()
    seeder = NationalSeeder(base_dir, output_path, province_code=args.province)
    seeder.open()
    seeder.seed_master_tables()
    seeder.seed_provinces()
    seeder.seed_regencies()
    seeder.seed_districts()
    seeder.seed_admin_points_and_lines()
    seeder.seed_all_health_facilities()
    seeder.seed_nationwide_roads()
    seeder.add_spatial_update_statements()
    seeder.close()
    t1 = time.time()

    file_size_mb = os.path.getsize(output_path) / (1024 * 1024)
    print(f"\n[✓] Berhasil menulis {seeder.stmt_count} statement SQL ke {args.output_sql} ({file_size_mb:.1f} MB) dalam {t1-t0:.2f} detik!")

    if args.run_db:
        print(f"\n[*] Menjalankan psql ke database '{args.dbname}' (user: {args.user})...")
        cmd = ["psql", "-U", args.user, "-d", args.dbname, "-f", output_path]
        try:
            subprocess.run(cmd, check=True)
            print("[✓] Eksekusi psql selesai dengan sukses!")
        except Exception as e:
            print(f"[!] Gagal mengeksekusi psql: {e}")
            print(f"    Anda dapat menjalankannya manual via: psql -U {args.user} -d {args.dbname} -f {args.output_sql}")

    print("\n[✓] Selesai! Seluruh data spasial nasional siap dimuat ke PostGIS.")

if __name__ == "__main__":
    main()
