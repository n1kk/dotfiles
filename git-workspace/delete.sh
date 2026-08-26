# summary: remove the worktree you are standing in
# order: 3

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"

cmd_usage() {
  cat <<'EOF'
git-workspace delete — remove the worktree you are currently inside.

  git-workspace delete [-f]

Removes the folder, and the local branch too if it is fully merged (branch
deletion uses "git branch -d", which refuses to drop unmerged work).

Refuses if the worktree has uncommitted changes; -f removes it anyway.

Run from inside the worktree — the main repo is never deleted. Your shell is
left in the main repo, since the folder it was sitting in is gone. Under VS
Code the window is closed too, as it would otherwise linger on a dead folder.
EOF
}

cmd_run() {
  local force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -f|--force) force=1; shift ;;
      *) cmd_usage >&2; die "unknown option: $1" ;;
    esac
  done
  gw_in_repo

  local here main branch
  here=$(git rev-parse --show-toplevel)
  main=$(gw_main_worktree)
  [ "$here" != "$main" ] \
    || die "this is the main repo, not a worktree — use 'git-workspace prune', or run this inside one"

  branch=$(git symbolic-ref --quiet --short HEAD || printf '')
  echo "🗑  $here${branch:+  ($branch)}"

  # Step out before removing, or the shell is left on a cwd that is gone.
  cd "$main" || die "could not enter $main"
  gw_remove_worktree "$here" "$branch" "$force" || exit 1
  gw_close_vscode_window
  echo "   you are now in $main"
}
