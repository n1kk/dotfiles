# summary: show worktrees, upstreams and merge state
# order: 2

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"

cmd_usage() {
  cat <<'EOF'
git-workspace list — show every worktree and where its branch stands.

  git-workspace list

Columns: folder, branch, upstream, state. State is one of

  merged   the work is in the default branch, by merge, squash or rebase, and
           whether or not the remote branch still exists - safe to prune
  open     pushed, and not in the default branch yet
  gone     the upstream was deleted but the work is not in the default
           branch, so it was abandoned rather than merged
  local    never pushed, and not in the default branch

Merged covers more than a fast-forward: a branch counts as merged when merging
it into the default branch would change nothing, which is what a squashed or
rebased MR leaves behind.

Remote state comes from your cached refs, so run "git fetch --prune" first
if you want it current, or use "git-workspace prune", which fetches itself.
EOF
}

cmd_run() {
  [ $# -eq 0 ] || { cmd_usage >&2; die "list takes no arguments"; }
  gw_in_repo

  local default rows=0 path branch state upstream
  default=$(gw_default_ref)

  echo "main: $(gw_main_worktree)   default branch: $default"
  echo

  while IFS=$'\t' read -r path branch; do
    [ -n "$path" ] || continue
    if [ "$rows" -eq 0 ]; then
      printf '%-34s %-24s %-26s %s\n' FOLDER BRANCH UPSTREAM STATE
    fi
    rows=$((rows + 1))

    if [ -z "$branch" ]; then
      printf '%-34s %-24s %-26s %s\n' "$(basename -- "$path")" "(detached)" "-" "-"
      continue
    fi

    upstream=$(gw_upstream_of "$branch")
    state=$(gw_branch_state "$branch" "$default")
    printf '%-34s %-24s %-26s %s\n' \
      "$(basename -- "$path")" "$branch" "${upstream:--}" "$state"
  done < <(gw_other_worktrees)

  [ "$rows" -eq 0 ] && echo "No worktrees yet — create one with: git-workspace new BRANCH"
  return 0
}
