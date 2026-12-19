#!/usr/bin/env bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DOCTOR_SCRIPT="$REPO_DIR/doctor.sh"
TMP_DIR=$(mktemp -d)
trap 'find "$TMP_DIR" -depth -delete' EXIT

mkdir -p "$TMP_DIR/bin" "$TMP_DIR/home"

cat > "$TMP_DIR/bin/vim" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$VIM_TEST_LOG"
if [ "$1" = "--version" ]; then
    echo "VIM test version"
else
    sleep 30
fi
EOF
chmod +x "$TMP_DIR/bin/vim"

cat > "$TMP_DIR/bin/tmux" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$TMUX_TEST_LOG"
if [ "$1" = "-V" ]; then
    echo "tmux 3.4"
else
    sleep 30
fi
EOF
chmod +x "$TMP_DIR/bin/tmux"

cat > "$TMP_DIR/bin/tool" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${MOCK_TOOL_VERSION:-test version}"
EOF
chmod +x "$TMP_DIR/bin/tool"

for tool in timew todo tb ghq fzf git gh node npm; do
    ln -s "$TMP_DIR/bin/tool" "$TMP_DIR/bin/$tool"
done

BASE_PATH="$TMP_DIR/bin:$PATH"
export HOME="$TMP_DIR/home"
export PATH="$BASE_PATH"
export VIM_TEST_LOG="$TMP_DIR/vim.log"
export TMUX_TEST_LOG="$TMP_DIR/tmux.log"
unset CODESPACES WSL_DISTRO_NAME CLOUD_SHELL

run_doctor() {
    local expected_code="$1"
    shift
    local code
    if OUTPUT=$(timeout 10s "$DOCTOR_SCRIPT" "$@"); then
        code=0
    else
        code=$?
    fi
    if [ "$code" -ne "$expected_code" ]; then
        echo "doctor.sh $* exited with $code (expected $expected_code)" >&2
        echo "$OUTPUT" >&2
        return 1
    fi
    if [ "$(tail -n 1 "$VIM_TEST_LOG")" != "--version" ]; then
        echo "doctor.sh $* did not request the Vim version" >&2
        return 1
    fi
    if [ "${EXPECT_TMUX_PROBE:-true}" = true ] && [ "$(tail -n 1 "$TMUX_TEST_LOG")" != "-V" ]; then
        echo "doctor.sh $* did not probe tmux with -V" >&2
        return 1
    fi
}

assert_json() {
    local json_text="$1"
    local expr="$2"
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$expr" <<PY <<<"$json_text"
import json, sys
data = json.load(sys.stdin)
code = sys.argv[1]
exec(code, {"data": data})
PY
    fi
}

# ----------------------------------------------------------------------------
# 1. Help and version flags (--help, -h, --version, -v)
# ----------------------------------------------------------------------------
for flag in --help -h; do
    HELP_OUT=$("$DOCTOR_SCRIPT" "$flag")
    [[ "$HELP_OUT" == *"Usage: ./doctor.sh [OPTIONS]"* ]]
done

REPO_VERSION=$(tr -d '[:space:]' < "$REPO_DIR/VERSION")
for flag in --version -v; do
    VER_OUT=$("$DOCTOR_SCRIPT" "$flag")
    [ "$VER_OUT" = "dotfiles v${REPO_VERSION}" ]
done

# ----------------------------------------------------------------------------
# 2. Degraded state (missing dotfiles, config dirs, and Vim plugins)
# ----------------------------------------------------------------------------
run_doctor 1
[[ "$OUTPUT" == *"Environment Configuration Settings Report"* && "$OUTPUT" == *"VIM test version"* ]]
[[ "$OUTPUT" == *"tmux 3.4"* ]]
[[ "$OUTPUT" != *'\033['* ]]
[[ "$OUTPUT" == *$'\033[1m'timew*$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[1m'tmux*$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[0;90m'"$TMP_DIR/bin/tmux"$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[1m'.vimrc*$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[1m'.tmux.conf*$'\033[0m'* ]]
[[ "$OUTPUT" == *$'\033[1m''~/.local/bin in PATH'*$'\033[0m'* ]]
[[ "$OUTPUT" == *"ACTION REQUIRED"* ]]
platform_line=$(printf '%s\n' "$OUTPUT" | grep -F 'Platform:')
[[ "$platform_line" == *$'\033[1m'*$'\033[0m'* ]]

run_doctor 1 --summary
[[ "$OUTPUT" == *"Environment Degraded"* ]]
[[ "$OUTPUT" == *$'\033['* && "$OUTPUT" != *'\033['* ]]

run_doctor 1 -s
[[ "$OUTPUT" == *"Environment Degraded"* ]]

run_doctor 1 --json
[[ "$OUTPUT" == *'"health"'* && "$OUTPUT" == *'"dotfiles"'* && "$OUTPUT" == *'"vim_plugins"'* ]]
[[ "$OUTPUT" != *$'\033'* && "$OUTPUT" != *'\033['* ]]
assert_json "$OUTPUT" '
assert data["health"]["status"] == "DEGRADED"
assert data["health"]["failed"] == 4  # .vimrc, .tmux.conf, .bash_aliases, vim_plugins
assert data["tools"]["todo"]["status"] == "PASS"
assert data["tools"]["tmux"]["status"] == "PASS"
assert data["tools"]["tmux"]["version"] == "tmux 3.4"
assert data["tools"]["vim"]["version"] == "VIM test version"
assert data["dotfiles"][".vimrc"]["status"] == "FAIL"
assert data["dotfiles"][".tmux.conf"]["status"] == "FAIL"
assert data["dotfiles"][".bash_aliases"]["status"] == "FAIL"
assert data["vim_plugins"]["status"] == "FAIL"
assert data["vim_plugins"]["installed_count"] == 0
assert data["vim_plugins"]["installed"] == []
assert len(data["vim_plugins"]["missing"]) == 9
'
platform=$(printf '%s\n' "$OUTPUT" | grep '"platform":')

# Cloud Shell env var is ignored
CLOUD_SHELL=1 run_doctor 1 --json
[[ "$(printf '%s\n' "$OUTPUT" | grep '"platform":')" == "$platform" ]]

# ----------------------------------------------------------------------------
# 3. Missing individual binaries (todo, tmux)
# ----------------------------------------------------------------------------
command() {
    if [ "$1" = "-v" ] && [ "$2" = "todo" ]; then
        return 1
    fi
    builtin command "$@"
}
export -f command
run_doctor 1 --json
assert_json "$OUTPUT" '
assert data["tools"]["todo"]["status"] == "FAIL"
assert data["tools"]["tmux"]["status"] == "PASS"
'
unset -f command

command() {
    if [ "$1" = "-v" ] && [ "$2" = "tmux" ]; then
        return 1
    fi
    builtin command "$@"
}
export -f command
EXPECT_TMUX_PROBE=false run_doctor 1 --json
assert_json "$OUTPUT" '
assert data["tools"]["tmux"]["status"] == "FAIL"
assert data["tools"]["tmux"]["version"] == "Not installed"
assert data["health"]["status"] == "DEGRADED"
'
unset -f command

# ----------------------------------------------------------------------------
# 4. Fully healthy state (exit 0, 0 warnings, 0 failures)
# ----------------------------------------------------------------------------
HEALTHY_HOME="$TMP_DIR/healthy-home"
mkdir -p \
    "$HEALTHY_HOME/.local/bin" \
    "$HEALTHY_HOME/.local/state/dotfiles" \
    "$HEALTHY_HOME/.npm-global/bin" \
    "$HEALTHY_HOME/.config/timewarrior" \
    "$HEALTHY_HOME/.local/share/timewarrior" \
    "$HEALTHY_HOME/wiki"
for plugin in vim-sensible vim-surround vim-commentary vim-fugitive vim-repeat vimwiki vim-wakatime fzf fzf.vim; do
    mkdir -p "$HEALTHY_HOME/.vim/pack/plugins/start/$plugin"
done
cp "$REPO_DIR/.vimrc" "$HEALTHY_HOME/.vimrc"
cp "$REPO_DIR/.tmux.conf" "$HEALTHY_HOME/.tmux.conf"
cp "$REPO_DIR/.bash_aliases" "$HEALTHY_HOME/.bash_aliases"
printf '%s\n' "$REPO_VERSION" > "$HEALTHY_HOME/.local/state/dotfiles/version"

export HOME="$HEALTHY_HOME"
export PATH="$HEALTHY_HOME/.local/bin:$HEALTHY_HOME/.npm-global/bin:$BASE_PATH"

run_doctor 0
[[ "$OUTPUT" == *"ALL SYSTEMS OPERATIONAL"* ]]
[[ "$OUTPUT" == *"Dotfiles Version:"* && "$OUTPUT" == *"v${REPO_VERSION}"* ]]
[[ "$OUTPUT" == *"Up to date (v${REPO_VERSION})"* ]]
[[ "$OUTPUT" == *"In sync with repo ($HEALTHY_HOME/.tmux.conf)"* ]]

run_doctor 0 --summary
[[ "$OUTPUT" == *"Environment Healthy"* && "$OUTPUT" == *"0 warnings"* && "$OUTPUT" == *"Version: v${REPO_VERSION}"* ]]

run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["failed"] == 0
assert data["health"]["warnings"] == 0
assert data["health"]["passed"] == data["health"]["total_checks"]
assert data["version"]["repo"] == "'"$REPO_VERSION"'"
assert data["version"]["installed"] == "'"$REPO_VERSION"'"
assert data["version"]["status"] == "PASS"
assert data["tools"]["tmux"]["status"] == "PASS"
assert data["dotfiles"][".vimrc"]["status"] == "PASS"
assert data["dotfiles"][".tmux.conf"]["status"] == "PASS"
assert data["dotfiles"][".bash_aliases"]["status"] == "PASS"
assert data["vim_plugins"]["status"] == "PASS"
assert data["vim_plugins"]["installed_count"] == 9
assert data["vim_plugins"]["missing"] == []
'

# ----------------------------------------------------------------------------
# 5. Operational with warnings (exit 0, warnings > 0, failed == 0)
# ----------------------------------------------------------------------------
# 5a. Locally modified .tmux.conf -> WARN
printf '\n# local override\n' >> "$HEALTHY_HOME/.tmux.conf"
run_doctor 0
[[ "$OUTPUT" == *"OPERATIONAL WITH WARNINGS"* ]]
[[ "$OUTPUT" == *"Modified locally (differs from repo)"* ]]

run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["failed"] == 0
assert data["health"]["warnings"] == 1
assert data["dotfiles"][".tmux.conf"]["status"] == "WARN"
assert "Modified locally" in data["dotfiles"][".tmux.conf"]["message"]
'
cp "$REPO_DIR/.tmux.conf" "$HEALTHY_HOME/.tmux.conf"

# 5b. Partial Vim plugins (2 of 9) -> WARN
for plugin in vim-commentary vim-fugitive vim-repeat vimwiki vim-wakatime fzf fzf.vim; do
    rmdir "$HEALTHY_HOME/.vim/pack/plugins/start/$plugin"
done
run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["failed"] == 0
assert data["health"]["warnings"] == 1
assert data["vim_plugins"]["status"] == "WARN"
assert data["vim_plugins"]["installed_count"] == 2
assert len(data["vim_plugins"]["installed"]) == 2
assert len(data["vim_plugins"]["missing"]) == 7
'
for plugin in vim-commentary vim-fugitive vim-repeat vimwiki vim-wakatime fzf fzf.vim; do
    mkdir -p "$HEALTHY_HOME/.vim/pack/plugins/start/$plugin"
done

# 5c. Fallback tool path (ghq only in ~/.local/bin, not in PATH) -> WARN
cp "$TMP_DIR/bin/tool" "$HEALTHY_HOME/.local/bin/ghq"
chmod +x "$HEALTHY_HOME/.local/bin/ghq"
command() {
    if [ "$1" = "-v" ] && [ "$2" = "ghq" ]; then
        return 1
    fi
    builtin command "$@"
}
export -f command
PATH="$HEALTHY_HOME/.npm-global/bin:$BASE_PATH" run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["failed"] == 0
assert data["tools"]["ghq"]["status"] == "WARN"
assert data["tools"]["ghq"]["path"].endswith("/.local/bin/ghq")
'
unset -f command
rm -f "$HEALTHY_HOME/.local/bin/ghq"

# 5d. Missing wiki & Timewarrior data dirs -> WARN, still exit 0
rmdir "$HEALTHY_HOME/wiki" "$HEALTHY_HOME/.config/timewarrior" "$HEALTHY_HOME/.local/share/timewarrior"
run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["failed"] == 0
assert data["health"]["warnings"] == 2
'
mkdir -p "$HEALTHY_HOME/wiki" "$HEALTHY_HOME/.config/timewarrior" "$HEALTHY_HOME/.local/share/timewarrior"

# 5e. Missing, outdated, ahead, and malformed installed version -> WARN, still exit 0
rm -f "$HEALTHY_HOME/.local/state/dotfiles/version"
run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["warnings"] == 1
assert data["version"]["status"] == "WARN"
assert data["version"]["installed"] == ""
assert "Not recorded" in data["version"]["message"]
'

printf '0.7.0\n' > "$HEALTHY_HOME/.local/state/dotfiles/version"
run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["warnings"] == 1
assert data["version"]["status"] == "WARN"
assert data["version"]["installed"] == "0.7.0"
assert "Outdated" in data["version"]["message"]
'

printf '9.9.9\n' > "$HEALTHY_HOME/.local/state/dotfiles/version"
run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["warnings"] == 1
assert data["version"]["status"] == "WARN"
assert data["version"]["installed"] == "9.9.9"
assert "Ahead of repo" in data["version"]["message"]
'

printf 'not-a-version\n' > "$HEALTHY_HOME/.local/state/dotfiles/version"
run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["health"]["status"] == "HEALTHY"
assert data["health"]["warnings"] == 1
assert data["version"]["status"] == "WARN"
assert "Invalid installed version" in data["version"]["message"]
'
printf '%s\n' "$REPO_VERSION" > "$HEALTHY_HOME/.local/state/dotfiles/version"

# ----------------------------------------------------------------------------
# 6. NVM-managed Node PATH edge case
# ----------------------------------------------------------------------------
NVM_BIN="$TMP_DIR/.nvm/versions/node/v20.0.0/bin"
mkdir -p "$NVM_BIN"
ln -s "$TMP_DIR/bin/tool" "$NVM_BIN/node"
PATH="$NVM_BIN:$HEALTHY_HOME/.local/bin:$BASE_PATH" run_doctor 0
[[ "$OUTPUT" == *"Managed by active NVM environment"* ]]
[[ "$OUTPUT" == *"ALL SYSTEMS OPERATIONAL"* ]]

# ----------------------------------------------------------------------------
# 7. Platform detection & precedence
# ----------------------------------------------------------------------------
CODESPACES=true run_doctor 0 --json
assert_json "$OUTPUT" 'assert data["system"]["platform"] == "GitHub Codespaces"'

CODESPACES=true WSL_DISTRO_NAME=Ubuntu run_doctor 0 --json
assert_json "$OUTPUT" 'assert data["system"]["platform"] == "GitHub Codespaces"'

if [ ! -d /workspaces ]; then
    WSL_DISTRO_NAME=Ubuntu run_doctor 0 --json
    assert_json "$OUTPUT" 'assert data["system"]["platform"] == "Windows Subsystem for Linux"'
fi

# ----------------------------------------------------------------------------
# 8. JSON escaping with quotes, backslashes, and pipes in version strings
# ----------------------------------------------------------------------------
MOCK_TOOL_VERSION='ver "1.0" \ beta | extra' run_doctor 0 --json
assert_json "$OUTPUT" '
assert data["tools"]["git"]["version"] == "ver \"1.0\" \\ beta | extra"
'

# ----------------------------------------------------------------------------
# 9. Shell helper env-status --help
# ----------------------------------------------------------------------------
HELP_OUTPUT=$(cd "$REPO_DIR" && source .bash_aliases && env-status --help)
[[ "$HELP_OUTPUT" == *"Usage: ./doctor.sh [OPTIONS]"* ]]

echo "Doctor regression checks passed"
