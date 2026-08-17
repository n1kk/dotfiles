load-dotfiles() {
  emulate -L zsh                                  # keep working if a sourced file changes options
  local start=${${1:-$PWD}:A} dir file            # :A = absolute path, symlinks resolved
  local -aU dirs files                            # -U dedupes, so $HOME can't be sourced twice

  dir=$start
  while true; do
    dirs+=($dir)
    [[ $dir == / ]] && break
    dir=${dir:h}                                  # :h = parent directory
  done
  [[ $start != ${HOME:A}(|/*) ]] && dirs+=(${HOME:A})   # (|/*) = $HOME itself, or anything under it

  # dirs=(${(Oa)dirs})                            # uncomment: root first, so nearest .dotfiles wins
  for dir in $dirs; do files+=($dir/.dotfiles/*.sh(N-.D)); done   # N no-match ok, - follow symlinks, . files only, D include dotted names
  for file in $files; do
    echo "Sourcing: $file"
    source $file
  done
}
