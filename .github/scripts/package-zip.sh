#!/usr/bin/env bash

set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "ERROR: usage: package-zip.sh <service_path> <lambda_runtime> <output_zip_path>" >&2
  exit 1
fi

SERVICE="$1"
RUNTIME="$2"
OUT_ZIP="$3"
PYTHON_BIN="${PYTHON_BIN:-python3}"
LIMIT_250MB_BYTES=262144000

if [ -z "$SERVICE" ]; then
  echo "ERROR: service_path is required." >&2
  exit 1
fi
if [ ! -d "$SERVICE" ]; then
  echo "ERROR: service_path '$SERVICE' is not a directory." >&2
  exit 1
fi

if [ -z "$RUNTIME" ]; then
  echo "ERROR: lambda_runtime must be supplied by the caller service" >&2
  exit 1
fi
VER="${RUNTIME#python}"
if ! [[ "$VER" =~ ^[0-9]+\.[0-9]+$ ]]; then
  echo "ERROR: invalid lambda_runtime '$RUNTIME'; expected e.g. python3.11 (major.minor)." >&2
  exit 1
fi

PKG="$(mktemp -d)"
cleanup() { rm -rf "$PKG"; }
trap cleanup EXIT

cp -R "$SERVICE" "$PKG/$SERVICE"
find "$PKG" -type d -name __pycache__ -prune -exec rm -rf {} +

if [ -f "$SERVICE/setup.py" ]; then
  echo "Installing deps from $SERVICE/setup.py" >&2
  "$PYTHON_BIN" -m pip install --no-cache-dir "./$SERVICE" --target "$PKG"
elif [ -f "$SERVICE/requirements.txt" ]; then
  echo "Installing deps from $SERVICE/requirements.txt" >&2
  "$PYTHON_BIN" -m pip install --no-cache-dir -r "$SERVICE/requirements.txt" --target "$PKG"
else
  echo "ERROR: no $SERVICE/setup.py or $SERVICE/requirements.txt found." >&2
  echo "Add a dependency file, or use the container-image path for this service." >&2
  exit 1
fi

UNZIPPED_BYTES="$("$PYTHON_BIN" - "$PKG" <<'PY'
import os, sys
total = 0
for root, _dirs, files in os.walk(sys.argv[1]):
    for name in files:
        path = os.path.join(root, name)
        if not os.path.islink(path):
            total += os.path.getsize(path)
print(total)
PY
)"
UNZIPPED_MB=$((UNZIPPED_BYTES / 1024 / 1024))
echo "Unzipped package: ${UNZIPPED_BYTES} bytes (${UNZIPPED_MB} MB), limit ${LIMIT_250MB_BYTES} bytes"
if [ "$UNZIPPED_BYTES" -gt "$LIMIT_250MB_BYTES" ]; then
  echo "ERROR: unzipped package ${UNZIPPED_BYTES} bytes exceeds the ${LIMIT_250MB_BYTES}-byte Lambda limit." >&2
  echo "Use the container-image path or trim dependencies." >&2
  exit 1
fi

case "$OUT_ZIP" in
  /*) ABS_ZIP="$OUT_ZIP" ;;
  *)  ABS_ZIP="$PWD/$OUT_ZIP" ;;
esac
mkdir -p "$(dirname "$ABS_ZIP")"
( cd "$PKG" && zip -qr "$ABS_ZIP" . )
echo "ZIP written: $OUT_ZIP ($(wc -c < "$ABS_ZIP" | tr -d ' ') bytes)"
