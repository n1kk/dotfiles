# Shared helpers for the git-workspace subcommands.
#
# The leading "_" marks this as shared code rather than a command, so the
# router ignores it. Subcommands source it themselves; it pulls in lib.sh in
# turn, which is where die/need/confirm come from.

# Include guard: several subcommands may pull this in, directly or indirectly.
[ -n "${GW_COMMON_LOADED:-}" ] && return 0
GW_COMMON_LOADED=1

# git-workspace/_common.sh -> .. is the dotfiles root
# shellcheck source=/dev/null
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

need git

# Folder-safe version of a branch name: feature/log_in-2 -> feature-log-in-2
gw_slugify() {
  printf '%s' "$1" | sed 's/[^A-Za-z0-9]\{1,\}/-/g; s/^-*//; s/-*$//'
}

gw_in_repo() {
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "not inside a git repository"
}

# The main worktree is always the first entry git reports.
gw_main_worktree() {
  git worktree list --porcelain | awk '/^worktree /{print substr($0,10); exit}'
}

# Where a branch's worktree goes: sibling of the main repo, named after it.
gw_path_for() {
  local main parent
  main=$(gw_main_worktree)
  parent=$(dirname -- "$main")
  printf '%s/%s_%s' "$parent" "$(basename -- "$main")" "$(gw_slugify "$1")"
}

# origin/HEAD if set, else origin/main, else origin/master, else local
# main/master, else whatever HEAD is on.
gw_default_ref() {
  local ref
  ref=$(git symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null) \
    && { printf '%s' "${ref#refs/remotes/}"; return; }
  for ref in origin/main origin/master; do
    git show-ref --verify --quiet "refs/remotes/$ref" && { printf '%s' "$ref"; return; }
  done
  for ref in main master; do
    git show-ref --verify --quiet "refs/heads/$ref" && { printf '%s' "$ref"; return; }
  done
  git rev-parse --abbrev-ref HEAD
}

# Are we standing in a linked worktree rather than the main checkout?
gw_in_worktree() {
  local here
  here=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [ -n "$here" ] && [ "$here" != "$(gw_main_worktree)" ]
}

# Where a new branch should start when no source was given. Branching off the
# worktree you are standing in keeps its work, which is almost always what you
# want when spinning a second branch out of one in progress. Falls back to the
# default branch from the main checkout, or from a detached worktree.
gw_default_source() {
  local branch
  if gw_in_worktree; then
    branch=$(git symbolic-ref --quiet --short HEAD 2>/dev/null)
    [ -n "$branch" ] && { printf '%s' "$branch"; return; }
  fi
  gw_default_ref
}

# Emits "<path>\t<branch>" for every worktree except the main one. Detached
# worktrees come through with an empty branch.
gw_other_worktrees() {
  local main path branch line
  main=$(gw_main_worktree)
  path=""; branch=""
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) path="${line#worktree }" ;;
      "branch "*)   branch="${line#branch }"; branch="${branch#refs/heads/}" ;;
      "")
        [ -n "$path" ] && [ "$path" != "$main" ] && printf '%s\t%s\n' "$path" "$branch"
        path=""; branch=""
        ;;
    esac
  done < <(git worktree list --porcelain; echo)
}

# The upstream a branch is configured to track, empty if none. for-each-ref,
# not "rev-parse @{upstream}" — rev-parse echoes the unresolved literal when
# the remote branch has been deleted, which is exactly the case we care about.
gw_upstream_of() {
  git for-each-ref --format='%(upstream:short)' "refs/heads/$1" 2>/dev/null
}

# merged | open | gone | local
#
# Merged is asked first, of the local branch, because it is a question about
# where the work ended up and not about the remote. Asking the upstream ref
# first meant that the moment a host deleted the branch behind a landed PR —
# which is the normal end of one — the ref lookup failed, "gone" returned
# early, and mergedness was never tested at all. Every finished worktree then
# reported gone, and prune, which takes only merged ones by default, found
# nothing to do.
#
# A squash merge still lands here as gone: it rewrites the work into a commit
# the branch is no ancestor of, so there is nothing left to prove it by. That
# is what --local is for.
gw_branch_state() {
  local branch="$1" default="$2" upstream
  if git merge-base --is-ancestor "refs/heads/$branch" "$default" 2>/dev/null; then
    printf 'merged'; return
  fi
  upstream=$(gw_upstream_of "$branch")
  [ -n "$upstream" ] || { printf 'local'; return; }
  git show-ref --verify --quiet "refs/remotes/$upstream" || { printf 'gone'; return; }
  printf 'open'
}

# gw_remove_worktree <path> <branch> <force>
gw_remove_worktree() {
  local path="$1" branch="$2" force="$3" args=()
  [ "$force" -eq 1 ] && args=(--force)
  git worktree remove "${args[@]+"${args[@]}"}" "$path" 2>/dev/null || {
    echo "❌ could not remove $path (uncommitted changes? re-run with -f)" >&2
    return 1
  }
  echo "🗑  removed $(basename -- "$path")"
  # -d refuses unless the branch is merged into HEAD, or fully pushed to its
  # upstream. Either way nothing unreachable is dropped, and a branch that
  # still holds unpushed work simply survives.
  if [ -n "$branch" ] && git branch -d "$branch" >/dev/null 2>&1; then
    echo "   also deleted branch $branch (merged or fully pushed)"
  fi
  return 0
}

# VS Code keeps the deleted folder open on a dead window. There is no CLI for
# closing a window, so this drives the menu shortcut, and gives up quietly if
# accessibility permission was never granted.
gw_close_vscode_window() {
  [ "${TERM_PROGRAM:-}" = vscode ] || return 0
  command -v osascript >/dev/null 2>&1 || return 0
  echo "   closing the VS Code window"
  osascript -e 'tell application "System Events" to tell process "Code" to keystroke "w" using {command down, shift down}' \
    >/dev/null 2>&1 \
    || echo "   (could not close it automatically — close the window by hand)"
}
