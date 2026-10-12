# summary: remove worktrees that are done with
# order: 4

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"

cmd_usage() {
  cat <<'EOF'
git-workspace prune — clean up worktrees you are finished with.

  git-workspace prune [--local|--all] [-f] [--no-fetch]

By default removes only worktrees whose branch is in the default branch
already. A deleted remote branch does not stop that being recognised, so the
usual end of a pull request — merged, branch deleted by the host — prunes
without any extra flag. Fetches with --prune first so the remote state is
current.

A squash merge is the exception: it rewrites the work into a commit the branch
is no ancestor of, so nothing is left to prove the work landed and it reports
"gone" rather than "merged". Those need --local, which cannot tell a squashed
branch from an abandoned one.

  --local     also remove worktrees whose upstream is gone from origin —
              squash-merged and abandoned alike — and ones that were never
              pushed. Merged ones still go too.
  --all       remove every worktree, merged or not
  -f          skip the confirmation prompt, and remove even with uncommitted
              changes
  --no-fetch  use cached remote refs instead of fetching

Merged local branches are deleted along with their worktree ("git branch -d",
so unmerged work is never dropped). Prints what it will remove and asks first
unless -f is given.
EOF
}

cmd_run() {
  local mode=merged force=0 fetch=1
  while [ $# -gt 0 ]; do
    case "$1" in
      --local) mode=local; shift ;;
      --all)   mode=all;   shift ;;
      -f|--force) force=1; shift ;;
      --no-fetch) fetch=0; shift ;;
      *) cmd_usage >&2; die "unknown option: $1" ;;
    esac
  done
  gw_in_repo

  if [ "$fetch" -eq 1 ] && git remote | grep -q .; then
    echo "⏳ fetching..."
    git fetch --prune --quiet 2>/dev/null || echo "   (fetch failed, using cached refs)"
  fi

  local default path branch state
  default=$(gw_default_ref)

  local -a paths=() branches=() states=()
  while IFS=$'\t' read -r path branch; do
    [ -n "$path" ] || continue
    if [ -z "$branch" ]; then
      state=detached
    else
      state=$(gw_branch_state "$branch" "$default")
    fi

    case "$mode" in
      merged) [ "$state" = merged ] || continue ;;
      local)  case "$state" in merged|gone|local) ;; *) continue ;; esac ;;
      all)    ;;
    esac

    paths+=("$path"); branches+=("$branch"); states+=("$state")
  done < <(gw_other_worktrees)

  if [ ${#paths[@]} -eq 0 ]; then
    echo "Nothing to prune."
    return 0
  fi

  echo "These worktrees will be removed:"
  local i
  for i in "${!paths[@]}"; do
    printf '  %-34s %s\n' "$(basename -- "${paths[$i]}")" "${states[$i]}"
  done

  if [ "$force" -eq 0 ]; then
    confirm "Remove ${#paths[@]} worktree(s)?" || { echo "Aborted."; return 1; }
  fi

  local here removed=0 failed=0
  here=$(git rev-parse --show-toplevel)
  cd "$(gw_main_worktree)" || die "could not enter the main worktree"

  for i in "${!paths[@]}"; do
    if gw_remove_worktree "${paths[$i]}" "${branches[$i]}" "$force"; then
      removed=$((removed + 1))
      # If we just deleted the folder the caller was standing in, the editor
      # window pointing at it is now dead too.
      [ "${paths[$i]}" = "$here" ] && gw_close_vscode_window
    else
      failed=$((failed + 1))
    fi
  done

  git worktree prune
  if [ "$failed" -gt 0 ]; then
    echo "✅ removed $removed, $failed failed"
  else
    echo "✅ removed $removed"
  fi
  [ "$failed" -eq 0 ]
}
