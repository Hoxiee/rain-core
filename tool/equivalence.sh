#!/usr/bin/env bash
# Prove the active series produces the same trees as the historical series.
#
# Usage: tool/equivalence.sh [--profile NAME]...
#
# Requires the historical tag (git fetch --tags) and network access for the
# pinned mihomo base. The target is the tree of a fresh checkout after
# `git add -A && git write-tree`, which covers tracked content and modes.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC1091
. "$ROOT/base.env"
tag=${MIHOMO_HISTORICAL_TAG:-series-152}
profiles=()

# Components added after series-152. They are outside the consolidation, so
# reverse them before comparing the active tree with the historical one.
additive=(
  core/0113-openvpn-buffers.patch
  core/0170-adaptive-relay.patch
  core/0180-mmdb-lifecycle.patch
  core/0190-fakeip-state.patch
  core/0191-engine-lifecycle.patch
  core/0192-low-memory-quic.patch
  core/0193-geo-cache-lifetime.patch
)

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --profile)
      [ $# -ge 2 ] || usage
      profiles+=("$2")
      shift
      ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
  shift
done
[ "${#profiles[@]}" -gt 0 ] || profiles=(core flclash rainclash)

git -C "$ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null 2>&1 || {
  printf 'missing tag %s: run git fetch --tags\n' "$tag" >&2
  exit 1
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/historical"
git -C "$ROOT" archive "$tag" base.env tool patches profiles | tar -x -C "$work/historical"

for profile in "${profiles[@]}"; do
  target="$work/$profile"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$MIHOMO_TAG" "$MIHOMO_URL" "$target"
  [ "$(git -C "$target" rev-parse HEAD)" = "$MIHOMO_COMMIT" ] || {
    printf 'base mismatch: %s is not %s\n' "$MIHOMO_TAG" "$MIHOMO_COMMIT" >&2
    exit 1
  }
  "$work/historical/tool/patch.sh" apply "$target" --profile "$profile" >/dev/null
  historical=$(git -C "$target" add -A && git -C "$target" write-tree)
  git -C "$target" reset -q --hard HEAD && git -C "$target" clean -qfd
  "$ROOT/tool/patch.sh" apply "$target" --profile "$profile" >/dev/null
  for ((i = ${#additive[@]} - 1; i >= 0; i--)); do
    patch=${additive[i]}
    if "$ROOT/tool/patch.sh" list --profile "$profile" | grep -qxF "$patch"; then
      git -C "$target" apply -R "$ROOT/patches/$patch"
    fi
  done
  current=$(git -C "$target" add -A && git -C "$target" write-tree)
  if [ "$historical" != "$current" ]; then
    printf '%s: %s != %s\n' "$profile" "$historical" "$current" >&2
    exit 1
  fi
  printf '%-10s %s\n' "$profile" "$current"
done
printf 'equivalence ok (%s vs active series)\n' "$tag"
