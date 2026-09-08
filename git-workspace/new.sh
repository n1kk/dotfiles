# summary: create a worktree for a branch
# order: 1

# shellcheck source=/dev/null
. "$(dirname -- "${BASH_SOURCE[0]}")/_common.sh"

cmd_usage() {
  cat <<'EOF'
git-workspace new — create a worktree folder for a branch.

  git-workspace new BRANCH [SOURCE]

The folder is created next to the main repo, named after it plus a slug of
the branch: a repo at ~/code/my-repo with branch feature/login gives
~/code/my-repo_feature-login.

  BRANCH   checked out if it already exists locally or on origin, otherwise
           created fresh
  SOURCE   starting point for a new branch. Defaults to the branch of the
           worktree you are standing in, so spinning a second branch out of
           one in progress keeps its work; from the main checkout it is the
           repo's default branch (origin/HEAD, origin/main, origin/master).
           The new folder is always placed beside the main repo, whichever
           worktree you run this from.

Once the worktree exists, local files are copied in, dependencies installed
and the folder opened. Each step is driven by an environment variable, so
export these from a dotfile (a subcommand runs in its own process, so they
must be exported, not merely set):

  GW_COPY_GLOBS  semicolon-separated globs of files to copy in from the
                 main repo — the ignored things the app actually needs, like
                 env files. Default: "**/*.local;**/*.local.*"
                 Matched with git's :(glob) pathspec over ignored files, so **
                 spans directories and dotfiles are matched. Files inside a
                 wholly-ignored folder are skipped. Set empty to copy nothing.

                 Separately, any ignored folder holding a .gitignore of
                 "**/*" is brought across whole — that marker is what
                 separates local state worth keeping (generated code, local
                 config) from rebuildable output like node_modules and build/.
                 Such a folder is symlinked when the repo's ignore rules also
                 match a symlink, so edits persist in the main repo and
                 outlive the branch; otherwise it is copied. Note that a rule
                 written "<dir>/" matches only a real directory, so writing it
                 as "<dir>" is what buys you the link.

  GW_POST_CMD    command to run inside the new worktree. Unset means: work
                 out the package manager from the lockfile and install —
                 pnpm-lock.yaml, then yarn.lock, then npm for anything else
                 with a package.json. Set empty to run nothing.

  GW_OPEN        1 (default) opens the new folder in your editor, 0 does not
  GW_OPEN_CMD    what to open it with. Default: "code"

  git-workspace new feature/login
  git-workspace new hotfix/crash origin/release-2
  GW_OPEN=0 GW_POST_CMD= git-workspace new spike/idea
EOF
}

# Directories git ignores wholesale, one per line with a trailing slash. Used
# to copy the ones worth copying, and to stay out of the ones that are not.
gw_ignored_dirs() {
  ( cd "$1" && git ls-files -o -i --exclude-standard --directory ) | grep '/$'
}

# Pass 1 — individual files the app needs but git does not carry: env files,
# generated config.
#
# Matching is done by git's :(glob) pathspec, not the shell. Shell globbing
# gets this wrong twice over: ** is inert without `shopt -s globstar` (and
# /bin/bash is 3.2, which has no globstar at all), and a leading dot is not
# matched by * without `shopt -s dotglob`, so .env.local would be missed.
# git's pathspec has gitignore's ** semantics and no dotfile blind spot.
gw_copy_globs() {
  local main="$1" dest="$2"
  local patterns="${GW_COPY_GLOBS-**/*.local;**/*.local.*}"
  [ -n "$patterns" ] || return 0

  local ignored_dirs pattern rel d skip
  ignored_dirs=$(gw_ignored_dirs "$main")

  while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    while IFS= read -r rel; do
      [ -n "$rel" ] || continue

      # Never reach inside a wholly-ignored directory — node_modules and build
      # caches are ignored for good reason. Pass 2 picks up the ones that do
      # deserve copying.
      skip=0
      while IFS= read -r d; do
        [ -n "$d" ] || continue
        case "$rel" in "$d"*) skip=1; break ;; esac
      done <<EOF
$ignored_dirs
EOF
      [ "$skip" -eq 1 ] && continue

      [ -e "$dest/$rel" ] && continue
      mkdir -p "$dest/$(dirname -- "$rel")"
      cp -p "$main/$rel" "$dest/$rel" 2>/dev/null \
        && echo "   copied $rel" \
        || echo "   ⚠️  could not copy $rel"
    done < <( cd "$main" && git ls-files -o -i --exclude-standard -- ":(glob)$pattern" )
  done <<EOF
$(printf '%s' "$patterns" | tr ';' '\n')
EOF
}

# Pass 2 — whole folders that carry their own .gitignore of "**/*". That
# marker is what distinguishes deliberately self-contained local state
# (generated code, local config) from output you can rebuild: node_modules and
# build/ are ignored too, but carry no such file, so they are left behind.
#
# A symlink is preferred: edits then land in the main repo and outlive the
# branch, instead of dying with the worktree. It is only safe when the repo's
# own ignore rules match the link itself — git sees a symlink as a file, so a
# rule written "<dir>/" matches the real folder but never the link, and the
# link's inner .gitignore is unreachable because git refuses to follow it.
# Instead of guessing at the pattern, make the link and ask git; if it would
# show up as untracked, fall back to copying.
gw_share_ignored_dirs() {
  local main="$1" dest="$2" d
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    d="${d%/}"
    [ -f "$main/$d/.gitignore" ] || continue
    grep -q '\*\*/\*' "$main/$d/.gitignore" 2>/dev/null || continue
    if [ -e "$dest/$d" ] || [ -L "$dest/$d" ]; then
      echo "   skipped $d/ (already in the worktree)"
      continue
    fi
    mkdir -p "$(dirname -- "$dest/$d")"

    if ln -s "$main/$d" "$dest/$d" 2>/dev/null \
       && ( cd "$dest" && git check-ignore -q "$d" 2>/dev/null ); then
      echo "   linked $d/ → $main/$d (edits persist in the main repo)"
      continue
    fi

    # Only ever remove the link, never what it points at.
    [ -L "$dest/$d" ] && rm -f -- "$dest/$d"
    cp -R -p "$main/$d" "$dest/$d" 2>/dev/null \
      && echo "   copied $d/ (a symlink here would show as untracked)" \
      || echo "   ⚠️  could not copy $d/"
  done < <( gw_ignored_dirs "$main" )
}

# pnpm, then yarn, then npm — the first lockfile found wins.
gw_install_cmd() {
  local dest="$1"
  [ -f "$dest/package.json" ] || return 0
  if   [ -f "$dest/pnpm-lock.yaml" ]; then printf 'pnpm install'
  elif [ -f "$dest/yarn.lock" ];      then printf 'yarn install'
  else                                     printf 'npm install'
  fi
}

gw_post_cmd() {
  local dest="$1" cmd
  # Set-but-empty means "run nothing", which is why this tests whether the
  # variable is set rather than whether it is non-empty.
  if [ "${GW_POST_CMD+set}" = set ]; then
    cmd="$GW_POST_CMD"
  else
    cmd=$(gw_install_cmd "$dest")
  fi
  [ -n "$cmd" ] || return 0

  echo "   running: $cmd"
  ( cd "$dest" && eval "$cmd" ) \
    || echo "   ⚠️  '$cmd' failed — the worktree is fine, finish the install by hand"
}

# The npm/pnpm/yarn wrappers in .node_modules_ignore.sh normally do this, but
# they are shell functions and this runs in its own process, which inherits
# exported variables and nothing else — so mark the freshly installed
# node_modules here. Sweeps nested ones too. Called by path rather than via
# PATH, so it works however git-workspace was invoked.
gw_ignore_node_modules() {
  local dest="$1" tool out
  tool="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../bin" && pwd)/node-modules"
  [ -x "$tool" ] || return 0

  out=$("$tool" ignore "$dest" 2>&1) || true
  case "$out" in
    *"No node_modules directories found"*) return 0 ;;
  esac
  printf '%s\n' "$out" | grep -v '^🔍' | sed 's/^/   /'
}

gw_open_editor() {
  local dest="$1" cmd="${GW_OPEN_CMD:-code}"
  [ "${GW_OPEN:-1}" = 0 ] && return 0
  command -v "${cmd%% *}" >/dev/null 2>&1 || {
    echo "   (not opening: '${cmd%% *}' is not on PATH)"
    return 0
  }
  echo "   opening in ${cmd%% *}"
  # shellcheck disable=SC2086
  $cmd "$dest" >/dev/null 2>&1 || echo "   ⚠️  could not open $dest"
}

# Both arguments are branches: the first is often new, but checking out an
# existing one is just as common, and SOURCE is always an existing ref.
cmd_complete() {
  case "$1" in
    1|2) git for-each-ref --format='%(refname:short)' refs/heads refs/remotes 2>/dev/null ;;
  esac
}

cmd_run() {
  local branch="${1:-}" source="${2:-}"
  [ -n "$branch" ] || { cmd_usage >&2; die "BRANCH is required"; }
  [ $# -le 2 ] || { cmd_usage >&2; die "too many arguments"; }
  gw_in_repo

  local path main
  path=$(gw_path_for "$branch")
  main=$(gw_main_worktree)
  [ -e "$path" ] && die "'$path' already exists"

  if git show-ref --verify --quiet "refs/heads/$branch"; then
    echo "🌱 $branch (existing local branch) → $path"
    git worktree add "$path" "$branch" || die "❌ could not create worktree"
  elif git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    echo "🌱 $branch (tracking origin/$branch) → $path"
    git worktree add --track -b "$branch" "$path" "origin/$branch" \
      || die "❌ could not create worktree"
  else
    [ -n "$source" ] || source=$(gw_default_source)
    git rev-parse --verify --quiet "$source" >/dev/null \
      || die "source '$source' does not exist"
    echo "🌱 $branch (new, from $source) → $path"
    # --no-track: branching off origin/main would otherwise inherit it as the
    # upstream, and the new branch would report as already merged.
    git worktree add --no-track -b "$branch" "$path" "$source" \
      || die "❌ could not create worktree"
  fi

  gw_share_ignored_dirs "$main" "$path"
  gw_copy_globs "$main" "$path"
  gw_post_cmd "$path"
  gw_ignore_node_modules "$path"
  gw_open_editor "$path"

  echo "✅ $path"
  echo "   cd $path"
}
