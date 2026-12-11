#!/usr/bin/env bash
# Cross-core XHTTP packet-up benchmark.
#
# Usage:
#   tool/bench.sh [--benchtime 2x] [--target NAME=DIR]...
#
# With no --target, clones the pinned mihomo base and builds a core-profile
# checkout. Each target is modified in place (the benchmark file is copied into
# transport/xhttp and removed afterwards), so pass disposable checkouts.
#
# The benchmark uses a fake transport with a fixed response delay. It measures
# the client's packet-up scheduling, not a real network; use tool/xray_interop.sh
# for wire compatibility.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC1091
. "$ROOT/base.env"
benchtime=2x
declare -a targets=()

usage() {
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --benchtime)
      [ $# -ge 2 ] || usage
      benchtime=$2
      shift 2
      ;;
    --target)
      [ $# -ge 2 ] || usage
      targets+=("$2")
      shift 2
      ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done

work=$(mktemp -d)
declare -a copied=()
cleanup() {
  local f
  for f in "${copied[@]}"; do
    rm -f "$f"
  done
  rm -rf "$work"
}
trap cleanup EXIT

clone_base() {
  local dir=$1
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$MIHOMO_TAG" "$MIHOMO_URL" "$dir"
  local head
  head=$(git -C "$dir" rev-parse HEAD)
  [ "$head" = "$MIHOMO_COMMIT" ] || {
    printf 'base mismatch: %s is %s, base.env pins %s\n' "$MIHOMO_TAG" "$head" "$MIHOMO_COMMIT" >&2
    exit 1
  }
}

if [ "${#targets[@]}" -eq 0 ]; then
  clone_base "$work/stock"
  cp -a "$work/stock" "$work/core"
  "$ROOT/tool/patch.sh" apply "$work/core" --profile core >/dev/null
  targets=("stock=$work/stock" "core=$work/core")
fi

printf '| target | %s |\n|---|---|\n' "$benchtime"
for target in "${targets[@]}"; do
  name=${target%%=*}
  dir=${target#*=}
  [ -d "$dir/transport/xhttp" ] || {
    printf '%s: not a mihomo checkout: %s\n' "$name" "$dir" >&2
    exit 1
  }
  dst="$dir/transport/xhttp/zz_rain_bench_test.go"
  [ ! -e "$dst" ] || {
    printf '%s: refusing to overwrite %s\n' "$name" "$dst" >&2
    exit 1
  }
  cp "$ROOT/tool/bench/xhttp_packet_up_test.go" "$dst"
  copied+=("$dst")
  out="$work/$name.out"
  if ! (cd "$dir" && GOFLAGS=-mod=mod go test -tags with_gvisor -run '^$' \
      -bench 'BenchmarkPacketUpPublic' -benchtime "$benchtime" -count=1 -timeout 10m \
      ./transport/xhttp/) >"$out" 2>&1; then
    printf '%s failed:\n' "$name" >&2
    cat "$out" >&2
    exit 1
  fi
  printf '### %s\n\n' "$name"
  awk '/^BenchmarkPacketUpPublic/ {
    name = $1
    sub(/-[0-9]+$/, "", name)
    for (i = 1; i <= NF; i++) if ($i == "MB/s") print "| " name " | " $(i-1) " MB/s |"
  }' "$out"
  printf '\n'
done
