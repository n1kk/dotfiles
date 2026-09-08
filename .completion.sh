# Tab completion for the routed tools in ./bin.
#
# One completion function serves all of them. It asks the tool what it can do
# rather than hardcoding anything, so a new subcommand — or a new routed tool
# — is completable the moment it exists, with no change here:
#
#   <tool> --complete-commands            name:summary per line
#   <tool> --complete-args <cmd> <n>      candidates for the nth argument
#
# A command file completes its own arguments by defining cmd_complete; one
# that does not falls through to ordinary file completion.

# compinit is not cheap: ~0.2s, or 0.31s the first time when it rebuilds the
# dump. -C skips the per-directory security audit and reuses the cached dump,
# which brings it to ~0.01s. Rebuild by hand after installing new completions:
#     rm -f ~/.zcompdump && compinit
autoload -Uz compinit
if [[ -n ~/.zcompdump(#qN.mh-24) ]]; then
  compinit -C            # dump is under a day old: trust it
else
  compinit               # rebuild, and audit, once a day
fi

_dotfiles_router() {
  local tool=${words[1]:t}
  local -a items

  if (( CURRENT == 2 )); then
    items=( ${(f)"$(command $tool --complete-commands 2>/dev/null)"} )
    (( $#items )) || return 1
    _describe -t commands 'command' items
    return
  fi

  # Everything after the subcommand is positional as far as the tool is
  # concerned; the tool decides whether it has anything to offer.
  items=( ${(f)"$(command $tool --complete-args ${words[2]} $(( CURRENT - 2 )) 2>/dev/null)"} )
  if (( $#items )); then
    _describe -t arguments 'argument' items
  else
    _files
  fi
}

# Register every routed tool: an executable in a .dotfiles/bin with a folder of
# the same name beside it. Same rule the router uses to find its commands, so
# the two can never drift apart.
_dotfiles_register_completions() {
  local bin tool
  for bin in ${(M)path:#*/.dotfiles/bin}; do
    for tool in $bin/*(N-*:t); do
      [[ -d ${bin:h}/$tool ]] && compdef _dotfiles_router $tool
    done
  done
}
_dotfiles_register_completions
