zmodload zsh/datetime     # $EPOCHREALTIME: float seconds, and no fork per prompt
zmodload zsh/net/socket   # zsocket, for p_ssh_agent
zmodload zsh/system       # sysread, for p_ssh_agent
typeset -F SECONDS        # sub-second $SECONDS. Counts from shell start no matter
                          # where this runs, so the first prompt can report real
                          # startup - including .zshenv and everything in .zshrc
                          # sourced before this file. Set p_time_took_timer
                          # yourself if you want to time from some other point.
typeset -g p_node_v_key="" p_node_v_cache=""
typeset -g p_pkg_v_key=""  p_pkg_v_cache=""

$var() { echo "${!1}"; }
$truthy() { [[ "${!1,,}" =~ ^(1|true)$ ]]; }
$join() { local IFS="$1"; shift; echo "$*"; }
$filter() { for a in "$@"; do [[ -n "$a" ]] && echo "$a"; done; }

P_GIT_BRANCH_COLOR="magenta"
P_GIT_BRANCH_SYMBOL="󰘬 "
P_GIT_STAGED_FILES_COLOR="green"
P_GIT_STAGED_FILES_SYMBOL=" "
P_GIT_UNSTAGED_FILES_COLOR="blue"
P_GIT_UNSTAGED_FILES_SYMBOL=" "
P_GIT_UNTRACKED_FILES_COLOR="red"
P_GIT_UNTRACKED_FILES_SYMBOL=" "
P_GIT_WORKTREE_COLOR="$P_GIT_BRANCH_COLOR"   # its own setting, same as the branch for now
P_GIT_WORKTREE_SYMBOL=""                     # e.g. " " or "󰙅 " if you want an icon
P_PATH_COLOR="cyan"
P_PATH_SYMBOL=" "
# The sub-path on the input line gets its own blue, distinct from the path
# above so the two read as related but not the same field. 256-colour
# terminals get a proper azure; anything else falls back to plain blue, since
# %F{39} on an 8-colour terminal emits nonsense rather than degrading.
# Other shades worth trying: 33 deeper, 67 muted, 75/111 lighter, 45 toward cyan.
if [[ $TERM == *256color* || $TERM == *direct* || -n $COLORTERM ]]; then
  P_GIT_SUBNAV_COLOR="39"
else
  P_GIT_SUBNAV_COLOR="blue"
fi
P_CARET_SYMBOL=""
P_SHOW_USER=0
P_USER_SYMBOL=" "
P_SHOW_HOST=0
P_HOST_SYMBOL=" "
P_NODE_SYMBOL="󰎙"
P_NPM_SYMBOL=" "
P_PNPM_SYMBOL=" "
P_YARN_SYMBOL=" "
P_SSH_AGENT_SYMBOL=" "
P_SSH_AGENT_COLOR="yellow"
P_TIME_TOOK_SYMBOL="󱦟 " # 󱦠 󰔛 󱦟
# P_TIME_TOOK_SYMBOL="" # 󱦠 󰔛 󱦟
P_TIME_TOOK_COLOR="242"    # grey; 8 or 240-245 depending on how dim you want it
P_EXIT_OK_SYMBOL="✓ "      # swap for a nerd glyph if you prefer:
P_EXIT_OK_COLOR="green"
P_EXIT_ERR_SYMBOL="✗ "     #
P_EXIT_ERR_COLOR="red"
P_NEW_LINE_CHAR=$'\n'
P_GIT_SUBNAV=1  # in a repo, show the repo folder as the path and put the part
                # below it on the input line. 0 keeps the whole path up top
P_WRAP=1        # 0 disables wrapping; the middle line then always stays one line
P_WRAP_AT=0     # 0 measures against the terminal width, or set a fixed column count

autoload -Uz vcs_info
# Registered through add-zsh-hook rather than defined as precmd/preexec
# directly: those are plain functions, so whoever is sourced last silently
# wins. Hooks append to $precmd_functions instead, so this file coexists with
# anything else that wants the same hook, and where it sits in .zshrc stops
# mattering. add-zsh-hook ignores a name it has already registered, so
# re-sourcing this file is harmless.
autoload -Uz add-zsh-hook
zstyle ':vcs_info:*' check-for-changes true
zstyle ':vcs_info:git:*' stagedstr "%F{${P_GIT_STAGED_FILES_COLOR}}${P_GIT_STAGED_FILES_SYMBOL}%f"
zstyle ':vcs_info:git:*' unstagedstr "%F{${P_GIT_UNSTAGED_FILES_COLOR}}${P_GIT_UNSTAGED_FILES_SYMBOL}%f"
zstyle ':vcs_info:git:*' formats "%F{${P_GIT_BRANCH_COLOR}}${P_GIT_BRANCH_SYMBOL}%b %f%c%u%m"
zstyle ':vcs_info:git*+set-message:*' hooks git-untracked
zstyle ':vcs_info:git:*' actionformats "%F{${P_GIT_BRANCH_COLOR}}${P_GIT_BRANCH_SYMBOL}%b%f %F{red}|%a%f %c%u" "%F{yellow}%m%f"

+vi-git-untracked() {
  if [[ $(git rev-parse --is-inside-work-tree 2> /dev/null) == 'true' ]] && \
     git status --porcelain | grep -m 1 '^??' &>/dev/null
  then
    hook_com[misc]="%F{${P_GIT_UNTRACKED_FILES_COLOR}}${P_GIT_UNTRACKED_FILES_SYMBOL}%f"
  fi
}

# https://zsh.sourceforge.io/Doc/Release/Prompt-Expansion.html

# Single line prompt, set to 1 to enable
# or type P_SINGLELINE=1 in terminal to enable for this session only
export P_SINGLELINE=0

p_preexec() {
  p_time_took_start
}

p_precmd() {
  # Stop the clock before anything else in here runs: vcs_info shells out to
  # git, and whatever precmd spends is not part of the command you just ran.
  p_time_took_end

  vcs_info

  SEP="$P_NEW_LINE_CHAR"
  if [[ $P_SINGLELINE -ne 0 ]]; then SEP=""; fi
  # Inside a repo the path stops at the repo folder and everything below it
  # moves down to the input line: the top line stays a stable "which project am
  # I in", and the part that changes as you move around sits where you type.
  # Must come before P_INPUT_CHAR, which embeds P_SUBPATH — computing it after
  # would leave the input line one directory behind.
  p_git_worktree                          # sets P_GIT_WT and P_GIT_ROOT
  P_SSH_AGENT=""
  [[ -n $P_GIT_ROOT ]] && p_ssh_agent
  P_SUBPATH=""
  if [[ $P_GIT_SUBNAV -ne 0 && -n $P_GIT_ROOT ]]; then
    local root_disp=${P_GIT_ROOT/#${HOME:A}/\~}
    # A literal path, unlike %~, so any % in it has to be escaped or prompt
    # expansion would read it as an escape of its own.
    P_PATH="%F{${P_PATH_COLOR}}${P_PATH_SYMBOL}${root_disp//\%/%%}%f"
    [[ $PWD != $P_GIT_ROOT ]] && P_SUBPATH=${PWD#$P_GIT_ROOT/}
  else
    P_PATH="%F{${P_PATH_COLOR}}${P_PATH_SYMBOL}%~%f"
  fi

  # Always show the exit code: green check + 0 on success, red cross + the code
  # otherwise. %(?...) is resolved at render time, so it still sees the real
  # exit status even though vcs_info has run since.
  P_EXITCODE="%(?.%F{${P_EXIT_OK_COLOR}}${P_EXIT_OK_SYMBOL}0%f.%F{${P_EXIT_ERR_COLOR}}${P_EXIT_ERR_SYMBOL}%?%f)"
  # red input char and username for priviledged mode as a warning
  # Built up first rather than inline: a ${VAR:+…} whose replacement contains
  # %F{…} nests braces inside the expansion, and zsh matches the wrong one.
  local sub_disp=""
  [[ -n $P_SUBPATH ]] && sub_disp="%F{${P_GIT_SUBNAV_COLOR}}${P_SUBPATH//\%/%%}%f "
  P_INPUT_CHAR="${SEP}${sub_disp}%(!.%F{red}#%f.${P_CARET_SYMBOL} )"
  
  if [[ $P_SHOW_USER -ne 0 ]]; then 
    P_USER="%F{%(!.red.green)}${P_USER_SYMBOL}%n%f"; 
  fi

  if [[ $P_SHOW_HOST -ne 0 ]]; then 
    P_HOST="%F{blue} ${P_HOST_SYMBOL} %m%f"
  fi
  
  P_GIT="${vcs_info_msg_0_}"

  # Only a JS project cares about these, and skipping them elsewhere also skips
  # the node/npm calls behind them. P_JS carries its own leading space so the
  # prompt does not keep a gap where it used to be.
  # These set P_NODE_V / P_NPM_V directly rather than echoing: "$(...)" is a
  # subshell, so the version cache they keep would be thrown away.
  if [[ -f package.json ]]; then
    p_node_v
    p_npm_v
    P_JS=" ${P_NODE_V} ${P_NPM_V}"
  else
    P_JS=""
  fi

  # status line above the prompt: [ <exit> <elapsed> ]
  P_PRE_PROMPT="[ ${P_EXITCODE} %F{${P_TIME_TOOK_COLOR}}${P_TIME_TOOK}%f ]${SEP}"

  # The middle line is path + git + stack. When that will not fit, the path
  # drops onto its own line directly above the input, leaving git and the stack
  # on the line above it — so the part that grows without bound gets a line to
  # itself. Nothing to do in single-line mode, where SEP is empty, or when
  # there is no git/stack half to keep behind.
  local mid_path="${P_USER}${P_HOST} ${P_PATH}"
  local mid_info="${P_GIT_WT}${P_SSH_AGENT}${vcs_info_msg_0_}${P_JS}"
  P_MID="${mid_path} ${mid_info}"
  if [[ -n "$SEP" && $P_WRAP -ne 0 && -n "$mid_info" ]]; then
    # Each fallback is tested numerically, not with :- , because COLUMNS is
    # often set to 0 rather than left unset when there is no terminal — and a
    # limit of 0 would wrap every prompt.
    local limit=$P_WRAP_AT
    (( limit > 0 )) || limit=$COLUMNS
    (( limit > 0 )) || limit=80
    p_width "$P_MID"
    (( REPLY > limit )) && P_MID="${mid_info}${SEP}${mid_path}"
  fi

  P_POST_PROMPT="${vcs_info_msg_1_}"
  if [[ -n "$P_POST_PROMPT" ]]; then
    P_POST_PROMPT="${SEP}${P_POST_PROMPT}"
  fi

  setopt PROMPT_SUBST
  PROMPT='${P_PRE_PROMPT}${P_MID}${P_POST_PROMPT} ${P_INPUT_CHAR}'
}

# Asking node/npm for their version means starting node - npm -v alone is a
# quarter of a second, and it ran before every prompt. Every version manager
# (nvm, fnm, volta, asdf) switches versions by rewriting $PATH, so an unchanged
# $PATH means an unchanged binary and the answer can be reused. `command` skips
# the npm/pnpm/yarn wrapper functions from .node_modules_ignore.sh.

p_node_v() {
  if [[ $PATH != $p_node_v_key ]]; then
    p_node_v_key=$PATH
    if (( $+commands[node] )); then
      p_node_v_cache=${$(command node -v)%%.*}     # v24.1.0 -> v24
    else
      p_node_v_cache="-"
    fi
  fi
  P_NODE_V="%F{green}${P_NODE_SYMBOL}%f ${p_node_v_cache}"
}

p_npm_v() {
  local tool color symbol v
  if [ -f ./pnpm-lock.yaml ]; then
    tool=pnpm color=yellow symbol=$P_PNPM_SYMBOL
  elif [ -f ./yarn.lock ]; then
    tool=yarn color=blue   symbol=$P_YARN_SYMBOL
  else
    tool=npm  color=red    symbol=$P_NPM_SYMBOL
  fi

  # keyed on the tool too, since that is chosen per directory by lockfile
  if [[ "$tool:$PATH" != $p_pkg_v_key ]]; then
    p_pkg_v_key="$tool:$PATH"
    if (( $+commands[$tool] )); then
      v=${$(command $tool -v)#v}
      # split on "." and keep the first two, rather than trimming the last
      # component - that would turn 9.0.0-alpha.1 into 9.0.0-alpha
      p_pkg_v_cache=${(j:.:)${(s:.:)v}[1,2]}       # 11.7.0 -> 11.7
    else
      p_pkg_v_cache="-"
    fi
  fi
  P_NPM_V="%F{$color}${symbol}%f ${p_pkg_v_cache}"
}

# Sets REPLY to how wide a prompt string will actually render: prompt escapes
# expanded, SGR colour codes removed (they occupy no columns), and counted with
# (m) so a double-width glyph counts as two. No subshell — this runs on every
# prompt.
p_width() {
  setopt local_options extended_glob
  local s=${(%%)1}
  REPLY=${(m)#${s//$'\e'\[[0-9;]#m/}}
}

# In a linked worktree, ".git" is a FILE pointing back at the main repo:
#     gitdir: /path/to/my-repo/.git/worktrees/<name>
# so the main repo can be named without running git at all. The "/worktrees/"
# segment is what tells it apart from a submodule, whose .git file points at
# ".git/modules/" instead. $(<file) is read by the shell, so this walk costs
# stat calls and no forks.
p_git_worktree() {
  P_GIT_WT=""
  P_GIT_ROOT=""
  local dir=$PWD content main
  while true; do
    if [[ -f $dir/.git ]]; then
      P_GIT_ROOT=$dir
      content=$(<"$dir/.git")
      content=${content#gitdir: }
      if [[ $content == */.git/worktrees/* ]]; then
        main=${content%/.git/worktrees/*}
        P_GIT_WT="%F{${P_GIT_WORKTREE_COLOR}}${P_GIT_WORKTREE_SYMBOL}[${main:t}]%f "
      fi
      return 0
    fi
    if [[ -d $dir/.git ]]; then           # the main worktree: no marker to show
      P_GIT_ROOT=$dir
      return 0
    fi
    [[ $dir == / ]] && return 0
    dir=${dir:h}
  done
}

# Sets P_SSH_AGENT to the key icon when the ssh-agent git would use here holds
# at least one key: the private one from git-auth, or else the shared one.
# A running agent is not enough, because macOS always runs one, empty or not.
# Talks to the agent socket directly because it runs on every prompt: 0.1ms,
# against 5.6ms to fork "ssh-add -l".
#   request   length 1 (4 bytes), type 11 "list keys"
#   reply     length (4 bytes), type 12 "key list", key count (4 bytes), keys
p_ssh_agent() {
  setopt local_options no_multibyte       # so string indexes count bytes
  local REPLY agent_reply agent_sock=$SSH_AUTH_SOCK
  [[ -S $git_auth_sock ]] && agent_sock=$git_auth_sock
  [[ -S $agent_sock ]] || return 0
  zsocket $agent_sock 2>/dev/null || return 0
  local -i agent_fd=$REPLY
  print -nu $agent_fd '\0\0\0\x01\x0b'
  sysread -t 0.2 -i $agent_fd agent_reply # gives up on a stuck agent
  exec {agent_fd}>&-
  if [[ $agent_reply[5] == $'\x0c' && $agent_reply[6,9] != $'\0\0\0\0' ]]; then
    P_SSH_AGENT="%F{${P_SSH_AGENT_COLOR}}${P_SSH_AGENT_SYMBOL}%f"
  fi
}

p_time_took_start() {
  p_time_took_timer=$EPOCHREALTIME
}

p_time_took_end() {
  local elapsed elapsed_formatted

  if [ $p_time_took_timer ]; then
    elapsed=$((EPOCHREALTIME - p_time_took_timer))
    unset p_time_took_timer
  else
    # No timer means no command ran - the first prompt, or an empty line. Show
    # the shell's own age instead, so the field is never blank.
    elapsed=$SECONDS
  fi

  # Format the time nicely. printf -v assigns in place; "$(printf ...)" would
  # be a subshell for something this hot.
  local -i ms mins
  if (( elapsed < 59.9995 )); then
    printf -v elapsed_formatted "%.3f" $elapsed
  else
    # Round to milliseconds *before* splitting, or 59.9996s would truncate to
    # 0 minutes and then round up to "0:60.000".
    ms=$(( elapsed * 1000 + 0.5 ))                  # -i truncates, so this rounds
    mins=$(( ms / 60000 ))
    printf -v elapsed_formatted "%d:%.3f" $mins $(( (ms - mins * 60000) / 1000.0 ))
  fi

  P_TIME_TOOK="${P_TIME_TOOK_SYMBOL}${elapsed_formatted}"
}

add-zsh-hook preexec p_preexec
add-zsh-hook precmd  p_precmd
