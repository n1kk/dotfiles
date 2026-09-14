# Where the package managers keep what they download, and hiding it.
#
# These are the same problem node_modules is — hundreds of thousands of small
# files, every byte of them re-downloadable — except they are not under any
# project, so a walk will never find them. They are also the ones that keep
# growing whatever you do to your projects.
#
# Each manager is asked rather than guessed at, because all of these are
# configurable and a machine that has moved any of them is exactly the machine
# where a guess would silently mark the wrong folder. Asking costs about 0.7s
# for the three that are installed here.

[ -n "${NM_CACHES_LOADED:-}" ] && return 0
NM_CACHES_LOADED=1

# nm_cache_emit <manager's answer>  — print it, if it is a path worth marking.
#
# A manager with nothing configured answers "undefined" rather than failing,
# so the reply has to be read before it is believed.
nm_cache_emit() {
  local p="$1"
  # Absolute or nothing: a relative answer means the manager was telling us
  # something other than where its cache is.
  case "$p" in ''|undefined|null|[!/]*) return 0 ;; esac

  # pnpm and yarn both hand back a versioned leaf — .../pnpm/store/v11,
  # .../yarn/v6 — and marking that one leaves the next format bump unmarked,
  # silently, months later. The marker covers everything below it, so the
  # parent is both correct now and still correct after an upgrade.
  case "${p##*/}" in v[0-9]|v[0-9][0-9]) p="${p%/*}" ;; esac

  [ -d "$p" ] || return 0
  case "$NM_CACHE_SEEN" in *"|$p|"*) return 0 ;; esac
  NM_CACHE_SEEN="$NM_CACHE_SEEN$p|"
  printf '%s\n' "$p"
}

# nm_cache_paths — one store or cache root per line. Managers that are not
# installed contribute nothing.
nm_cache_paths() {
  NM_CACHE_SEEN="|"

  if command -v npm >/dev/null 2>&1; then
    nm_cache_emit "$(npm config get cache 2>/dev/null)"
  fi
  if command -v pnpm >/dev/null 2>&1; then
    nm_cache_emit "$(pnpm store path 2>/dev/null)"
  fi
  if command -v yarn >/dev/null 2>&1; then
    # Classic and berry disagree about both the question and the answer:
    # "yarn cache dir" is not a berry command, and cacheFolder is not a
    # classic setting. Berry can also print a notice first, so take the last
    # line of the reply.
    case "$(yarn --version 2>/dev/null)" in
      1.*) nm_cache_emit "$(yarn cache dir 2>/dev/null | tail -1)" ;;
      *)   nm_cache_emit "$(yarn config get cacheFolder 2>/dev/null | tail -1)" ;;
    esac
  fi
  if command -v bun >/dev/null 2>&1; then
    nm_cache_emit "$(bun pm cache 2>/dev/null | tail -1)"
  fi
  return 0
}

# nm_ignore_caches <quiet> <ignore-folder> [-s|-t]  — mark the lot.
#
# Sets NM_CACHE_MARKED / _ALREADY / _FAILED, and returns non-zero if anything
# failed. Quiet prints only what changed: this also runs on the back of a
# plain "ignore", where three lines reporting that nothing happened would sit
# in front of the thing actually asked for. A failure is never quiet.
nm_ignore_caches() {
  local quiet="$1" tool="$2"
  shift 2
  local p out status disp
  NM_CACHE_MARKED=0 NM_CACHE_ALREADY=0 NM_CACHE_FAILED=0

  while IFS= read -r p; do
    [ -n "$p" ] || continue
    out=$("$tool" "$@" "$p" 2>&1)
    # Matched on the glyphs, not the words: "already off:" contains "off:",
    # so a substring test on the text calls every re-run a fresh marking.
    case "$out" in
      *"❌"*)        status=failed;  NM_CACHE_FAILED=$(( NM_CACHE_FAILED + 1 )) ;;
      *"✅"*|*"🚫"*) status=marked;  NM_CACHE_MARKED=$(( NM_CACHE_MARKED + 1 )) ;;
      *)             status=already; NM_CACHE_ALREADY=$(( NM_CACHE_ALREADY + 1 )) ;;
    esac

    if [ "$quiet" -eq 0 ] || [ "$status" != already ]; then
      nm_status_color "$status"
      disp="${p/#$HOME/~}"
      printf '%s%-9s%s %s\n' "$NM_TC" "$status" "$NM_OFF" "$disp"
    fi
  done < <(nm_cache_paths)

  [ "$NM_CACHE_FAILED" -eq 0 ]
}
