zmodload zsh/datetime     # $EPOCHREALTIME: float seconds, and no fork per prompt
typeset -F SECONDS        # sub-second $SECONDS. Counts from shell start no matter
                          # where this runs, so the first prompt can report real
                          # startup - including .zshenv and everything in .zshrc
                          # sourced before this file. Set p_time_took_timer
                          # yourself if you want to time from some other point.
typeset -g p_startup_reported=0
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
P_PATH_COLOR="cyan"
P_PATH_SYMBOL=" "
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
P_TIME_TOOK_SYMBOL="󱦟 " # 󱦠 󰔛 󱦟
P_NEW_LINE_CHAR=$'\n'

autoload -Uz vcs_info
zstyle ':vcs_info:*' check-for-changes true
zstyle ':vcs_info:git:*' stagedstr "%F{${P_GIT_STAGED_FILES_COLOR}}${P_GIT_STAGED_FILES_SYMBOL}%f"
zstyle ':vcs_info:git:*' unstagedstr "%F{${P_GIT_UNSTAGED_FILES_COLOR}}${P_GIT_UNSTAGED_FILES_SYMBOL}%f"
zstyle ':vcs_info:git:*' formats "%F{${P_GIT_BRANCH_COLOR}}${P_GIT_BRANCH_SYMBOL}%b %f%c%u%m"
zstyle ':vcs_info:git*+set-message:*' hooks git-untracked
zstyle ':vcs_info:git*+set-message:*' hooks git-ssh-agent
zstyle ':vcs_info:git:*' actionformats "%F{${P_GIT_BRANCH_COLOR}}${P_GIT_BRANCH_SYMBOL}%b%f %F{red}|%a%f %c%u" "%F{yellow}%m%f"

+vi-git-untracked() {
  if [[ $(git rev-parse --is-inside-work-tree 2> /dev/null) == 'true' ]] && \
     git status --porcelain | grep -m 1 '^??' &>/dev/null
  then
    hook_com[misc]="%F{${P_GIT_UNTRACKED_FILES_COLOR}}${P_GIT_UNTRACKED_FILES_SYMBOL}%f"
  fi
}

+vi-git-ssh-agent() {
  if [ -z "${SSH_AGENT_PID}" ] ; then
    echo "no auth" > /dev/null
  else 
    hook_com[misc]="%F{yellow}${P_SSH_AGENT_SYMBOL}%f"
  fi
}

# https://zsh.sourceforge.io/Doc/Release/Prompt-Expansion.html

# Single line prompt, set to 1 to enable
# or type P_SINGLELINE=1 in terminal to enable for this session only
export P_SINGLELINE=0

preexec() {
  p_time_took_start
}

precmd() {
  vcs_info

  SEP="$P_NEW_LINE_CHAR"
  if [[ $P_SINGLELINE -ne 0 ]]; then SEP=""; fi
  # print last commands exit code if it was non zero
  P_EXITCODE="%(?..%F{red}[%?]%f) "
  # red input char and username for priviledged mode as a warning
  P_INPUT_CHAR="${SEP}%(!.%F{red}#%f.${P_CARET_SYMBOL} )"
  
  if [[ $P_SHOW_USER -ne 0 ]]; then 
    P_USER="%F{%(!.red.green)}${P_USER_SYMBOL}%n%f"; 
  fi

  if [[ $P_SHOW_HOST -ne 0 ]]; then 
    P_HOST="%F{blue} ${P_HOST_SYMBOL} %m%f"
  fi
  
  P_PATH="%F{${P_PATH_COLOR}}${P_PATH_SYMBOL}%~%f"
  P_GIT="${vcs_info_msg_0_}"

  # Stop the clock first: p_node_v/p_npm_v shell out, and timing them as part
  # of the command you just ran added their cost to every reported time.
  # These set P_TIME_TOOK / P_NODE_V / P_NPM_V directly rather than echoing:
  # "$(...)" is a subshell, so anything they remember would be thrown away.
  p_time_took_end
  p_node_v
  p_npm_v

  P_PRE_PROMPT="${P_EXITCODE}"
  if [[ -n "$P_PRE_PROMPT" ]]; then
    P_PRE_PROMPT="${P_PRE_PROMPT}${SEP}"
  fi

  P_POST_PROMPT="${vcs_info_msg_1_}"
  if [[ -n "$P_POST_PROMPT" ]]; then
    P_POST_PROMPT="${SEP}${P_POST_PROMPT}"
  fi

  setopt PROMPT_SUBST
  PROMPT='${P_PRE_PROMPT}${P_USER}${P_HOST} ${P_PATH} ${P_TIME_TOOK}${vcs_info_msg_0_} ${P_NODE_V} ${P_NPM_V}${P_POST_PROMPT} ${P_INPUT_CHAR}'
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
  local tool color symbol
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
      p_pkg_v_cache=${$(command $tool -v)%%.*}     # 11.2.0 -> 11
    else
      p_pkg_v_cache="-"
    fi
  fi
  P_NPM_V="%F{$color}${symbol}%f ${p_pkg_v_cache}"
}

p_time_took_start() {
  p_time_took_timer=$EPOCHREALTIME
}

p_time_took_end() {
  local elapsed elapsed_formatted=""

  if [ $p_time_took_timer ]; then
    elapsed=$((EPOCHREALTIME - p_time_took_timer))
    unset p_time_took_timer
  elif (( ! p_startup_reported )); then
    # No timer means no command ran, so this is the first prompt: report how
    # long the shell took to start, straight from $SECONDS.
    elapsed=$SECONDS
    p_startup_reported=1
  fi

  if [ -n "$elapsed" ]; then
    # Format the time nicely
    if (( elapsed >= 60 )); then
      local minutes=$((elapsed / 60))
      local seconds=$((elapsed % 60))
      elapsed_formatted="$(printf "%d:%.3f" $minutes $seconds)"
    else
      elapsed_formatted="$(printf "%.3f" $elapsed)"
    fi
  fi

  if [ -n "$elapsed_formatted" ]; then
    P_TIME_TOOK="${P_TIME_TOOK_SYMBOL}${elapsed_formatted} "
  else
    P_TIME_TOOK=""
  fi
}
