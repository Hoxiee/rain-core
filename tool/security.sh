#!/usr/bin/env bash
# Check a prepared module without modifying go.mod/go.sum.
# Usage: tool/security.sh --target DIR
# The advisory database updates independently of the pinned scanner version.
set -euo pipefail
if [ "$#" -ne 2 ] || [ "$1" != --target ]; then
  printf 'usage: %s --target DIR\n' "$0" >&2
  exit 2
fi
target=$(cd "$2" && pwd)
[ -f "$target/go.mod" ] || { printf 'missing go.mod: %s\n' "$target" >&2; exit 2; }
tools=$(mktemp -d)
trap 'rm -rf "$tools"' EXIT
# Install the tool separately without adding its dependencies to the application module.
(cd "$tools" && GOWORK=off GOBIN="$tools/bin" go install golang.org/x/vuln/cmd/govulncheck@v1.10.0)
printf 'govulncheck v1.10.0; target=%s; tags=with_gvisor\n' "$target"
(cd "$target" && GOWORK=off GOFLAGS=-mod=readonly CGO_ENABLED=0 "$tools/bin/govulncheck" -tags with_gvisor ./...)
