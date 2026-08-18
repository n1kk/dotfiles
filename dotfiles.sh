typeset -gaU _dotfiles_sourced                    # dirs already sourced this session, so cd can't re-source them

zmodload zsh/datetime                             # $EPOCHREALTIME: float seconds, no fork per file
: ${DOTFILES_TIME_FMT:=%.2f}                      # how each file's source time is printed, in seconds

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
  local bin t0 dt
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
    names=()
    for file in $files; do                        # source first, so each entry can carry its own timing
      t0=$EPOCHREALTIME
      source $file
      printf -v dt $DOTFILES_TIME_FMT $(( EPOCHREALTIME - t0 ))   # -v: assign, no subshell
      names+=("${file:t} ($dt)")
    done
    [[ -n $bin ]] && { names+=(bin/); (( $path[(Ie)$bin] )) || bins+=($bin) }   # skip if already on $PATH
    print -r -- "${dim}<${dir/#$home/~}/.dotfiles>${off} ${dim}${(j:, :)names}${off}"
  done
  (( $#bins )) && path=($bins $path)              # after the loop, so the nearest .dotfiles/bin wins
}

# List every executable currently reachable through a .dotfiles/bin on $PATH,
# grouped by folder, nearest first. Two things get flagged: a name also
# provided by an earlier folder (or anything else on $PATH), since only one of
# them can win, and a script that is missing its +x bit, since $PATH skips it.
dotfiles-list-bins() {
  emulate -L zsh
  local bin file name first
  local -a bins files out
  rehash                                          # so $commands matches the current $PATH

  bins=(${(M)path:#*/.dotfiles/bin})              # (M) keeps only the matching entries, in $PATH order
  (( $#bins )) || { echo "No .dotfiles/bin folders on \$PATH."; return 0 }

  for bin in $bins; do
    files=($bin/*(N-.))                           # N no-match ok, - follow symlinks, . regular files only
    out=()
    for file in $files; do
      name=${file:t}
      if [[ ! -x $file ]]; then
        # Only complain about things clearly meant to be run - a README or a
        # sourced helper sitting in bin/ is not a broken script. `read < file`
        # is a builtin redirect, so this costs no fork.
        first=''
        read -r first < $file 2>/dev/null
        [[ $first == '#!'* ]] && out+=("  $name (not executable)")
      elif [[ $commands[$name] == $file ]]; then
        out+=("  $name")
      else
        out+=("  $name (shadowed)")
      fi
    done
    (( $#out )) || continue                       # skip a folder with nothing worth listing
    print -r -- "${bin/#${HOME:A}/~}"
    print -rl -- $out
  done
}

# use this to run in on path change
# autoload -Uz add-zsh-hook
# add-zsh-hook chpwd dotfiles-load   # also load on cd/pushd/popd/autocd/z
