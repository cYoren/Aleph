#!/usr/bin/env bash
# Fails when the release tag does not match the version in pubspec.yaml.
#
#   scripts/check_release_tag.sh v1.0.10 [pubspec.yaml]
set -euo pipefail
tag="${1:?usage: check_release_tag.sh <tag> [pubspec.yaml]}"
pubspec="${2:-pubspec.yaml}"
tag="${tag#v}"
pub="$(sed -n 's/^version: \([^+]*\).*/\1/p' "$pubspec" | head -1)"
if [ -z "$pub" ]; then
  echo "no version found in $pubspec" >&2
  exit 1
fi
if [ "$tag" != "$pub" ]; then
  echo "tag v$tag does not match pubspec version $pub" >&2
  exit 1
fi
echo "tag v$tag matches pubspec $pub"
