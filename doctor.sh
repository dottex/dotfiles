#!/usr/bin/env bash
# ============================================================================
# doctor.sh - Environment Configuration Settings & Health Report
# Inspects and reports the health of developer tools, dotfiles, and paths.
# ============================================================================

set -e

# Colors
BOLD="\033[1m"
GREEN="\033[0;32m"
BLUE="\033[0;34m"
YELLOW="\033[0;33m"
RED="\033[0;31m"
CYAN="\033[0;36m"
GRAY="\033[0;90m"
RESET="\033[0m"

PASS_ICON="${GREEN}✔ PASS${RESET}"
WARN_ICON="${YELLOW}▲ WARN${RESET}"
FAIL_ICON="${RED}✖ FAIL${RESET}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

read_repo_version() {
    local version_file="$SCRIPT_DIR/VERSION" version=""
    if [ -f "$version_file" ] && [ -r "$version_file" ]; then
        IFS= read -r version < "$version_file" || true
        version="${version//[[:space:]]/}"
    fi
    printf '%s' "${version:-unknown}"
}

format_version() {
    local version="$1"
    if [ -z "$version" ] || [ "$version" = "unknown" ]; then
        printf 'unknown'
    elif [[ "$version" == v* ]]; then
        printf '%s' "$version"
    else
        printf 'v%s' "$version"
    fi
}

is_valid_semver() {
    [[ "$1" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
}

compare_semver() {
    local a_maj a_min a_pat b_maj b_min b_pat
    IFS=. read -r a_maj a_min a_pat <<< "$1"
    IFS=. read -r b_maj b_min b_pat <<< "$2"
    if [ "$a_maj" -ne "$b_maj" ]; then
        [ "$a_maj" -lt "$b_maj" ] && printf 'lt' || printf 'gt'
        return 0
    fi
    if [ "$a_min" -ne "$b_min" ]; then
        [ "$a_min" -lt "$b_min" ] && printf 'lt' || printf 'gt'
        return 0
    fi
    if [ "$a_pat" -ne "$b_pat" ]; then
        [ "$a_pat" -lt "$b_pat" ] && printf 'lt' || printf 'gt'
        return 0
    fi
    printf 'eq'
}

REPO_VERSION="$(read_repo_version)"
REPO_VERSION_LABEL="$(format_version "$REPO_VERSION")"

MODE="full"
if [ "$1" = "--json" ]; then
    MODE="json"
elif [ "$1" = "--summary" ] || [ "$1" = "-s" ]; then
    MODE="summary"
elif [ "$1" = "--version" ] || [ "$1" = "-v" ]; then
    echo "dotfiles $REPO_VERSION_LABEL"
    exit 0
elif [ "$1" = "--help" ] || [ "$1" = "-h" ]; then
    echo "Usage: ./doctor.sh [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  --json          Output status in JSON format"
    echo "  -s, --summary   Output concise single-block summary"
    echo "  -v, --version   Show dotfiles version"
    echo "  -h, --help      Show this help message"
    exit 0
fi

TARGET_USER="$(whoami)"
TARGET_HOME="$HOME"

# Counters for health verdict
TOTAL_CHECKS=0
PASSED_CHECKS=0
WARNING_CHECKS=0
FAILED_CHECKS=0

record_check() {
    local status="$1" # PASS, WARN, FAIL
    TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
    case "$status" in
        PASS) PASSED_CHECKS=$((PASSED_CHECKS + 1)) ;;
        WARN) WARNING_CHECKS=$((WARNING_CHECKS + 1)) ;;
        FAIL) FAILED_CHECKS=$((FAILED_CHECKS + 1)) ;;
    esac
}

json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    printf '%s' "$s"
}

json_array() {
    if [ "$#" -eq 0 ]; then
        printf '[]'
        return
    fi
    local first=true item
    printf '['
    for item in "$@"; do
        [ "$first" = true ] && first=false || printf ','
        printf '"%s"' "$(json_escape "$item")"
    done
    printf ']'
}

# ----------------------------------------------------------------------------
# 1. System & Platform Detection
# ----------------------------------------------------------------------------
HOSTNAME_STR=$(hostname 2>/dev/null || echo "unknown")
KERNEL_STR=$(uname -sr 2>/dev/null || echo "unknown")
ARCH_STR=$(uname -m 2>/dev/null || echo "unknown")

if [ -f /etc/os-release ]; then
    OS_NAME=$(grep "^PRETTY_NAME=" /etc/os-release | cut -d= -f2 | tr -d '"')
else
    OS_NAME=$(uname -s)
fi

PLATFORM="Generic Linux VM"
if [ -n "$CODESPACES" ] || [ -d "/workspaces" ]; then
    PLATFORM="GitHub Codespaces"
elif [ -n "$WSL_DISTRO_NAME" ] || { [ -r /proc/sys/kernel/osrelease ] && grep -qiE '(microsoft|wsl)' /proc/sys/kernel/osrelease; }; then
    PLATFORM="Windows Subsystem for Linux"
elif [ -f /etc/lsb-release ] && grep -qi "chromeos" /etc/lsb-release 2>/dev/null; then
    PLATFORM="ChromeOS (Crostini)"
elif [ -d "/dev/cpt" ] || [ -f "/usr/bin/sommelier" ]; then
    PLATFORM="ChromeOS (Crostini)"
fi

# ----------------------------------------------------------------------------
# 1b. Repository & Installed Version Check
# ----------------------------------------------------------------------------
GIT_COMMIT=""
GIT_TAG=""
if command -v git &>/dev/null && { [ -d "$SCRIPT_DIR/.git" ] || [ -f "$SCRIPT_DIR/.git" ]; }; then
    candidate_commit=$(git -c safe.directory="$SCRIPT_DIR" -C "$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || true)
    if [[ "$candidate_commit" =~ ^[0-9a-f]{4,40}$ ]]; then
        GIT_COMMIT="$candidate_commit"
        candidate_tag=$(git -c safe.directory="$SCRIPT_DIR" -C "$SCRIPT_DIR" describe --tags --exact-match HEAD 2>/dev/null || true)
        if [[ "$candidate_tag" =~ ^[A-Za-z0-9._+-]+$ ]]; then
            GIT_TAG="$candidate_tag"
        fi
    fi
fi

DOTFILES_VERSION_DISPLAY="$REPO_VERSION_LABEL"
if [ -n "$GIT_TAG" ] && [ -n "$GIT_COMMIT" ]; then
    DOTFILES_VERSION_DISPLAY="$REPO_VERSION_LABEL (tag: $GIT_TAG, $GIT_COMMIT)"
elif [ -n "$GIT_COMMIT" ]; then
    DOTFILES_VERSION_DISPLAY="$REPO_VERSION_LABEL ($GIT_COMMIT)"
fi

INSTALLED_VERSION=""
INSTALLED_VERSION_FILE="$TARGET_HOME/.local/state/dotfiles/version"
INSTALLED_VERSION_PATH_OK=true
for state_dir in "$TARGET_HOME/.local" "$TARGET_HOME/.local/state" "$TARGET_HOME/.local/state/dotfiles"; do
    if [ -L "$state_dir" ] || { [ -e "$state_dir" ] && [ ! -d "$state_dir" ]; }; then
        INSTALLED_VERSION_PATH_OK=false
        break
    fi
done
if [ "$INSTALLED_VERSION_PATH_OK" = true ] && { [ -L "$INSTALLED_VERSION_FILE" ] || { [ -e "$INSTALLED_VERSION_FILE" ] && [ ! -f "$INSTALLED_VERSION_FILE" ]; }; }; then
    INSTALLED_VERSION_PATH_OK=false
fi

if [ "$INSTALLED_VERSION_PATH_OK" = true ] && [ -f "$INSTALLED_VERSION_FILE" ] && [ -r "$INSTALLED_VERSION_FILE" ]; then
    IFS= read -r INSTALLED_VERSION < "$INSTALLED_VERSION_FILE" || true
    INSTALLED_VERSION="${INSTALLED_VERSION//[[:space:]]/}"
fi

if ! is_valid_semver "$REPO_VERSION"; then
    VERSION_STATUS="WARN"
    VERSION_MSG="Repo VERSION file missing or invalid"
elif [ "$INSTALLED_VERSION_PATH_OK" = false ]; then
    VERSION_STATUS="WARN"
    VERSION_MSG="Invalid installed version path ($INSTALLED_VERSION_FILE)"
elif [ ! -e "$INSTALLED_VERSION_FILE" ]; then
    VERSION_STATUS="WARN"
    VERSION_MSG="Not recorded (repo $REPO_VERSION_LABEL; run ./install.sh to record)"
elif ! is_valid_semver "$INSTALLED_VERSION"; then
    VERSION_STATUS="WARN"
    VERSION_MSG="Invalid installed version record (repo $REPO_VERSION_LABEL; run ./install.sh to repair)"
else
    case "$(compare_semver "$INSTALLED_VERSION" "$REPO_VERSION")" in
        eq)
            VERSION_STATUS="PASS"
            VERSION_MSG="Up to date ($REPO_VERSION_LABEL)"
            ;;
        lt)
            VERSION_STATUS="WARN"
            VERSION_MSG="Outdated (installed $(format_version "$INSTALLED_VERSION"), repo $REPO_VERSION_LABEL; run ./install.sh to update)"
            ;;
        gt)
            VERSION_STATUS="WARN"
            VERSION_MSG="Ahead of repo (installed $(format_version "$INSTALLED_VERSION"), repo $REPO_VERSION_LABEL)"
            ;;
    esac
fi

# ----------------------------------------------------------------------------
# 2. Tool Checks Helper
# ----------------------------------------------------------------------------
check_tool() {
    local cmd="$1"
    local fallback_path="$2"
    local version_flag="${3:---version}"
    
    local resolved_path=""
    local version_str="Not installed"
    local status="FAIL"

    if command -v "$cmd" &>/dev/null; then
        resolved_path=$(command -v "$cmd")
        version_str=$("$cmd" $version_flag 2>&1 | head -n 1 | tr -d '\r' || echo "installed")
        status="PASS"
    elif [ -n "$fallback_path" ] && [ -x "$fallback_path" ]; then
        resolved_path="$fallback_path"
        version_str=$("$fallback_path" $version_flag 2>&1 | head -n 1 | tr -d '\r' || echo "installed")
        status="WARN" # Installed but not in active PATH
    fi

    printf '%s|%s|%s|%s\n' "$status" "$cmd" "$resolved_path" "$version_str"
}

# Collect Tool Info
TOOL_RESULTS=()
TOOL_RESULTS+=("$(check_tool timew "$TARGET_HOME/.local/bin/timew" "--version")")
TOOL_RESULTS+=("$(check_tool todo "" "--version")")
TOOL_RESULTS+=("$(check_tool tb "$TARGET_HOME/.npm-global/bin/tb" "--version")")
TOOL_RESULTS+=("$(check_tool ghq "$TARGET_HOME/.local/bin/ghq" "--version")")
TOOL_RESULTS+=("$(check_tool fzf "$TARGET_HOME/.local/bin/fzf" "--version")")
TOOL_RESULTS+=("$(check_tool vim "" "--version")")
TOOL_RESULTS+=("$(check_tool tmux "" "-V")")
TOOL_RESULTS+=("$(check_tool git "" "--version")")
TOOL_RESULTS+=("$(check_tool gh "" "--version")")
TOOL_RESULTS+=("$(check_tool node "" "-v")")
TOOL_RESULTS+=("$(check_tool npm "" "-v")")

# ----------------------------------------------------------------------------
# 3. Dotfiles Sync & Config Health
# ----------------------------------------------------------------------------
check_dotfile_sync() {
    local target_file="$1"
    local repo_file="$2"
    local label="$3"

    if [ ! -f "$target_file" ]; then
        printf 'FAIL|%s|%s|Missing (%s not found)\n' "$label" "$target_file" "$target_file"
    elif [ -f "$repo_file" ] && cmp -s "$target_file" "$repo_file"; then
        printf 'PASS|%s|%s|In sync with repo (%s)\n' "$label" "$target_file" "$target_file"
    elif [ -f "$repo_file" ]; then
        printf 'WARN|%s|%s|Modified locally (differs from repo)\n' "$label" "$target_file"
    else
        printf 'PASS|%s|%s|Exists (%s)\n' "$label" "$target_file" "$target_file"
    fi
}

DOTFILE_RESULTS=()
DOTFILE_RESULTS+=("$(check_dotfile_sync "$TARGET_HOME/.vimrc" "$SCRIPT_DIR/.vimrc" ".vimrc")")
DOTFILE_RESULTS+=("$(check_dotfile_sync "$TARGET_HOME/.tmux.conf" "$SCRIPT_DIR/.tmux.conf" ".tmux.conf")")
DOTFILE_RESULTS+=("$(check_dotfile_sync "$TARGET_HOME/.bash_aliases" "$SCRIPT_DIR/.bash_aliases" ".bash_aliases")")

CONFIG_RESULTS=()
# Timewarrior config check
if [ -d "$TARGET_HOME/.config/timewarrior" ] && [ -d "$TARGET_HOME/.local/share/timewarrior" ]; then
    CONFIG_RESULTS+=("PASS|Timewarrior Data|Config & Database initialized")
else
    CONFIG_RESULTS+=("WARN|Timewarrior Data|Missing config/data directory")
fi

# Vimwiki directory check
if [ -d "$TARGET_HOME/wiki" ]; then
    CONFIG_RESULTS+=("PASS|Vimwiki Folder|~/wiki exists")
else
    CONFIG_RESULTS+=("WARN|Vimwiki Folder|~/wiki not created yet")
fi

# Installed dotfiles version check
CONFIG_RESULTS+=("$VERSION_STATUS|Installed Version|$VERSION_MSG")

# ----------------------------------------------------------------------------
# 4. PATH Health Checks
# ----------------------------------------------------------------------------
PATH_RESULTS=()
if [[ ":$PATH:" == *":$TARGET_HOME/.local/bin:"* ]]; then
    PATH_RESULTS+=("PASS|~/.local/bin in PATH|Present")
else
    PATH_RESULTS+=("WARN|~/.local/bin in PATH|Missing from current PATH")
fi

if [[ ":$PATH:" == *":$TARGET_HOME/.npm-global/bin:"* ]]; then
    PATH_RESULTS+=("PASS|~/.npm-global/bin in PATH|Present")
else
    # Check if NVM is active (in which case npm-global is not strictly needed)
    if command -v node &>/dev/null && [[ "$(command -v node)" == *".nvm"* ]]; then
        PATH_RESULTS+=("PASS|Node & NPM PATH|Managed by active NVM environment")
    else
        PATH_RESULTS+=("WARN|~/.npm-global/bin in PATH|Missing from current PATH")
    fi
fi

# ----------------------------------------------------------------------------
# 5. Vim Plugins Count & Integrity
# ----------------------------------------------------------------------------
VIM_PACK_DIR="$TARGET_HOME/.vim/pack/plugins/start"
EXPECTED_PLUGINS=("vim-sensible" "vim-surround" "vim-commentary" "vim-fugitive" "vim-repeat" "vimwiki" "vim-wakatime" "fzf" "fzf.vim")
INSTALLED_PLUGINS=()
MISSING_PLUGINS=()

for p in "${EXPECTED_PLUGINS[@]}"; do
    if [ -d "$VIM_PACK_DIR/$p" ]; then
        INSTALLED_PLUGINS+=("$p")
    else
        MISSING_PLUGINS+=("$p")
    fi
done

VIM_PLUGINS_TOTAL=${#EXPECTED_PLUGINS[@]}
VIM_PLUGINS_INSTALLED=${#INSTALLED_PLUGINS[@]}

if [ "$VIM_PLUGINS_INSTALLED" -eq "$VIM_PLUGINS_TOTAL" ]; then
    PLUGIN_STATUS="PASS"
    PLUGIN_MSG="All $VIM_PLUGINS_TOTAL plugins installed"
elif [ "$VIM_PLUGINS_INSTALLED" -gt 0 ]; then
    PLUGIN_STATUS="WARN"
    PLUGIN_MSG="$VIM_PLUGINS_INSTALLED/$VIM_PLUGINS_TOTAL plugins installed (Missing: ${MISSING_PLUGINS[*]})"
else
    PLUGIN_STATUS="FAIL"
    PLUGIN_MSG="No plugins found in $VIM_PACK_DIR"
fi

# ----------------------------------------------------------------------------
# Compute Check Statistics
# ----------------------------------------------------------------------------
for row in "${TOOL_RESULTS[@]}" "${DOTFILE_RESULTS[@]}" "${CONFIG_RESULTS[@]}" "${PATH_RESULTS[@]}"; do
    IFS='|' read -r st _ <<< "$row"
    record_check "$st"
done
record_check "$PLUGIN_STATUS"

# ============================================================================
# JSON Output Mode
# ============================================================================
if [ "$MODE" = "json" ]; then
    cat << EOF
{
  "system": {
    "hostname": "$(json_escape "$HOSTNAME_STR")",
    "os": "$(json_escape "$OS_NAME")",
    "kernel": "$(json_escape "$KERNEL_STR")",
    "arch": "$(json_escape "$ARCH_STR")",
    "user": "$(json_escape "$TARGET_USER")",
    "home": "$(json_escape "$TARGET_HOME")",
    "platform": "$(json_escape "$PLATFORM")"
  },
  "version": {
    "repo": "$(json_escape "$REPO_VERSION")",
    "git_tag": "$(json_escape "$GIT_TAG")",
    "git_commit": "$(json_escape "$GIT_COMMIT")",
    "installed": "$(json_escape "$INSTALLED_VERSION")",
    "status": "$(json_escape "$VERSION_STATUS")",
    "message": "$(json_escape "$VERSION_MSG")"
  },
  "health": {
    "total_checks": $TOTAL_CHECKS,
    "passed": $PASSED_CHECKS,
    "warnings": $WARNING_CHECKS,
    "failed": $FAILED_CHECKS,
    "status": "$([ $FAILED_CHECKS -eq 0 ] && echo "HEALTHY" || echo "DEGRADED")"
  },
  "tools": {
$(
    first=true
    for row in "${TOOL_RESULTS[@]}"; do
        IFS='|' read -r st name path ver <<< "$row"
        [ "$first" = true ] && first=false || echo ","
        printf '    "%s": {"status": "%s", "path": "%s", "version": "%s"}' \
            "$(json_escape "$name")" "$(json_escape "$st")" "$(json_escape "$path")" "$(json_escape "$ver")"
    done
)
  },
  "dotfiles": {
$(
    first=true
    for row in "${DOTFILE_RESULTS[@]}"; do
        IFS='|' read -r st name path msg <<< "$row"
        [ "$first" = true ] && first=false || echo ","
        printf '    "%s": {"status": "%s", "path": "%s", "message": "%s"}' \
            "$(json_escape "$name")" "$(json_escape "$st")" "$(json_escape "$path")" "$(json_escape "$msg")"
    done
)
  },
  "vim_plugins": {
    "status": "$PLUGIN_STATUS",
    "installed_count": $VIM_PLUGINS_INSTALLED,
    "total_expected": $VIM_PLUGINS_TOTAL,
    "installed": $(json_array "${INSTALLED_PLUGINS[@]}"),
    "missing": $(json_array "${MISSING_PLUGINS[@]}")
  }
}
EOF
    [ $FAILED_CHECKS -eq 0 ] && exit 0 || exit 1
fi

# ============================================================================
# Summary Output Mode
# ============================================================================
if [ "$MODE" = "summary" ]; then
    if [ $FAILED_CHECKS -eq 0 ]; then
        echo -e "${GREEN}✔ Environment Healthy${RESET} ($PASSED_CHECKS/$TOTAL_CHECKS checks passed, $WARNING_CHECKS warnings) | Platform: $PLATFORM | User: $TARGET_USER | Version: $REPO_VERSION_LABEL"
        exit 0
    else
        echo -e "${RED}✖ Environment Degraded${RESET} ($FAILED_CHECKS failed, $WARNING_CHECKS warnings, $PASSED_CHECKS passed) | Platform: $PLATFORM | Version: $REPO_VERSION_LABEL"
        exit 1
    fi
fi

# ============================================================================
# Full Colorized Terminal Output Mode
# ============================================================================
echo ""
echo -e "${BOLD}${CYAN}╔══════════════════════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}${CYAN}║            Environment Configuration Settings Report            ║${RESET}"
echo -e "${BOLD}${CYAN}╚══════════════════════════════════════════════════════════════════╝${RESET}"
echo ""

# Section 1: System Info
echo -e "${BOLD}${BLUE}── System & Host Context ──────────────────────────────────────────${RESET}"
printf "  %-20s %b%s%b\n" "Platform:" "$BOLD" "$PLATFORM" "$RESET"
printf "  %-20s %s\n" "Dotfiles Version:" "$DOTFILES_VERSION_DISPLAY"
printf "  %-20s %s\n" "Operating System:" "$OS_NAME ($ARCH_STR)"
printf "  %-20s %s\n" "Kernel:" "$KERNEL_STR"
printf "  %-20s %s (%s)\n" "User & Home:" "$TARGET_USER" "$TARGET_HOME"
printf "  %-20s %s\n" "Shell:" "$SHELL"
echo ""

# Section 2: Core Tools
echo -e "${BOLD}${BLUE}── Developer Tools & Binaries ─────────────────────────────────────${RESET}"
printf "  %-8s %-14s %-24s %s\n" "STATUS" "TOOL" "VERSION" "PATH"
echo -e "  ${GRAY}──────   ────────────── ──────────────────────── ────────────────────${RESET}"

for row in "${TOOL_RESULTS[@]}"; do
    IFS='|' read -r st name path ver <<< "$row"
    ver="${ver:0:22}"

    case "$st" in
        PASS) icon="$PASS_ICON" ;;
        WARN) icon="$WARN_ICON" ;;
        FAIL) icon="$FAIL_ICON" ;;
    esac

    printf "  %b  %b%-14s%b %-24s %b%s%b\n" "$icon" "$BOLD" "$name" "$RESET" "$ver" "$GRAY" "$path" "$RESET"
done
echo ""

# Section 3: Dotfiles & Configs
echo -e "${BOLD}${BLUE}── Dotfiles & Configuration Health ────────────────────────────────${RESET}"
for row in "${DOTFILE_RESULTS[@]}"; do
    IFS='|' read -r st label _ msg <<< "$row"

    case "$st" in
        PASS) icon="$PASS_ICON" ;;
        WARN) icon="$WARN_ICON" ;;
        FAIL) icon="$FAIL_ICON" ;;
    esac

    printf "  %b  %b%-22s%b %s\n" "$icon" "$BOLD" "$label" "$RESET" "$msg"
done
for row in "${CONFIG_RESULTS[@]}"; do
    IFS='|' read -r st label msg <<< "$row"

    case "$st" in
        PASS) icon="$PASS_ICON" ;;
        WARN) icon="$WARN_ICON" ;;
        FAIL) icon="$FAIL_ICON" ;;
    esac

    printf "  %b  %b%-22s%b %s\n" "$icon" "$BOLD" "$label" "$RESET" "$msg"
done
echo ""

# Section 4: PATH & Environment
echo -e "${BOLD}${BLUE}── Shell PATH & Exports ───────────────────────────────────────────${RESET}"
for row in "${PATH_RESULTS[@]}"; do
    IFS='|' read -r st label msg <<< "$row"

    case "$st" in
        PASS) icon="$PASS_ICON" ;;
        WARN) icon="$WARN_ICON" ;;
        FAIL) icon="$FAIL_ICON" ;;
    esac

    printf "  %b  %b%-26s%b %s\n" "$icon" "$BOLD" "$label" "$RESET" "$msg"
done
echo ""

# Section 5: Vim Plugins
echo -e "${BOLD}${BLUE}── Vim Plugins (~/.vim/pack/plugins/start) ────────────────────────${RESET}"
case "$PLUGIN_STATUS" in
    PASS) icon="$PASS_ICON" ;;
    WARN) icon="$WARN_ICON" ;;
    FAIL) icon="$FAIL_ICON" ;;
esac
printf "  %b  %s (%d/%d active)\n" "$icon" "$PLUGIN_MSG" "$VIM_PLUGINS_INSTALLED" "$VIM_PLUGINS_TOTAL"

if [ "$VIM_PLUGINS_INSTALLED" -gt 0 ]; then
    echo -e "  ${GRAY}Active:${RESET} $(echo "${INSTALLED_PLUGINS[*]}" | tr ' ' ', ')"
fi
echo ""

# Section 6: Overall Verdict
echo -e "${BOLD}${BLUE}── Overall Health Verdict ─────────────────────────────────────────${RESET}"
if [ "$FAILED_CHECKS" -eq 0 ] && [ "$WARNING_CHECKS" -eq 0 ]; then
    echo -e "  ${GREEN}${BOLD}✔ ALL SYSTEMS OPERATIONAL${RESET} ($PASSED_CHECKS/$TOTAL_CHECKS checks passed with 0 warnings)"
elif [ "$FAILED_CHECKS" -eq 0 ]; then
    echo -e "  ${YELLOW}${BOLD}▲ OPERATIONAL WITH WARNINGS${RESET} ($PASSED_CHECKS passed, $WARNING_CHECKS warnings)"
else
    echo -e "  ${RED}${BOLD}✖ ACTION REQUIRED${RESET} ($FAILED_CHECKS checks failed, $WARNING_CHECKS warnings, $PASSED_CHECKS passed)"
fi
echo ""

[ "$FAILED_CHECKS" -eq 0 ] && exit 0 || exit 1
