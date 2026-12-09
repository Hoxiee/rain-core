#!/usr/bin/env bash
# Apply, revert, and inspect a rain-core profile.
#
# Usage:
#   tool/patch.sh <list|status|check|apply|revert> [target] [--target DIR] [--profile NAME] [--allow-base-mismatch]
#
# The target is a mihomo git checkout. It defaults to $MIHOMO_DIR.
# It must be at the base.env commit unless --allow-base-mismatch is given.
# The profile defaults to $MIHOMO_PROFILE, then rainclash.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC1091
. "$ROOT/base.env"
profile=${MIHOMO_PROFILE:-rainclash}
allow_base_mismatch=0

die() {
  printf 'rain-core: %s\n' "$*" >&2
  exit 1
}

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

read_profile() {
  local name=$1 stack=${2:-:} file line
  [[ "$name" =~ ^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*\.txt$ ]] || die "invalid profile: $name"
  [[ "$stack" != *":$name:"* ]] || die "profile include cycle: $name"
  file="$ROOT/profiles/$name"
  [ -f "$file" ] || die "profile not found: $name"
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    case "$line" in
      ''|\#*) continue ;;
      include\ *) read_profile "${line#include }" "$stack$name:" || return 1 ;;
      *)
        [[ "$line" =~ ^[a-zA-Z0-9_-][a-zA-Z0-9_./-]*\.patch$ ]] || die "invalid patch path: $line"
        case "/$line/" in */../*|*/./*|*//*) die "invalid patch path: $line" ;; esac
        [ -f "$ROOT/patches/$line" ] || die "patch not found: $line"
        printf '%s\n' "$line"
        ;;
    esac
  done < "$file"
}

cmd=${1:-status}
shift || true

target=''
while [ $# -gt 0 ]; do
  case "$1" in
    --target)
      [ $# -ge 2 ] || die '--target needs a directory'
      target=$2
      shift 2
      ;;
    --profile)
      [ $# -ge 2 ] || die '--profile needs a name'
      profile=$2
      shift 2
      ;;
    --allow-base-mismatch)
      allow_base_mismatch=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      [ -z "$target" ] || die "unexpected argument: $1"
      target=$1
      shift
      ;;
  esac
done
target=${target:-${MIHOMO_DIR:-}}
profile_text=$(read_profile "$profile.txt") || die "cannot load profile: $profile"
[ -n "$profile_text" ] || die "empty profile: $profile"
mapfile -t patches <<< "$profile_text"
declare -A seen=()
for patch in "${patches[@]}"; do
  [ -z "${seen[$patch]:-}" ] || die "duplicate patch: $patch"
  seen[$patch]=1
done

patch_path() {
  printf '%s/patches/%s' "$ROOT" "$1"
}

needs_target() {
  [ -n "$target" ] || die 'no target: pass a mihomo checkout or set MIHOMO_DIR'
  [ -d "$target" ] || die "target is not a directory: $target"
  git -C "$target" rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
    die "target is not a git worktree: $target"
}

verify_base() {
  [ "$allow_base_mismatch" -eq 1 ] && return 0
  local head
  head=$(git -C "$target" rev-parse HEAD) || die "cannot read the HEAD of $target"
  [ "$head" = "$MIHOMO_COMMIT" ] ||
    die "target is at $head, base.env pins $MIHOMO_COMMIT; rebase the series or pass --allow-base-mismatch"
}

prepare_series() {
  needs_target
  target=$(cd "$target" && pwd)
  [ -z "$(git -C "$target" rev-parse --show-prefix)" ] || die 'target must be the git worktree root'
  verify_base
  scratch=$(mktemp -d)
  trap 'rm -rf "$scratch"' EXIT
  git -c advice.detachedHead=false clone --quiet --shared -- "$target" "$scratch/tree"
  git -C "$target" diff --binary HEAD -- > "$scratch/changes.patch"
  if [ -s "$scratch/changes.patch" ]; then
    git -C "$scratch/tree" apply "$scratch/changes.patch"
  fi
  git -C "$target" ls-files --others --exclude-standard -z > "$scratch/untracked"
  if [ -s "$scratch/untracked" ]; then
    tar -C "$target" --null -T "$scratch/untracked" -cf "$scratch/untracked.tar"
    tar -C "$scratch/tree" -xf "$scratch/untracked.tar"
  fi
  git -C "$scratch/tree" add -A
  local snapshot candidate i p valid
  snapshot=$(git -C "$scratch/tree" write-tree)
  for ((candidate=${#patches[@]}; candidate>=0; candidate--)); do
    git -C "$scratch/tree" read-tree --reset -u "$snapshot"
    git -C "$scratch/tree" clean -fdq
    valid=1
    for ((i=candidate-1; i>=0; i--)); do
      p=${patches[$i]}
      if ! git -C "$scratch/tree" apply --reverse "$(patch_path "$p")" >/dev/null 2>&1; then
        valid=0
        break
      fi
    done
    [ "$valid" -eq 1 ] || continue
    for p in "${patches[@]}"; do
      if ! git -C "$scratch/tree" apply "$(patch_path "$p")" >/dev/null 2>&1; then
        valid=0
        break
      fi
    done
    if [ "$valid" -eq 1 ]; then
      applied=$candidate
      # The scratch tree has tracked files and nonignored untracked files, but
      # not ignored ones. A patch that creates a path already present as
      # ignored would pass here and fail on the real tree, so check those.
      local line path
      declare -A gone=()
      for ((i=applied; i<${#patches[@]}; i++)); do
        p=${patches[$i]}
        while IFS= read -r line; do
          case "$line" in
            " create mode "*)
              path=${line#" create mode "}
              path=${path#* }
              if [ -n "${gone[$path]:-}" ]; then
                unset 'gone[$path]'
                continue
              fi
              [ ! -e "$target/$path" ] ||
                die "patch $p creates $path, which already exists in the target"
              ;;
            " delete mode "*)
              path=${line#" delete mode "}
              path=${path#* }
              gone[$path]=1
              ;;
          esac
        done < <(git -C "$target" apply --summary "$(patch_path "$p")" 2>/dev/null)
      done
      return
    fi
  done
  die "damaged or out-of-order series for $profile; target unchanged"
}

case "$cmd" in
  list)
    printf '%s\n' "${patches[@]}"
    ;;

  status)
    prepare_series
    for ((i=0; i<${#patches[@]}; i++)); do
      if [ "$i" -lt "$applied" ]; then state=applied; else state=pending; fi
      printf '%-8s %s\n' "$state" "${patches[$i]}"
    done
    ;;
  check)
    prepare_series
    printf 'validated %d ordered patches (%d applied)\n' "${#patches[@]}" "$applied"
    ;;
  apply)
    prepare_series
    applied_now=()
    for ((i=applied; i<${#patches[@]}; i++)); do
      p=${patches[$i]}
      if ! git -C "$target" apply "$(patch_path "$p")"; then
        printf 'rain-core: %s failed to apply; rolling back\n' "$p" >&2
        for ((j=${#applied_now[@]}-1; j>=0; j--)); do
          git -C "$target" apply --reverse "$(patch_path "${applied_now[$j]}")" ||
            printf 'rain-core: cannot reverse %s\n' "${applied_now[$j]}" >&2
        done
        exit 1
      fi
      applied_now+=("$p")
      printf 'applied  %s\n' "$p"
    done
    ;;
  revert)
    prepare_series
    for ((i=applied-1; i>=0; i--)); do
      p=${patches[$i]}
      git -C "$target" apply --reverse "$(patch_path "$p")"
      printf 'reverted %s\n' "$p"
    done
    ;;
  *) usage; die "unknown command: $cmd" ;;
esac
