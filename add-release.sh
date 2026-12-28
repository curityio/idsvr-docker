#!/bin/bash

# Adds VERSION to versions.yaml, replacing the previous patch of the same minor version

set -e

D=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
VERSIONS_FILE="$D/versions.yaml"
export VERSION

[[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?$ ]] && echo "VERSION must be set, e.g. VERSION=11.7.0" >&2 && exit 1
command -v yq >/dev/null || { echo "yq not found in PATH" >&2; exit 1; }

LISTED=$(yq -r '.versions[].version' "$VERSIONS_FILE")
if grep -qxF -- "$VERSION" <<<"$LISTED"; then
  echo "$VERSION is already in versions.yaml"
  exit 0
fi

MINOR=$(cut -d. -f1,2 <<<"$VERSION")
CURRENT=$(grep "^${MINOR//./\\.}\." <<<"$LISTED" || true)
export CURRENT

if [[ -n "$CURRENT" ]]; then
  # Compare without the pre-release suffix, so that 12.0.0 can replace 12.0.0-preview
  NEWEST=$(printf '%s\n' "${CURRENT%%-*}" "${VERSION%%-*}" | sort -V | tail -n 1)
  if [[ "$NEWEST" != "${VERSION%%-*}" ]]; then
    echo "versions.yaml already has the newer version $CURRENT" >&2
    exit 1
  fi
  if [[ "$CURRENT" == "${VERSION%%-*}" ]]; then
    echo "versions.yaml already has the stable release $CURRENT, not replacing it with the pre-release $VERSION" >&2
    exit 1
  fi
  # Hotfixes belong to the patch that is replaced, so they are dropped with it
  yq -i '(.versions[] | select(.version == strenv(CURRENT))) |= {"version": (strenv(VERSION) | . style="double")}' "$VERSIONS_FILE"
  echo "Replaced $CURRENT with $VERSION in versions.yaml"
else
  yq -i '.versions = [{"version": (strenv(VERSION) | . style="double")}] + .versions' "$VERSIONS_FILE"
  echo "Added $VERSION to versions.yaml"
fi
