#!/usr/bin/env bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOCTOR_SCRIPT="$SCRIPT_DIR/../doctor.sh"
TMP_DIR=$(mktemp -d)
trap 'rm -f "$TMP_DIR/vim" "$TMP_DIR/vim.log" "$TMP_DIR/tool" "$TMP_DIR/timew" "$TMP_DIR/todo" "$TMP_DIR/tb" "$TMP_DIR/ghq" "$TMP_DIR/fzf" "$TMP_DIR/git" "$TMP_DIR/gh" "$TMP_DIR/node" "$TMP_DIR/npm"; rmdir "$TMP_DIR/home" "$TMP_DIR"' EXIT
mkdir "$TMP_DIR/home"

cat > "$TMP_DIR/vim" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$VIM_TEST_LOG"
if [ "$1" = "--version" ]; then
    echo "VIM test version"
else
    sleep 30
fi
EOF
chmod +x "$TMP_DIR/vim"

cat > "$TMP_DIR/tool" <<'EOF'
#!/usr/bin/env bash
echo "test version"
EOF
chmod +x "$TMP_DIR/tool"
for tool in timew todo tb ghq fzf git gh node npm; do
    ln -s "$TMP_DIR/tool" "$TMP_DIR/$tool"
done

export HOME="$TMP_DIR/home"
export PATH="$TMP_DIR:$PATH"
export VIM_TEST_LOG="$TMP_DIR/vim.log"
unset CLOUD_SHELL

run_status() {
    local code
    if OUTPUT=$(timeout 10s "$DOCTOR_SCRIPT" "$@"); then
        code=0
    else
        code=$?
    fi
    if [ "$code" -ne 1 ]; then
        echo "doctor.sh $* did not report degraded health (exit $code)" >&2
        return 1
    fi
    if [ "$(tail -n 1 "$VIM_TEST_LOG")" != "--version" ]; then
        echo "doctor.sh $* did not request the Vim version" >&2
        return 1
    fi
}

run_status
[[ "$OUTPUT" == *"Environment Configuration Settings Report"* && "$OUTPUT" == *"VIM test version"* ]]
[[ "$OUTPUT" != *'\033['* ]]
[[ "$OUTPUT" == *$'\033[1m'timew*$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[0;90m'"$TMP_DIR/timew"$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[1m'.vimrc*$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[1m''~/.local/bin in PATH'*$'\033[0m'* ]]
platform_line=$(printf '%s\n' "$OUTPUT" | grep -F 'Platform:')
[[ "$platform_line" == *$'\033[1m'*$'\033[0m'* ]]

run_status --summary
[[ "$OUTPUT" == *"Environment "* ]]
[[ "$OUTPUT" == *$'\033['* && "$OUTPUT" != *'\033['* ]]

run_status --json
[[ "$OUTPUT" == *'"health"'* && "$OUTPUT" == *'"vim_plugins"'* && "$OUTPUT" == *'"VIM test version"'* ]]
[[ "$OUTPUT" == *'"todo": {"status": "PASS"'* ]]
[[ "$OUTPUT" != *$'\033'* && "$OUTPUT" != *'\033['* ]]
platform=$(printf '%s\n' "$OUTPUT" | grep '"platform":')

CLOUD_SHELL=1 run_status --json
[[ "$(printf '%s\n' "$OUTPUT" | grep '"platform":')" == "$platform" ]]

command() {
    if [ "$1" = "-v" ] && [ "$2" = "todo" ]; then
        return 1
    fi
    builtin command "$@"
}
export -f command
run_status --json
[[ "$OUTPUT" == *'"todo": {"status": "FAIL"'* ]]
unset -f command

HELP_OUTPUT=$(cd "$SCRIPT_DIR/.." && source .bash_aliases && env-status --help)
[[ "$HELP_OUTPUT" == *"Usage: ./doctor.sh [OPTIONS]"* ]]

echo "Doctor regression checks passed"
