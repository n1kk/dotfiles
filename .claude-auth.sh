CLAUDE_IDENTITY_KEYS='["oauthAccount","userID"]'
CLAUDE_KEYCHAIN_SERVICE="Claude Code-credentials"

_claude_kc_account() {
  security find-generic-password -s "$CLAUDE_KEYCHAIN_SERVICE" 2>/dev/null \
    | awk -F'"' '/"acct"<blob>=/ {print $4; exit}'
}

claude-auth-save() {
  emulate -L zsh
  local profile="$1"
  [[ -n "$profile" ]] || { echo "Usage: claude-session-save <profile-name>" >&2; return 1 }
  command -v jq >/dev/null || { echo "Error: jq is required (brew install jq)" >&2; return 1 }

  local dest="$HOME/.claude-session-$profile" saved=0
  if [[ -e "$dest" ]]; then
    read -q "REPLY?$dest already exists. Overwrite? [y/N] "; echo
    [[ "$REPLY" == [yY] ]] || { echo "Aborted."; return 1 }
  fi
  mkdir -p "$dest" && chmod 700 "$dest"

  if [[ -f "$HOME/.claude.json" ]]; then
    jq --argjson keys "$CLAUDE_IDENTITY_KEYS" \
       'with_entries(select(.key as $k | $keys | index($k)))' \
       "$HOME/.claude.json" > "$dest/identity.json" || return 1
    chmod 600 "$dest/identity.json"
    echo "saved identity: $(jq -r '.oauthAccount.emailAddress // "unknown"' "$dest/identity.json")"
    saved=1
  fi

  if security find-generic-password -s "$CLAUDE_KEYCHAIN_SERVICE" -w > "$dest/keychain.json" 2>/dev/null; then
    chmod 600 "$dest/keychain.json"
    _claude_kc_account > "$dest/keychain.acct"
    echo "saved keychain token"
    saved=1
  else
    rm -f -- "$dest/keychain.json"
  fi

  if [[ -f "$HOME/.claude/.credentials.json" ]]; then
    cp -p -- "$HOME/.claude/.credentials.json" "$dest/credentials.json"
    chmod 600 "$dest/credentials.json"
    echo "saved credentials file"
    saved=1
  fi

  (( saved )) || { echo "Nothing to save - are you logged in?" >&2; return 1 }
  echo "-> $dest"
}

claude-auth-restore() {
  emulate -L zsh
  local profile="$1"
  [[ -n "$profile" ]] || { echo "Usage: claude-session-restore <profile-name>" >&2; claude-session-list; return 1 }
  command -v jq >/dev/null || { echo "Error: jq is required (brew install jq)" >&2; return 1 }

  local src="$HOME/.claude-session-$profile"
  [[ -d "$src" ]] || { echo "Error: profile '$profile' not found at $src" >&2; return 1 }

  local backup="$HOME/.claude-session-autobackup"
  mkdir -p "$backup" && chmod 700 "$backup"
  [[ -f "$HOME/.claude.json" ]] && cp -p -- "$HOME/.claude.json" "$backup/claude.json.full"
  [[ -f "$HOME/.claude/.credentials.json" ]] && cp -p -- "$HOME/.claude/.credentials.json" "$backup/credentials.json"
  security find-generic-password -s "$CLAUDE_KEYCHAIN_SERVICE" -w > "$backup/keychain.json" 2>/dev/null
  [[ -s "$backup/keychain.json" ]] || rm -f "$backup/keychain.json"
  chmod 600 "$backup"/*(N) 2>/dev/null

  mkdir -p "$HOME/.claude"

  if [[ -f "$src/identity.json" ]]; then
    [[ -f "$HOME/.claude.json" ]] || echo '{}' > "$HOME/.claude.json"
    jq --slurpfile s "$src/identity.json" --argjson keys "$CLAUDE_IDENTITY_KEYS" \
       'reduce $keys[] as $k (.; if ($s[0]|has($k)) then .[$k] = $s[0][$k] else del(.[$k]) end)' \
       "$HOME/.claude.json" > "$HOME/.claude.json.tmp" \
      && mv -- "$HOME/.claude.json.tmp" "$HOME/.claude.json" \
      || { echo "Error: merge failed, ~/.claude.json untouched" >&2; rm -f "$HOME/.claude.json.tmp"; return 1 }
    echo "restored identity: $(jq -r '.oauthAccount.emailAddress // "unknown"' "$HOME/.claude.json")"
  fi

  if [[ -f "$src/keychain.json" ]]; then
    local acct="$(cat "$src/keychain.acct" 2>/dev/null)"
    [[ -n "$acct" ]] || acct="$USER"
    security add-generic-password -U -s "$CLAUDE_KEYCHAIN_SERVICE" -a "$acct" \
      -w "$(<"$src/keychain.json")" \
      && echo "restored keychain token" \
      || { echo "Error: keychain write failed" >&2; return 1 }
  fi

  if [[ -f "$src/credentials.json" ]]; then
    cp -p -- "$src/credentials.json" "$HOME/.claude/.credentials.json"
    chmod 600 "$HOME/.claude/.credentials.json"
    echo "restored credentials file"
  fi

  echo "Fully quit and reopen VS Code. Previous state backed up to $backup"
}

claude-auth-list() {
  emulate -L zsh
  local -a profiles
  profiles=(${HOME}/.claude-session-*(N/:t))
  profiles=(${profiles:#.claude-session-autobackup})
  (( ${#profiles} )) || { echo "No saved profiles found."; return 0 }
  local p
  for p in ${profiles/#.claude-session-/}; do
    printf '  %-12s %s\n' "$p" \
      "$(jq -r '.oauthAccount.emailAddress // "?"' "$HOME/.claude-session-$p/identity.json" 2>/dev/null)"
  done
}

