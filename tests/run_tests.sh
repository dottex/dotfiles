#!/usr/bin/env bash
# ============================================================================
# tests/run_tests.sh - Dotfiles Environment Automated Test Suite
# Zero external dependencies. Runs on any POSIX shell environment.
# Usage: ./tests/run_tests.sh [--verbose]
# ============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
HELPERS="$SCRIPT_DIR/test_helpers.sh"

if [ ! -f "$HELPERS" ]; then
    echo "ERROR: test_helpers.sh not found at $HELPERS"
    exit 1
fi
# shellcheck source=tests/test_helpers.sh
source "$HELPERS"

TARGET_HOME="$HOME"
VIM_PACK_DIR="$TARGET_HOME/.vim/pack/plugins/start"

BOLD="\033[1m"
BLUE="\033[0;34m"
RESET="\033[0m"

section() { echo ""; echo -e "${BOLD}${BLUE}── $1 ────────────────────────────────────────${RESET}"; }

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}║       Dotfiles Environment Test Suite                ║${RESET}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════╝${RESET}"
echo "  Repo:    $REPO_DIR"
echo "  User:    $(whoami)"
echo "  Home:    $TARGET_HOME"
echo "  Date:    $(date)"

# ============================================================================
# Test 1: Shell Script Syntax Validation
# ============================================================================
section "1. Shell Script Syntax Validation"

begin_test "install.sh syntax"
assert_bash_syntax "$REPO_DIR/install.sh" || true

begin_test "doctor.sh syntax"
assert_bash_syntax "$REPO_DIR/doctor.sh" || true

begin_test "release.sh syntax"
assert_bash_syntax "$REPO_DIR/release.sh" || true

begin_test "tests/run_tests.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/run_tests.sh" || true

begin_test "tests/test_helpers.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/test_helpers.sh" || true

begin_test "tests/test_doctor.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/test_doctor.sh" || true

begin_test "tests/test_install_devtodo.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/test_install_devtodo.sh" || true

begin_test "tests/test_installer.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/test_installer.sh" || true

begin_test "tests/test_bash_aliases.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/test_bash_aliases.sh" || true

begin_test "tests/test_versioning.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/test_versioning.sh" || true

begin_test "privacy-check.sh syntax"
assert_bash_syntax "$REPO_DIR/privacy-check.sh" || true

begin_test "tests/test_privacy_check.sh syntax"
assert_bash_syntax "$REPO_DIR/tests/test_privacy_check.sh" || true

begin_test ".bash_aliases syntax"
assert_bash_syntax "$REPO_DIR/.bash_aliases" || true

# ============================================================================
# Test 2: Repository File Integrity
# ============================================================================
section "2. Repository File Integrity"

begin_test ".vimrc exists in repo"
assert_file "$REPO_DIR/.vimrc" || true

begin_test ".tmux.conf exists in repo"
assert_file "$REPO_DIR/.tmux.conf" || true

begin_test ".bash_aliases exists in repo"
assert_file "$REPO_DIR/.bash_aliases" || true

begin_test ".gitignore exists in repo"
assert_file "$REPO_DIR/.gitignore" || true

begin_test "README.md exists in repo"
assert_file "$REPO_DIR/README.md" || true

begin_test "VERSION exists in repo"
assert_file "$REPO_DIR/VERSION" || true

begin_test "CHANGELOG.md exists in repo"
assert_file "$REPO_DIR/CHANGELOG.md" || true

begin_test "install.sh is executable"
if [ -x "$REPO_DIR/install.sh" ]; then
    pass "$REPO_DIR/install.sh is executable"
else
    fail "install.sh is not executable"
fi

begin_test "doctor.sh is executable"
if [ -x "$REPO_DIR/doctor.sh" ]; then
    pass "$REPO_DIR/doctor.sh is executable"
else
    fail "doctor.sh is not executable"
fi

begin_test "release.sh is executable"
if [ -x "$REPO_DIR/release.sh" ]; then
    pass "$REPO_DIR/release.sh is executable"
else
    fail "release.sh is not executable"
fi

begin_test "privacy-check.sh is executable"
if [ -x "$REPO_DIR/privacy-check.sh" ]; then
    pass "$REPO_DIR/privacy-check.sh is executable"
else
    fail "privacy-check.sh is not executable"
fi

begin_test "tests/run_tests.sh is executable"
if [ -x "$REPO_DIR/tests/run_tests.sh" ]; then
    pass "$REPO_DIR/tests/run_tests.sh is executable"
else
    fail "tests/run_tests.sh is not executable"
fi

begin_test "installer selection and backups"
if bash "$SCRIPT_DIR/test_installer.sh"; then
    pass "installer selection and backup checks passed"
else
    fail "installer selection and backup checks failed"
fi

begin_test "versioning and release checks"
if bash "$SCRIPT_DIR/test_versioning.sh"; then
    pass "versioning and release checks passed"
else
    fail "versioning and release checks failed"
fi

begin_test "privacy leakage checks"
if bash "$SCRIPT_DIR/test_privacy_check.sh"; then
    pass "privacy leakage checks passed"
else
    fail "privacy leakage checks failed"
fi

# ============================================================================
# Test 3: Core Developer Tools
# ============================================================================
section "3. Core Developer Tools"

begin_test "timew (Timewarrior) installed"
assert_cmd "timew" || true

begin_test "Timewarrior version returns output"
assert_exit_ok "timew --version" "timew --version" || true

begin_test "Timewarrior config directory exists"
assert_dir "$TARGET_HOME/.config/timewarrior" || true

begin_test "Timewarrior data directory exists"
assert_dir "$TARGET_HOME/.local/share/timewarrior" || true

begin_test "devtodo (todo) installed"
assert_cmd "todo" || true

begin_test "devtodo version returns output"
assert_exit_ok "todo --version" "todo --version" || true

begin_test "taskbook (tb) installed"
assert_cmd "tb" "$TARGET_HOME/.npm-global/bin/tb" || true

begin_test "ghq installed"
assert_cmd "ghq" "$TARGET_HOME/.local/bin/ghq" || true

begin_test "ghq version returns output"
GHQ_BIN=$(command -v ghq 2>/dev/null || echo "$TARGET_HOME/.local/bin/ghq")
assert_exit_ok "\"$GHQ_BIN\" --version" "ghq --version" || true

begin_test "fzf installed"
assert_cmd "fzf" "$TARGET_HOME/.local/bin/fzf" || true

begin_test "fzf version returns output"
FZF_BIN=$(command -v fzf 2>/dev/null || echo "$TARGET_HOME/.local/bin/fzf")
assert_exit_ok "\"$FZF_BIN\" --version" "fzf --version" || true

begin_test "vim installed"
assert_cmd "vim" || true

begin_test "tmux installed"
assert_cmd "tmux" || true

begin_test "tmux version returns output"
assert_exit_ok "tmux -V" "tmux -V" || true

begin_test "git installed"
assert_cmd "git" || true

# ============================================================================
# Test 4: Vim Configuration & Plugins
# ============================================================================
section "4. Vim Configuration & Plugins"

begin_test "~/.vimrc exists"
assert_file "$TARGET_HOME/.vimrc" || true

begin_test "Vim loads .vimrc without errors"
VIM_ERR_FILE=$(mktemp)
if vim -u "$TARGET_HOME/.vimrc" -c 'quit' </dev/null 2>"$VIM_ERR_FILE"; then
    pass "Vim exited cleanly with .vimrc"
elif [ -s "$VIM_ERR_FILE" ]; then
    err=$(cat "$VIM_ERR_FILE")
    # WakaTime auth warning is expected and non-fatal
    if echo "$err" | grep -qi "wakatime" || echo "$err" | grep -qi "api key"; then
        pass "Vim loaded (.vimrc OK, WakaTime key not configured - expected)"
    else
        fail "Vim errors: $err"
    fi
else
    pass "Vim loaded .vimrc successfully"
fi
rm -f "$VIM_ERR_FILE"

EXPECTED_PLUGINS=("vim-sensible" "vim-surround" "vim-commentary" "vim-fugitive" "vim-repeat" "vimwiki" "vim-wakatime" "fzf" "fzf.vim")
for plugin in "${EXPECTED_PLUGINS[@]}"; do
    begin_test "Vim plugin: $plugin"
    assert_dir "$VIM_PACK_DIR/$plugin" || true
done

begin_test ".vimrc contains fzf mappings"
if grep -q "leader.*f.*:Files" "$TARGET_HOME/.vimrc" || grep -q "leader.*f.*:Files" "$REPO_DIR/.vimrc"; then
    pass "fzf <Leader>f mapping found"
else
    fail "fzf Leader mapping not found in .vimrc"
fi

# ============================================================================
# Test 5: Shell Configuration & Dotfiles Sync
# ============================================================================
section "5. Shell Configuration & Dotfiles Sync"

begin_test "~/.bash_aliases exists"
assert_file "$TARGET_HOME/.bash_aliases" || true

begin_test ".bash_aliases in sync with repo"
if [ -f "$TARGET_HOME/.bash_aliases" ] && [ -f "$REPO_DIR/.bash_aliases" ]; then
    assert_files_equal "$TARGET_HOME/.bash_aliases" "$REPO_DIR/.bash_aliases" || true
else
    skip "Cannot compare - one or both files missing"
fi

begin_test ".vimrc in sync with repo"
if [ -f "$TARGET_HOME/.vimrc" ] && [ -f "$REPO_DIR/.vimrc" ]; then
    assert_files_equal "$TARGET_HOME/.vimrc" "$REPO_DIR/.vimrc" || true
else
    skip "Cannot compare - one or both files missing"
fi

begin_test "~/.tmux.conf exists"
assert_file "$TARGET_HOME/.tmux.conf" || true

begin_test ".tmux.conf in sync with repo"
if [ -f "$TARGET_HOME/.tmux.conf" ] && [ -f "$REPO_DIR/.tmux.conf" ]; then
    assert_files_equal "$TARGET_HOME/.tmux.conf" "$REPO_DIR/.tmux.conf" || true
else
    skip "Cannot compare - one or both files missing"
fi

begin_test "tmux loads .tmux.conf without errors"
if command -v tmux &>/dev/null && [ -f "$TARGET_HOME/.tmux.conf" ]; then
    TMUX_SOCK_DIR=$(mktemp -d)
    chmod 700 "$TMUX_SOCK_DIR"
    TMUX_OUT_FILE="$TMUX_SOCK_DIR/out"
    if tmux -S "$TMUX_SOCK_DIR/sock" -f /dev/null start-server \; source-file "$TARGET_HOME/.tmux.conf" \; kill-server >"$TMUX_OUT_FILE" 2>&1; then
        if [ -s "$TMUX_OUT_FILE" ]; then
            fail "tmux config warnings/errors: $(cat "$TMUX_OUT_FILE")"
        else
            pass "tmux parsed .tmux.conf cleanly"
        fi
    else
        fail "tmux failed to parse .tmux.conf: $(cat "$TMUX_OUT_FILE")"
        tmux -S "$TMUX_SOCK_DIR/sock" kill-server &>/dev/null || true
    fi
    rm -rf "$TMUX_SOCK_DIR"
else
    skip "tmux or ~/.tmux.conf not present"
fi

begin_test "tmux binds prefix+R to reload .tmux.conf without overriding prefix+r"
if command -v tmux &>/dev/null && [ -f "$TARGET_HOME/.tmux.conf" ]; then
    TMUX_SOCK_DIR=$(mktemp -d)
    chmod 700 "$TMUX_SOCK_DIR"
    TMUX_KEYS=$(tmux -S "$TMUX_SOCK_DIR/sock" -f /dev/null start-server \; source-file "$TARGET_HOME/.tmux.conf" \; list-keys -T prefix R \; list-keys -T prefix r \; kill-server 2>&1 || true)
    rm -rf "$TMUX_SOCK_DIR"
    if printf '%s\n' "$TMUX_KEYS" | grep -qE 'prefix[[:space:]]+R[[:space:]]+source-file.*\.tmux\.conf' && printf '%s\n' "$TMUX_KEYS" | grep -qE 'prefix[[:space:]]+r[[:space:]]+refresh-client'; then
        pass "prefix+R reloads ~/.tmux.conf and prefix+r keeps refresh-client"
    else
        fail "unexpected tmux reload bindings: $TMUX_KEYS"
    fi
else
    skip "tmux or ~/.tmux.conf not present"
fi

begin_test "tmux status-right includes dotfiles version indicator"
if [ -f "$TARGET_HOME/.tmux.conf" ] && grep -q '\.local/state/dotfiles/version' "$TARGET_HOME/.tmux.conf"; then
    pass "status-right reads ~/.local/state/dotfiles/version"
else
    fail "status-right does not reference ~/.local/state/dotfiles/version"
fi

begin_test ".bash_aliases helper behavior"
if bash "$SCRIPT_DIR/test_bash_aliases.sh"; then
    pass "bash aliases helper checks passed"
else
    fail "bash aliases helper checks failed"
fi

begin_test "~/.local/bin in PATH"
assert_in_path "$TARGET_HOME/.local/bin" || true

begin_test ".npm-global/bin or NVM node in PATH"
if [[ ":$PATH:" == *":$TARGET_HOME/.npm-global/bin:"* ]]; then
    pass "~/.npm-global/bin in PATH"
elif command -v node &>/dev/null && [[ "$(command -v node)" == *".nvm"* ]]; then
    pass "NVM-managed node is active"
else
    fail "Neither .npm-global/bin nor NVM node found in PATH"
fi

begin_test ".bashrc sources .bash_aliases"
if [ -f "$TARGET_HOME/.bashrc" ] && grep -q ".bash_aliases" "$TARGET_HOME/.bashrc"; then
    pass ".bashrc sources .bash_aliases"
else
    fail ".bashrc does not source .bash_aliases"
fi

# ============================================================================
# Test 6: Environment Status Report
# ============================================================================
section "6. Environment Status Report (doctor.sh)"

DOCTOR_SCRIPT="$REPO_DIR/doctor.sh"

begin_test "doctor.sh isolated behavior & edge cases"
if bash "$SCRIPT_DIR/test_doctor.sh"; then
    pass "doctor.sh regression checks passed"
else
    fail "doctor.sh regression checks failed"
fi

begin_test "doctor.sh --help exits cleanly"
assert_exit_ok "\"$DOCTOR_SCRIPT\" --help" "doctor.sh --help" || true

begin_test "doctor.sh --version exits cleanly"
assert_exit_ok "\"$DOCTOR_SCRIPT\" --version" "doctor.sh --version" || true

begin_test "install.sh --version exits cleanly"
assert_exit_ok "\"$REPO_DIR/install.sh\" --version" "install.sh --version" || true

begin_test "doctor.sh --summary exits 0 or 1 with output"
SUMMARY_CODE=0
SUMMARY_OUT=$("$DOCTOR_SCRIPT" --summary 2>&1) || SUMMARY_CODE=$?
if [ "$SUMMARY_CODE" -le 1 ] && [[ "$SUMMARY_OUT" == *"Environment "* ]]; then
    pass "summary (exit $SUMMARY_CODE): $SUMMARY_OUT"
else
    fail "doctor.sh --summary failed (exit $SUMMARY_CODE): $SUMMARY_OUT"
fi

begin_test "doctor.sh --json produces valid JSON"
JSON_OUT=$("$DOCTOR_SCRIPT" --json 2>/dev/null || true)
if [ -n "$JSON_OUT" ]; then
    assert_valid_json "$JSON_OUT" "JSON output is valid" || true
else
    fail "doctor.sh --json produced no output"
fi

begin_test "doctor.sh JSON contains 'health' key"
assert_contains "$JSON_OUT" '"health"' "JSON has health section" || true

begin_test "doctor.sh JSON contains 'version' key"
assert_contains "$JSON_OUT" '"version"' "JSON has version section" || true

begin_test "doctor.sh JSON contains 'tools' key"
assert_contains "$JSON_OUT" '"tools"' "JSON has tools section" || true

begin_test "doctor.sh JSON contains 'dotfiles' key"
assert_contains "$JSON_OUT" '"dotfiles"' "JSON has dotfiles section" || true

begin_test "doctor.sh JSON contains 'vim_plugins' key"
assert_contains "$JSON_OUT" '"vim_plugins"' "JSON has vim_plugins section" || true

begin_test "doctor.sh JSON reports tmux tool and .tmux.conf"
if [[ "$JSON_OUT" == *'"tmux":'* && "$JSON_OUT" == *'".tmux.conf":'* ]]; then
    pass "JSON includes tmux and .tmux.conf"
else
    fail "JSON missing tmux or .tmux.conf status"
fi

begin_test "doctor.sh detects WSL"
WSL_JSON_OUT=$(WSL_DISTRO_NAME=Ubuntu "$DOCTOR_SCRIPT" --json 2>/dev/null || true)
assert_contains "$WSL_JSON_OUT" '"platform": "Windows Subsystem for Linux"' "WSL platform identified" || true

begin_test "doctor.sh full report renders tmux and exits 0 or 1"
FULL_CODE=0
FULL_OUT=$("$DOCTOR_SCRIPT" 2>&1) || FULL_CODE=$?
if [ "$FULL_CODE" -le 1 ] && [[ "$FULL_OUT" == *"Environment Configuration Settings Report"* && "$FULL_OUT" == *"tmux"* && "$FULL_OUT" == *".tmux.conf"* ]]; then
    pass "doctor.sh full report succeeded (exit $FULL_CODE)"
else
    fail "doctor.sh full report failed (exit $FULL_CODE)"
fi

# ============================================================================
# Test 7: Idempotency & Speed
# ============================================================================
section "7. Idempotency Check (install.sh re-run speed)"

begin_test "devtodo installation and rerun"
if bash "$SCRIPT_DIR/test_install_devtodo.sh"; then
    pass "devtodo is installed when missing and skipped on rerun"
else
    fail "devtodo installer regression checks failed"
fi

begin_test "install.sh re-run completes within 15 seconds"
T_START=$(date +%s)
if "$REPO_DIR/install.sh" --all --yes &>/dev/null; then
    T_END=$(date +%s)
    DURATION=$((T_END - T_START))
    assert_time_limit 15 "$DURATION" "install.sh re-run" || true
else
    fail "install.sh re-run exited with non-zero status"
fi

# ============================================================================
# Final Summary
# ============================================================================
print_summary
