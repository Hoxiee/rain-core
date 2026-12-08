#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
{
  git diff --name-only --diff-filter=ACMR -z HEAD -- '*.go'
  git ls-files --others --exclude-standard -z -- '*.go'
} > "$tmp"
if [ -s "$tmp" ]; then
  unformatted=$(xargs -0 gofmt -l < "$tmp")
  if [ -n "$unformatted" ]; then
    printf 'gofmt needed:\n%s\n' "$unformatted" >&2
    exit 1
  fi
fi
