#!/usr/bin/env bash

set -euo pipefail

if [ "$#" -ne 5 ]; then
  echo "ERROR: usage: build-push-image.sh <dockerfile_path> <service_path> <exec_script> <ecr_repository_url> <build_context>" >&2
  exit 1
fi

DOCKERFILE="$1"
SERVICE_PATH="$2"
EXEC_SCRIPT="$3"
ECR_REPO="$4"
BUILD_CONTEXT="$5"

if [ -z "$DOCKERFILE" ]; then
  echo "ERROR: dockerfile_path is required." >&2
  exit 1
fi
if [ -z "$SERVICE_PATH" ]; then
  echo "ERROR: service_path is required." >&2
  exit 1
fi
if [ -z "$EXEC_SCRIPT" ]; then
  echo "ERROR: exec_script is required." >&2
  exit 1
fi
if [ -z "$ECR_REPO" ]; then
  echo "ERROR: ecr_repository_url is required." >&2
  exit 1
fi
if [ -z "$BUILD_CONTEXT" ]; then
  echo "ERROR: build_context is required." >&2
  exit 1
fi

REPO_NAME="${GITHUB_REPOSITORY##*/}"
REPO_NAME="${REPO_NAME:-service}"
SANITIZED_REPO_NAME="$(printf '%s' "$REPO_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9._-]/-/g')"
TAG="${SANITIZED_REPO_NAME}-latest"

ECR_REPOSITORY_NAME="${ECR_REPO#*/}"
ECR_HOST="${ECR_REPO%%/*}"
if [[ "$ECR_REPO" != */* ]] || [[ "$ECR_HOST" != *.dkr.ecr.* ]]; then
  echo "ERROR: ecr_repository_url '$ECR_REPO' is not a valid ECR URL (expected <host>.dkr.ecr.<region>.amazonaws.com/<repo>)." >&2
  exit 1
fi

if [ -z "${AWS_REGION:-}" ]; then
  echo "ERROR: AWS_REGION must be supplied by the caller" >&2
  exit 1
fi

docker build \
  -f "$DOCKERFILE" \
  --build-arg "EXEC_SCRIPT=$EXEC_SCRIPT" \
  --build-arg "SERVICE=$SERVICE_PATH" \
  -t "$ECR_REPO:$TAG" \
  "$BUILD_CONTEXT"

docker push "$ECR_REPO:$TAG"

IMAGE_DIGEST=""
for _attempt in 1 2 3; do
  IMAGE_DIGEST="$(aws ecr describe-images \
    --region "$AWS_REGION" \
    --repository-name "$ECR_REPOSITORY_NAME" \
    --image-ids imageTag="$TAG" \
    --query 'imageDetails[0].imageDigest' \
    --output text 2>/dev/null || true)"

  if [ -n "$IMAGE_DIGEST" ] && [ "$IMAGE_DIGEST" != "None" ]; then
    break
  fi

  if [ "$_attempt" -lt 3 ]; then
    sleep 5
  fi
done

if [ -z "$IMAGE_DIGEST" ] || [ "$IMAGE_DIGEST" = "None" ]; then
  echo "ERROR: failed to resolve image digest for $ECR_REPO:$TAG" >&2
  exit 1
fi

URI="$ECR_REPO@$IMAGE_DIGEST"
echo "$URI"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "image_uri=$URI" >> "$GITHUB_OUTPUT"
fi
