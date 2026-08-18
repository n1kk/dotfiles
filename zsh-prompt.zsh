p_time_took_timer=$(date +%s.%N)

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

  P_NODE_V="$(p_node_v)"
  P_NPM_V="$(p_npm_v)"
  P_TIME_TOOK="$(p_time_took_end)"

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

p_node_v() {
  if which node > /dev/null; then
    local NODE_V_MAJOR=$(node -v | cut -d "." -f 1)
    echo "%F{green}${P_NODE_SYMBOL}%f ${NODE_V_MAJOR}"
  else
    echo "%F{green}${P_NODE_SYMBOL}%f -"
  fi
}

p_npm_v() {
  if [ -f ./pnpm-lock.yaml ]; then
    if which pnpm > /dev/null; then
      local PNPM_V_MAJOR=$(pnpm -v | cut -d "." -f 1)
      echo "%F{yellow}${P_PNPM_SYMBOL}%f ${PNPM_V_MAJOR}"
    else
      echo "%F{yellow}${P_PNPM_SYMBOL}%f -"
    fi
  elif [ -f ./yarn.lock ]; then
    if which yarn > /dev/null; then
      local YARN_V_MAJOR=$(yarn -v | cut -d "." -f 1)
      echo "%F{blue}${P_YARN_SYMBOL}%f ${YARN_V_MAJOR}"
    else
      echo "%F{blue}${P_YARN_SYMBOL}%f -"
    fi
  else 
    if which npm > /dev/null; then
      local NPM_V_MAJOR=$(npm -v | cut -d "." -f 1)
      echo "%F{red}${P_NPM_SYMBOL}%f ${NPM_V_MAJOR}"
    else
      echo "%F{red}${P_NPM_SYMBOL}%f -"
    fi
  fi
}

p_time_took_start() {
  p_time_took_timer=$(date +%s.%N)
}

p_time_took_end() {
  local elapsed_formatted=""
  
  if [ $p_time_took_timer ]; then
    local now=$(date +%s.%N)
    local elapsed=$((now - p_time_took_timer))
    # local elapsed="62.123"
    
    # Format the time nicely
    if (( elapsed >= 60 )); then
      local minutes=$((elapsed / 60))
      local seconds=$((elapsed % 60))
      elapsed_formatted="$(printf "%d:%.3f" $minutes $seconds)"
    else
      elapsed_formatted="$(printf "%.3f" $elapsed)"
    fi
    
    unset p_time_took_timer
  fi

  if [ -n "$elapsed_formatted" ]; then
    echo "${P_TIME_TOOK_SYMBOL}${elapsed_formatted} "    
  fi
}
