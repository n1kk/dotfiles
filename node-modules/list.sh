# summary: show every node_modules with its size and package manager
# order: 1

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"

cmd_usage() {
  cat <<'EOF'
node-modules list — every node_modules below a folder, with size and owner.

  node-modules list [DIR]

  DIR   folder to walk (default: current directory)

Columns are manager, size, then path — the path last because it is the only
one whose width varies, so the numbers stay in line and remain scannable.

  MANAGER  the lockfile beside the folder: pnpm, yarn, npm, bun, or ? when
           there is nothing to go on. A trailing * means node_modules is
           itself a symlink — a workspace package or a manual link
  SIZE     space actually taken on disk (allocated blocks, symlinks not
           followed, so a linked folder costs nothing here)
  PATH     relative to DIR

Rows appear as they are measured rather than after the whole tree has been
walked, which matters when sizing a big tree — every row costs a du. That is
why they come in path order: sorting would mean waiting for the last one.
Fixed-width columns keep it aligned anyway, and the path is last precisely
because it is the only one that varies. To rank by size, pipe it:

  node-modules list | sort -k2 -h -r

Managers are coloured: npm red, pnpm yellow, yarn blue, anything else white.
Sizes are coloured once they are worth noticing: yellow over 200MB, red over
1GB — the total included.
Nested node_modules are not listed separately; they are part of the install
above them.
EOF
}

# A folder is the only argument, and the only thing it can be.
cmd_complete() { printf '%s\n' ':dirs'; }

cmd_run() {
  [ $# -le 1 ] || { cmd_usage >&2; die "too many arguments"; }
  local root; root=$(nm_root "${1:-}") || die "not a directory: ${1:-$PWD}"

  local dir kb mgr total=0 count=0
  nm_init_colors

  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    [ "$count" -eq 0 ] && printf '%-8s %8s  %s\n' MANAGER SIZE PATH
    kb=$(nm_size_kb "$dir"); kb=${kb:-0}
    mgr=$(nm_manager "$dir")
    nm_color "$mgr"
    nm_size_color "$kb"
    total=$((total + kb))
    count=$((count + 1))
    # The colour codes sit outside the %-8s / %8s fields, so they take up no
    # width and the columns stay lined up.
    printf '%s%-8s%s %s%8s%s  %s\n' \
      "$NM_C" "$mgr" "$NM_OFF" \
      "$NM_SC" "$(nm_human "$kb")" "$NM_SC_OFF" \
      "$(nm_rel "$root" "$dir")"
  done < <(nm_find "$root")

  if [ "$count" -eq 0 ]; then
    echo "No node_modules under $root"
    return 0
  fi

  nm_size_color "$total"
  echo
  printf '%-8s %s%8s%s  %s\n' "" "$NM_SC" "$(nm_human "$total")" "$NM_SC_OFF" "in $count folder(s)"
}
