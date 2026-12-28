#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "ERROR: usage: fetch-r2-credentials.sh <mode: state|ensure> <aws_region>" >&2
  exit 1
fi

MODE="$1"
REGION="$2"

if [ "$MODE" != "state" ] && [ "$MODE" != "ensure" ]; then
  echo "ERROR: mode must be 'state' or 'ensure', got '$MODE'" >&2
  exit 1
fi

if [ -z "$REGION" ]; then
  echo "ERROR: aws_region must be non-empty" >&2
  exit 1
fi

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
PRIMITIVE="$SCRIPT_DIR/fetch-ssm-parameter.sh"

if [ ! -f "$PRIMITIVE" ] || [ ! -r "$PRIMITIVE" ] || [ ! -x "$PRIMITIVE" ]; then
  echo "ERROR: primitive missing or not executable: $PRIMITIVE" >&2
  exit 1
fi

TMPENV=$(mktemp)
trap 'rm -f "$TMPENV"' EXIT

GITHUB_ENV="$TMPENV" bash "$PRIMITIVE" /infra/r2/account-id R2_ACCOUNT_ID "$REGION"

ACCOUNT_ID=$(grep '^R2_ACCOUNT_ID=' "$TMPENV" | cut -d= -f2-)

if ! [[ "$ACCOUNT_ID" =~ ^[0-9a-f]{32}$ ]]; then
  echo "ERROR: fetched Cloudflare account ID has invalid format." >&2
  exit 1
fi

if [ -n "${GITHUB_ENV:-}" ]; then
  grep '^R2_ACCOUNT_ID=' "$TMPENV" >>"$GITHUB_ENV"
else
  printf '%s\n' "$ACCOUNT_ID"
fi

if [ "$MODE" = "state" ]; then
  bash "$PRIMITIVE" /infra/r2/access-key-id R2_ACCESS_KEY_ID "$REGION"
  bash "$PRIMITIVE" /infra/r2/secret-access-key R2_SECRET_ACCESS_KEY "$REGION"
else
  bash "$PRIMITIVE" /infra/cloudflare/api-token CF_API_TOKEN "$REGION"
fi
