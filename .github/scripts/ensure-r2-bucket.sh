#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "ERROR: usage: ensure-r2-bucket.sh <cloudflare_account_id> <bucket_name>" >&2
  exit 1
fi

ACCOUNT_ID="$1"
BUCKET_NAME="$2"

if [ -z "$ACCOUNT_ID" ]; then
  echo "ERROR: cloudflare_account_id must not be empty" >&2
  exit 1
fi

if [ -z "$BUCKET_NAME" ]; then
  echo "ERROR: bucket_name must not be empty" >&2
  exit 1
fi

if [ -n "${CF_API_TOKEN:-}" ]; then
  API_TOKEN="$CF_API_TOKEN"
else
  API_TOKEN="${CLOUDFLARE_API_TOKEN:-}"
fi

if [ -z "$API_TOKEN" ]; then
  echo "ERROR: CF_API_TOKEN (or CLOUDFLARE_API_TOKEN) must be set" >&2
  exit 1
fi

if ! [[ "$BUCKET_NAME" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
  echo "ERROR: bucket_name '$BUCKET_NAME' must match ^[a-z0-9][a-z0-9-]*$" >&2
  exit 1
fi

CURL="${CURL_BIN:-curl}"
API_BASE="https://api.cloudflare.com/client/v4/accounts/${ACCOUNT_ID}/r2/buckets"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

GET_BODY="$WORK_DIR/get_body.json"
GET_STATUS="$WORK_DIR/get_status.txt"
CREATE_BODY="$WORK_DIR/create_body.json"
CREATE_STATUS="$WORK_DIR/create_status.txt"
CREATE_PAYLOAD="$WORK_DIR/create_payload.json"

get_bucket_status() {
  : >"$GET_BODY"
  : >"$GET_STATUS"

  local http_status
  http_status="$("$CURL" -sS -o "$GET_BODY" -w '%{http_code}' \
    -X GET "${API_BASE}/${BUCKET_NAME}" \
    -H "Authorization: Bearer ${API_TOKEN}" \
    -H "Content-Type: application/json")"

  printf '%s' "$http_status" >"$GET_STATUS"

  python3 - "$GET_BODY" "$http_status" <<'PY'
import json
import sys

body_path, http_status = sys.argv[1], sys.argv[2]

try:
    with open(body_path, encoding="utf-8") as handle:
        raw = handle.read()
    data = json.loads(raw) if raw.strip() else None
except (OSError, json.JSONDecodeError) as error:
    print(f"ERROR: unable to read R2 bucket response ({error})", file=sys.stderr)
    sys.exit(2)

if http_status == "200" and isinstance(data, dict) and data.get("success") is True:
    print("EXISTS")
    sys.exit(0)

if http_status == "404":
    print("MISSING")
    sys.exit(0)

message = f"HTTP {http_status}"
if isinstance(data, dict):
    errors = data.get("errors")
    if isinstance(errors, list) and errors and isinstance(errors[0], dict):
        api_message = errors[0].get("message")
        if api_message:
            message = str(api_message)
print(f"ERROR: reading R2 bucket failed: {message}", file=sys.stderr)
sys.exit(1)
PY
}

STATUS="$(get_bucket_status)"

if [ "$STATUS" = "EXISTS" ]; then
  echo "R2 bucket '$BUCKET_NAME' already exists."
  exit 0
fi

python3 - "$BUCKET_NAME" "$CREATE_PAYLOAD" <<'PY'
import json
import sys

bucket_name, payload_path = sys.argv[1], sys.argv[2]

with open(payload_path, "w", encoding="utf-8") as handle:
    json.dump({"name": bucket_name, "location": "apac"}, handle)
PY

CREATE_HTTP_STATUS="$("$CURL" -sS -o "$CREATE_BODY" -w '%{http_code}' \
  -X POST "$API_BASE" \
  -H "Authorization: Bearer ${API_TOKEN}" \
  -H "Content-Type: application/json" \
  --data "@${CREATE_PAYLOAD}")"

printf '%s' "$CREATE_HTTP_STATUS" >"$CREATE_STATUS"

CREATE_OUTCOME="$(python3 - "$CREATE_BODY" "$CREATE_HTTP_STATUS" <<'PY'
import json
import sys

body_path, http_status = sys.argv[1], sys.argv[2]

message = f"HTTP {http_status}"
try:
    with open(body_path, encoding="utf-8") as handle:
        raw = handle.read()
    data = json.loads(raw) if raw.strip() else None
    if http_status == "200" and isinstance(data, dict) and data.get("success") is True:
        print("CREATED")
        sys.exit(0)
    if isinstance(data, dict):
        errors = data.get("errors")
        if isinstance(errors, list) and errors and isinstance(errors[0], dict):
            api_message = errors[0].get("message")
            if api_message:
                message = str(api_message)
except (OSError, json.JSONDecodeError) as error:
    message = f"unable to read R2 bucket create response ({error})"

print(message)
PY
)"

if [ "$CREATE_OUTCOME" = "CREATED" ]; then
  echo "R2 bucket '$BUCKET_NAME' created."
  exit 0
fi

STATUS="$(get_bucket_status)"

if [ "$STATUS" = "EXISTS" ]; then
  echo "R2 bucket '$BUCKET_NAME' already exists."
  exit 0
fi

echo "ERROR: creating R2 bucket '$BUCKET_NAME' failed: $CREATE_OUTCOME" >&2
exit 1
