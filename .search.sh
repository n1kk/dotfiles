search() {
    local pattern="$1"
    local path="${2:-.}"
    
    # Convert to absolute path
    local abs_path=$(cd "$path" 2>/dev/null && pwd)
    
    /usr/bin/find "$abs_path" -iname "*$pattern*" 2>/dev/null | while read -r file; do
        echo "file://$file"
    done
}
