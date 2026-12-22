#!/bin/sh
set -e
export SENTINELLE_DATABASE_URL="${SENTINELLE_DATABASE_URL:-sqlite:////data/sentinelle.db}"
export SENTINELLE_BLOB_DIR="${SENTINELLE_BLOB_DIR:-/data/blobs}"
python -m app.bootstrap /data
set -a
. /data/secrets.env
set +a
export SENTINELLE_DATABASE_URL="${SENTINELLE_DATABASE_URL:-sqlite:////data/sentinelle.db}"
export SENTINELLE_BLOB_DIR="${SENTINELLE_BLOB_DIR:-/data/blobs}"
exec uvicorn app.main:create_app --factory --host 0.0.0.0 --port 8000 --no-server-header --no-access-log
