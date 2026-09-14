# summary: delete every node_modules to reclaim the space
# order: 4

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"

cmd_usage() {
  cat <<'EOF'
node-modules purge — remove every node_modules below a folder.

  node-modules purge [-n] [-f] [DIR]

  DIR   folder to walk (default: current directory)
  -n    dry run: list what would go, delete nothing
  -f    skip the confirmation prompt

Runs in two passes. The first measures, printing each folder as it is sized —
a du per folder is the slow part, so the rows appear as they are found rather
than after the whole tree has been walked. Then it asks, and the second pass
removes, again reporting as it goes.

Sizes over 200MB are yellow and over 1GB red, so the ones worth reclaiming
stand out while the list is still scrolling.

Everything it removes is reinstallable — that is the point — but it is still a
recursive delete, so it will not proceed on its own: without -f, and without a
terminal to ask, it stops.

A symlinked node_modules has only the link removed, never what it points at.
EOF
}

cmd_complete() {
  printf -- '%s\n' \
    '-n:dry run, print what would go and delete nothing' \
    '-f:skip the confirmation' \
    ':dirs'
}

cmd_run() {
  local dry=0 force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -n|--dry-run) dry=1; shift ;;
      -f|--force) force=1; shift ;;
      --) shift; break ;;
      -*) cmd_usage >&2; die "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -le 1 ] || { cmd_usage >&2; die "too many arguments"; }

  local root; root=$(nm_root "${1:-}") || die "not a directory: ${1:-$PWD}"
  nm_init_colors

  # Pass 1: measure, streaming. The list has to be complete before we can ask
  # for confirmation, but there is no reason to be silent while building it.
  local dir kb total=0
  local -a dirs=() sizes=()
  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    kb=$(nm_size_kb "$dir"); kb=${kb:-0}
    nm_size_color "$kb"
    total=$((total + kb))
    dirs+=("$dir"); sizes+=("$kb")
    printf '%s%8s%s  %s\n' "$NM_SC" "$(nm_human "$kb")" "$NM_SC_OFF" "$(nm_rel "$root" "$dir")"
  done < <(nm_find "$root")

  if [ ${#dirs[@]} -eq 0 ]; then
    echo "No node_modules under $root"
    return 0
  fi

  nm_size_color "$total"
  echo
  printf '%s%8s%s  %s\n' "$NM_SC" "$(nm_human "$total")" "$NM_SC_OFF" "in ${#dirs[@]} folder(s)"

  if [ "$dry" -eq 1 ]; then
    echo
    echo "(dry run — nothing removed)"
    return 0
  fi

  if [ "$force" -eq 0 ]; then
    echo
    confirm "Remove ${#dirs[@]} node_modules folder(s), freeing $(nm_human "$total")?" \
      || { echo "Aborted."; return 1; }
    echo
  fi

  # Pass 2: remove, also streaming — deleting a large tree is not instant.
  local i status removed=0 failed=0 freed=0
  for i in "${!dirs[@]}"; do
    # rm never follows a symlink, so a linked node_modules loses the link only.
    if rm -rf -- "${dirs[$i]}" 2>/dev/null; then
      status=removed; removed=$((removed + 1)); freed=$((freed + sizes[i]))
    else
      status=failed; failed=$((failed + 1))
    fi
    nm_status_color "$status"
    printf '%s%-9s%s %s\n' "$NM_TC" "$status" "$NM_OFF" "$(nm_rel "$root" "${dirs[$i]}")"
  done

  echo
  if [ "$failed" -gt 0 ]; then
    printf '%-9s %s\n' "" "removed $removed, $failed failed, freed $(nm_human "$freed")"
  else
    printf '%-9s %s\n' "" "removed $removed folder(s), freed $(nm_human "$freed")"
  fi
  [ "$failed" -eq 0 ]
}
