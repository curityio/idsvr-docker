#!/bin/bash

set -e

D=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
IMAGE_BASE="curity.azurecr.io/curity/idsvr"
DOCKER_CONTEXT="$D"
VERSIONS_FILE="$D/versions.yaml"
# Highest stable version. Anything with a suffix, e.g. 12.0.0-preview, is a pre-release and never gets the latest tags
LATEST_VERSION=$(yq -r '.versions[].version' "$VERSIONS_FILE" | { grep -v -e '-' || true; } | sort -V | tail -n 1)
FORCE_BUILD=${FORCE_DISTRO:-none}
UNPACKED=

# Prints the layers of a published image for one architecture, or nothing if it is not published.
# Reads only metadata from the registry. Pulling both architectures and using docker inspect is not reliable,
# it can return the architecture of the host instead of the one that was pulled last.
published_layers() {
  jq -r --arg platform "linux/$2" 'to_entries[] | select(.key | startswith($platform)) | .value.rootfs.diff_ids[]' <<<"$1"
}

build_multiplatform_image() {
  DOCKERFILE=$1
  X86_LAYER_ID=$2
  ARM_LAYER_ID=$3

  PUBLISHED_IMAGE=$(docker buildx imagetools inspect "$4" --format '{{json .Image}}' || true)
  X86_LAYERS=$(published_layers "$PUBLISHED_IMAGE" amd64 || true)
  ARM_LAYERS=$(published_layers "$PUBLISHED_IMAGE" arm64 || true)

  if [[ -z "$X86_LAYER_ID" ]] || [[ $X86_LAYERS != *$X86_LAYER_ID* ]] ||
     [[ -z "$ARM_LAYER_ID" ]] || [[ $ARM_LAYERS != *$ARM_LAYER_ID* ]] ||
     [[ $(basename "$DOCKERFILE") == *$FORCE_BUILD* ]] || [[ $FORCE_UPDATE_VERSION == *$VERSION* ]]; then

    UNPACKED=1
    TARGET_ARCH=-amd64 ARTIFACT=linux "$D"/download-release.sh
    TARGET_ARCH=-arm64 ARTIFACT=linux-arm "$D"/download-release.sh

    TAG_ARGS=()
    for TAG in "${@:4}"; do TAG_ARGS+=(-t "$TAG"); done

    if [[ -n "${PUSH_IMAGES}" ]]; then PUSH="--push"; else PUSH=""; fi
    echo "Running docker buildx for tags: ${*:4} with parameters --platform linux/amd64,linux/arm64 ${PUSH}"
    docker buildx build --platform linux/amd64,linux/arm64 ${PUSH} --build-arg VERSION="${VERSION}" "${TAG_ARGS[@]}" -f "${DOCKERFILE}" "${DOCKER_CONTEXT}"
    else
      echo "$4 is based on the latest base image, skip building"
  fi
}

MINOR_VERSION=$(cut -d. -f1,2 <<<"$VERSION")

IMAGES=$(yq -o=json -I=0 '.images' "$VERSIONS_FILE")
IMAGE_COUNT=$(jq 'length' <<<"$IMAGES")

for ((i=0; i<IMAGE_COUNT; i++)); do
  IMAGE=$(jq -c ".[$i]" <<<"$IMAGES")
  NAME=$(jq -r '.name' <<<"$IMAGE")
  DOCKERFILE_NAME=$(jq -r '.dockerfile' <<<"$IMAGE")

  TAG_PATTERNS=$(jq -r '.tags[]' <<<"$IMAGE")
  if [[ "$VERSION" == "$LATEST_VERSION" ]]; then
    TAG_PATTERNS="$TAG_PATTERNS $(jq -r '.latest_tags // [] | .[]' <<<"$IMAGE")"
  fi

  TAGS=()
  for TAG_PATTERN in $TAG_PATTERNS; do
    TAGS+=("${IMAGE_BASE}:$(sed -e "s/{version}/$VERSION/g" -e "s/{minor}/$MINOR_VERSION/g" <<<"$TAG_PATTERN")")
  done

  # Exported by update-multiplatform-images.sh, e.g. DEBIAN_SLIM_X86_LAST_LAYER_ID
  VAR_PREFIX=$(tr 'a-z-' 'A-Z_' <<<"$NAME")
  X86_VAR="${VAR_PREFIX}_X86_LAST_LAYER_ID"
  ARM_VAR="${VAR_PREFIX}_ARM_LAST_LAYER_ID"

  build_multiplatform_image "$D/$DOCKERFILE_NAME" "${!X86_VAR}" "${!ARM_VAR}" "${TAGS[@]}"
done

# All images of this version are built, free up the space before the next version.
# The downloaded archives are kept, download-release.sh reuses them if their hash still matches.
if [[ -n "$UNPACKED" ]]; then
  rm -rf "$D/idsvr-$VERSION-amd64" "$D/idsvr-$VERSION-arm64"
fi
