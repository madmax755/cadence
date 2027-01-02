#!/usr/bin/env bash
# Adapted from Daybreak (MIT). See LICENSE.
set -euo pipefail

tag="${RELEASE_TAG:-}"
if [[ -z "$tag" || "${GITHUB_EVENT_NAME:-}" == push ]]; then
  pubspec="${1:-$(dirname "$0")/../pubspec.yaml}"
  version=$(awk '$1 == "version:" {split($2, a, "+"); print a[1]; exit}' "$pubspec")
  if [[ "${GITHUB_EVENT_NAME:-}" == push && "$tag" != "v$version" ]]; then
    echo "::error::The release tag must match v$version from pubspec.yaml." >&2
    exit 1
  fi
  tag="v$version"
fi
if [[ ! "$tag" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
  echo "::error::Expected a vX.Y.Z tag or X.Y.Z version in pubspec.yaml." >&2
  exit 1
fi
name="${tag#v}"
if [[ ! "${GITHUB_RUN_NUMBER:-}" =~ ^[1-9][0-9]*$ ]]; then
  echo "::error::Expected a positive GITHUB_RUN_NUMBER." >&2
  exit 1
fi
# A new dispatch gets a new build number, even for the same tag. A rerun
# keeps its number, so use a new dispatch after a successful ASC upload.
number=$((2000 + GITHUB_RUN_NUMBER))

{
  echo "build_name=$name"
  echo "build_number=$number"
} >>"${GITHUB_OUTPUT:-/dev/stdout}"
echo "Version $name, build number $number" >&2
