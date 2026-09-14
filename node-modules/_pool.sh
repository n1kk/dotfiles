# Live parallel job runner, used by "node-modules reinstall".
#
# Jobs run N at a time. Each writes to its own log, and the last few lines of
# every job still running are kept redrawn in a block at the bottom of the
# screen. A job that finishes collapses to one permanent line printed above
# that block, so the screen shows what has happened and what is happening at
# once, and no two jobs ever interleave their output.
#
# Without a terminal — a pipe, or TERM=dumb — there is no block and no cursor
# movement at all: finished jobs just print as they land.

[ -n "${NM_POOL_LOADED:-}" ] && return 0
NM_POOL_LOADED=1

# Lines of live output shown per running job.
POOL_PREVIEW=${NM_PREVIEW_LINES:-3}
[ "$POOL_PREVIEW" -ge 1 ] 2>/dev/null || POOL_PREVIEW=1

# Lines of a failed job's output printed under its ❌.
POOL_FAIL_LINES=${NM_FAIL_LINES:-8}
[ "$POOL_FAIL_LINES" -ge 1 ] 2>/dev/null || POOL_FAIL_LINES=8

POOL_SPIN=( '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏' )

# ---------------------------------------------------------------------------
# terminal
# ---------------------------------------------------------------------------

# Width and height, re-read on resize. A live line that wraps is fatal to the
# display: the block is erased by counting lines back up from the cursor, and
# a wrapped line occupies two of them while counting as one.
pool_measure() {
  local w h
  # Off a terminal nothing is ever erased and nothing can wrap, so a failed
  # job's output is left whole — cutting it there would only lose detail from
  # a log or a grep.
  if [ "${POOL_TTY:-0}" -eq 0 ]; then POOL_WIDTH=100000 POOL_HEIGHT=100000; return 0; fi
  w=$(tput cols 2>/dev/null) || w=""
  h=$(tput lines 2>/dev/null) || h=""
  [ -n "$w" ] || w=${COLUMNS:-0}
  [ -n "$h" ] || h=${LINES:-0}
  [ "${w:-0}" -gt 0 ] 2>/dev/null || w=80
  [ "${h:-0}" -gt 0 ] 2>/dev/null || h=24
  POOL_WIDTH=$w POOL_HEIGHT=$h
}

# Erase the live block, leaving the cursor where the block began. Printing
# anything permanent goes through here first, so it lands above the block.
pool_erase() {
  [ "$POOL_TTY" -eq 1 ] && [ "$POOL_DRAWN" -gt 0 ] \
    && printf '\033[%dA\033[J' "$POOL_DRAWN"
  POOL_DRAWN=0
}

# pool_cut <text> [columns already spoken for]  — sets POOL_CUT to something
# that fits on one line.
#
# Always applied to plain text, never to text that already carries colour: an
# escape sequence occupies no columns but would be counted by ${#}, and a line
# cut through the middle of one leaves the rest of the screen wearing it.
pool_cut() {
  local max=$(( POOL_WIDTH - 1 - ${2:-0} ))
  [ "$max" -lt 8 ] && max=8
  POOL_CUT="$1"
  [ ${#POOL_CUT} -gt "$max" ] && POOL_CUT="${POOL_CUT:0:$(( max - 1 ))}…"
  return 0
}

# pool_emit <colour> <plain text>  — one line of the live block
pool_emit() {
  pool_cut "$2"
  printf '%s%s%s\n' "$1" "$POOL_CUT" "${1:+$NM_OFF}"
  POOL_DRAWN=$(( POOL_DRAWN + 1 ))
}

# pool_emit2 <colour> <fixed prefix> <text>  — same, for a line whose leading
# columns are coloured and the rest is not. The prefix has a known width, so
# only the tail needs cutting and the colour never spans the cut.
pool_emit2() {
  pool_cut "$3" "${#2}"
  printf '%s%s%s%s\n' "$1" "$2" "${1:+$NM_OFF}" "$POOL_CUT"
  POOL_DRAWN=$(( POOL_DRAWN + 1 ))
}

# pool_secs <seconds>  — sets POOL_SECS, 5 columns at most and readable past a
# minute. Assigns rather than echoes: this runs per job per frame, and $( )
# would be a fork every time for two divisions.
pool_secs() {
  if [ "$1" -lt 60 ]; then printf -v POOL_SECS '%ds' "$1"
  else printf -v POOL_SECS '%dm%02ds' $(( $1 / 60 )) $(( $1 % 60 ))
  fi
}

# ---------------------------------------------------------------------------
# lifecycle
# ---------------------------------------------------------------------------

# pool_start <max jobs>
pool_start() {
  POOL_MAX="$1"
  POOL_TMP=$(mktemp -d -t node-modules-pool) || die "could not create a temp directory"
  POOL_N=0 POOL_NEXT=0 POOL_ACTIVE=0 POOL_OK=0 POOL_FAIL=0
  POOL_DRAWN=0 POOL_TICK=0
  POOL_Q_TAG=() POOL_Q_LABEL=() POOL_Q_DIR=() POOL_Q_CMD=() POOL_Q_NOTE=()
  POOL_SLOT_PID=() POOL_SLOT_Q=() POOL_SLOT_START=()

  POOL_TTY=0
  [ -t 1 ] && [ -n "${TERM:-}" ] && [ "$TERM" != dumb ] && POOL_TTY=1

  pool_measure
  trap 'pool_measure' WINCH
  trap 'pool_cancel; exit 130' INT
  trap 'pool_cancel; exit 143' TERM
  trap 'pool_cleanup' EXIT
  [ "$POOL_TTY" -eq 1 ] && printf '\033[?25l'
  return 0
}

# pool_add <tag> <label> <dir> <command> [note]
pool_add() {
  POOL_Q_TAG[$POOL_N]="$1"
  POOL_Q_LABEL[$POOL_N]="$2"
  POOL_Q_DIR[$POOL_N]="$3"
  POOL_Q_CMD[$POOL_N]="$4"
  POOL_Q_NOTE[$POOL_N]="${5:-}"
  POOL_N=$(( POOL_N + 1 ))
}

pool_launch() {
  local s="$1" q="$2" log prev rc
  log="$POOL_TMP/$q.log" prev="$POOL_TMP/$q.prev" rc="$POOL_TMP/$q.rc"
  : > "$prev"
  : > "$log"

  # Job control just across the fork, so the job lands in a process group of
  # its own and cancelling can take the package manager and everything it
  # spawned with it. A job sharing our group has no name for its subtree:
  # killing what we started would leave the install itself running.
  #
  # Then disowned, for two reasons. Bash announces jobs that die by signal —
  # by printing the whole job body, which on cancellation is several screens
  # of this function quoted back. And the jobs table is not needed: the status
  # travels by file, and bash reaps a disowned child all the same, so a job
  # that dies without writing one still disappears from kill -0.
  set -m

  # One awk keeps both files: the whole log, and a preview holding only the
  # last few lines. The parent then reads a fixed-size file with $(<…) instead
  # of forking a tail per job per frame — at 8 jobs and 10 frames a second
  # that is 80 processes a second, about a seventh of a core, against nothing.
  #
  # Rewriting the preview costs a truncate per output line, but installs speak
  # in tens of lines, not thousands: 400 lines through this measured 0.02s.
  {
    ( cd -- "${POOL_Q_DIR[$q]}" 2>/dev/null \
        || { echo "cannot enter ${POOL_Q_DIR[$q]}"; exit 127; }
      eval "${POOL_Q_CMD[$q]}" </dev/null 2>&1
    ) | awk -v K="$POOL_PREVIEW" -v OUT="$prev" -v LOG="$log" '
        { print > LOG
          b[NR % K] = $0
          printf "" > OUT
          for (i = NR > K ? NR - K + 1 : 1; i <= NR; i++) print b[i % K] > OUT
          close(OUT) }
        END { close(LOG) }'

    # The exit status has to cross a process boundary: $! names the awk, not
    # the manager, so PIPESTATUS is captured here and written out. The rename
    # is what makes it a safe test for the parent — the file appears whole, and
    # only once the pipeline is done and the log is flushed. Polling for it
    # also sidesteps "has this pid gone", which stays true for a zombie until
    # somebody reaps it.
    st=${PIPESTATUS[0]}
    printf '%s' "$st" > "$rc.tmp" && mv -f "$rc.tmp" "$rc"
  } &

  POOL_SLOT_PID[$s]=$!
  disown "$!" 2>/dev/null || :
  set +m

  POOL_SLOT_Q[$s]="$q"
  POOL_SLOT_START[$s]=$SECONDS
  POOL_ACTIVE=$(( POOL_ACTIVE + 1 ))
}

# One permanent line per finished job, plus the tail of the output when it
# failed. Only ever called with the live block erased.
pool_report() {
  local q="$1" st="$2" secs="$3" tag label note l n
  tag="${POOL_Q_TAG[$q]}" label="${POOL_Q_LABEL[$q]}" note="${POOL_Q_NOTE[$q]}"
  nm_color "$tag"
  pool_secs "$secs"

  if [ "$st" -eq 0 ]; then
    POOL_OK=$(( POOL_OK + 1 ))
    printf '✅ %s%-5s%s %s%5s%s  %s%s\n' \
      "$NM_C" "$tag" "$NM_OFF" "$NM_DIM" "$POOL_SECS" "$NM_OFF" \
      "$label" "${note:+   $NM_DIM($note)$NM_OFF}"
    return 0
  fi

  POOL_FAIL=$(( POOL_FAIL + 1 ))
  printf '❌ %s%-5s%s %s%5s%s  %s%s\n' \
    "$NM_C" "$tag" "$NM_OFF" "$NM_DIM" "$POOL_SECS" "$NM_OFF" \
    "$label" "${note:+   $NM_DIM($note)$NM_OFF}"

  # The end of the output, not a line guessed at by pattern: whichever manager
  # it is, what went wrong is among the last things it said. Three kinds of
  # noise are dropped first, all of which otherwise push the actual error out
  # of view — yarn follows every failure with ten stack frames from inside its
  # own bundle and a link to its docs, and npm signs off pointing at a logfile
  # that says no more than this does.
  n=0
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    # Cut to the window like the live block, though nothing here will be
    # erased: a wrapped line is only ugly at this point, not corrupting.
    pool_cut "$l" 5
    printf '   %s│ %s%s\n' "$NM_DIM" "$POOL_CUT" "$NM_OFF"
    n=$(( n + 1 ))
  done < <(grep -Eiv '^[[:space:]]+at |complete log of this run|for documentation about this command' \
             "$POOL_TMP/$q.log" 2>/dev/null | tail -n "$POOL_FAIL_LINES")
  [ "$n" -eq 0 ] && printf '   %s│ (no output)%s\n' "$NM_DIM" "$NM_OFF"
  return 0
}

# Collect anything that has finished. The status file is written before the
# job exits, so its presence means done-and-flushed: a job is never reported
# twice and never reported early.
#
# A job can still vanish without writing one — killed from outside, or out of
# memory — and waiting for a file that will never appear is a hang rather than
# an error. So a slot whose process is gone with nothing to show for it is
# taken as failed.
pool_reap() {
  local s q st
  for (( s = 0; s < POOL_MAX; s++ )); do
    q="${POOL_SLOT_Q[$s]:-}"
    [ -n "$q" ] || continue
    if [ -f "$POOL_TMP/$q.rc" ]; then
      st=$(<"$POOL_TMP/$q.rc")
    elif kill -0 "${POOL_SLOT_PID[$s]}" 2>/dev/null; then
      continue
    else
      st=137
      echo "killed before it finished" >> "$POOL_TMP/$q.log"
    fi
    pool_report "$q" "${st:-1}" $(( SECONDS - POOL_SLOT_START[$s] ))
    POOL_SLOT_Q[$s]="" POOL_SLOT_PID[$s]=""
    POOL_ACTIVE=$(( POOL_ACTIVE - 1 ))
  done
}

pool_fill() {
  local s
  for (( s = 0; s < POOL_MAX; s++ )); do
    [ "$POOL_NEXT" -lt "$POOL_N" ] || return 0
    [ -z "${POOL_SLOT_Q[$s]:-}" ] || continue
    pool_launch "$s" "$POOL_NEXT"
    POOL_NEXT=$(( POOL_NEXT + 1 ))
  done
}

pool_draw() {
  [ "$POOL_TTY" -eq 1 ] || return 0
  local s q k frame head l n left
  k="$POOL_PREVIEW"

  # Shrink the preview until the block fits the window. Once it has scrolled,
  # the lines to erase are no longer where counting back up from the cursor
  # says they are, and every frame after that corrupts the screen a bit more.
  while [ "$k" -gt 0 ] \
    && [ $(( POOL_ACTIVE * (k + 1) + 1 )) -gt $(( POOL_HEIGHT - 1 )) ]; do
    k=$(( k - 1 ))
  done

  frame="${POOL_SPIN[$(( POOL_TICK / 2 % 10 ))]}"
  for (( s = 0; s < POOL_MAX; s++ )); do
    q="${POOL_SLOT_Q[$s]:-}"
    [ -n "$q" ] || continue
    nm_color "${POOL_Q_TAG[$q]}"
    pool_secs $(( SECONDS - POOL_SLOT_START[$s] ))
    printf -v head '%s  %-5s %5s  ' "$frame" "${POOL_Q_TAG[$q]}" "$POOL_SECS"
    pool_emit2 "$NM_C" "$head" "${POOL_Q_LABEL[$q]}"
    [ "$k" -gt 0 ] || continue
    # awk truncates and rewrites this file per output line, so a frame can
    # catch it mid-rewrite and show fewer lines. It corrects itself a tenth of
    # a second later, which is cheaper than locking to avoid a flicker.
    n=0
    while [ "$n" -lt "$k" ] && IFS= read -r l; do
      pool_emit "$NM_DIM" "   │ $l"
      n=$(( n + 1 ))
    done < "$POOL_TMP/$q.prev"
  done

  left=$(( POOL_N - POOL_NEXT ))
  [ "$left" -gt 0 ] && pool_emit "$NM_DIM" "   $left waiting"
  return 0
}

# pool_wait  — run the queue to completion. Non-zero if any job failed.
pool_wait() {
  while [ "$POOL_ACTIVE" -gt 0 ] || [ "$POOL_NEXT" -lt "$POOL_N" ]; do
    pool_erase
    pool_reap
    pool_fill
    pool_draw
    POOL_TICK=$(( POOL_TICK + 1 ))
    # A tenth of a second is one sleep per frame — a fork, but the only one in
    # the loop, and it buys a display that reads as live. bash has no builtin
    # wait-for-a-while, and read -t takes whole seconds on the bash that ships
    # with macOS.
    [ "$POOL_ACTIVE" -gt 0 ] && sleep 0.1
  done
  pool_erase
  [ "$POOL_FAIL" -eq 0 ]
}

# Kill each job's whole process group, not just the shell we started: a manager
# spawns children of its own, and those are what would carry on unpacking into
# node_modules after the tool had gone. The fallback to a plain kill is for the
# case where the group no longer exists.
pool_cancel() {
  local s pid
  for (( s = 0; s < ${POOL_MAX:-0}; s++ )); do
    pid="${POOL_SLOT_PID[$s]:-}"
    [ -n "$pid" ] || continue
    kill -TERM -"$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || :
  done
  pool_erase
  [ "${POOL_TTY:-0}" -eq 1 ] && printf '\033[?25h'
  printf '\n%s⚠️  interrupted — %d done, %d still running%s\n' \
    "$NM_YELLOW" "$(( POOL_OK + POOL_FAIL ))" "${POOL_ACTIVE:-0}" "$NM_OFF" >&2
  return 0
}

pool_cleanup() {
  [ "${POOL_TTY:-0}" -eq 1 ] && printf '\033[?25h'
  [ -n "${POOL_TMP:-}" ] && rm -rf -- "$POOL_TMP"
  return 0
}
