#!/usr/bin/env bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ALIASES_FILE="$REPO_DIR/.bash_aliases"

TMP_DIR=$(mktemp -d)
trap 'find "$TMP_DIR" -depth -delete' EXIT

mkdir -p "$TMP_DIR/home" "$TMP_DIR/bin" "$TMP_DIR/empty" "$TMP_DIR/empty-bin"

# Minimal clean bin directory for missing-tool tests
for tool in mkdir echo grep tr; do
    if command -v "$tool" >/dev/null 2>&1; then
        ln -s "$(command -v "$tool")" "$TMP_DIR/empty-bin/$tool"
    fi
done

export CALL_LOG="$TMP_DIR/calls.log"
cat > "$TMP_DIR/bin/mock" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >> "$CALL_LOG"
echo "mock:${0##*/} $*"
EOF
chmod +x "$TMP_DIR/bin/mock"
for tool in vim tb timew fzf; do
    ln -s "$TMP_DIR/bin/mock" "$TMP_DIR/bin/$tool"
done

# ----------------------------------------------------------------------------
# 1. PATH setup & deduplication when sourced multiple times
# ----------------------------------------------------------------------------
(
    export HOME="$TMP_DIR/home"
    export PATH="/usr/bin:/bin"
    source "$ALIASES_FILE"
    [[ ":$PATH:" == *":$HOME/.local/bin:"* ]]
    [[ ":$PATH:" == *":$HOME/.npm-global/bin:"* ]]
    first_path="$PATH"
    source "$ALIASES_FILE"
    [ "$PATH" = "$first_path" ]
)

# ----------------------------------------------------------------------------
# 2. fzf integration sets FZF_DEFAULT_OPTS when present, skips when absent
# ----------------------------------------------------------------------------
(
    export HOME="$TMP_DIR/home"
    export PATH="$TMP_DIR/bin:/usr/bin:/bin"
    unset FZF_DEFAULT_OPTS
    source "$ALIASES_FILE"
    [ -n "${FZF_DEFAULT_OPTS:-}" ]
    [[ "$FZF_DEFAULT_OPTS" == *"--height 40%"* ]]
)

(
    export HOME="$TMP_DIR/home"
    export PATH="$TMP_DIR/empty-bin"
    unset FZF_DEFAULT_OPTS
    source "$ALIASES_FILE"
    [ -z "${FZF_DEFAULT_OPTS:-}" ]
)

# ----------------------------------------------------------------------------
# 3. wiki helper creates ~/wiki and opens ~/wiki/index.md with vim
# ----------------------------------------------------------------------------
: > "$CALL_LOG"
(
    export HOME="$TMP_DIR/home"
    export PATH="$TMP_DIR/bin:/usr/bin:/bin"
    source "$ALIASES_FILE"
    wiki >/dev/null
)
test -d "$TMP_DIR/home/wiki"
grep -qx "vim $TMP_DIR/home/wiki/index.md" "$CALL_LOG"

# ----------------------------------------------------------------------------
# 4. today helper: tools present vs tools missing
# ----------------------------------------------------------------------------
: > "$CALL_LOG"
TODAY_OUT=$(
    export HOME="$TMP_DIR/home"
    export PATH="$TMP_DIR/bin:/usr/bin:/bin"
    source "$ALIASES_FILE"
    today
)
[[ "$TODAY_OUT" == *"Taskbook Overview"* && "$TODAY_OUT" == *"Timewarrior Summary"* ]]
grep -qx "tb " "$CALL_LOG"
grep -qx "timew summary :today" "$CALL_LOG"

MISSING_OUT=$(
    export HOME="$TMP_DIR/home"
    export PATH="$TMP_DIR/empty-bin"
    source "$ALIASES_FILE"
    today
)
[[ "$MISSING_OUT" == *"taskbook (tb) not found in PATH"* ]]
[[ "$MISSING_OUT" == *"timewarrior (timew) not found in PATH"* ]]

# ----------------------------------------------------------------------------
# 5. env-status & test-env resolution and missing fallbacks
# ----------------------------------------------------------------------------
# 5a. Missing when run from empty directory and no ~/dotfiles
NO_SCRIPT_ENV=$(
    export HOME="$TMP_DIR/home"
    cd "$TMP_DIR/empty"
    source "$ALIASES_FILE"
    env-status
)
[[ "$NO_SCRIPT_ENV" == *"doctor.sh not found"* ]]

NO_SCRIPT_TEST=$(
    export HOME="$TMP_DIR/home"
    cd "$TMP_DIR/empty"
    source "$ALIASES_FILE"
    test-env
)
[[ "$NO_SCRIPT_TEST" == *"tests/run_tests.sh not found"* ]]

# 5b. Resolves ./doctor.sh from repo dir and forwards arguments
LOCAL_ENV=$(
    export HOME="$TMP_DIR/home"
    cd "$REPO_DIR"
    source "$ALIASES_FILE"
    env-status --help
)
[[ "$LOCAL_ENV" == *"Usage: ./doctor.sh [OPTIONS]"* ]]

# 5c. Resolves ~/dotfiles/doctor.sh and ~/dotfiles/tests/run_tests.sh
mkdir -p "$TMP_DIR/home/dotfiles/tests"
cat > "$TMP_DIR/home/dotfiles/doctor.sh" <<'EOF'
#!/usr/bin/env bash
echo "fake-doctor:$*"
EOF
cat > "$TMP_DIR/home/dotfiles/tests/run_tests.sh" <<'EOF'
#!/usr/bin/env bash
echo "fake-tests:$*"
EOF
chmod +x "$TMP_DIR/home/dotfiles/doctor.sh" "$TMP_DIR/home/dotfiles/tests/run_tests.sh"

HOME_ENV=$(
    export HOME="$TMP_DIR/home"
    cd "$TMP_DIR/empty"
    source "$ALIASES_FILE"
    env-status --json
)
[ "$HOME_ENV" = "fake-doctor:--json" ]

HOME_TEST=$(
    export HOME="$TMP_DIR/home"
    cd "$TMP_DIR/empty"
    source "$ALIASES_FILE"
    test-env --verbose
)
[ "$HOME_TEST" = "fake-tests:--verbose" ]

echo "Bash aliases regression checks passed"
