# summary: hide every node_modules from Spotlight and Time Machine
# order: 2

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"
# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_caches.sh"

cmd_usage() {
  cat <<'EOF'
node-modules ignore — keep node_modules out of Spotlight and Time Machine.

  node-modules ignore [-s] [-t] [DIR]

  DIR   folder to walk (default: current directory)
  -s    Spotlight marker only, leave backups alone
  -t    Time Machine exclusion only, no Spotlight marker

The marking itself is done by ignore-folder, so there is one implementation of
what "ignored" means. This walks the tree and feeds it one folder at a time,
reporting each as it goes rather than after the whole walk — on a big tree the
silence otherwise looks like a hang.

  marked    the markers were applied
  already   nothing to do, it was already hidden
  failed    could not be marked

The markers cover everything below them, so the search never descends into a
node_modules it has found. Both live on the directory itself, so deleting and
recreating it throws them away and needs another run.

The package manager caches are covered as well — see "ignore-system" — since
they are the same pile of re-downloadable files and no walk of a project tree
will ever reach them. That pass says nothing when they are already hidden,
which after the first run is every time.
EOF
}

cmd_complete() {
  printf -- '%s\n' \
    '-s:Spotlight marker only, leave backups alone' \
    '-t:Time Machine exclusion only, no Spotlight marker' \
    ':dirs'
}

cmd_run() {
  local -a flags=()
  while [ $# -gt 0 ]; do
    case "$1" in
      -s|-t) flags+=("$1"); shift ;;
      --) shift; break ;;
      -*) cmd_usage >&2; die "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -le 1 ] || { cmd_usage >&2; die "too many arguments"; }

  local root; root=$(nm_root "${1:-}") || die "not a directory: ${1:-$PWD}"
  nm_init_colors

  local tool
  tool="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../bin" && pwd)/ignore-folder"
  [ -x "$tool" ] || die "missing $tool"

  local dir out status marked=0 already=0 failed=0 count=0
  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    count=$((count + 1))

    out=$("$tool" ${flags[@]+"${flags[@]}"} "$dir" 2>&1)
    # Matched on the glyphs, not the words: "already off:" contains "off:",
    # so a substring test on the text calls every re-run a fresh marking.
    case "$out" in
      *"❌"*)               status=failed;  failed=$((failed + 1)) ;;
      *"✅"*|*"🚫"*)        status=marked;  marked=$((marked + 1)) ;;
      *)                    status=already; already=$((already + 1)) ;;
    esac

    nm_status_color "$status"
    printf '%s%-9s%s %s\n' "$NM_TC" "$status" "$NM_OFF" "$(nm_rel "$root" "$dir")"
  done < <(nm_find "$root")

  # The caches sit outside $root and are not node_modules, so the walk cannot
  # find them, but they are the same problem and anyone running this wants
  # them covered. Quiet, so the usual case — already marked from last time —
  # adds nothing at all to the output.
  nm_ignore_caches 1 "$tool" ${flags[@]+"${flags[@]}"}
  marked=$((marked + NM_CACHE_MARKED))
  failed=$((failed + NM_CACHE_FAILED))
  # Caches that were already hidden are deliberately left out of the count as
  # well as the listing. The summary sits directly under the lines it counts,
  # and "0 marked, 5 already" printed beneath two of them is a discrepancy to
  # puzzle over rather than information.

  if [ "$count" -eq 0 ]; then
    echo "No node_modules under $root"
    return 0
  fi

  echo
  printf '%-9s %s\n' "" "$marked marked, $already already, $failed failed"
  [ "$failed" -eq 0 ]
}
