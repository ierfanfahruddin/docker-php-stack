#!/bin/sh
# ==============================================================================
# clone_slim_db.sh
# Tarik (clone) database SIMRS berukuran besar (puluhan-ratusan GB) menjadi
# dump ramping / DB lokal baru yang siap dipakai development (~ratusan MB):
#   1. Schema lengkap via pg_dump (--section=pre-data & post-data): tabel, type,
#      sequence, function, view, PK, index, constraint.
#   2. Master & konfigurasi (app_*, mst_*, inv_stok*, dat_* template/non-trans):
#      diambil 100% utuh via COPY; khusus kolom blob foto/TTD/fingerprint di
#      mst_pasien dikosongkan saat strip_base64=true.
#   3. Transaksi (dat_*, inv_* non-stok): disaring konsisten pakai cutoff hari
#      yang sama (default 14 hari terakhir via created_at), plus memangkas
#      string Base64 canvas/TTD (> 2 KB) di kolom text/varchar besar.
#   4. Tabel log / peninggalan (rme_old, smartclaim_log, log_*, dpy_*, tmp_id):
#      hanya struktur tabelnya (0 baris), atau dibatasi --keep-log-days.
#
# Aman untuk server sumber: koneksi sumber selalu read-only + statement_timeout.
# Output langsung di-stream ke gzip tanpa file SQL sementara puluhan GB.
#
# Contoh pakai (di dalam container db-postgre-15):
#   docker cp scripts/db/clone_slim_db.sh db-postgre-15:/tmp/clone_slim_db.sh
#   docker exec -e SRC_PGPASSWORD='pass_rs' db-postgre-15 sh /tmp/clone_slim_db.sh \
#     --src-host 10.x.x.x --src-db tm_rs_simrs --src-user readonly \
#     --days 14 --out /backup/tm_rs_slim.sql.gz --dst-db tm_rs_simrs --create-dst
#
# Cek index created_at di server sebelum menembak DB ratusan GB:
#   docker exec -e SRC_PGPASSWORD='pass_rs' db-postgre-15 sh /tmp/clone_slim_db.sh \
#     --src-host 10.x.x.x --src-db tm_rs_simrs --check-indexes
# ==============================================================================
set -eu

SRC_HOST="localhost"
SRC_PORT="5432"
SRC_DB=""
SRC_USER="${POSTGRES_USER:-postgres}"
SRC_PASS="${SRC_PGPASSWORD:-${PGPASSWORD:-}}"

DST_HOST="localhost"
DST_PORT="5432"
DST_DB=""
DST_USER="${POSTGRES_USER:-postgres}"
DST_PASS="${DST_PGPASSWORD:-${POSTGRES_PASSWORD:-postgres}}"

DAYS="14"
SINCE_DATE=""
KEEP_LOG_DAYS="0"
STRIP_BASE64="true"
OUT_FILE=""
CREATE_DST="false"
DROP_DST="false"
CHECK_INDEXES="false"
STMT_TIMEOUT_MS="300000"
SCHEMA_NAME="public"

usage() {
  cat <<'EOF'
Penggunaan: clone_slim_db.sh --src-db NAMA_DB [opsi]

Opsi Sumber (Read-Only):
  --src-host HOST          Host PostgreSQL sumber (default: localhost)
  --src-port PORT          Port PostgreSQL sumber (default: 5432)
  --src-db DB              Nama database sumber (wajib)
  --src-user USER          User PostgreSQL sumber (default: postgres)
  --src-pass PASS          Password sumber (disarankan via env SRC_PGPASSWORD)
  --schema SCHEMA          Schema target (default: public)
  --statement-timeout MS   Timeout query per tabel di sumber (default: 300000 ms)

Opsi Filter & Pemangkasan:
  --days N                 Ambil transaksi N hari terakhir (default: 14)
  --since YYYY-MM-DD       Atau pakai tanggal cutoff eksplisit (menimpa --days)
  --keep-log-days N        Hari data log_* yang disimpan (default: 0 = struktur saja)
  --no-strip-base64        Jangan kosongkan foto/TTD/canvas Base64

Opsi Output / Restore Lokal:
  --out FILE.sql.gz        Simpan hasil dump terkompresi (.sql.gz)
  --dst-db DB              Langsung restore ke DB lokal ini
  --dst-host HOST          Host DB tujuan (default: localhost)
  --dst-port PORT          Port DB tujuan (default: 5432)
  --dst-user USER          User DB tujuan (default: postgres)
  --dst-pass PASS          Password DB tujuan (default: $POSTGRES_PASSWORD / postgres)
  --create-dst             Buat DB tujuan bila belum ada
  --drop-dst               DROP & buat ulang DB tujuan sebelum restore (hati-hati!)
  --check-indexes          Cek saja tabel >= 100 MB yang belum punya index created_at
  -h, --help               Tampilkan bantuan ini
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --src-host) SRC_HOST="$2"; shift 2 ;;
    --src-port) SRC_PORT="$2"; shift 2 ;;
    --src-db) SRC_DB="$2"; shift 2 ;;
    --src-user) SRC_USER="$2"; shift 2 ;;
    --src-pass) SRC_PASS="$2"; shift 2 ;;
    --schema) SCHEMA_NAME="$2"; shift 2 ;;
    --statement-timeout) STMT_TIMEOUT_MS="$2"; shift 2 ;;
    --days) DAYS="$2"; shift 2 ;;
    --since) SINCE_DATE="$2"; shift 2 ;;
    --keep-log-days) KEEP_LOG_DAYS="$2"; shift 2 ;;
    --no-strip-base64) STRIP_BASE64="false"; shift 1 ;;
    --out) OUT_FILE="$2"; shift 2 ;;
    --dst-host) DST_HOST="$2"; shift 2 ;;
    --dst-port) DST_PORT="$2"; shift 2 ;;
    --dst-db) DST_DB="$2"; shift 2 ;;
    --dst-user) DST_USER="$2"; shift 2 ;;
    --dst-pass) DST_PASS="$2"; shift 2 ;;
    --create-dst) CREATE_DST="true"; shift 1 ;;
    --drop-dst) DROP_DST="true"; CREATE_DST="true"; shift 1 ;;
    --check-indexes) CHECK_INDEXES="true"; shift 1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Argumen tidak dikenal: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [ -z "$SRC_DB" ]; then
  echo "[ERROR] --src-db wajib diisi." >&2
  usage >&2
  exit 1
fi

for cmd in psql pg_dump gzip mktemp rm wc; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[ERROR] Perintah '$cmd' tidak ditemukan di PATH." >&2
    exit 1
  fi
done

if [ -n "$SINCE_DATE" ]; then
  CUTOFF_SQL="'$SINCE_DATE 00:00:00'::timestamp"
  CUTOFF_LABEL=">= $SINCE_DATE"
else
  CUTOFF_SQL="date_trunc('day', CURRENT_TIMESTAMP) - INTERVAL '${DAYS} days'"
  CUTOFF_LABEL="${DAYS} hari terakhir"
fi

if [ "$KEEP_LOG_DAYS" -gt 0 ] 2>/dev/null; then
  LOG_CUTOFF_SQL="date_trunc('day', CURRENT_TIMESTAMP) - INTERVAL '${KEEP_LOG_DAYS} days'"
else
  LOG_CUTOFF_SQL=""
fi

if [ -z "$OUT_FILE" ] && [ -z "$DST_DB" ] && [ "$CHECK_INDEXES" != "true" ]; then
  STAMP=$(date +"%Y%m%d_%H%M%S")
  if [ -d /backup ]; then
    OUT_FILE="/backup/${SRC_DB}_slim_${STAMP}.sql.gz"
  else
    OUT_FILE="/tmp/${SRC_DB}_slim_${STAMP}.sql.gz"
  fi
fi

TMP_WORK=$(mktemp -d /tmp/clone_slim.XXXXXX)
cleanup() {
  rm -rf "$TMP_WORK"
}
trap cleanup EXIT INT TERM

# File .pgpass sementara agar password tidak terekspos di ps/argv
PGPASS_FILE="$TMP_WORK/pgpass"
: > "$PGPASS_FILE"
chmod 600 "$PGPASS_FILE"
printf '%s:%s:*:%s:%s\n' "$SRC_HOST" "$SRC_PORT" "$SRC_USER" "$SRC_PASS" >> "$PGPASS_FILE"
if [ -n "$DST_DB" ]; then
  printf '%s:%s:*:%s:%s\n' "$DST_HOST" "$DST_PORT" "$DST_USER" "$DST_PASS" >> "$PGPASS_FILE"
fi
export PGPASSFILE="$PGPASS_FILE"

SRC_RO_OPTS="-c default_transaction_read_only=on -c statement_timeout=${STMT_TIMEOUT_MS}"

src_psql() {
  PGOPTIONS="$SRC_RO_OPTS" psql -h "$SRC_HOST" -p "$SRC_PORT" -U "$SRC_USER" -d "$SRC_DB" -v ON_ERROR_STOP=1 "$@"
}

dst_psql() {
  target_db="$1"
  shift
  psql -h "$DST_HOST" -p "$DST_PORT" -U "$DST_USER" -d "$target_db" -v ON_ERROR_STOP=1 "$@"
}

log() {
  printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >&2
}

# ---- Mode Audit Index Sumber (Aman, 0 data diambil) --------------------------
if [ "$CHECK_INDEXES" = "true" ]; then
  log "Memeriksa tabel transaksi >= 100 MB tanpa index di created_at ($SRC_HOST/$SRC_DB)..."
  src_psql -c "
    SELECT
      c.relname AS table_name,
      pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size,
      EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = i.indkey[0]
        WHERE i.indrelid = c.oid AND a.attname = 'created_at'
      ) AS has_created_at_index
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = '$SCHEMA_NAME'
    JOIN information_schema.columns col
      ON col.table_schema = '$SCHEMA_NAME'
     AND col.table_name = c.relname
     AND col.column_name = 'created_at'
    WHERE c.relkind = 'r'
      AND (c.relname LIKE 'dat!_%' ESCAPE '!' OR c.relname LIKE 'inv!_%' ESCAPE '!')
      AND pg_total_relation_size(c.oid) >= 100 * 1048576
    ORDER BY pg_total_relation_size(c.oid) DESC;
  "
  exit 0
fi

FINAL_ARCHIVE="$OUT_FILE"
if [ -z "$FINAL_ARCHIVE" ]; then
  FINAL_ARCHIVE="$TMP_WORK/stream.sql.gz"
fi

log "=== Clone Slim DB: ${SRC_USER}@${SRC_HOST}:${SRC_PORT}/${SRC_DB} ==="
log "    Transaksi   : ${CUTOFF_LABEL}"
log "    Log table   : $([ -n "$LOG_CUTOFF_SQL" ] && echo "${KEEP_LOG_DAYS} hari terakhir" || echo 'schema saja (0 baris)')"
log "    Strip Base64: ${STRIP_BASE64}"
log "    Output      : ${FINAL_ARCHIVE}"

# ---- 1. Bangun manifest seluruh tabel dalam 1 query --------------------------
log "[1/4] Menyusun manifest tabel & proyeksi COPY..."
MANIFEST="$TMP_WORK/manifest.tsv"
TAB=$(printf '\t')

src_psql -t -A -F "$TAB" -c "
  WITH tbls AS (
    SELECT
      c.relname AS tbl,
      EXISTS (
        SELECT 1 FROM information_schema.columns col
        WHERE col.table_schema = '$SCHEMA_NAME'
          AND col.table_name = c.relname
          AND col.column_name = 'created_at'
      ) AS has_created_at
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = '$SCHEMA_NAME'
    WHERE c.relkind = 'r'
    ORDER BY c.relname
  ),
  cols AS (
    SELECT
      t.tbl,
      t.has_created_at,
      CASE
        WHEN t.tbl IN ('rme_old', 'smartclaim_log', 'tmp_id') OR t.tbl LIKE 'dpy!_%' ESCAPE '!' THEN 'SKIP'
        WHEN t.tbl LIKE 'log!_%' ESCAPE '!' THEN
          CASE WHEN '$LOG_CUTOFF_SQL' <> '' AND t.has_created_at THEN 'LOG_RECENT' ELSE 'SKIP' END
        WHEN (
          (t.tbl LIKE 'dat!_%' ESCAPE '!' AND t.tbl NOT IN ('dat_op_template_laporan', 'dat_shift', 'dat_subscription'))
          OR (t.tbl LIKE 'inv!_%' ESCAPE '!' AND t.tbl NOT IN ('inv_stok', 'inv_stok_darah', 'inv_custom_item'))
        ) AND t.has_created_at THEN 'RECENT'
        ELSE 'FULL'
      END AS mode,
      string_agg(quote_ident(col.column_name), ', ' ORDER BY col.ordinal_position) AS col_list,
      string_agg(
        CASE
          WHEN '$STRIP_BASE64' = 'true'
           AND t.tbl = 'mst_pasien'
           AND col.column_name IN (
             'photo','ttd',
             'fingerprint_kanan_jempol','fingerprint_kanan_telunjuk','fingerprint_kanan_tengah','fingerprint_kanan_manis','fingerprint_kanan_kelingking',
             'fingerprint_kiri_jempol','fingerprint_kiri_telunjuk','fingerprint_kiri_tengah','fingerprint_kiri_manis','fingerprint_kiri_kelingking',
             'ttd_pasien_pra_op','keluarga_pasien_pra_op'
           )
          THEN CASE WHEN col.is_nullable = 'YES' THEN 'NULL' ELSE '''''' END
          WHEN '$STRIP_BASE64' = 'true'
           AND (t.tbl LIKE 'dat!_%' ESCAPE '!' OR t.tbl LIKE 'mst!_%' ESCAPE '!')
           AND (col.data_type = 'text' OR (col.data_type = 'character varying' AND (col.character_maximum_length IS NULL OR col.character_maximum_length > 2000)))
          THEN 'CASE WHEN ' || quote_ident(col.column_name) || ' IS NULL OR length(' || quote_ident(col.column_name) || ') <= 2000 THEN ' || quote_ident(col.column_name)
               || ' WHEN ' || quote_ident(col.column_name) || ' ~* ''^data:[^;]+;base64,'' THEN ' || (CASE WHEN col.is_nullable = 'YES' THEN 'NULL' ELSE '''''' END)
               || ' WHEN ' || quote_ident(col.column_name) || ' ~* '';base64,'' THEN regexp_replace(' || quote_ident(col.column_name) || ', ''data:[^;]+;base64,[A-Za-z0-9+/=\\r\\n]+'', '''', ''gi'')'
               || ' WHEN ' || quote_ident(col.column_name) || ' ~ ''^[A-Za-z0-9+/=\\r\\n]+$'' THEN ' || (CASE WHEN col.is_nullable = 'YES' THEN 'NULL' ELSE '''''' END)
               || ' ELSE ' || quote_ident(col.column_name) || ' END'
          ELSE quote_ident(col.column_name)
        END,
        ', ' ORDER BY col.ordinal_position
      ) AS sel_list
    FROM tbls t
    JOIN information_schema.columns col
      ON col.table_schema = '$SCHEMA_NAME' AND col.table_name = t.tbl
    GROUP BY t.tbl, t.has_created_at
  )
  SELECT tbl, mode, col_list, sel_list
  FROM cols
  WHERE mode <> 'SKIP'
  ORDER BY tbl;
" > "$MANIFEST"

TOTAL_TBL=$(wc -l < "$MANIFEST" | tr -d ' ')
log "    Tabel diisi data: ${TOTAL_TBL} (sisanya schema kosong)"

# ---- 2-4. Stream pre-data + COPY data + sequences + post-data -> gzip -------
mkdir -p "$(dirname "$FINAL_ARCHIVE")"

stream_dump() {
  log "[2/4] Mengambil schema pre-data via pg_dump..."
  printf -- '-- Slim Clone generated at %s from %s/%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$SRC_HOST" "$SRC_DB"
  printf -- '-- Cutoff transaksi: %s | Strip Base64: %s\n\n' "$CUTOFF_LABEL" "$STRIP_BASE64"
  PGOPTIONS="$SRC_RO_OPTS" pg_dump -h "$SRC_HOST" -p "$SRC_PORT" -U "$SRC_USER" -d "$SRC_DB" \
    --schema="$SCHEMA_NAME" --no-owner --no-privileges --schema-only --section=pre-data \
    | sed "s/^CREATE SCHEMA ${SCHEMA_NAME};/CREATE SCHEMA IF NOT EXISTS ${SCHEMA_NAME};/; s/^CREATE SCHEMA \"${SCHEMA_NAME}\";/CREATE SCHEMA IF NOT EXISTS \"${SCHEMA_NAME}\";/"
  printf '\nSET search_path TO %s;\nSET session_replication_role = replica;\n\n' "$SCHEMA_NAME"

  log "[3/4] Menyalin data ${TOTAL_TBL} tabel via COPY -> gzip..."
  IDX=0
  while IFS="$TAB" read -r TBL MODE COL_LIST SEL_LIST; do
    [ -z "$TBL" ] && continue
    IDX=$((IDX + 1))

    WHERE_CLAUSE=""
    case "$MODE" in
      RECENT) WHERE_CLAUSE="WHERE \"created_at\" >= ${CUTOFF_SQL}" ;;
      LOG_RECENT) WHERE_CLAUSE="WHERE \"created_at\" >= ${LOG_CUTOFF_SQL}" ;;
      FULL) WHERE_CLAUSE="" ;;
    esac

    printf '      [%s/%s] %s (%s)\n' "$IDX" "$TOTAL_TBL" "$TBL" "$MODE" >&2
    printf 'COPY "%s"."%s" (%s) FROM stdin;\n' "$SCHEMA_NAME" "$TBL" "$COL_LIST"
    src_psql -c "COPY (SELECT ${SEL_LIST} FROM \"${SCHEMA_NAME}\".\"${TBL}\" ${WHERE_CLAUSE}) TO STDOUT"
    printf '\\.\n\n'
  done < "$MANIFEST"

  log "    Menyinkronkan nilai sequence..."
  src_psql -t -A -c "
    SELECT format('SELECT pg_catalog.setval(%L, %s, true);', quote_ident(schemaname) || '.' || quote_ident(sequencename), last_value)
    FROM pg_sequences
    WHERE schemaname = '$SCHEMA_NAME' AND last_value IS NOT NULL
    ORDER BY sequencename;
  "

  printf '\nSET session_replication_role = DEFAULT;\n\n'

  log "[4/4] Mengambil schema post-data (index, PK, constraint)..."
  PGOPTIONS="$SRC_RO_OPTS" pg_dump -h "$SRC_HOST" -p "$SRC_PORT" -U "$SRC_USER" -d "$SRC_DB" \
    --schema="$SCHEMA_NAME" --no-owner --no-privileges --schema-only --section=post-data
  printf '\nANALYZE;\n'
}

{ stream_dump && touch "$TMP_WORK/stream.ok"; } | gzip -c > "$FINAL_ARCHIVE"
if [ ! -f "$TMP_WORK/stream.ok" ]; then
  rm -f "$FINAL_ARCHIVE"
  echo "[ERROR] Proses stream_dump gagal. Arsip dibatalkan." >&2
  exit 1
fi
log "    Arsip selesai: ${FINAL_ARCHIVE} ($(du -sh "$FINAL_ARCHIVE" | cut -f1))"

# ---- Opsional: Restore langsung ke DB lokal ----------------------------------
if [ -n "$DST_DB" ]; then
  if [ "$DROP_DST" = "true" ]; then
    log "Menghapus DB tujuan bila ada: ${DST_DB}..."
    dst_psql postgres -c "DROP DATABASE IF EXISTS \"${DST_DB}\";"
  fi

  EXISTS=$(dst_psql postgres -t -A -c "SELECT 1 FROM pg_database WHERE datname = '${DST_DB}';")
  if [ "$EXISTS" != "1" ] && [ "$CREATE_DST" = "true" ]; then
    log "Membuat DB tujuan: ${DST_DB}..."
    dst_psql postgres -c "CREATE DATABASE \"${DST_DB}\" ENCODING 'UTF8';"
  elif [ "$EXISTS" != "1" ]; then
    echo "[ERROR] DB tujuan '${DST_DB}' belum ada. Tambah --create-dst." >&2
    exit 1
  fi

  log "Merestore ${FINAL_ARCHIVE} ke ${DST_HOST}:${DST_PORT}/${DST_DB}..."
  gzip -dc "$FINAL_ARCHIVE" | dst_psql "$DST_DB" -q
  log "Restore selesai. Ukuran DB lokal:"
  dst_psql "$DST_DB" -c "SELECT current_database() AS db, pg_size_pretty(pg_database_size(current_database())) AS size;"
fi

log "=== Selesai ==="
