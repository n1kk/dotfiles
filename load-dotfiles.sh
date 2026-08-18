typeset -gaU _dotfiles_sourced                    # dirs already sourced this session, so cd can't re-source them

load-dotfiles() {
  emulate -L zsh                                  # keep working if a sourced file changes options
  local force=0
  [[ $1 == (-f|--force) ]] && { force=1; shift }  # -f: source again even if already seen
  local start=${${1:-$PWD}:A} home=${HOME:A} dir file   # :A = absolute path, symlinks resolved
  local -aU dirs                                  # -U dedupes, so a dir can't be sourced twice
  local -a files names
  local dim='' off=''
  if [[ -t 1 && -n $TERM && $TERM != dumb ]]; then   # colorize only when stdout is a real terminal
    dim=$'\e[2;90m' off=$'\e[0m'    # 90 = bright black, i.e. grey
  fi

  dir=$start
  while true; do
    [[ $dir == $home ]] && break                  # stop at $HOME, it is loaded separately below
    dirs+=($dir)
    [[ $dir == / ]] && break
    dir=${dir:h}                                  # :h = parent directory
  done

  # dirs=(${(Oa)dirs})                            # uncomment: root first, so nearest .dotfiles wins
  for dir in $dirs $home; do                      # $HOME last, so its files are listed on their own line
    files=($dir/.dotfiles/*.sh(N-.D))             # N no-match ok, - follow symlinks, . files only, D include dotted names
    (( $#files )) || continue
    if (( ! force )) && (( $_dotfiles_sourced[(Ie)$dir] )); then continue; fi   # (Ie) = index of exact match, 0 if absent
    _dotfiles_sourced+=($dir)
    names=(${files:t})                            # :t = basename
    print -r -- "${dim}<${dir/#$home/~}/.dotfiles>${off} ${dim}${(j:, :)names}${off}"
    for file in $files; do source $file; done
  done
}

# use this to run in on path change
# autoload -Uz add-zsh-hook
# add-zsh-hook chpwd load-dotfiles   # also load on cd/pushd/popd/autocd/z
