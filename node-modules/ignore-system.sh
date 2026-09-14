# summary: hide the package manager caches and stores
# order: 3

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"
# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_caches.sh"

cmd_usage() {
  cat <<'EOF'
node-modules ignore-system — hide the package manager caches from Spotlight
and Time Machine.

  node-modules ignore-system [-s] [-t]

  -s    Spotlight marker only, leave backups alone
  -t    Time Machine exclusion only, no Spotlight marker

The same problem as node_modules, in the one place a walk will never reach:
npm's cache, pnpm's content-addressable store, yarn's cache, bun's. Hundreds
of thousands of small files, all of them re-downloadable, and unlike a project
they grow whether or not you touch anything.

Each manager is asked where its own cache lives rather than the usual paths
being assumed, since every one of them is configurable. Managers that are not
installed are passed over. Where a manager reports a versioned folder — pnpm's
store/v11, yarn's v6 — the parent is marked instead, so the next format bump
does not quietly land outside the exclusion.

It takes no directory: these are wherever the manager says they are. Plain
"node-modules ignore" runs this too, and says nothing unless it changed
something, so there is rarely a reason to run it by hand.

  marked    the markers were applied
  already   nothing to do, it was already hidden
  failed    could not be marked

Both markers live on the directory itself, so a manager that deletes and
recreates its cache throws them away and needs another run.
EOF
}

# No :dirs — the caches are wherever the managers say, so there is no path to
# hand this command and offering one would only invite the error.
cmd_complete() {
  printf -- '%s\n' \
    '-s:Spotlight marker only, leave backups alone' \
    '-t:Time Machine exclusion only, no Spotlight marker'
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
  [ $# -eq 0 ] || { cmd_usage >&2; die "ignore-system takes no directory"; }

  nm_init_colors

  local tool
  tool="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../bin" && pwd)/ignore-folder"
  [ -x "$tool" ] || die "missing $tool"

  # Not quiet: this one was asked for, so "already" is the answer to the
  # question rather than noise in front of somebody else's.
  nm_ignore_caches 0 "$tool" ${flags[@]+"${flags[@]}"}
  local rc=$?

  if [ $(( NM_CACHE_MARKED + NM_CACHE_ALREADY + NM_CACHE_FAILED )) -eq 0 ]; then
    echo "No package manager caches found"
    return 0
  fi

  echo
  printf '%-9s %s\n' "" \
    "$NM_CACHE_MARKED marked, $NM_CACHE_ALREADY already, $NM_CACHE_FAILED failed"
  return $rc
}
