export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

export DENO_INSTALL="/Users/n1kk/.deno"
export PATH="$DENO_INSTALL/bin:$PATH"

mds_ignore() {
    local target_dir="${1:-$(pwd)}"
    local metadata_file="$target_dir/.metadata_never_index"
  
    if [[ -d "$target_dir" && ! -f "$metadata_file" ]]; then
        touch "$metadata_file" 2>/dev/null
        echo "✅ Created .metadata_never_index in '$target_dir'"
    fi
}

npm() {
  command npm "$@"
  local exit_code=$?
  mds_ignore "node_modules"
  return $exit_code
}

pnpm() {
  command pnpm "$@"
  local exit_code=$?
  mds_ignore "node_modules"
  return $exit_code
}

add_metadata_recursive() {
    local start_dir="${1:-$(pwd)}"
    local metadata_file=".metadata_never_index"
    local created_count=0
    local existing_count=0

    # Check if start directory exists
    if [[ ! -d "$start_dir" ]]; then
        echo "❌ Directory '$start_dir' does not exist"
        return 1
    fi

    echo "🔍 Searching for node_modules directories in: $start_dir"

    # Find all node_modules directories and process them
    while IFS= read -r -d '' node_modules_dir; do
        local metadata_path="$node_modules_dir/$metadata_file"
        
        if [[ -f "$metadata_path" ]]; then
            ((existing_count++))
        else
            if touch "$metadata_path" 2>/dev/null; then
                echo "✅ Created: $metadata_path"
                ((created_count++))
            else
                echo "❌ Failed: $metadata_path (permission denied?)"
            fi
        fi
    done < <(find "$start_dir" -type d -name "node_modules" -print0)

    # Summary
    echo
    echo "📊 Summary:"
    echo "   Created: $created_count files"
    echo "   Already existed: $existing_count files"
    echo "   Total node_modules found: $((created_count + existing_count))"
}


# pnpm
export PNPM_HOME="/Users/n1kk/Library/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME:"*) ;;
  *) export PATH="$PNPM_HOME:$PATH" ;;
esac
# pnpm end
