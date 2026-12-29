#!/bin/bash

set -e

D=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
VERSIONS_FILE="$D/versions.yaml"

[[ -z "${CLIENT_ID}" ]] && echo "CLIENT_ID not set" >&2 && exit 1;
[[ -z "${CLIENT_SECRET}" ]] && echo "CLIENT_SECRET not set" >&2 && exit 1;

for cmd in yq jq docker; do
  command -v "$cmd" >/dev/null || { echo "$cmd not found in PATH" >&2; exit 1; }
done

VERSIONS=$(yq -r '.versions[].version' "$VERSIONS_FILE" | sort -Vr)
[[ -z "$VERSIONS" ]] && echo "No versions found in $VERSIONS_FILE" >&2 && exit 1

# Two patches of the same minor would overwrite each other's minor tags
DUPLICATE_MINORS=$(cut -d. -f1,2 <<<"$VERSIONS" | uniq -d)
[[ -n "$DUPLICATE_MINORS" ]] && echo "Keep only the latest patch in $VERSIONS_FILE for:" $DUPLICATE_MINORS >&2 && exit 1

# Export the last layer of each base image, e.g. UBUNTU_X86_LAST_LAYER_ID and UBUNTU_ARM_LAST_LAYER_ID.
# Only metadata is read from the registry, nothing is pulled. jq -e fails the job if a layer is missing.
BASE_IMAGES=$(yq -r '.images[] | .name + " " + .base_image' "$VERSIONS_FILE")
while read -r NAME BASE_IMAGE; do
  INSPECT=$(docker buildx imagetools inspect "$BASE_IMAGE" --format '{{json .Image}}' </dev/null)
  for PLATFORM in X86:linux/amd64 ARM:linux/arm64; do
    LAYER_ID=$(jq -er --arg platform "${PLATFORM#*:}" '[to_entries[] | select(.key | startswith($platform))][0].value.rootfs.diff_ids[-1]' <<<"$INSPECT")
    export "$(tr 'a-z-' 'A-Z_' <<<"$NAME")_${PLATFORM%%:*}_LAST_LAYER_ID=$LAYER_ID"
  done
done <<<"$BASE_IMAGES"

docker buildx create --use
docker buildx inspect --bootstrap
for VERSION in $VERSIONS; do
  VERSION=${VERSION} "$D"/build-multiplatform-images.sh
done

# Delete stopped containers and images
docker buildx stop && docker buildx rm
docker rm $(docker ps --filter status=exited -q) || true
docker image prune -af
