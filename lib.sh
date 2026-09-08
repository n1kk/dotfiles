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
