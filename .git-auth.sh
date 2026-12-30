# Unlocks this repo's ssh key for git in this terminal only.
#
# A function because the private agent's socket is kept in a variable of this
# shell. It is not exported, so child processes are not told about it, and
# $SSH_AUTH_SOCK stays as it was. bin/git-auth finds and adds the key.

typeset -g git_auth_sock                    # empty until git-auth starts an agent
typeset -g _git_auth_bin=${${(%):-%x}:A:h}/bin/git-auth

git-auth() {
  # any argument is -h or a mistake, and neither needs an agent
  if (( $# == 0 )) && [[ ! -S $git_auth_sock ]]; then
    _git_auth_start_agent || return
  fi
  GIT_AUTH_SOCK=$git_auth_sock $_git_auth_bin "$@"
}

git() {
  # "git auth" would run bin/git-auth directly, which cannot set up this shell
  if [[ $1 == auth ]]; then
    shift
    git-auth "$@"
  elif [[ -S $git_auth_sock ]]; then
    SSH_AUTH_SOCK=$git_auth_sock command git "$@"
  else
    command git "$@"
  fi
}

# Starts an agent that lives exactly as long as this shell.
# "ssh-agent <command>" exits after its command does, and the command here is
# a cat that waits on a pipe held open by this shell. The system closes the
# pipe however the shell ends, so this also covers a crash and "exec zsh",
# where a zshexit hook would not run.
_git_auth_start_agent() {
  setopt local_options no_monitor no_bg_nice
  zmodload zsh/system
  local dir shell_alive_fd
  dir=$(mktemp -d "${TMPDIR:-/tmp}/git-auth.XXXXXX") || return   # readable by this user only
  mkfifo $dir/shell-alive || return
  {
    trap '' HUP INT QUIT                    # closing the terminal must not skip the cleanup
    # the fallback read lets sysopen below return if the agent fails to start
    ssh-agent -a $dir/agent cat $dir/shell-alive || : <$dir/shell-alive
    rm -rf $dir                             # locks at once: the agent itself exits up to 10s later
  } </dev/null &>/dev/null &!
  # waits for cat, so the agent is ready after this
  # cloexec because a child holding the pipe would keep the agent alive
  sysopen -w -o cloexec -u shell_alive_fd $dir/shell-alive || return
  git_auth_sock=$dir/agent
}
