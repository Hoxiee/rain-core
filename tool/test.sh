#!/usr/bin/env bash
# Apply a profile to a fresh mihomo checkout and run the packages it changes.
#
# Usage:
#   tool/test.sh [--keep] [--profile NAME] [--build]
#
# The checkout is temporary; --keep prints its path and leaves it in place.
# The profile defaults to $MIHOMO_PROFILE, then rainclash.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC1091
. "$ROOT/base.env"

profile=${MIHOMO_PROFILE:-rainclash}
keep=0
build=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) keep=1 ;;
    --build) build=1 ;;
    --profile)
      [ $# -ge 2 ] || { printf 'usage: %s [--keep] [--profile NAME] [--build]\n' "$0" >&2; exit 2; }
      profile=$2
      shift
      ;;
    *)
      printf 'usage: %s [--keep] [--profile NAME] [--build]\n' "$0" >&2
      exit 2
      ;;
  esac
  shift
done

tmp=$(mktemp -d)
cleanup() {
  if [ "$keep" -eq 0 ]; then
    rm -rf "$tmp"
  else
    printf 'kept: %s\n' "$tmp/mihomo"
  fi
}
trap cleanup EXIT

git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$MIHOMO_TAG" "$MIHOMO_URL" "$tmp/mihomo"
head=$(git -C "$tmp/mihomo" rev-parse HEAD)
[ "$head" = "$MIHOMO_COMMIT" ] || {
  printf 'base mismatch: %s is %s, base.env pins %s\n' "$MIHOMO_TAG" "$head" "$MIHOMO_COMMIT" >&2
  exit 1
}
printf 'base: %s (%s), profile: %s\n' "$MIHOMO_TAG" "$MIHOMO_COMMIT" "$profile"
"$ROOT/tool/patch.sh" apply "$tmp/mihomo" --profile "$profile" >/dev/null
printf 'applied %d patches\n' "$("$ROOT/tool/patch.sh" list --profile "$profile" | wc -l)"

cd "$tmp/mihomo"
"$ROOT/tool/gofmt.sh"
# Patch 0006 imports metacubex/mldsa. The consuming application module carries
# this requirement; the scratch checkout does the same here.
go mod edit -require=github.com/metacubex/mldsa@v0.1.1
export GOFLAGS=-mod=mod
go mod download github.com/metacubex/mldsa

# Packages whose tests live in the rainclash profile are optional elsewhere: a
# missing directory or a package without test files is reported and compiled,
# not treated as a gate failure.
optional_packages=' ./component/pingconfig/ ./component/proxydialer/ ./component/dialer/ ./component/egress/ ./tunnel/statistic/ ./hub/executor/ '

has_tests() {
  local tested
  if ! tested=$(go list -tags with_gvisor \
    -f '{{if or .TestGoFiles .XTestGoFiles}}{{.ImportPath}}{{end}}' "$1"); then
    return 1
  fi
  [ -n "$tested" ]
}

is_optional_package() {
  case " $optional_packages " in
    *" $1 "*) return 0 ;;
  esac
  return 1
}

load_packages() {
  selected_packages=()
  compiled_packages=()
  local entry package compile
  while IFS= read -r entry; do
    case "$entry" in
      '' | '#'*) continue ;;
    esac
    compile=0
    case "$entry" in
      compile:*) package=${entry#compile:}; compile=1 ;;
      *) package=$entry ;;
    esac
    if [ ! -d "${package%/...}" ]; then
      if [ "$profile" != rainclash ] && is_optional_package "$package"; then
        printf 'optional package absent from %s: %s\n' "$profile" "$package"
        continue
      fi
      printf 'missing test package: %s\n' "$package" >&2
      return 1
    fi
    if [ "$compile" -eq 1 ]; then
      compiled_packages+=("$package")
      continue
    fi
    if ! has_tests "$package"; then
      if [ "$profile" != rainclash ] && is_optional_package "$package"; then
        printf 'optional package has no tests in %s, compiling only: %s\n' "$profile" "$package"
        compiled_packages+=("$package")
        continue
      fi
      printf 'gate package has no test files: %s (mark it compile: or add tests)\n' "$package" >&2
      return 1
    fi
    selected_packages+=("$package")
  done < "$1"
  [ "${#selected_packages[@]}" -gt 0 ] || return 1
  if [ "${#compiled_packages[@]}" -gt 0 ]; then
    go build -tags with_gvisor "${compiled_packages[@]}"
  fi
}
load_packages "$ROOT/tool/packages.txt"
go test -tags with_gvisor -count=1 -timeout 600s "${selected_packages[@]}"
load_packages "$ROOT/tool/race-packages.txt"
go test -race -tags with_gvisor -count=2 -timeout 600s "${selected_packages[@]}"
go test -race -tags with_gvisor -count=20 -timeout 600s ./transport/muxcool/
# Nested modules are excluded from ./...; run their ownership gate explicitly.
(cd third_party/smux && go test -race -count=100 -timeout 60s ./...)
# These composition races are not exercised by transport-only package tests.
go test -race -tags with_gvisor -run '^TestInboundVless_XHTTP$' -count=3 -timeout 600s ./listener/inbound/
if [ "$build" -eq 1 ]; then
  go build -tags with_gvisor ./...
fi
printf 'series ok\n'
