typeset -gaU _dotfiles_sourced                    # dirs already sourced this session, so cd can't re-source them

# Fills $dim / $off in the *caller's* scope - both callers declare them local,
# so nothing leaks. Empty unless stdout is a real terminal.
_dotfiles_colors() {
  dim='' off=''
  if [[ -t 1 && -n $TERM && $TERM != dumb ]]; then
    dim=$'\e[2;90m' off=$'\e[0m'                  # 90 = bright black, i.e. grey
  fi
}

dotfiles-load() {
  emulate -L zsh                                  # keep working if a sourced file changes options
  local force=0
  [[ $1 == (-f|--force) ]] && { force=1; shift }  # -f: source again even if already seen
  local start=${${1:-$PWD}:A} home=${HOME:A} dir file   # :A = absolute path, symlinks resolved
  local -aU dirs                                  # -U dedupes, so a dir can't be sourced twice
  local -a files names bins
  local bin
  local dim off
  _dotfiles_colors

  dir=$start
  while true; do
    [[ $dir == $home ]] && break                  # stop at $HOME, it is loaded separately below
    dirs+=($dir)
    [[ $dir == / ]] && break
    dir=${dir:h}                                  # :h = parent directory
  done

  # dirs=(${(Oa)dirs})                            # uncomment: root first, so nearest .dotfiles wins
  for dir in $dirs $home; do                      # $HOME last, so its files are listed on their own line
    files=($dir/.dotfiles/.*.sh(N-.))             # leading dot: only .foo.sh is auto-sourced, plain foo.sh is
    bin=$dir/.dotfiles/bin                        # left for shared code / manual imports.
    [[ -d $bin ]] || bin=''                       # N no-match ok, - follow symlinks, . regular files only
    (( $#files )) || [[ -n $bin ]] || continue
    if (( ! force )) && (( $_dotfiles_sourced[(Ie)$dir] )); then continue; fi   # (Ie) = index of exact match, 0 if absent
    _dotfiles_sourced+=($dir)
    names=(${files:t})                            # :t = basename
    [[ -n $bin ]] && { names+=(bin/); (( $path[(Ie)$bin] )) || bins+=($bin) }   # skip if already on $PATH
    print -r -- "${dim}<${dir/#$home/~}/.dotfiles>${off} ${dim}${(j:, :)names}${off}"
    for file in $files; do source $file; done
  done
  (( $#bins )) && path=($bins $path)              # after the loop, so the nearest .dotfiles/bin wins
}

# List every executable currently reachable through a .dotfiles/bin on $PATH,
# grouped by folder, nearest first. A name also provided by an earlier folder
# (or by anything else on $PATH) is flagged, since only one of them can win.
dotfiles-list-bins() {
  emulate -L zsh
  local bin name
  local -a bins names
  rehash                                          # so $commands matches the current $PATH

  bins=(${(M)path:#*/.dotfiles/bin})              # (M) keeps only the matching entries, in $PATH order
  (( $#bins )) || { echo "No .dotfiles/bin folders on \$PATH."; return 0 }

  for bin in $bins; do
    names=($bin/*(N-*:t))                         # N no-match ok, - follow symlinks, * executable, :t basename
    (( $#names )) || continue
    print -r -- "${bin/#${HOME:A}/~}"
    for name in $names; do
      if [[ $commands[$name] == $bin/$name ]]; then
        print -r -- "  $name"
      else
        print -r -- "  $name (shadowed)"
      fi
    done
  done
}

# use this to run in on path change
# autoload -Uz add-zsh-hook
# add-zsh-hook chpwd dotfiles-load   # also load on cd/pushd/popd/autocd/z
