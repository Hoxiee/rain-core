#!/usr/bin/env bash
# Cross-compile library packages; this does not run target-platform tests.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
. "$ROOT/base.env"
: "${GOOS:?set GOOS}"
: "${GOARCH:?set GOARCH}"
tags=${BUILD_TAGS:-}
profile=${MIHOMO_PROFILE:-rainclash}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$MIHOMO_TAG" "$MIHOMO_URL" "$tmp/mihomo"
[ "$(git -C "$tmp/mihomo" rev-parse HEAD)" = "$MIHOMO_COMMIT" ] || exit 1
"$ROOT/tool/patch.sh" apply "$tmp/mihomo" --profile "$profile" >/dev/null
cd "$tmp/mihomo"
go mod edit -require=github.com/metacubex/mldsa@v0.1.1
export GOFLAGS=-mod=mod CGO_ENABLED=0
packages=$(go list -tags "$tags" -f '{{if and (ne .Name "main") (or .GoFiles .CgoFiles)}}{{.ImportPath}}{{end}}' ./...)
[ -n "$packages" ] || exit 1
mapfile -t package_list <<< "$packages"
go build -tags "$tags" "${package_list[@]}"
printf 'compiled %s/%s tags=%s profile=%s\n' "$GOOS" "$GOARCH" "$tags" "$profile"
