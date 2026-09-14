# Subcommand router, shared by the routed tools.
#
# Not in lib.sh: only tools built this way need it. A routed tool sources this
# file, which pulls in lib.sh itself.
#
#   bin/mytool        . "…/router.sh"; router_main "$0" "what it does" "$@"
#   mytool/list.sh    defines cmd_usage and cmd_run
#   mytool/_shared.sh sourced by the commands, ignored by the router

[ -n "${ROUTER_SH_LOADED:-}" ] && return 0
ROUTER_SH_LOADED=1

# shellcheck source=/dev/null
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# router_dir <argv0>  — the command folder belonging to this executable
router_dir() {
  local bin
  bin=$(cd -- "$(dirname -- "$1")" && pwd)
  printf '%s/%s' "$(dirname -- "$bin")" "$(basename -- "$1")"
}

# router_commands <dir>  — "name<TAB>summary" per command, in declared order
router_commands() {
  local dir="$1" f name summary order
  for f in "$dir"/*; do
    [ -f "$f" ] || continue
    name=$(basename -- "$f")
    case "$name" in _*) continue ;; esac
    name="${name%.sh}"
    summary=$(sed -n 's/^# summary: *//p' "$f" | head -1)
    order=$(sed -n 's/^# order: *//p' "$f" | head -1)
    printf '%s\t%s\t%s\n' "${order:-99}" "$name" "$summary"
  done | sort -n -k1,1 | cut -f2-
}

# router_usage <name> <tagline> <dir>
router_usage() {
  local name="$1" tagline="$2" dir="$3" cmd summary rows w=0
  rows=$(router_commands "$dir")

  # The name column is measured, not fixed: a command as long as
  # "ignore-system" ran straight into its own summary under a hardcoded width,
  # and the next long name would have done it again.
  while IFS="$(printf '\t')" read -r cmd summary; do
    [ -n "$cmd" ] && [ "${#cmd}" -gt "$w" ] && w=${#cmd}
  done <<EOF
$rows
EOF

  printf '%s — %s\n\n  %s <command> [args]\n\nCommands:\n' "$name" "$tagline" "$name"
  while IFS="$(printf '\t')" read -r cmd summary; do
    [ -n "$cmd" ] && printf "  %-${w}s  %s\n" "$cmd" "$summary"
  done <<EOF
$rows
EOF
  printf "\nRun '%s <command> --help' for details.\n" "$name"
}

# router_resolve <dir> <name>  — path to that command's file, or non-zero
router_resolve() {
  local dir="$1" want="$2" f name
  for f in "$dir"/*; do
    [ -f "$f" ] || continue
    name=$(basename -- "$f")
    case "$name" in _*) continue ;; esac
    [ "${name%.sh}" = "$want" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

# router_main <argv0> <tagline> [args...]  — the whole dispatch
router_main() {
  local argv0="$1" tagline="$2"
  shift 2
  local name dir cmd file
  name=$(basename -- "$argv0")
  dir=$(router_dir "$argv0")
  [ -d "$dir" ] || die "missing command folder: $dir"

  cmd="${1:-}"
  [ $# -gt 0 ] && shift

  case "$cmd" in
    -h|--help|help|'') router_usage "$name" "$tagline" "$dir"; return 0 ;;

    # Hidden, for the shell completion in .completion.sh. One entry point,
    # shared with the non-routed tools: --complete <arg-index> [words so far].
    # Index 1 is the subcommand itself; anything further is handed to that
    # command's own cmd_complete, if it defines one.
    --complete)
      local n="${1:-1}" sub cfile
      [ $# -gt 0 ] && shift
      if [ "$n" -le 1 ]; then
        router_commands "$dir" | awk -F'\t' '{ print $1 ":" $2 }'
      else
        sub="${1:-}"
        cfile=$(router_resolve "$dir" "$sub") || return 0
        # shellcheck source=/dev/null
        . "$cfile"
        command -v cmd_complete >/dev/null 2>&1 && cmd_complete "$(( n - 1 ))" "$@"
      fi
      return 0 ;;
  esac

  file=$(router_resolve "$dir" "$cmd") || {
    router_usage "$name" "$tagline" "$dir" >&2
    echo >&2
    die "unknown command: $cmd"
  }

  # shellcheck source=/dev/null
  . "$file"

  case "${1:-}" in
    -h|--help) cmd_usage; return 0 ;;
  esac
  cmd_run "$@"
}
