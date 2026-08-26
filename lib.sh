# Shared helpers for the scripts in ./bin.
#
# Deliberately NOT dot-prefixed: load-dotfiles only auto-sources .*.sh, so this
# file stays out of the interactive shell and is sourced explicitly instead:
#
#     . "$(cd -- "$(dirname -- "$0")/.." && pwd)/lib.sh"
#
# Must stay valid in both bash and zsh — bin/claude-auth is zsh, the rest bash.

die() { printf '%s\n' "$*" >&2; exit 1; }

# need <command> [hint]  — abort unless <command> is on PATH
need() {
  command -v "$1" >/dev/null 2>&1 || die "Error: $1 is required${2:+ ($2)}"
}

# confirm <prompt>  — 0 on yes, 1 on anything else. Auto-yes when not a tty.
confirm() {
  local ans
  if [ ! -t 0 ]; then return 1; fi
  printf '%s [y/N] ' "$1"
  read -r ans
  case "$ans" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

claude_config_dir() { printf '%s' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; }

# ---------------------------------------------------------------------------
# subcommand router
#
# A routed tool is a small executable in bin/ plus a folder of the same name
# sitting beside bin/:
#
#   bin/mytool        . "…/lib.sh"; router_main "$0" "what it does" "$@"
#   mytool/list.sh    defines cmd_usage and cmd_run
#   mytool/_shared.sh sourced by the commands, ignored by the router
#
# Files starting with "_" are shared code; every other file is a command,
# named after the file with any .sh suffix dropped. Each command file declares
# "# summary:" and "# order:" in its header, which is all the listing below
# needs — adding a file adds a command, with no router edit.
#
# The router sources only the chosen command file. Commands source whatever
# else they need themselves, so nothing is loaded for a command that is not
# being run.
# ---------------------------------------------------------------------------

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
  local name="$1" tagline="$2" dir="$3" cmd summary
  printf '%s — %s\n\n  %s <command> [args]\n\nCommands:\n' "$name" "$tagline" "$name"
  while IFS="$(printf '\t')" read -r cmd summary; do
    [ -n "$cmd" ] && printf '  %-10s %s\n' "$cmd" "$summary"
  done <<EOF
$(router_commands "$dir")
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
