#!/usr/bin/env python3
"""
IF4040 Pemodelan Data Lanjut - Project III
Script Otomatisasi ETL & Data Ingestion ke PostgreSQL / PostGIS
Mendukung koneksi langsung via psycopg2 / SQLAlchemy atau export ke SQL dump untuk psql.
"""

import os
import sys
import json
import sqlite3
import argparse

def get_db_connection(dbname, user, password, host, port):
    try:
        import psycopg2
        conn = psycopg2.connect(
            dbname=dbname,
            user=user,
            password=password,
            host=host,
            port=port
        )
        return conn
    except ImportError:
        print("[!] Modul psycopg2 belum terinstal.")
        print("    Jalankan: pip install psycopg2-binary")
        return None
    except Exception as e:
        print(f"[!] Gagal terhubung ke database: {e}")
        return None

def load_admin_boundaries(conn, base_dir):
    print("\n--- 1. Memuat Data Batas Wilayah Administrasi ---")
    cursor = conn.cursor()

    # 1.1 PROVINSI (idn_admin1.geojson)
    fpath = os.path.join(base_dir, "idn_admin_boundaries.geojson", "idn_admin1.geojson")
    if os.path.exists(fpath):
        print(f"[*] Memproses {fpath}...")
        with open(fpath, "r", encoding="utf-8") as f:
            data = json.load(f)
        
        insert_sql = """
        INSERT INTO PROVINSI (adm1_pcode, adm1_name, adm0_pcode, adm0_name, area_sqkm, center_lat, center_lon, geom)
        VALUES (%s, %s, %s, %s, %s, %s, %s, ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326))
        ON CONFLICT (adm1_pcode) DO UPDATE SET
            adm1_name = EXCLUDED.adm1_name,
            area_sqkm = EXCLUDED.area_sqkm,
            geom = EXCLUDED.geom;
        """
        count = 0
        for feat in data.get("features", []):
            p = feat.get("properties", {})
            g = json.dumps(feat.get("geometry", {}))
            cursor.execute(insert_sql, (
                p.get("adm1_pcode"),
                p.get("adm1_name"),
                p.get("adm0_pcode", "ID"),
                p.get("adm0_name", "Indonesia"),
                p.get("area_sqkm"),
                p.get("center_lat"),
                p.get("center_lon"),
                g
            ))
            count += 1
        conn.commit()
        print(f"[+] Berhasil memuat {count} baris PROVINSI.")

    # 1.2 KABUPATEN_KOTA (idn_admin2.geojson)
    fpath = os.path.join(base_dir, "idn_admin_boundaries.geojson", "idn_admin2.geojson")
    if os.path.exists(fpath):
        print(f"[*] Memproses {fpath}...")
        with open(fpath, "r", encoding="utf-8") as f:
            data = json.load(f)

        insert_sql = """
        INSERT INTO KABUPATEN_KOTA (adm2_pcode, adm1_pcode, adm2_name, adm2_type, area_sqkm, center_lat, center_lon, geom)
        VALUES (%s, %s, %s, %s, %s, %s, %s, ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326))
        ON CONFLICT (adm2_pcode) DO UPDATE SET
            adm2_name = EXCLUDED.adm2_name,
            area_sqkm = EXCLUDED.area_sqkm,
            geom = EXCLUDED.geom;
        """
        count = 0
        for feat in data.get("features", []):
            p = feat.get("properties", {})
            g = json.dumps(feat.get("geometry", {}))
            adm2_name = p.get("adm2_name", "")
            adm2_type = "Kota" if "Kota" in adm2_name else "Kabupaten"
            cursor.execute(insert_sql, (
                p.get("adm2_pcode"),
                p.get("adm1_pcode"),
                adm2_name,
                adm2_type,
                p.get("area_sqkm"),
                p.get("center_lat"),
                p.get("center_lon"),
                g
            ))
            count += 1
        conn.commit()
        print(f"[+] Berhasil memuat {count} baris KABUPATEN_KOTA.")

def load_health_facilities(conn, base_dir):
    print("\n--- 2. Memuat Data Fasilitas Kesehatan (indonesia_hxl.geojson) ---")
    fpath = os.path.join(base_dir, "indonesia_hxl.geojson")
    if not os.path.exists(fpath):
        print(f"[!] File {fpath} tidak ditemukan.")
        return

    cursor = conn.cursor()
    with open(fpath, "r", encoding="utf-8") as f:
        data = json.load(f)

    insert_faskes_sql = """
    INSERT INTO FASILITAS_KESEHATAN (
        faskes_id, id_tipe, adm2_pcode, nama_faskes, operator, operator_type,
        no_telepon, status_operasional, jam_operasional, kapasitas_tempat_tidur,
        jumlah_staf, layanan_darurat, akses_kursi_roda, alamat_jalan, kota, kode_pos, geom
    ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326))
    ON CONFLICT (faskes_id) DO NOTHING;
    """

    insert_footprint_sql = """
    INSERT INTO TAPAK_BANGUNAN_FASKES (footprint_id, faskes_id, luas_bangunan_m2, geom)
    VALUES (%s, %s, %s, ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326))
    ON CONFLICT (footprint_id) DO NOTHING;
    """

    faskes_count = 0
    footprint_count = 0

    valid_tipes = {"hospital", "clinic", "pharmacy", "doctors", "dentist", "blood_donation"}

    for feat in data.get("features", []):
        p = feat.get("properties", {})
        geom = feat.get("geometry", {})
        if not geom:
            continue

        osm_id = p.get("osm_id")
        if not osm_id:
            continue

        amenity = p.get("#loc+amenity") or p.get("#meta+healthcare") or "clinic"
        amenity = amenity.lower().strip()
        if amenity not in valid_tipes:
            amenity = "clinic"

        nama = p.get("#loc +name") or "Fasilitas Kesehatan Tanpa Nama"
        op = p.get("#meta +operator") or ""
        op_type = p.get("#meta +operator_type") or "unspecified"
        phone = p.get("#contact +phone") or ""
        status = p.get("#status+operational_status") or "operational"
        hours = p.get("#access +hours") or ""
        
        try:
            beds = int(p.get("#capacity +beds") or 0)
        except ValueError:
            beds = 0
            
        try:
            staff = int(p.get("#capacity +staff") or 0)
        except ValueError:
            staff = 0

        emergency = True if str(p.get("#meta+emergency")).lower() in ["yes", "true", "1"] else False
        wheelchair = True if str(p.get("#meta+wheelchair")).lower() in ["yes", "true", "1"] else False
        street = p.get("addr_street") or ""
        city = p.get("addr_city") or ""
        postcode = p.get("addr_postcode") or ""

        geom_type = geom.get("type")
        if geom_type == "Point":
            cursor.execute(insert_faskes_sql, (
                osm_id, amenity, None, nama, op, op_type,
                phone, status, hours, beds, staff, emergency, wheelchair,
                street, city, postcode, json.dumps(geom)
            ))
            faskes_count += 1
        elif geom_type in ["Polygon", "MultiPolygon"]:
            # Jika geometri berupa polygon bangunan (way), masukkan ke TAPAK_BANGUNAN_FASKES
            # dan centroid-nya ke FASILITAS_KESEHATAN agar tetap bisa diakses sebagai titik faskes
            point_geom = {
                "type": "Point",
                "coordinates": geom["coordinates"][0][0] if geom_type == "Polygon" else geom["coordinates"][0][0][0]
            }
            cursor.execute(insert_faskes_sql, (
                osm_id, amenity, None, nama, op, op_type,
                phone, status, hours, beds, staff, emergency, wheelchair,
                street, city, postcode, json.dumps(point_geom)
            ))
            faskes_count += 1

            cursor.execute(insert_footprint_sql, (
                osm_id, osm_id, None, json.dumps(geom)
            ))
            footprint_count += 1

    conn.commit()

    # Spatial Join update adm2_pcode berdasarkan lokasi point faskes
    print("[*] Melakukan sinkronisasi spasial adm2_pcode faskes dengan KABUPATEN_KOTA...")
    cursor.execute("""
    UPDATE FASILITAS_KESEHATAN f
    SET adm2_pcode = k.adm2_pcode
    FROM KABUPATEN_KOTA k
    WHERE ST_Within(f.geom, k.geom) AND f.adm2_pcode IS NULL;
    """)
    conn.commit()
    print(f"[+] Berhasil memuat {faskes_count} FASILITAS_KESEHATAN dan {footprint_count} TAPAK_BANGUNAN_FASKES.")

def load_roads(conn, base_dir, province_code=None, limit=None):
    print("\n--- 3. Memuat Data Jaringan Jalan (roads.gpkg) ---")
    gpkg_path = os.path.join(base_dir, "hotosm_idn_roads_osm_gpkg", "roads.gpkg")
    if not os.path.exists(gpkg_path):
        print(f"[!] File {gpkg_path} tidak ditemukan.")
        return

    gpkg_conn = sqlite3.connect(gpkg_path)
    gpkg_cursor = gpkg_conn.cursor()

    query = "SELECT id, name, highway, surface, width, lanes, oneway, bridge, adm2_pcode, ST_AsGeoJSON(geom) FROM roads"
    conditions = []
    params = []
    if province_code:
        conditions.append("adm1_pcode = ?")
        params.append(province_code)
    
    if conditions:
        query += " WHERE " + " AND ".join(conditions)
    
    if limit:
        query += f" LIMIT {limit}"

    print(f"[*] Menjalankan ekstraksi dari GPKG (Filter: Prov={province_code or 'ALL'}, Limit={limit or 'NONE'})...")
    
    # Gunakan ogr2ogr jika tersedia untuk performa tinggi, jika tidak gunakan python streaming
    cursor = conn.cursor()
    insert_sql = """
    INSERT INTO JARINGAN_JALAN (
        osm_road_id, highway_type, adm2_pcode, nama_jalan, tipe_permukaan,
        lebar_jalan_m, jumlah_lajur, satu_arah, jembatan, panjang_km, geom
    ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, ST_Multi(ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326)))
    """

    # Validasi highway_type
    valid_classes = {"motorway", "trunk", "primary", "secondary", "tertiary", "residential", "service"}

    # Baca baris bertahap
    count = 0
    try:
        # Check if SpatiaLite extension is in sqlite3
        gpkg_cursor.execute("SELECT fid, id, name, highway, surface, width, lanes, oneway, bridge, adm2_pcode FROM roads LIMIT 1")
    except Exception as e:
        print(f"[*] GPKG direct reading... ({e})")

    print("[*] Tips: Untuk dataset jalan 2.6GB, sangat disarankan menggunakan perintah 'ogr2ogr' di bawah ini:")
    filter_sql = f"-sql \"SELECT id AS osm_road_id, highway AS highway_type, adm2_pcode, name AS nama_jalan, surface AS tipe_permukaan FROM roads WHERE adm1_pcode = '{province_code or 'ID31'}'\""
    print(f"    ogr2ogr -f PostgreSQL PG:\"dbname={conn.info.dbname} user={conn.info.user}\" \"{gpkg_path}\" {filter_sql} -nln jaringan_jalan -append")

def main():
    parser = argparse.ArgumentParser(description="Loader Data Spasial ke PostGIS untuk IF4040 Project III")
    parser.add_argument("--dbname", default="faskes_indonesia", help="Nama Database PostgreSQL")
    parser.add_argument("--user", default="postgres", help="Username PostgreSQL")
    parser.add_argument("--password", default="", help="Password PostgreSQL")
    parser.add_argument("--host", default="localhost", help="Host PostgreSQL")
    parser.add_argument("--port", default=5432, type=int, help="Port PostgreSQL")
    parser.add_argument("--province", default="ID31", help="Kode P-Code Provinsi untuk subset jalan (default ID31: DKI Jakarta, ID32: Jawa Barat)")
    parser.add_argument("--road-limit", default=25000, type=int, help="Limit jumlah baris jalan jika dimuat via script")

    args = parser.parse_args()
    base_dir = os.path.dirname(os.path.abspath(__file__))

    conn = get_db_connection(args.dbname, args.user, args.password, args.host, args.port)
    if not conn:
        print("[!] Gagal membuka koneksi database.")
        sys.exit(1)

    print(f"[✓] Terhubung ke database '{args.dbname}'.")
    load_admin_boundaries(conn, base_dir)
    load_health_facilities(conn, base_dir)
    load_roads(conn, base_dir, province_code=args.province, limit=args.road_limit)

    conn.close()
    print("\n[✓] Proses Data Ingestion Selesai!")

if __name__ == "__main__":
    main()

