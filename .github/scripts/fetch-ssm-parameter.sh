#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  echo "ERROR: usage: fetch-ssm-parameter.sh <parameter_name> <env_var_name> [aws_region]" >&2
  exit 1
fi

PARAMETER_NAME="$1"
ENV_VAR_NAME="$2"
REGION="${3:-}"

if [ -z "$PARAMETER_NAME" ] || [ "${PARAMETER_NAME#/}" = "$PARAMETER_NAME" ]; then
  echo "ERROR: parameter_name must be non-empty and start with '/'" >&2
  exit 1
fi

if ! [[ "$ENV_VAR_NAME" =~ ^[A-Z_][A-Z0-9_]*$ ]]; then
  echo "ERROR: env_var_name '$ENV_VAR_NAME' must match ^[A-Z_][A-Z0-9_]*$" >&2
  exit 1
fi

AWS_BIN="${AWS_BIN:-aws}"
AWS_ARGS=(ssm get-parameter --name "$PARAMETER_NAME" --with-decryption --query Parameter.Value --output text)
if [ -n "$REGION" ]; then
  AWS_ARGS+=(--region "$REGION")
fi

if ! VALUE="$("$AWS_BIN" "${AWS_ARGS[@]}")"; then
  echo "ERROR: failed to read SSM parameter '$PARAMETER_NAME'" >&2
  exit 1
fi

if [ -z "$VALUE" ]; then
  echo "ERROR: SSM parameter '$PARAMETER_NAME' returned an empty value" >&2
  exit 1
fi

if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
  echo "::add-mask::$VALUE"
fi

if [ -n "${GITHUB_ENV:-}" ]; then
  printf '%s=%s\n' "$ENV_VAR_NAME" "$VALUE" >>"$GITHUB_ENV"
else
  printf '%s\n' "$VALUE"
fi
