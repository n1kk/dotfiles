# summary: run install in every project, using each one's package manager
# order: 4

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"

cmd_usage() {
  cat <<'EOF'
node-modules reinstall — install dependencies in every project below a folder.

  node-modules reinstall [-n] [-i] [-f] [--only M] [--with M]
                         [--default-manager M] [DIR]

  DIR                  folder to walk (default: current directory)
  -n                   dry run: print the command per project, run nothing
  -i                   interactive: let a manager prompt you (see below)
  -f                   skip the confirmation --with asks for
  --only M             only touch projects whose lockfile says M
  --with M             install with M whatever the project uses. Where that
                       differs, the old lockfile is deleted so the new manager
                       writes its own — this is how you move a project across.
  --default-manager M  what to use when a project has no lockfile.
                       Also $NM_DEFAULT_MANAGER. Falls back to pnpm when it is
                       installed, npm otherwise.

  # move every yarn project over to pnpm
  node-modules reinstall --only yarn --with pnpm

Projects are found by package.json, ignoring node_modules and .git. Only the
outermost one on each branch is installed: a workspace has a single lockfile
at its root and one install covers every package, so installing per package
would be both wrong and slow.

The manager comes from the lockfile — pnpm-lock.yaml, yarn.lock,
package-lock.json, bun.lockb — and from the default only when there is none.

Runs go through each manager's non-interactive flag (pnpm --yes, yarn
--non-interactive; npm and bun need none), because a prompt in the middle of a
long sweep stalls it with nothing on screen to explain why. pnpm asks before
purging a modules directory it did not create — with --yes it answers itself
and carries on. Pass -i when you would rather answer, and it is run attached
to your terminal instead.

  installed   the install succeeded
  failed      it did not; the offending line of output is shown
  skipped     nothing to do

--with only removes the lockfile, never node_modules. A tree left by another
manager can confuse the new one — pnpm clears it out itself, others may not,
so consider "node-modules purge" first when moving between managers.

Installs run one after another for now.
EOF
}

# What to use when a project has no lockfile to tell us.
nm_default_manager() {
  if [ -n "${1:-}" ]; then printf '%s' "$1"; return; fi
  if [ -n "${NM_DEFAULT_MANAGER:-}" ]; then printf '%s' "$NM_DEFAULT_MANAGER"; return; fi
  if command -v pnpm >/dev/null 2>&1; then printf 'pnpm'; else printf 'npm'; fi
}

# The install command for a manager, plus the flag that stops it asking. npm
# and bun never prompt during install, so they have nothing to add.
nm_install_cmd() {
  local mgr="$1" interactive="$2" flag=""
  case "$mgr" in
    pnpm) [ "$interactive" -eq 0 ] && flag=' --yes' ;;
    yarn) [ "$interactive" -eq 0 ] && flag=' --non-interactive' ;;
    npm|bun) ;;
    *) return 1 ;;
  esac
  # printf last on purpose: ending a branch on "[ … ] && flag=…" would make the
  # function return 1 whenever that test is false, which reads as "unknown
  # manager" to the caller.
  printf '%s install%s' "$mgr" "$flag"
}

# The lockfile each manager writes, so --with knows what to clear away.
nm_lockfile() {
  case "$1" in
    pnpm) printf 'pnpm-lock.yaml' ;;
    yarn) printf 'yarn.lock' ;;
    npm)  printf 'package-lock.json' ;;
    bun)  printf 'bun.lockb' ;;
  esac
}

# Positional 1 is DIR, which the shell completes better itself. The values
# after --only/--with/--default-manager are the ones worth offering, and the
# last word handed over is the one before the cursor.
cmd_complete() {
  local prev="${!#}"
  case "$prev" in
    --only|--with|--default-manager) printf 'pnpm\nyarn\nnpm\nbun\n' ;;
  esac
}

cmd_run() {
  local dry=0 interactive=0 force=0 default_mgr="" only="" with=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -n|--dry-run) dry=1; shift ;;
      -i|--interactive) interactive=1; shift ;;
      -f|--force) force=1; shift ;;
      --only) only="${2:-}"; shift 2 ;;
      --with) with="${2:-}"; shift 2 ;;
      --default-manager) default_mgr="${2:-}"; shift 2 ;;
      --) shift; break ;;
      -*) cmd_usage >&2; die "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -le 1 ] || { cmd_usage >&2; die "too many arguments"; }

  local root; root=$(nm_root "${1:-}") || die "not a directory: ${1:-$PWD}"
  nm_init_colors

  default_mgr=$(nm_default_manager "$default_mgr")
  local m
  for m in "$default_mgr" ${only:+"$only"} ${with:+"$with"}; do
    nm_install_cmd "$m" 1 >/dev/null \
      || die "unknown manager: $m (want pnpm, yarn, npm or bun)"
  done

  # --with deletes lockfiles, which is a change to the repo rather than to
  # rebuildable output, so it asks first.
  if [ -n "$with" ] && [ "$dry" -eq 0 ] && [ "$force" -eq 0 ]; then
    confirm "Install everything with $with, deleting the lockfiles of projects that use something else?" \
      || { echo "Aborted."; return 1; }
  fi

  local pkg dir last="" mgr cmd out status
  local installed=0 failed=0 skipped=0 count=0

  while IFS= read -r pkg; do
    [ -n "$pkg" ] || continue
    dir=$(dirname -- "$pkg")

    # Outermost only. Lexicographic order puts a parent directly before
    # anything nested in it, so comparing against the last one taken is
    # enough. Guarded on $last: empty would make the pattern "/*", which
    # matches every absolute path.
    if [ -n "$last" ]; then
      case "$dir" in "$last"/*) continue ;; esac
    fi
    last="$dir"
    count=$((count + 1))

    # Detected is what the lockfile says; empty means there is no lockfile and
    # the default stands in. Only a real lockfile is ever deleted.
    local detected lock note=""
    detected=$(nm_project_manager "$dir")
    mgr="${detected:-$default_mgr}"

    # Filtered on the lockfile, not on $mgr: a project with no lockfile is not
    # a project of any manager, so --only never sweeps one up just because the
    # fallback default happens to match.
    if [ -n "$only" ] && [ "$detected" != "$only" ]; then
      count=$((count - 1))
      continue
    fi

    if [ -n "$with" ]; then
      if [ -n "$detected" ] && [ "$with" != "$detected" ]; then
        lock=$(nm_lockfile "$detected")
        note="was $detected, removed $lock"
        [ "$dry" -eq 0 ] && rm -f -- "$dir/$lock"
      fi
      mgr="$with"
    fi
    cmd=$(nm_install_cmd "$mgr" "$interactive")

    if [ "$dry" -eq 1 ]; then
      nm_color "$mgr"
      printf '%s%-8s%s %s  %s%s\n' "$NM_C" "$mgr" "$NM_OFF" \
        "$(nm_rel "$root" "$dir")" "($cmd)" "${note:+   would remove ${note#*removed }}"
      continue
    fi

    if ! command -v "$mgr" >/dev/null 2>&1; then
      status=skipped; skipped=$((skipped + 1)); out="$mgr is not installed"
    elif [ "$interactive" -eq 1 ]; then
      # Attached to the terminal, so a prompt can actually be answered.
      if ( cd "$dir" && eval "$cmd" ); then
        status=installed; installed=$((installed + 1)); out=""
      else
        status=failed; failed=$((failed + 1)); out="see output above"
      fi
    else
      # stdin closed as well as --yes: belt and braces, so a manager that
      # prompts for something --yes does not cover fails instead of hanging.
      if out=$( cd "$dir" && eval "$cmd" </dev/null 2>&1 ); then
        status=installed; installed=$((installed + 1)); out=""
      else
        status=failed; failed=$((failed + 1))
        # Managers end on boilerplate ("a complete log of this run…"), so take
        # the first line that actually names the problem and fall back to the
        # last line only if none does.
        out=$(printf '%s' "$out" \
                | grep -vi 'complete log of this run' \
                | grep -m1 -iE 'err!|error|ERR_|E[0-9]{3}|not found|failed' \
              || printf '%s' "$out" | grep -v '^$' | tail -1)
      fi
    fi

    nm_status_color "$status"
    printf '%s%-9s%s %-8s %s%s%s\n' \
      "$NM_TC" "$status" "$NM_OFF" "$mgr" "$(nm_rel "$root" "$dir")" \
      "${note:+   ($note)}" "${out:+   $out}"
  done < <(nm_find_projects "$root")

  if [ "$count" -eq 0 ]; then
    echo "No ${only:+$only }projects under $root"
    return 0
  fi

  [ "$dry" -eq 1 ] && { echo; echo "(dry run — nothing installed)"; return 0; }

  echo
  printf '%-9s %s\n' "" "$installed installed, $failed failed, $skipped skipped"
  [ "$failed" -eq 0 ]
}
