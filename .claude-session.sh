#!/usr/bin/env bash
# claude-sessions.sh — manage Claude Code sessions that got orphaned by a moved
# or renamed project folder.
#
# Claude Code binds each session to the directory it was started in and stores
# the transcript at:
#     $CLAUDE_CONFIG_DIR/projects/<encoded-cwd>/<session-id>.jsonl
# where <encoded-cwd> is the absolute path with every non-alphanumeric character
# replaced by "-". Move the project and /resume can no longer find it.
#
# Install:   source /path/to/claude-sessions.sh     (add to ~/.bashrc or ~/.zshrc)
# Or run:    ./claude-sessions.sh list|move [args]
#
# Provides:  cc-sessions        list sessions and the folder each is bound to
#            cc-session-move    rebind sessions from an old path to a new one
#
# Works in bash 4+ and zsh. No jq or other dependencies.

# ---------------------------------------------------------------------------
# internal helpers
# ---------------------------------------------------------------------------

_cc_projects_dir() {
    printf '%s/projects' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

# Claude Code's project-directory encoding: non-alphanumerics become "-".
_cc_encode() {
    printf '%s' "$1" | sed 's/[^a-zA-Z0-9]/-/g'
}

# Absolute, ~-expanded, no trailing or duplicate slashes. Does not require the
# directory to exist (the whole point is that it usually doesn't any more).
_cc_abspath() {
    local p="$1"
    case "$p" in "~"|"~/"*) p="$HOME${p#\~}" ;; esac
    case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
    printf '%s' "$p" | sed 's|//*|/|g; s|/$||'
}

# The dash encoding is lossy, so read the real path back out of the transcript.
_cc_extract_cwd() {
    head -n 40 "$1" 2>/dev/null \
        | grep -o '"cwd"[[:space:]]*:[[:space:]]*"[^"]*"' \
        | head -n 1 \
        | sed 's/.*"cwd"[[:space:]]*:[[:space:]]*"//; s/"$//'
}

# Best-effort one-liner: the stored summary, else the first message content.
_cc_extract_preview() {
    local p
    p=$(grep -o '"summary"[[:space:]]*:[[:space:]]*"[^"]*"' "$1" 2>/dev/null | head -n 1 \
        | sed 's/.*"summary"[[:space:]]*:[[:space:]]*"//; s/"$//')
    if [ -z "$p" ]; then
        p=$(head -n 40 "$1" 2>/dev/null \
            | grep -o '"content"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 \
            | sed 's/.*"content"[[:space:]]*:[[:space:]]*"//; s/"$//')
    fi
    printf '%s' "${p:0:100}" | tr '\n\t' '  '
}

_cc_mtime_files() {
    find "$1" -mindepth 2 -maxdepth 2 -name '*.jsonl' -printf '%T@\t%p\n' 2>/dev/null \
        || find "$1" -mindepth 2 -maxdepth 2 -name '*.jsonl' -exec stat -f '%m%t%N' {} + 2>/dev/null
}

_cc_fmt_time() {
    date -d "@${1%.*}" '+%Y-%m-%d %H:%M' 2>/dev/null \
        || date -r "${1%.*}" '+%Y-%m-%d %H:%M' 2>/dev/null
}

_cc_esc_pat()  { printf '%s' "$1" | sed 's/[][\\.*^$|/&]/\\&/g'; }
_cc_esc_repl() { printf '%s' "$1" | sed 's/[\\&|/]/\\&/g'; }

_cc_warn_len() {
    [ ${#1} -le 200 ] && return 0
    echo "WARNING: encoded name for '$2' is ${#1} chars. Claude Code truncates" >&2
    echo "         names over 200 chars and appends a hash of the full path," >&2
    echo "         which this function does not reproduce. Verify by hand." >&2
}

# ---------------------------------------------------------------------------
# cc-sessions — list sessions and their bound project folders
# ---------------------------------------------------------------------------

claude-session-list() {
    local projects_dir only_broken=0 preview=0 filter="" limit=0
    local OPTIND=1 OPTARG opt
    local rows mtime file sid cwd state mark when size count=0

    while getopts ":bpd:l:h" opt; do
        case "$opt" in
            b) only_broken=1 ;;
            p) preview=1 ;;
            d) filter="$OPTARG" ;;
            l) limit="$OPTARG" ;;
            h|*)
                cat <<'EOF'
claude-session-list — list Claude Code sessions and the project folder each is bound to.

  claude-session-list              list everything, newest first
  claude-session-list -b           only sessions whose project folder is gone
  claude-session-list -p           include a short preview of the conversation
  claude-session-list -d PATH      only sessions bound under PATH (prefix match)
  claude-session-list -l N         limit to N results
EOF
                [ "$opt" = h ] && return 0 || return 1
                ;;
        esac
    done

    projects_dir=$(_cc_projects_dir)
    if [ ! -d "$projects_dir" ]; then
        echo "No projects dir at $projects_dir" >&2
        return 1
    fi

    rows=$(_cc_mtime_files "$projects_dir")
    if [ -z "$rows" ]; then
        echo "No sessions found under $projects_dir"
        return 0
    fi

    printf '%-3s %-38s %-17s %8s  %s\n' "OK" "SESSION ID" "LAST ACTIVITY" "SIZE" "PROJECT PATH"

    while IFS=$'\t' read -r mtime file; do
        [ -n "${file:-}" ] || continue

        sid=$(basename "$file" .jsonl)
        cwd=$(_cc_extract_cwd "$file")
        [ -n "$cwd" ] || cwd="?  (encoded: $(basename "$(dirname "$file")"))"

        if [ -d "$cwd" ]; then state=ok; mark=" ✓ "; else state=gone; mark=" ✗ "; fi

        [ "$only_broken" -eq 1 ] && [ "$state" = ok ] && continue
        if [ -n "$filter" ]; then
            case "$cwd" in "$filter"*) ;; *) continue ;; esac
        fi

        when=$(_cc_fmt_time "$mtime")
        size=$(du -h "$file" 2>/dev/null | cut -f1)

        printf '%-3s %-38s %-17s %8s  %s\n' "$mark" "$sid" "$when" "$size" "$cwd"
        [ "$preview" -eq 1 ] && printf '    └ %s\n' "$(_cc_extract_preview "$file")"

        count=$((count + 1))
        [ "$limit" -gt 0 ] && [ "$count" -ge "$limit" ] && break
    done < <(printf '%s\n' "$rows" | sort -rn)

    echo
    echo "✗ = project folder is missing (moved/renamed) — session cannot be resumed."
    echo "  Fix with:    cc-session-move <old-path> <new-path>"
    echo "  Resume with: cd <project> && claude --resume <session-id>"
}

# ---------------------------------------------------------------------------
# cc-session-move — rebind sessions from an old project path to a new one
# ---------------------------------------------------------------------------

claude-session-move() {
    local session="" copy=0 deep=0 dry=0 force=0
    local OPTIND=1 OPTARG opt
    local claude_dir projects_dir old new src_dir dst_dir old_p new_r
    local backup f src dst sid ans
    local -a files
    files=()

    while getopts ":s:cDnfh" opt; do
        case "$opt" in
            s) session="$OPTARG" ;;
            c) copy=1 ;;
            D) deep=1 ;;
            n) dry=1 ;;
            f) force=1 ;;
            h|*)
                cat <<'EOF'
claude-session-move — rebind Claude Code sessions to a moved/renamed project folder.

  claude-session-move [options] OLD_PATH NEW_PATH

It moves the transcripts into the project directory encoded from NEW_PATH and
rewrites the "cwd" field inside each one so Claude Code agrees.

  -s ID    only this session id (default: every session bound to OLD_PATH)
  -c       copy instead of move (leaves the originals in place)
  -D       deep rewrite: replace OLD_PATH everywhere in the transcript, not
           just in "cwd" — also fixes file paths in recorded tool calls
  -n       dry run: print the plan and stop
  -f       skip the confirmation prompt
  -h       this help

  claude-session-move ~/code/old-name ~/code/new-name
  cd ~/code/new-name && claude --resume
EOF
                [ "$opt" = h ] && return 0 || return 1
                ;;
        esac
    done
    shift $((OPTIND - 1))

    if [ $# -ne 2 ]; then
        echo "Usage: claude-session-move [options] OLD_PATH NEW_PATH   (-h for help)" >&2
        return 1
    fi

    claude_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    projects_dir=$(_cc_projects_dir)
    old=$(_cc_abspath "$1")
    new=$(_cc_abspath "$2")

    if [ "$old" = "$new" ]; then
        echo "Old and new paths are identical." >&2
        return 1
    fi

    src_dir="$projects_dir/$(_cc_encode "$old")"
    dst_dir="$projects_dir/$(_cc_encode "$new")"
    _cc_warn_len "$(basename "$src_dir")" "$old"
    _cc_warn_len "$(basename "$dst_dir")" "$new"

    if [ ! -d "$src_dir" ]; then
        echo "No sessions for '$old' (looked in $src_dir)" >&2
        return 1
    fi
    [ -d "$new" ] || echo "Note: '$new' does not exist yet — create it before resuming."

    if [ -n "$session" ]; then
        if [ ! -f "$src_dir/$session.jsonl" ]; then
            echo "No transcript $session.jsonl in $src_dir" >&2
            return 1
        fi
        files=("$src_dir/$session.jsonl")
    else
        while IFS= read -r f; do
            files+=("$f")
        done < <(find "$src_dir" -maxdepth 1 -name '*.jsonl' | sort)
    fi
    if [ ${#files[@]} -eq 0 ]; then
        echo "No .jsonl transcripts in $src_dir" >&2
        return 1
    fi

    echo "Old path : $old"
    echo "New path : $new"
    echo "From     : $src_dir"
    echo "To       : $dst_dir"
    echo "Action   : $([ $copy -eq 1 ] && echo copy || echo move), $([ $deep -eq 1 ] && echo 'deep rewrite' || echo 'cwd rewrite only')"
    echo "Sessions : ${#files[@]}"
    printf '  - %s\n' "${files[@]##*/}"

    if [ $dry -eq 1 ]; then
        echo
        echo "(dry run — nothing changed)"
        return 0
    fi

    if [ $force -eq 0 ]; then
        printf 'Proceed? [y/N] '
        read -r ans
        case "$ans" in
            y|Y|yes|YES) ;;
            *) echo "Aborted."; return 1 ;;
        esac
    fi

    old_p=$(_cc_esc_pat "$old")
    new_r=$(_cc_esc_repl "$new")

    mkdir -p "$dst_dir" || return 1
    backup="$claude_dir/session-move-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup" || return 1

    for src in "${files[@]}"; do
        sid=$(basename "$src" .jsonl)
        dst="$dst_dir/$sid.jsonl"

        cp -p "$src" "$backup/$sid.jsonl" || return 1

        if [ $deep -eq 1 ]; then
            sed "s|$old_p|$new_r|g" "$src" > "$dst.tmp" || return 1
        else
            # matches the exact cwd and any subdirectory of it
            sed "s|\(\"cwd\"[[:space:]]*:[[:space:]]*\"\)$old_p|\1$new_r|g" "$src" > "$dst.tmp" || return 1
        fi
        mv "$dst.tmp" "$dst" || return 1
        touch -r "$src" "$dst" 2>/dev/null

        # sidecar directory some versions keep next to the transcript
        if [ -d "$src_dir/$sid" ]; then
            rm -rf "$dst_dir/$sid"
            if [ $copy -eq 1 ]; then
                cp -R "$src_dir/$sid" "$dst_dir/$sid"
            else
                mv "$src_dir/$sid" "$dst_dir/$sid"
            fi
        fi

        [ $copy -eq 0 ] && rm -f "$src"
        echo "  ✓ $sid"
    done

    # The /resume picker is fed by a per-project index; drop the stale ones so
    # Claude Code rebuilds them. Transcripts themselves are untouched.
    rm -f "$dst_dir/sessions-index.json"
    if [ $copy -eq 0 ]; then
        rm -f "$src_dir/sessions-index.json"
        rmdir "$src_dir" 2>/dev/null
    fi

    echo
    echo "Backups: $backup"
    echo "Now run: cd \"$new\" && claude --resume"
}

# ---------------------------------------------------------------------------
# CLI dispatch when executed rather than sourced
# ---------------------------------------------------------------------------

# Detect "sourced" portably: zsh has no BASH_SOURCE, and $0 == $0 would
# otherwise make sourcing this file run the CLI.
_cc_sourced=0
if [ -n "${ZSH_VERSION:-}" ]; then
    case ":${ZSH_EVAL_CONTEXT:-}:" in *:file:*) _cc_sourced=1 ;; esac
elif [ -n "${BASH_VERSION:-}" ]; then
    [ "${BASH_SOURCE[0]}" != "$0" ] && _cc_sourced=1
fi

if [ "$_cc_sourced" -eq 0 ]; then
    _cc_cmd="${1:-list}"
    [ $# -gt 0 ] && shift
    case "$_cc_cmd" in
        list|ls|sessions) cc-sessions "$@" ;;
        move|mv|rebind)   cc-session-move "$@" ;;
        -h|--help|help)
            echo "Usage: $0 list [opts]        # see cc-sessions -h"
            echo "       $0 move [opts] OLD NEW # see cc-session-move -h"
            ;;
        *) cc-sessions "$_cc_cmd" "$@" ;;
    esac
fi
unset _cc_sourced
