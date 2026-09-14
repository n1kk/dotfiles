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
# that does not falls through to ordinary file completion. A ":dirs" line in
# the reply asks for directories as well as whatever else came back — without
# it, offering flags and offering paths would be an either/or, and a command
# taking [-n] [DIR] could only ever complete one of the two.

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

  # The tool is asked for the argument it is being asked about, plus what has
  # been typed so far. Everything else — which argument means what, whether a
  # subcommand changes the answer — is the tool's business, not the shell's.
  items=( ${(f)"$(command $tool --complete $(( CURRENT - 1 )) ${words[2,-1]} 2>/dev/null)"} )

  # ":dirs" is a request, not a candidate — pull it out before anything is
  # offered, and narrow the path completion to folders, which is all any of
  # these take. Located and removed by index: quoting the pattern stops
  # (Ie) matching at all, and ${items:#…} inside quotes joins the array
  # before matching, so both of the obvious spellings silently do nothing.
  local dirs=${items[(Ie):dirs]}
  (( dirs )) && items[dirs]=()

  (( $#items )) && _describe -t arguments 'argument' items
  if (( dirs )); then
    _files -/
  elif (( ! $#items )); then
    _files
  fi
}

# Register a tool if it can answer --complete. Two ways to qualify, neither of
# which involves running anything at shell start:
#
#   * a folder of the same name beside bin/ — a routed tool, which gets it
#     from router.sh for free
#   * a "# completion" line in the file — how a plain tool opts in
_dotfiles_register_completions() {
  local bin tool
  local -a marked
  for bin in ${(M)path:#*/.dotfiles/bin}; do
    # One grep for the whole folder, not one per file: this runs on every
    # shell start, and a dozen greps cost about 70ms more than one.
    marked=( ${(f)"$(grep -l '^# completion' $bin/*(N-.) 2>/dev/null)"} )
    for tool in $bin/*(N-*:t); do
      if [[ -d ${bin:h}/$tool || ${marked[(Ie)$bin/$tool]} -gt 0 ]]; then
        compdef _dotfiles_router $tool
      fi
    done
  done
}
_dotfiles_register_completions
