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

# is the branch's work in the default branch already
#
# asked of the local branch, not of the upstream: a host deletes the branch
# when an MR lands, so asking the remote first reported every finished
# worktree as gone and prune skipped the lot
# the ancestor test is cheap and catches plain merges
# squash and rebase merges rewrite the commits, so the tip is no ancestor even
# though the work landed - ask whether merging would change anything instead
# conflicts come back as rc 1 and count as not merged, same as an old git
# without --write-tree
gw_is_merged() {
  local branch="$1" default="$2" tree
  git merge-base --is-ancestor "refs/heads/$branch" "$default" 2>/dev/null && return 0
  tree=$(git merge-tree --write-tree "$default" "refs/heads/$branch" 2>/dev/null) || return 1
  tree=${tree%%$'\n'*}
  [ "$tree" = "$(git rev-parse "$default^{tree}" 2>/dev/null)" ]
}

# never pushed is asked first and wins: a worktree made minutes ago has no
# commits of its own, so its tip is still the default branch and the merge
# test would happily call it merged before any work had started
gw_branch_state() {
  local branch="$1" default="$2" upstream
  upstream=$(gw_upstream_of "$branch")
  [ -n "$upstream" ] || { printf 'local'; return; }
  gw_is_merged "$branch" "$default" && { printf 'merged'; return; }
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
  if [ -n "$branch" ]; then
    if git branch -d "$branch" >/dev/null 2>&1; then
      echo "   also deleted branch $branch (merged or fully pushed)"
    elif gw_is_merged "$branch" "$(gw_default_ref)"; then
      # -d also refuses a squashed branch, since its tip is no ancestor of
      # default, so prune would clear the folder and leave the branch for ever
      # -D is safe here only because merging it was just shown to add nothing
      git branch -D "$branch" >/dev/null 2>&1 \
        && echo "   also deleted branch $branch (its work is in the default branch)"
    fi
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
