#!/usr/bin/env bash
# Builds your 6 images for ARM64 and pushes them to Amazon ECR.
# Run from anywhere:  ./scripts/push-images.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)" # the project folder
REGION="us-east-1"
TAG="${TAG:-latest}"
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"

echo "==> Logging Docker in to $REGISTRY"
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

# build <image name> <Dockerfile> <build folder>
build() {
  local image="$REGISTRY/observability-lab-$1:$TAG"
  echo "==> Building $image"
  docker build --platform linux/arm64 -t "$image" -f "$2" "$3"
  docker push "$image"
}

build orders-api   "$ROOT/app/Dockerfile"              "$ROOT/app"
build prometheus   "$ROOT/ecs/prometheus/Dockerfile"   "$ROOT"
build alertmanager "$ROOT/ecs/alertmanager/Dockerfile" "$ROOT"
build blackbox     "$ROOT/ecs/blackbox/Dockerfile"     "$ROOT"
build loki         "$ROOT/ecs/loki/Dockerfile"         "$ROOT"
build grafana      "$ROOT/ecs/grafana/Dockerfile"      "$ROOT"

echo "==> All 6 images pushed with tag: $TAG"