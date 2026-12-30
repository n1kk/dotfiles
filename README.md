# dotfiles

My zsh setup for macOS: a small loader, a prompt, and command line tools.

## Setup

Clone to `~/.dotfiles`, then add this to `~/.zshrc`:

```zsh
source "$HOME/.dotfiles/dotfiles.sh"
dotfiles-load
autoload -Uz add-zsh-hook
add-zsh-hook chpwd dotfiles-load    # also load when you change folder

source "$HOME/.dotfiles/zsh-prompt.zsh"
```

The prompt needs a [Nerd Font](https://www.nerdfonts.com) for its icons.

## How loading works

`dotfiles-load` looks for a `.dotfiles` folder in the current folder, in each
parent and in your home folder. For each one it finds, it:

- sources the files named `.*.sh`
- adds `bin/` to `PATH`
- prints what it loaded

So any project can have its own `.dotfiles` folder, loaded when you `cd` in.
Each folder loads once per session. To load it again, run `dotfiles-load -f`.

## Tools

Run any tool with `-h` for details, or `dotfiles-list-bins` to list them all.
The `git-*` tools also work as git commands, for example `git workspace`.

| Tool | What it does |
| --- | --- |
| `git-auth` | unlock this repo's ssh key, for git in this terminal only |
| `git-backup` | push repos to a backup remote, uncommitted work included |
| `git-extract-subtree` | copy a subfolder into a new repo with its history |
| `git-workspace` | manage git worktrees, one folder per branch |
| `node-modules` | find, measure and remove `node_modules` folders |
| `ignore-folder` | hide folders from Spotlight and Time Machine |
| `search` | find files by name, printed as clickable links |
| `to-gif`, `to-mp4`, `to-webm` | convert a video |
| `frames-to-clip` | turn images into a gif, mp4 or webm |
| `iso-to-usb` | write an ISO image to a USB drive or SD card |
| `claude-auth` | save and switch Claude Code logins |
| `claude-session` | recover Claude Code sessions after a project folder moves |

## Layout

- `.*.sh`: sourced into every session
- `bin/`: the tools
- `git-workspace/`, `node-modules/`: subcommands of the tools with those names
- other `.sh` files: the loader and code shared by the tools
- `zsh-prompt.zsh`: the prompt, with its settings at the top
