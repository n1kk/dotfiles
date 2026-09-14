# summary: run install in every project, using each one's package manager
# order: 5

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"
# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_pool.sh"

cmd_usage() {
  cat <<'EOF'
node-modules reinstall — install dependencies in every project below a folder.

  node-modules reinstall [-n] [-i] [-f] [-j N] [--offline] [--only M]
                         [--with M] [--default-manager M] [DIR]

  DIR                  folder to walk (default: current directory)
  -n                   dry run: print the command per project, run nothing
  -i                   interactive: one at a time, attached to your terminal
  -f                   skip the confirmation --with asks for
  -j N                 how many installs to run at once. Also $NM_JOBS,
                       default 4. -j 1 still uses the live display.
  --offline            install from the cache only, never the network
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

Installs run in parallel, each one's output captured separately so two of them
can never interleave. While a job runs it shows the last few lines it printed;
when it finishes it collapses to a single line — ✅ and how long it took, or ❌
and the end of its output, which is where managers put the actual error. On
anything that is not a terminal the live block is dropped and the one-line
results simply print as they land.

  $NM_PREVIEW_LINES   live lines per running job (default 3)
  $NM_FAIL_LINES      lines of output shown for a failed job (default 8)

More jobs is not always faster, and the reason is what each install is waiting
on. Cold, it waits on the network, and overlapping that is most of the win —
8 projects on this machine went 15.0s at -j 1 to 3.5s at 2, 2.4s at 4 and 2.4s
at 8. Warm, it waits on the disk instead, which does not overlap: the same
sweep went 9.6s to 7.2s to 6.2s, and stayed there. Both curves flatten around
four, which is why that is the default. Raising it costs more sockets, more
pressure on a shared store, and eight managers each already using every core
they can.

Parallel runs cannot be interactive, so they go through each manager's
non-interactive flag (pnpm --yes, yarn --non-interactive; npm and bun need
none) with stdin closed as well — a manager that stops to ask a question it
cannot be asked fails fast instead of hanging a slot forever. pnpm asks before
purging a modules directory it did not create; --yes answers that itself. Pass
-i to answer things yourself, which runs one project at a time attached to
your terminal, with the manager's own output on screen.

--with removes the lockfile and nothing else. node_modules is left exactly as
it is, and the incoming manager will not reliably clear it either — measured
across all six pairs, pnpm keeps the old tree and moves whatever clashes into
node_modules/.ignored, yarn prunes what it does not recognise, and npm does
one or the other depending on what it finds. Either way the previous
manager's .package-lock.json, .yarn-integrity or .pnpm can still be sitting
there afterwards. Run "node-modules purge" first if you want the switch to
start from nothing.

--offline is the cache and nothing else: npm, pnpm and yarn all spell it the
same way, and all three fail rather than quietly reaching for the network, so
a project that needs something it has never downloaded is reported as failed.
That is the point of it — on a bad connection, or a plane, the alternative is
a sweep that hangs on a socket instead of telling you. Bun has no offline
mode, so bun projects are skipped rather than fetched behind your back.
EOF
}

# What to use when a project has no lockfile to tell us.
nm_default_manager() {
  if [ -n "${1:-}" ]; then printf '%s' "$1"; return; fi
  if [ -n "${NM_DEFAULT_MANAGER:-}" ]; then printf '%s' "$NM_DEFAULT_MANAGER"; return; fi
  if command -v pnpm >/dev/null 2>&1; then printf 'pnpm'; else printf 'npm'; fi
}

# The flag that confines a manager to its cache, or non-zero when it has none.
#
# The three that have one agree on the spelling, and all three treat it as a
# refusal rather than a preference: npm answers ENOTCACHED, pnpm and yarn
# "trigger an error if any required dependencies are not available in local
# cache". That is what makes the flag worth having — --prefer-offline would
# fall back to the network, which is the thing being avoided.
nm_offline_flag() {
  case "$1" in
    npm|pnpm|yarn) printf ' --offline' ;;
    *) return 1 ;;
  esac
}

# nm_install_cmd <manager> <interactive> [offline]  — the install command.
#
# Returns 1 for a manager we do not know, and 2 for one that cannot do what
# --offline asks; the caller has to tell those apart, since the first is a
# mistake and the second is a project to skip.
nm_install_cmd() {
  local mgr="$1" interactive="$2" offline="${3:-0}" flag="" off=""
  case "$mgr" in
    pnpm) [ "$interactive" -eq 0 ] && flag=' --yes' ;;
    yarn) [ "$interactive" -eq 0 ] && flag=' --non-interactive' ;;
    npm|bun) ;;
    *) return 1 ;;
  esac
  if [ "$offline" -eq 1 ]; then
    off=$(nm_offline_flag "$mgr") || return 2
  fi
  # printf last on purpose: ending a branch on "[ … ] && flag=…" would make the
  # function return 1 whenever that test is false, which reads as "unknown
  # manager" to the caller.
  printf '%s install%s%s' "$mgr" "$flag" "$off"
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

# The last word handed over is the one before the cursor, so a flag that takes
# a value answers for itself and nothing else is offered alongside it.
# Otherwise: the flags, and a folder for the one positional.
cmd_complete() {
  local prev="${!#}"
  case "$prev" in
    --only|--with|--default-manager)
      printf '%s\n' pnpm yarn npm bun; return ;;
    # A count, so there is nothing to look up — but offering the useful ones
    # beats falling through to filenames, which a number will never be.
    -j|--jobs)
      printf '%s\n' '1:one at a time' '2' '4:the default' '8'; return ;;
  esac
  printf -- '%s\n' \
    '-n:dry run, print the command per project and run nothing' \
    '-i:interactive, one project at a time on your terminal' \
    '-f:skip the confirmation --with asks for' \
    '-j:how many installs to run at once' \
    '--offline:install from the cache only, never the network' \
    '--only:only touch projects whose lockfile says this manager' \
    '--with:install with this manager whatever the project uses' \
    '--default-manager:what to use when a project has no lockfile' \
    ':dirs'
}

cmd_run() {
  local dry=0 interactive=0 force=0 default_mgr="" only="" with="" jobs="" offline=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -n|--dry-run) dry=1; shift ;;
      -i|--interactive) interactive=1; shift ;;
      -f|--force) force=1; shift ;;
      -j|--jobs) jobs="${2:-}"; shift 2 ;;
      --offline) offline=1; shift ;;
      --only) only="${2:-}"; shift 2 ;;
      --with) with="${2:-}"; shift 2 ;;
      --default-manager) default_mgr="${2:-}"; shift 2 ;;
      --) shift; break ;;
      -*) cmd_usage >&2; die "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -le 1 ] || { cmd_usage >&2; die "too many arguments"; }

  jobs="${jobs:-${NM_JOBS:-4}}"
  case "$jobs" in ''|*[!0-9]*) die "-j wants a number, got: $jobs" ;; esac
  [ "$jobs" -ge 1 ] || die "-j wants at least 1"
  # A prompt can only be answered by the job that owns the terminal, and in a
  # pool no job owns it.
  [ "$interactive" -eq 1 ] && jobs=1

  local root; root=$(nm_root "${1:-}") || die "not a directory: ${1:-$PWD}"
  nm_init_colors

  default_mgr=$(nm_default_manager "$default_mgr")
  local m
  for m in "$default_mgr" ${only:+"$only"} ${with:+"$with"}; do
    nm_install_cmd "$m" 1 >/dev/null \
      || die "unknown manager: $m (want pnpm, yarn, npm or bun)"
    # A manager named on the command line is a choice, not a discovery: asking
    # for --offline --with bun is a contradiction worth refusing up front,
    # rather than silently skipping every project it was meant to convert.
    if [ "$offline" -eq 1 ]; then
      nm_offline_flag "$m" >/dev/null || die "$m has no offline mode"
    fi
  done

  # --with deletes lockfiles, which is a change to the repo rather than to
  # rebuildable output, so it asks first.
  if [ -n "$with" ] && [ "$dry" -eq 0 ] && [ "$force" -eq 0 ]; then
    confirm "Install everything with $with, deleting the lockfiles of projects that use something else?" \
      || { echo "Aborted."; return 1; }
  fi

  # ---- scan -------------------------------------------------------------
  #
  # The whole tree is walked before anything is installed, because a pool has
  # to be handed work rather than discovering it while it renders. The walk
  # can be slow on a big tree, so it counts out loud on one rewritten line —
  # no newline, so it leaves nothing behind for the live block to collide
  # with.
  local -a J_TAG=() J_LABEL=() J_DIR=() J_CMD=() J_NOTE=() J_SKIP=()
  local pkg dir last="" mgr detected lock note cmd rc n=0 skipped=0 tty=0
  [ -t 1 ] && [ -n "${TERM:-}" ] && [ "$TERM" != dumb ] && tty=1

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

    # Detected is what the lockfile says; empty means there is no lockfile and
    # the default stands in. Only a real lockfile is ever deleted.
    note=""
    detected=$(nm_project_manager "$dir")
    mgr="${detected:-$default_mgr}"

    # Filtered on the lockfile, not on $mgr: a project with no lockfile is not
    # a project of any manager, so --only never sweeps one up just because the
    # fallback default happens to match.
    if [ -n "$only" ] && [ "$detected" != "$only" ]; then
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

    J_TAG[$n]="$mgr"
    J_LABEL[$n]=$(nm_rel "$root" "$dir")
    J_DIR[$n]="$dir"
    J_NOTE[$n]="$note"

    # Both reasons to leave a project alone are knowable now, and settling
    # them here keeps every later loop down to a single test. --offline is
    # asked first because when both are true it is the more useful answer:
    # "bun cannot do that" tells you something "bun is not installed" does not.
    rc=0
    cmd=$(nm_install_cmd "$mgr" "$interactive" "$offline") || rc=$?
    J_CMD[$n]="$cmd"
    if [ "$rc" -eq 2 ]; then
      J_SKIP[$n]="no offline mode"
    elif ! command -v "$mgr" >/dev/null 2>&1; then
      J_SKIP[$n]="not installed"
    else
      J_SKIP[$n]=""
    fi
    n=$(( n + 1 ))
    [ "$tty" -eq 1 ] && printf '\r\033[K  scanning… %d projects' "$n"
  done < <(nm_find_projects "$root")
  [ "$tty" -eq 1 ] && printf '\r\033[K'

  if [ "$n" -eq 0 ]; then
    echo "No ${only:+$only }projects under $root"
    return 0
  fi

  local i
  if [ "$dry" -eq 1 ]; then
    for (( i = 0; i < n; i++ )); do
      nm_color "${J_TAG[$i]}"
      printf '%s%-8s%s %s  (%s)%s\n' "$NM_C" "${J_TAG[$i]}" "$NM_OFF" \
        "${J_LABEL[$i]}" "${J_SKIP[$i]:-${J_CMD[$i]}}" \
        "${J_NOTE[$i]:+   would remove ${J_NOTE[$i]#*removed }}"
    done
    echo
    echo "(dry run — nothing installed)"
    return 0
  fi

  # ---- interactive: one at a time, holding the terminal -------------------
  if [ "$interactive" -eq 1 ]; then
    local installed=0 failed=0
    for (( i = 0; i < n; i++ )); do
      nm_color "${J_TAG[$i]}"
      if [ -n "${J_SKIP[$i]}" ]; then
        skipped=$(( skipped + 1 ))
        printf '%s⏭  %-5s%s  %s  (%s)\n' \
          "$NM_WHITE" "${J_TAG[$i]}" "$NM_OFF" "${J_LABEL[$i]}" "${J_SKIP[$i]}"
        continue
      fi
      printf '\n%s▶  %-5s%s  %s\n' "$NM_C" "${J_TAG[$i]}" "$NM_OFF" "${J_LABEL[$i]}"
      if ( cd -- "${J_DIR[$i]}" && eval "${J_CMD[$i]}" ); then
        installed=$(( installed + 1 ))
      else
        failed=$(( failed + 1 ))
      fi
    done
    printf '\n%d installed, %d failed, %d skipped\n' "$installed" "$failed" "$skipped"
    [ "$failed" -eq 0 ]
    return
  fi

  # ---- parallel ----------------------------------------------------------
  pool_start "$jobs"
  for (( i = 0; i < n; i++ )); do
    # Reported here rather than from inside a job: neither a missing manager
    # nor one that cannot work offline is a failed install, and burning a slot
    # to discover that is waste.
    if [ -n "${J_SKIP[$i]}" ]; then
      skipped=$(( skipped + 1 ))
      nm_color "${J_TAG[$i]}"
      printf '%s⏭  %-5s%s  %s  %s(%s)%s\n' \
        "$NM_C" "${J_TAG[$i]}" "$NM_OFF" "${J_LABEL[$i]}" \
        "$NM_DIM" "${J_SKIP[$i]}" "$NM_OFF"
      continue
    fi
    pool_add "${J_TAG[$i]}" "${J_LABEL[$i]}" "${J_DIR[$i]}" "${J_CMD[$i]}" \
      "${J_NOTE[$i]}"
  done

  pool_wait
  rc=$?
  printf '\n%d installed, %d failed, %d skipped  %s(%d at a time)%s\n' \
    "$POOL_OK" "$POOL_FAIL" "$skipped" "$NM_DIM" "$jobs" "$NM_OFF"
  return $rc
}
