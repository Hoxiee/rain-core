#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/series/tool" "$tmp/series/profiles" "$tmp/series/patches/test"
cp "$ROOT/tool/patch.sh" "$tmp/series/tool/patch.sh"
manager="$tmp/series/tool/patch.sh"
target="$tmp/target"
git init -q "$target"
printf 'base\n' > "$target/value"
printf 'logging enabled\n' > "$target/controller"
git -C "$target" add value controller
git -C "$target" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm base
base_commit=$(git -C "$target" rev-parse HEAD)
printf 'MIHOMO_URL=https://example.invalid/mihomo.git\nMIHOMO_TAG=fixture\nMIHOMO_COMMIT=%s\n' "$base_commit" > "$tmp/series/base.env"
printf 'first\n' > "$target/value"
printf 'package fixture\n' > "$target/added.go"
git -C "$target" add -N added.go
git -C "$target" diff > "$tmp/series/patches/test/one.patch"
git -C "$target" add value added.go
printf 'package fixture\n\nvar Version = 2\n' > "$target/added.go"
printf 'second\n' > "$target/value"
git -C "$target" diff > "$tmp/series/patches/test/two.patch"
git -C "$target" reset --hard -q HEAD
printf 'test/one.patch\ntest/two.patch' > "$tmp/series/profiles/test.txt"
printf 'logging disabled\n' > "$target/controller"
git -C "$target" diff -- controller > "$tmp/series/patches/test/three.patch"
git -C "$target" add controller
printf 'logging enabled\n' > "$target/controller"
git -C "$target" diff -- controller > "$tmp/series/patches/test/four.patch"
git -C "$target" reset --hard -q HEAD
printf 'include test.txt\ntest/three.patch\ntest/four.patch\n' > "$tmp/series/profiles/cancellation.txt"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
reject() {
  if "$manager" "$@" > "$tmp/output" 2>&1; then fail "accepted $*"; fi
}
snapshot() {
  git -C "$target" diff --binary HEAD
  git -C "$target" ls-files --stage
  git -C "$target" ls-files --others --exclude-standard
  cat "$target/value"
}
original=$(snapshot)
git -C "$target" -c user.name=fixture -c user.email=fixture@example.invalid commit -q --allow-empty -m foreign
reject check "$target" --profile test
"$manager" check "$target" --profile test --allow-base-mismatch >/dev/null || fail 'an explicit foreign base was rejected'
git -C "$target" reset --hard -q "$base_commit"
[ "$(snapshot)" = "$original" ] || fail 'base check mutated target'
"$manager" check "$target" --profile test >/dev/null
"$manager" check "$target" --profile cancellation >/dev/null
[ "$(snapshot)" = "$original" ] || fail 'check mutated target'
"$manager" status "$target" --profile test > "$tmp/status"
[ "$(grep -c '^pending' "$tmp/status")" = 2 ] || fail 'pending series'
"$manager" apply "$target" --profile test >/dev/null
[ "$(cat "$target/value")" = second ] || fail 'dependent apply'
"$manager" apply "$target" --profile test >/dev/null
"$manager" check "$target" --profile test >/dev/null
"$manager" status "$target" --profile test > "$tmp/status"
[ "$(grep -c '^applied' "$tmp/status")" = 2 ] || fail 'applied series'
"$manager" revert "$target" --profile test >/dev/null
[ "$(snapshot)" = "$original" ] || fail 'revert changed original state'
git -C "$target" apply "$tmp/series/patches/test/one.patch"
"$manager" apply "$target" --profile test >/dev/null
printf 'corrupted\n' > "$target/value"
corrupted=$(snapshot)
reject check "$target" --profile test
reject apply "$target" --profile test
reject revert "$target" --profile test
[ "$(snapshot)" = "$corrupted" ] || fail 'failed preflight mutated target'
git -C "$target" reset --hard -q HEAD
rm "$target/added.go"
printf 'ignored.go\n' > "$target/.gitignore"
git -C "$target" add .gitignore
git -C "$target" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm ignore
printf 'MIHOMO_URL=https://example.invalid/mihomo.git\nMIHOMO_TAG=fixture\nMIHOMO_COMMIT=%s\n' "$(git -C "$target" rev-parse HEAD)" > "$tmp/series/base.env"
printf 'package fixture\n' > "$target/ignored.go"
cat > "$tmp/series/patches/test/ignored.patch" <<'PATCH'
diff --git a/ignored.go b/ignored.go
new file mode 100644
--- /dev/null
+++ b/ignored.go
@@ -0,0 +1 @@
+package created
PATCH
printf 'test/ignored.patch\n' > "$tmp/series/profiles/ignored.txt"
before_ignored=$(snapshot)
reject check "$target" --profile ignored
[ "$(snapshot)" = "$before_ignored" ] || fail 'ignored preflight mutated target'
rm "$target/ignored.go"
cat > "$tmp/series/patches/test/delete-value.patch" <<'PATCH'
diff --git a/value b/value
deleted file mode 100644
--- a/value
+++ /dev/null
@@ -1 +0,0 @@
-base
PATCH
cat > "$tmp/series/patches/test/create-value.patch" <<'PATCH'
diff --git a/value b/value
new file mode 100644
--- /dev/null
+++ b/value
@@ -0,0 +1 @@
+base
PATCH
printf 'test/delete-value.patch\ntest/create-value.patch\n' > "$tmp/series/profiles/recreate.txt"
before_recreate=$(snapshot)
"$manager" check "$target" --profile recreate >/dev/null
[ "$(snapshot)" = "$before_recreate" ] || fail 'recreate preflight mutated target'
printf 'package unrelated\n' > "$target/untracked file.go"
printf 'staged data\n' > "$target/staged.txt"
git -C "$target" add value staged.txt
before=$(snapshot)
index_before=$(sha256sum "$target/.git/index")
"$manager" check "$target" --profile test >/dev/null
[ "$(snapshot)" = "$before" ] || fail 'untracked/index preservation'
[ "$(sha256sum "$target/.git/index")" = "$index_before" ] || fail 'check wrote target index'
reject list --profile missing
: > "$tmp/series/profiles/empty.txt"
reject list --profile empty
printf 'include missing.txt\n' > "$tmp/series/profiles/broken.txt"
reject list --profile broken
printf 'include cycle.txt\n' > "$tmp/series/profiles/cycle.txt"
reject list --profile cycle
printf 'test/one.patch\ninclude test.txt\n' > "$tmp/series/profiles/duplicate.txt"
reject list --profile duplicate
printf 'test/absent.patch\n' > "$tmp/series/profiles/absent.txt"
reject list --profile absent
printf 'include ../test.txt\n' > "$tmp/series/profiles/escape.txt"
reject list --profile escape
printf 'test/one.patch\r\n# comment\r\n' > "$tmp/series/profiles/crlf.txt"
[ "$("$manager" list --profile crlf)" = test/one.patch ] || fail 'CRLF profile'
printf 'package fixture\nfunc  Bad( ){}\n' > "$target/new file.go"
if (cd "$target" && "$ROOT/tool/gofmt.sh") > "$tmp/format-output" 2>&1; then fail 'gofmt skipped untracked file'; fi
gofmt -w "$target/new file.go"
rm "$target/untracked file.go"
(cd "$target" && "$ROOT/tool/gofmt.sh")
printf 'patch manager ok\n'
