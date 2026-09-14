# Shared helpers for the node-modules subcommands.

[ -n "${NM_COMMON_LOADED:-}" ] && return 0
NM_COMMON_LOADED=1

# shellcheck source=/dev/null
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

# nm_find <root>  — every node_modules below <root>, one per line.
#
# -prune stops the walk at the first one on each branch: anything nested
# inside is part of that install, not a separate thing to report or remove.
# -type l is there too, since a symlinked node_modules is still one.
#
# -s makes find itself traverse in lexicographic order. Piping to sort would
# give the same order but cannot emit a line until the whole walk has
# finished — on a big tree that is a long silence that reads as a hang.
nm_find() {
  find -s "$1" \( -type d -o -type l \) -name node_modules -prune -print 2>/dev/null
}

# nm_find_projects <root>  — every package.json below <root>, one dir per line.
#
# node_modules and .git are pruned: a dependency's own package.json is not a
# project of yours. Ordering is lexicographic, so a parent always precedes
# anything nested inside it — which is what lets callers keep the outermost
# one and drop workspace packages.
nm_find_projects() {
  find -s "$1" \( -name node_modules -o -name .git \) -prune \
       -o -name package.json -type f -print 2>/dev/null
}

# nm_project_manager <project dir>  — the manager its lockfile implies, or
# empty when there is no lockfile to go on.
nm_project_manager() {
  if   [ -f "$1/pnpm-lock.yaml" ];    then printf 'pnpm'
  elif [ -f "$1/yarn.lock" ];         then printf 'yarn'
  elif [ -f "$1/package-lock.json" ]; then printf 'npm'
  elif [ -f "$1/bun.lockb" ];         then printf 'bun'
  fi
}

# nm_status_color <word>  — sets NM_TC for the leading status column
nm_status_color() {
  case "$1" in
    marked|removed|installed) NM_TC=$NM_GREEN ;;
    already|skipped)          NM_TC=$NM_WHITE ;;
    failed)                   NM_TC=$NM_RED ;;
    *)               NM_TC='' ;;
  esac
}

# nm_size_kb <dir>  — size on disk in KB. du counts allocated blocks, which is
# what the disk actually gives up, and does not follow symlinks, so a linked
# node_modules is correctly reported as costing nothing here.
nm_size_kb() {
  du -sk "$1" 2>/dev/null | awk '{print $1; exit}'
}

# Integer arithmetic rather than awk: this runs per row while the listing is
# streaming, and there is no reason to start a process for two divisions.
nm_human() {
  local kb="$1" t
  if [ "$kb" -lt 1024 ]; then
    printf '%dK' "$kb"
  elif [ "$kb" -lt 1048576 ]; then
    t=$(( kb * 10 / 1024 ))
    printf '%d.%dM' $(( t / 10 )) $(( t % 10 ))
  else
    t=$(( kb * 100 / 1048576 ))
    printf '%d.%02dG' $(( t / 100 )) $(( t % 100 ))
  fi
}

# Colours, empty unless stdout is a terminal. Set once, used per row.
nm_init_colors() {
  NM_RED='' NM_YELLOW='' NM_BLUE='' NM_WHITE='' NM_GREEN='' NM_DIM='' NM_OFF=''
  if [ -t 1 ] && [ -n "${TERM:-}" ] && [ "$TERM" != dumb ]; then
    NM_RED=$'\033[31m' NM_YELLOW=$'\033[33m' NM_BLUE=$'\033[34m'
    NM_GREEN=$'\033[32m' NM_WHITE=$'\033[37m' NM_DIM=$'\033[2m'
    NM_OFF=$'\033[0m'
  fi
}

# nm_color <manager>  — sets NM_C. Assigns rather than echoing so a row costs
# no subshell, and strips the "*" so a linked pnpm still reads as pnpm.
nm_color() {
  case "${1%\*}" in
    npm)  NM_C=$NM_RED ;;
    pnpm) NM_C=$NM_YELLOW ;;
    yarn) NM_C=$NM_BLUE ;;
    *)    NM_C=$NM_WHITE ;;
  esac
}

NM_SIZE_YELLOW=$(( 200 * 1024 ))    # 200 MB
NM_SIZE_RED=$(( 1024 * 1024 ))      # 1 GB

# nm_size_color <kb>  — sets NM_SC and its matching reset. Anything under the
# first threshold gets no colour at all, so NM_SC_OFF is emptied too rather
# than emitting a reset that would clear the surrounding style for nothing.
nm_size_color() {
  if   [ "$1" -ge "$NM_SIZE_RED" ];    then NM_SC=$NM_RED;    NM_SC_OFF=$NM_OFF
  elif [ "$1" -ge "$NM_SIZE_YELLOW" ]; then NM_SC=$NM_YELLOW; NM_SC_OFF=$NM_OFF
  else                                      NM_SC='';         NM_SC_OFF=''
  fi
}

# nm_manager <node_modules dir>  — which package manager owns it, judged by the
# lockfile beside it. A trailing "*" means the folder is itself a symlink,
# which is how workspace packages and manual links show up.
nm_manager() {
  local dir="$1" parent mgr
  parent=$(dirname -- "$dir")
  if   [ -f "$parent/pnpm-lock.yaml" ];    then mgr=pnpm
  elif [ -f "$parent/yarn.lock" ];         then mgr=yarn
  elif [ -f "$parent/package-lock.json" ]; then mgr=npm
  elif [ -f "$parent/bun.lockb" ];         then mgr=bun
  elif [ -f "$parent/package.json" ];      then mgr=npm
  else                                          mgr='?'
  fi
  [ -L "$dir" ] && mgr="$mgr*"
  printf '%s' "$mgr"
}

# nm_rel <root> <path>  — path relative to the walked root
nm_rel() {
  local root="$1" path="$2"
  case "$path" in
    "$root") printf '.' ;;
    "$root"/*) printf '%s' "${path#"$root"/}" ;;
    *) printf '%s' "$path" ;;
  esac
}

# nm_root [dir]  — resolve the folder to walk, defaulting to $PWD.
#
# Returns non-zero rather than calling die: callers use it as $(nm_root …),
# and a die inside a command substitution only kills the subshell — the script
# would sail on with an empty root.
nm_root() {
  local dir="${1:-$PWD}"
  [ -d "$dir" ] || return 1
  ( cd -- "$dir" && pwd )
}
