#!/usr/bin/env bash
# ============================================================================
# install.sh - Universal Environment Bootstrap & Dotfiles Installer
# Compatible with: WSL, ChromeOS, GitHub Codespaces, Linux VMs
# ============================================================================

set -e

# Color definitions for output
BOLD="\033[1m"
GREEN="\033[0;32m"
BLUE="\033[0;34m"
YELLOW="\033[0;33m"
RED="\033[0;31m"
RESET="\033[0m"

log_info()    { echo -e "${BLUE}[INFO]${RESET} $*"; }
log_success() { echo -e "${GREEN}[SUCCESS]${RESET} $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${RESET} $*"; }
log_error()   { echo -e "${RED}[ERROR]${RESET} $*"; }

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

REPO_VERSION="$(read_repo_version)"
REPO_VERSION_LABEL="$(format_version "$REPO_VERSION")"

usage() {
    cat <<'EOF'
Usage: ./install.sh [--only COMPONENTS | --all] [--yes] [--dry-run]
       ./install.sh [--version | --help]

Components: vimrc, tmux, bash, tools, vim-plugins
  --only LIST      Install comma-separated components
  --all            Install all components
  --yes            Skip interactive confirmation
  --dry-run        Preview without making changes
  -v, --version    Show dotfiles version
  --help           Show this help
EOF
}

declare -A SELECTED=()
ALL_COMPONENTS=(vimrc tmux bash tools vim-plugins)
SELECTION=""
YES=false
DRY_RUN=false

select_components() {
    local list="$1" component
    if [[ -z "$list" || "$list" == ,* || "$list" == *, || "$list" == *,,* ]]; then
        log_error "Component list must not be empty."
        return 1
    fi
    local components
    IFS=, read -r -a components <<< "$list"
    for component in "${components[@]}"; do
        case "$component" in
            vimrc|tmux|bash|tools|vim-plugins) SELECTED["$component"]=1 ;;
            *) log_error "Unknown component: $component"; return 1 ;;
        esac
    done
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --only)
            if [ -n "$SELECTION" ] || [ "$#" -lt 2 ]; then
                log_error "--only requires one component list and cannot be combined with --all."
                exit 1
            fi
            SELECTION=only
            select_components "$2"
            shift 2
            ;;
        --all)
            if [ -n "$SELECTION" ]; then
                log_error "--all cannot be combined with another selection."
                exit 1
            fi
            SELECTION=all
            shift
            ;;
        --yes) YES=true; shift ;;
        --dry-run) DRY_RUN=true; shift ;;
        -v|--version) echo "dotfiles $REPO_VERSION_LABEL"; exit 0 ;;
        --help) usage; exit 0 ;;
        *) log_error "Unknown option: $1"; usage; exit 1 ;;
    esac
done

UNATTENDED=false
if [ "$YES" = true ] || [ ! -t 0 ] || [ "${CODESPACES:-}" = true ]; then
    UNATTENDED=true
fi

if [ -z "$SELECTION" ]; then
    if [ "${CODESPACES:-}" = true ]; then
        SELECTION=all
    elif [ -t 0 ]; then
        echo "Components: ${ALL_COMPONENTS[*]}"
        printf 'Select comma-separated components (empty to cancel): '
        if ! IFS= read -r choices; then
            log_error "Could not read selection."
            exit 1
        fi
        if [ -z "$choices" ]; then
            log_info "Nothing selected."
            exit 0
        fi
        select_components "$choices"
        if [ "$YES" != true ]; then
            printf 'Install selected components (%s)? [y/N] ' "$choices"
            if ! IFS= read -r answer; then
                log_error "Could not read confirmation."
                exit 1
            fi
            case "$answer" in
                y|Y|yes|YES) ;;
                *) log_info "Cancelled."; exit 0 ;;
            esac
        fi
    else
        log_error "Non-interactive installation requires --only or --all."
        exit 1
    fi
fi
if [ "$SELECTION" = all ]; then
    for component in "${ALL_COMPONENTS[@]}"; do SELECTED["$component"]=1; done
fi

selected() { [ "${SELECTED[$1]:-}" = 1 ]; }

START_TIME=$(date +%s)

# ----------------------------------------------------------------------------
# 1. Determine Execution Context & User Information
# ----------------------------------------------------------------------------

# Identify target non-root user if running as root
if [ "$(id -u)" -eq 0 ]; then
    IS_ROOT=true
    if [ -n "$SUDO_USER" ] && [ "$SUDO_USER" != "root" ]; then
        TARGET_USER="$SUDO_USER"
    else
        # Try to find UID 1000 user (standard on Codespaces and Crostini)
        TARGET_USER=$(getent passwd | awk -F: '$3 == 1000 {print $1}')
        if [ -z "$TARGET_USER" ]; then
            TARGET_USER=$(whoami)
        fi
    fi
else
    IS_ROOT=false
    TARGET_USER="$(whoami)"
fi

TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
if [ -z "$TARGET_HOME" ]; then
    TARGET_HOME="$HOME"
fi

log_info "Running dotfiles ${BOLD}$REPO_VERSION_LABEL${RESET} setup for user: ${BOLD}$TARGET_USER${RESET} (Home: $TARGET_HOME)"

# Helper functions for privilege separation
run_as_target_user() {
    if [ "$IS_ROOT" = true ] && [ "$TARGET_USER" != "root" ]; then
        sudo -n -u "$TARGET_USER" HOME="$TARGET_HOME" PATH="$TARGET_HOME/.npm-global/bin:$TARGET_HOME/.local/bin:$PATH" "$@"
    else
        HOME="$TARGET_HOME" PATH="$TARGET_HOME/.npm-global/bin:$TARGET_HOME/.local/bin:$PATH" "$@"
    fi
}

run_as_root() {
    if [ "$IS_ROOT" = true ]; then
        "$@"
    elif command -v sudo &>/dev/null; then
        if [ "$UNATTENDED" = true ]; then
            sudo -n "$@"
        else
            sudo "$@"
        fi
    else
        log_error "Root privileges required for '$*' but sudo is not available."
        return 1
    fi
}

MANAGED_STATE_DIR="$TARGET_HOME/.local/state/dotfiles"
MANAGED_CHECKSUMS_FILE="$MANAGED_STATE_DIR/checksums"
MANAGED_VERSION_FILE="$MANAGED_STATE_DIR/version"

file_sha256() {
    local file="$1"
    if command -v sha256sum &>/dev/null; then
        sha256sum -- "$file" | awk '{print $1}'
    elif command -v shasum &>/dev/null; then
        shasum -a 256 -- "$file" | awk '{print $1}'
    else
        return 1
    fi
}

check_managed_state_dir() {
    local dir
    for dir in "$TARGET_HOME/.local" "$TARGET_HOME/.local/state" "$MANAGED_STATE_DIR"; do
        if [ -L "$dir" ] || { [ -e "$dir" ] && [ ! -d "$dir" ]; }; then
            return 1
        fi
    done
    return 0
}

check_managed_state_file() {
    local file="$1"
    check_managed_state_dir || return 1
    if [ -L "$file" ] || { [ -e "$file" ] && [ ! -f "$file" ]; }; then
        return 1
    fi
    return 0
}

check_managed_state_paths() {
    check_managed_state_file "$MANAGED_CHECKSUMS_FILE"
}

record_installed_version() {
    local existing="" temp
    [ -n "$REPO_VERSION" ] && [ "$REPO_VERSION" != "unknown" ] || return 0
    if ! check_managed_state_file "$MANAGED_VERSION_FILE"; then
        log_warn "Skipping installed version update; invalid state path: $MANAGED_VERSION_FILE"
        return 0
    fi
    if [ -f "$MANAGED_VERSION_FILE" ] && [ -r "$MANAGED_VERSION_FILE" ]; then
        IFS= read -r existing < "$MANAGED_VERSION_FILE" || true
        existing="${existing//[[:space:]]/}"
    fi
    if [ "$existing" = "$REPO_VERSION" ]; then
        return 0
    fi
    run_as_target_user mkdir -p "$MANAGED_STATE_DIR" || return 0
    temp=$(run_as_target_user mktemp "${MANAGED_VERSION_FILE}.tmp.XXXXXX") || return 0
    if ! run_as_target_user bash -c 'printf "%s\n" "$1" > "$2"' _ "$REPO_VERSION" "$temp"; then
        run_as_target_user rm -f -- "$temp"
        return 0
    fi
    if ! run_as_target_user mv -fT -- "$temp" "$MANAGED_VERSION_FILE"; then
        run_as_target_user rm -f -- "$temp"
        return 0
    fi
}

get_managed_checksum() {
    local name="$1"
    check_managed_state_paths && [ -f "$MANAGED_CHECKSUMS_FILE" ] || return 1
    awk -v target="$name" 'NF == 2 && $2 == target && $1 ~ /^[0-9a-fA-F]{64}$/ { hash = $1 } END { if (hash != "") print hash }' "$MANAGED_CHECKSUMS_FILE"
}

is_git_repo_dotfile_version() {
    local name="$1" target="$2" blob_oid
    command -v git &>/dev/null || return 1
    [ -d "$SCRIPT_DIR/.git" ] || [ -f "$SCRIPT_DIR/.git" ] || return 1
    blob_oid=$(git hash-object -- "$target" 2>/dev/null || true)
    [ -n "$blob_oid" ] || return 1
    git -c safe.directory="$SCRIPT_DIR" -C "$SCRIPT_DIR" log --all -m --raw --no-abbrev --format='' -- "$name" 2>/dev/null |
        awk -v oid="$blob_oid" '$4 == oid && $4 !~ /^0+$/ { found = 1; exit } END { exit !found }'
}

is_managed_dotfile() {
    local source="$1" target="$2" name recorded_hash target_hash
    [ ! -L "$target" ] && [ -f "$target" ] || return 1
    name=$(basename "$source")
    recorded_hash=$(get_managed_checksum "$name" 2>/dev/null || true)
    if [ -n "$recorded_hash" ]; then
        target_hash=$(file_sha256 "$target" 2>/dev/null || true)
        if [ -n "$target_hash" ] && [ "$target_hash" = "$recorded_hash" ]; then
            return 0
        fi
    fi
    is_git_repo_dotfile_version "$name" "$target"
}

record_managed_checksum() {
    local source="$1" name hash existing temp
    hash=$(file_sha256 "$source" 2>/dev/null || true)
    [ -n "$hash" ] || return 0
    name=$(basename "$source")
    if ! check_managed_state_paths; then
        log_warn "Skipping managed checksum update; invalid state path: $MANAGED_CHECKSUMS_FILE"
        return 0
    fi
    existing=$(get_managed_checksum "$name" 2>/dev/null || true)
    if [ "$existing" = "$hash" ]; then
        return 0
    fi
    run_as_target_user mkdir -p "$MANAGED_STATE_DIR" || return 0
    temp=$(run_as_target_user mktemp "${MANAGED_CHECKSUMS_FILE}.tmp.XXXXXX") || return 0
    if ! run_as_target_user bash -c '
        file="$1"; name="$2"; hash="$3"; temp="$4"
        if [ -f "$file" ]; then
            awk -v target="$name" "\$2 != target" "$file" > "$temp"
        else
            : > "$temp"
        fi
        printf "%s  %s\n" "$hash" "$name" >> "$temp"
    ' _ "$MANAGED_CHECKSUMS_FILE" "$name" "$hash" "$temp"; then
        run_as_target_user rm -f -- "$temp"
        return 0
    fi
    if ! run_as_target_user mv -fT -- "$temp" "$MANAGED_CHECKSUMS_FILE"; then
        run_as_target_user rm -f -- "$temp"
        return 0
    fi
}

preview_dotfile() {
    local source="$1" target="$2"
    if [ ! -f "$source" ]; then
        log_error "Missing source: $source"
        return 1
    elif [ -f "$target" ] && cmp -s "$source" "$target"; then
        log_info "Already in sync: $target"
    elif [ -e "$target" ] && [ ! -f "$target" ] && [ ! -L "$target" ]; then
        log_error "Cannot replace non-file: $target"
        return 1
    elif [ -e "$target" ] || [ -L "$target" ]; then
        if is_managed_dotfile "$source" "$target"; then
            log_info "Would update managed $(basename "$source") at $target (no backup needed)."
        else
            log_info "Would back up $target and copy $(basename "$source")."
        fi
    else
        log_info "Would copy $(basename "$source") to $target."
    fi
}

if [ "$DRY_RUN" = true ]; then
    log_info "Dry run for $TARGET_USER ($TARGET_HOME); no changes will be made."
    for component in "${ALL_COMPONENTS[@]}"; do
        selected "$component" || continue
        case "$component" in
            vimrc) preview_dotfile "$SCRIPT_DIR/.vimrc" "$TARGET_HOME/.vimrc" ;;
            tmux) preview_dotfile "$SCRIPT_DIR/.tmux.conf" "$TARGET_HOME/.tmux.conf" ;;
            bash)
                preview_dotfile "$SCRIPT_DIR/.bash_aliases" "$TARGET_HOME/.bash_aliases"
                log_info "Would configure .bashrc and .profile, backing up changed files."
                ;;
            tools) log_info "Would check/install packages and user tools, initialize Timewarrior, and back up changed npm configuration; installed state will be checked during installation." ;;
            vim-plugins) log_info "Would check Git, install missing Vim plugins, and create $TARGET_HOME/wiki." ;;
        esac
    done
    exit 0
fi

if [ "$UNATTENDED" = true ]; then
    export GIT_TERMINAL_PROMPT=0
fi

check_startup_symlink() {
    local file="$1" kind="$2"
    [ -L "$file" ] || return 0
    if [ ! -f "$file" ] || ! grep -q ".npm-global/bin" "$file" ||
        { [ "$kind" = bashrc ] && ! grep -q ".bash_aliases" "$file"; }; then
        log_error "Refusing to edit symlinked startup file: $file"
        return 1
    fi
}

if selected bash; then
    check_startup_symlink "$TARGET_HOME/.bashrc" bashrc
    check_startup_symlink "$TARGET_HOME/.profile" profile
fi

backup_file() {
    local file="$1" backup base suffix=0
    base="${file}.backup.$(date +%Y%m%d%H%M%S)"
    backup="$base"
    while [ -e "$backup" ] || [ -L "$backup" ]; do
        suffix=$((suffix + 1))
        backup="$base.$suffix"
    done
    if [ -L "$file" ]; then
        run_as_target_user ln -P -- "$file" "$backup" || return 1
    else
        run_as_target_user bash -c 'set -C; : > "$1"' _ "$backup" || return 1
        if ! run_as_target_user cp -p -- "$file" "$backup"; then
            run_as_target_user rm -f -- "$backup"
            return 1
        fi
    fi
    log_info "Backed up $file to $backup"
}

check_destination() {
    local file="$1"
    if [ -e "$file" ] && [ ! -f "$file" ] && [ ! -L "$file" ]; then
        log_error "Cannot replace non-file: $file"
        return 1
    fi
}

install_dotfile() {
    local source="$1" target="$2" temp managed=false
    [ -f "$source" ] || { log_error "Missing source: $source"; return 1; }
    check_destination "$target"
    if [ -f "$target" ] && cmp -s "$source" "$target"; then
        if [ ! -L "$target" ]; then
            record_managed_checksum "$source"
        fi
        return 0
    fi
    if is_managed_dotfile "$source" "$target"; then
        managed=true
    fi
    temp=$(run_as_target_user mktemp "${target}.tmp.XXXXXX")
    if ! run_as_target_user cp -- "$source" "$temp" || ! run_as_target_user chmod --reference="$source" "$temp"; then
        run_as_target_user rm -f -- "$temp"
        return 1
    fi
    if [ "$managed" = false ] && { [ -e "$target" ] || [ -L "$target" ]; } && ! backup_file "$target"; then
        run_as_target_user rm -f -- "$temp"
        return 1
    fi
    if ! run_as_target_user mv -fT -- "$temp" "$target"; then
        run_as_target_user rm -f -- "$temp"
        return 1
    fi
    record_managed_checksum "$source"
    if [ "$managed" = true ]; then
        log_success "Updated managed $(basename "$source") at $target"
    else
        log_success "Copied $(basename "$source") to $target"
    fi
}

# ----------------------------------------------------------------------------
# 2. System Packages (timewarrior, devtodo, tmux, git, curl, wget, unzip, vim)
# ----------------------------------------------------------------------------
if selected tools; then
# Detect NVM if present in user or system paths
for nvm_path in "$TARGET_HOME/.nvm/nvm.sh" "/usr/local/nvm/nvm.sh" "/usr/share/nvm/init-nvm.sh"; do
    if [ -s "$nvm_path" ]; then
        export NVM_DIR="$(dirname "$nvm_path")"
        [ -s "$nvm_path" ] && \. "$nvm_path" 2>/dev/null || true
        break
    fi
done

log_info "Checking system packages..."

REQUIRED_PACKAGES=()
command -v timew &>/dev/null || REQUIRED_PACKAGES+=("timewarrior")
command -v todo &>/dev/null  || REQUIRED_PACKAGES+=("devtodo")
command -v tmux &>/dev/null  || REQUIRED_PACKAGES+=("tmux")
command -v fzf &>/dev/null   || REQUIRED_PACKAGES+=("fzf")
command -v git &>/dev/null   || REQUIRED_PACKAGES+=("git")
command -v curl &>/dev/null  || REQUIRED_PACKAGES+=("curl")
command -v wget &>/dev/null  || REQUIRED_PACKAGES+=("wget")
command -v unzip &>/dev/null || REQUIRED_PACKAGES+=("unzip")
command -v vim &>/dev/null   || REQUIRED_PACKAGES+=("vim")
command -v node &>/dev/null  || REQUIRED_PACKAGES+=("nodejs")
command -v npm &>/dev/null   || REQUIRED_PACKAGES+=("npm")

if [ ${#REQUIRED_PACKAGES[@]} -gt 0 ]; then
    log_info "Installing missing packages: ${REQUIRED_PACKAGES[*]}..."
    if command -v apt-get &>/dev/null; then
        export DEBIAN_FRONTEND=noninteractive
        run_as_root apt-get update -qq
        run_as_root apt-get install -y -qq "${REQUIRED_PACKAGES[@]}" ca-certificates
        log_success "System packages installed successfully."
    else
        log_warn "apt-get not detected. Please ensure the following are installed: ${REQUIRED_PACKAGES[*]}"
    fi
else
    log_info "All required system packages are already installed."
fi

# ----------------------------------------------------------------------------
# 3. Create Persistent User Directories & Pre-init Configurations
# ----------------------------------------------------------------------------
log_info "Setting up directories in $TARGET_HOME..."
run_as_target_user mkdir -p "$TARGET_HOME/.local/bin"

# Pre-initialize Timewarrior configuration so it doesn't block on first-run prompt
run_as_target_user mkdir -p "$TARGET_HOME/.config/timewarrior/extensions"
run_as_target_user mkdir -p "$TARGET_HOME/.local/share/timewarrior/data"
run_as_target_user touch "$TARGET_HOME/.config/timewarrior/timewarrior.cfg"

# ----------------------------------------------------------------------------
# 4. Node & NPM Setup (with NVM Auto-Detection)
# ----------------------------------------------------------------------------
USING_NVM=false
for nvm_path in "$TARGET_HOME/.nvm/nvm.sh" "/usr/local/nvm/nvm.sh" "/usr/share/nvm/init-nvm.sh"; do
    if [ -s "$nvm_path" ]; then
        export NVM_DIR="$(dirname "$nvm_path")"
        [ -s "$nvm_path" ] && \. "$nvm_path" 2>/dev/null || true
        if command -v nvm &>/dev/null; then
            USING_NVM=true
            log_info "Detected NVM ($nvm_path). Node $(node -v 2>/dev/null || true) is active."
            break
        fi
    fi
done

if command -v npm &>/dev/null; then
    NPM_USERCONFIG=$(run_as_target_user npm config get userconfig)
    if [ -z "$NPM_USERCONFIG" ] || [ "$NPM_USERCONFIG" = undefined ]; then
        log_error "Could not determine npm user configuration."
        exit 1
    fi
    if [ "$USING_NVM" = true ]; then
        log_info "NVM is active. Keeping npm prefix clean for NVM version isolation."
        if [ -f "$NPM_USERCONFIG" ] && grep -qE '^[[:space:]]*prefix[[:space:]]*=' "$NPM_USERCONFIG"; then
            if [ -L "$NPM_USERCONFIG" ]; then
                log_error "Refusing to edit symlinked npm config: $NPM_USERCONFIG"
                exit 1
            fi
            backup_file "$NPM_USERCONFIG"
            run_as_target_user npm config delete prefix
        fi
    else
        log_info "System Node detected. Configuring npm prefix at $TARGET_HOME/.npm-global..."
        run_as_target_user mkdir -p "$TARGET_HOME/.npm-global"
        CURRENT_PREFIX=$(run_as_target_user npm config get prefix)
        if [ "$CURRENT_PREFIX" != "$TARGET_HOME/.npm-global" ]; then
            if [ -L "$NPM_USERCONFIG" ]; then
                log_error "Refusing to edit symlinked npm config: $NPM_USERCONFIG"
                exit 1
            fi
            check_destination "$NPM_USERCONFIG"
            if [ -e "$NPM_USERCONFIG" ]; then backup_file "$NPM_USERCONFIG"; fi
            run_as_target_user npm config set prefix "$TARGET_HOME/.npm-global"
        fi
    fi
    
    # Install taskbook if not present
    if ! command -v tb &>/dev/null && [ ! -f "$TARGET_HOME/.npm-global/bin/tb" ]; then
        log_info "Installing taskbook (tb)..."
        run_as_target_user npm install -g --silent taskbook
        log_success "Taskbook installed."
    else
        log_info "Taskbook is already installed."
    fi
else
    log_warn "npm not available. Skipping taskbook installation."
fi

# ----------------------------------------------------------------------------
# 5. Install ghq (GitHub Repository Manager)
# ----------------------------------------------------------------------------
if [ ! -f "$TARGET_HOME/.local/bin/ghq" ] && ! command -v ghq &>/dev/null; then
    log_info "Installing ghq into $TARGET_HOME/.local/bin..."
    ARCH=$(uname -m)
    case "$ARCH" in
        x86_64)  GHQ_ARCH="linux_amd64" ;;
        aarch64|arm64) GHQ_ARCH="linux_arm64" ;;
        *) GHQ_ARCH="linux_amd64" ;;
    esac

    GHQ_URL=$(curl -s "https://api.github.com/repos/x-motemen/ghq/releases/latest" 2>/dev/null | grep "browser_download_url.*${GHQ_ARCH}.zip" | cut -d '"' -f 4 | head -n 1 || true)
    
    if [ -z "$GHQ_URL" ]; then
        # Fallback to known release URL if GitHub API rate limit is reached
        GHQ_URL="https://github.com/x-motemen/ghq/releases/download/v1.7.1/ghq_${GHQ_ARCH}.zip"
    fi

    TMP_DIR=$(run_as_target_user mktemp -d)
    if run_as_target_user curl -fsSL "$GHQ_URL" -o "$TMP_DIR/ghq.zip"; then
        run_as_target_user unzip -q "$TMP_DIR/ghq.zip" -d "$TMP_DIR"
        run_as_target_user find "$TMP_DIR" -name ghq -type f -exec mv {} "$TARGET_HOME/.local/bin/ghq" \;
        run_as_target_user chmod +x "$TARGET_HOME/.local/bin/ghq"
        log_success "ghq installed."
    else
        log_warn "Failed to download ghq."
    fi
    run_as_target_user find "$TMP_DIR" -depth -delete
else
    log_info "ghq is already installed."
fi

# Fallback fzf binary installation if not available via package manager
if [ ! -f "$TARGET_HOME/.local/bin/fzf" ] && ! command -v fzf &>/dev/null; then
    log_info "Installing fzf binary into $TARGET_HOME/.local/bin..."
    ARCH=$(uname -m)
    case "$ARCH" in
        x86_64)  FZF_ARCH="linux_amd64" ;;
        aarch64|arm64) FZF_ARCH="linux_arm64" ;;
        *) FZF_ARCH="linux_amd64" ;;
    esac

    FZF_URL=$(curl -s "https://api.github.com/repos/junegunn/fzf/releases/latest" 2>/dev/null | grep "browser_download_url.*${FZF_ARCH}.tar.gz" | cut -d '"' -f 4 | head -n 1 || true)
    if [ -z "$FZF_URL" ]; then
        FZF_URL="https://github.com/junegunn/fzf/releases/download/v0.58.0/fzf-0.58.0-${FZF_ARCH}.tar.gz"
    fi

    TMP_DIR=$(run_as_target_user mktemp -d)
    if run_as_target_user curl -fsSL "$FZF_URL" -o "$TMP_DIR/fzf.tar.gz"; then
        run_as_target_user tar -xzf "$TMP_DIR/fzf.tar.gz" -C "$TMP_DIR"
        run_as_target_user mv "$TMP_DIR/fzf" "$TARGET_HOME/.local/bin/fzf"
        run_as_target_user chmod +x "$TARGET_HOME/.local/bin/fzf"
        log_success "fzf binary installed."
    else
        log_warn "Failed to download fzf binary."
    fi
    run_as_target_user find "$TMP_DIR" -depth -delete
fi
fi

# ----------------------------------------------------------------------------
# 6. Vim Plugins (Native Vim 8+ Packages)
# ----------------------------------------------------------------------------
if selected vim-plugins; then
if ! command -v git &>/dev/null; then
    log_error "Git is required for Vim plugins. Install it or select tools as well."
    exit 1
fi
log_info "Installing/updating Vim plugins..."
VIM_PACK_DIR="$TARGET_HOME/.vim/pack/plugins/start"
run_as_target_user mkdir -p "$VIM_PACK_DIR" "$TARGET_HOME/wiki"

PLUGINS=(
    "https://github.com/tpope/vim-sensible.git"
    "https://github.com/tpope/vim-surround.git"
    "https://github.com/tpope/vim-commentary.git"
    "https://github.com/tpope/vim-fugitive.git"
    "https://github.com/tpope/vim-repeat.git"
    "https://github.com/vimwiki/vimwiki.git"
    "https://github.com/wakatime/vim-wakatime.git"
    "https://github.com/junegunn/fzf.git"
    "https://github.com/junegunn/fzf.vim.git"
)

for repo in "${PLUGINS[@]}"; do
    plugin_name=$(basename "$repo" .git)
    plugin_path="$VIM_PACK_DIR/$plugin_name"
    if [ ! -d "$plugin_path" ]; then
        log_info "  -> Cloning $plugin_name..."
        run_as_target_user git clone --depth 1 -q "$repo" "$plugin_path"
    else
        log_info "  -> $plugin_name is already present."
    fi
done
fi

# ----------------------------------------------------------------------------
# 7. Dotfiles & Shell Configuration
# ----------------------------------------------------------------------------
update_startup_file() {
    local file="$1" kind="$2" temp need_path=false need_aliases=false
    if [ -L "$file" ] && [ ! -f "$file" ]; then
        log_error "Refusing to edit dangling startup symlink: $file"
        return 1
    fi
    [ -f "$file" ] || return 0
    grep -q ".npm-global/bin" "$file" || need_path=true
    if [ "$kind" = bashrc ] && ! grep -q ".bash_aliases" "$file"; then
        need_aliases=true
    fi
    if [ "$need_path" = false ] && [ "$need_aliases" = false ]; then return 0; fi
    if [ -L "$file" ]; then
        log_error "Refusing to edit symlinked startup file: $file"
        return 1
    fi
    temp=$(run_as_target_user mktemp "${file}.tmp.XXXXXX")
    if ! run_as_target_user cp -p -- "$file" "$temp"; then
        run_as_target_user rm -f -- "$temp"
        return 1
    fi
    if ! {
        if [ "$need_path" = true ]; then
            if [ "$kind" = bashrc ]; then
                printf '\n%s\n' 'export PATH="$HOME/.npm-global/bin:$HOME/.local/bin:$PATH"'
            else
                cat <<'EOF'

# User local & npm-global PATH
if [ -d "$HOME/.npm-global/bin" ]; then
    PATH="$HOME/.npm-global/bin:$PATH"
fi
if [ -d "$HOME/.local/bin" ]; then
    PATH="$HOME/.local/bin:$PATH"
fi
export PATH
EOF
            fi
        fi
        if [ "$need_aliases" = true ]; then
            cat <<'EOF'

# Source .bash_aliases if present
if [ -f ~/.bash_aliases ]; then
    . ~/.bash_aliases
fi
EOF
        fi
    } >> "$temp"; then
        run_as_target_user rm -f -- "$temp"
        return 1
    fi
    if ! backup_file "$file" || ! run_as_target_user mv -fT -- "$temp" "$file"; then
        run_as_target_user rm -f -- "$temp"
        return 1
    fi
}

if selected vimrc; then
    install_dotfile "$SCRIPT_DIR/.vimrc" "$TARGET_HOME/.vimrc"
fi
if selected tmux; then
    install_dotfile "$SCRIPT_DIR/.tmux.conf" "$TARGET_HOME/.tmux.conf"
fi
if selected bash; then
    update_startup_file "$TARGET_HOME/.bashrc" bashrc
    update_startup_file "$TARGET_HOME/.profile" profile
    install_dotfile "$SCRIPT_DIR/.bash_aliases" "$TARGET_HOME/.bash_aliases"
fi

# ----------------------------------------------------------------------------
# 8. Record Installed Version
# ----------------------------------------------------------------------------
record_installed_version

# ----------------------------------------------------------------------------
# 9. Summary Banner
# ----------------------------------------------------------------------------
END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

echo ""
echo -e "${BOLD}${GREEN}======================================================${RESET}"
echo -e "${BOLD}${GREEN} Environment Initialization Complete ($REPO_VERSION_LABEL, ${DURATION}s)!${RESET}"
echo -e "${BOLD}${GREEN}======================================================${RESET}"
if selected tools; then
echo -e "  - ${BOLD}Timewarrior:${RESET}  $(command -v timew &>/dev/null && timew --version 2>&1 | head -n 1 || echo 'Installed (restart shell)')"
echo -e "  - ${BOLD}DevTodo:${RESET}      $(command -v todo &>/dev/null && todo --version 2>&1 | head -n 1 || echo 'Not installed')"
echo -e "  - ${BOLD}Taskbook:${RESET}     $(command -v tb &>/dev/null && tb --version 2>&1 || ([ -f "$TARGET_HOME/.npm-global/bin/tb" ] && "$TARGET_HOME/.npm-global/bin/tb" --version 2>&1) || echo 'Installed')"
echo -e "  - ${BOLD}ghq:${RESET}          $([ -f "$TARGET_HOME/.local/bin/ghq" ] && "$TARGET_HOME/.local/bin/ghq" --version 2>&1 | head -n 1 || echo 'Installed')"
echo -e "  - ${BOLD}fzf:${RESET}          $(command -v fzf &>/dev/null && fzf --version 2>&1 | head -n 1 || ([ -f "$TARGET_HOME/.local/bin/fzf" ] && "$TARGET_HOME/.local/bin/fzf" --version 2>&1 | head -n 1) || echo 'Installed')"
fi
if selected vim-plugins; then
echo -e "  - ${BOLD}Vim Plugins:${RESET}  $(ls -1 "$VIM_PACK_DIR" 2>/dev/null | wc -l) plugins in ~/.vim/pack/plugins/start"
echo -e "  - ${BOLD}Vimwiki:${RESET}      Configured with Markdown syntax (~/wiki/)"
fi
if selected bash; then
echo -e "  - ${BOLD}Shell Helpers:${RESET} env-status, test-env, today, wiki, tw, tb"
fi
if selected tmux; then
echo -e "  - ${BOLD}tmux:${RESET}         ~/.tmux.conf installed (run: tmux source ~/.tmux.conf)"
fi
echo ""
if selected bash; then
echo -e "To reload your current shell immediately, run:"
echo -e "  ${BOLD}source ~/.bashrc${RESET}"
echo ""
fi
