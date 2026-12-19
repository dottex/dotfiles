#!/usr/bin/env bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TMP_DIR=$(mktemp -d)
trap 'find "$TMP_DIR" -depth -delete' EXIT
mkdir -p "$TMP_DIR/bin" "$TMP_DIR/work"
export TEST_ROOT="$TMP_DIR"
export TEST_LOG="$TMP_DIR/calls"
export TEST_UID=1234
unset CODESPACES

cat > "$TMP_DIR/bin/mock" <<'EOF'
#!/usr/bin/env bash
case "${0##*/}" in
    id) echo "$TEST_UID" ;;
    whoami) echo testuser ;;
    getent)
        if [ "$1" = passwd ] && [ "$#" -eq 1 ]; then
            printf 'uid1000user:x:1000:1000::%s:/bin/bash\n' "$TEST_HOME"
        elif [ "$1" = passwd ] && [ "$2" = uid1000user ]; then
            printf 'uid1000user:x:1000:1000::%s:/bin/bash\n' "$TEST_HOME"
        else
            printf 'testuser:x:1234:1234::%s:/bin/bash\n' "$TEST_HOME"
        fi
        ;;
    date)
        if [ "$1" = +%Y%m%d%H%M%S ]; then echo 20000101000000; else /bin/date "$@"; fi
        ;;
    sudo)
        printf 'sudo %s\n' "$*" >> "$TEST_LOG"
        if [ "$1" = -n ]; then shift; fi
        if [ "$1" = -u ]; then shift 2; fi
        while [[ "$1" == *=* ]]; do export "$1"; shift; done
        exec "$@"
        ;;
    npm)
        printf 'npm %s\n' "$*" >> "$TEST_LOG"
        if [ "$1" = config ] && [ "$2" = get ]; then
            case "$3" in
                userconfig) echo "$TEST_HOME/.npmrc" ;;
                prefix) echo "${TEST_PREFIX:-$TEST_HOME/.npm-global}" ;;
            esac
        elif [ "$1" = config ] && [ "$2" = set ] && [ "$3" = prefix ]; then
            printf 'prefix=%s\n' "$4" >> "$TEST_HOME/.npmrc"
        elif [ "$1" = config ] && [ "$2" = delete ] && [ "$3" = prefix ]; then
            grep -v '^prefix=' "$TEST_HOME/.npmrc" > "$TEST_HOME/.npmrc.new"
            /bin/mv "$TEST_HOME/.npmrc.new" "$TEST_HOME/.npmrc"
        fi
        ;;
    cp)
        if [ "${FAIL_BACKUP:-}" = true ] && [[ "$*" == *".backup."* ]]; then exit 1; fi
        exec /bin/cp "$@"
        ;;
    mv)
        if [ "${FAIL_MOVE:-}" = true ]; then exit 1; fi
        exec /bin/mv "$@"
        ;;
    apt-get)
        printf 'apt-get %s\n' "$*" >> "$TEST_LOG"
        if [ "${ALLOW_APT_TMUX:-}" = true ]; then
            if [ "$1" = install ]; then
                case " $* " in
                    *" tmux "*) ln -s "$TEST_ROOT/bin/mock" "$TEST_TMUX_BIN/tmux" ;;
                    *) exit 1 ;;
                esac
            fi
            exit 0
        fi
        exit 1
        ;;
    git)
        if [ "$1" = hash-object ] || { [ "$1" = -c ] && [ "$3" = -C ] && [ "$5" = log ]; }; then
            exec /usr/bin/git "$@"
        fi
        printf 'git %s\n' "$*" >> "$TEST_LOG"
        exit 1
        ;;
    curl|chown)
        printf '%s %s\n' "${0##*/}" "$*" >> "$TEST_LOG"
        exit 1
        ;;
    *) echo "test version" ;;
esac
EOF
chmod +x "$TMP_DIR/bin/mock"
for tool in id whoami getent date sudo npm cp mv git apt-get curl chown timew todo tmux fzf wget unzip vim node tb ghq; do
    ln -s "$TMP_DIR/bin/mock" "$TMP_DIR/bin/$tool"
done
export PATH="$TMP_DIR/bin:$PATH"

new_home() {
    export TEST_HOME="$TMP_DIR/$1"
    mkdir "$TEST_HOME"
    : > "$TEST_LOG"
}

run_install() {
    (cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$REPO_DIR/install.sh" "$@")
}

new_home configs
printf 'original vim\n' > "$TEST_HOME/.vimrc"
printf 'original tmux\n' > "$TEST_HOME/.tmux.conf"
printf 'untouched bash\n' > "$TEST_HOME/.bashrc"
before=$(find "$TEST_HOME" -printf '%P %m %s %T@ %l\n' | sort)
run_install --only vimrc,tmux --dry-run > "$TMP_DIR/preview"
run_install --all --yes --dry-run > /dev/null
after=$(find "$TEST_HOME" -printf '%P %m %s %T@ %l\n' | sort)
test "$before" = "$after"
test ! -s "$TEST_LOG"
grep -q '\.vimrc' "$TMP_DIR/preview"
grep -q '\.tmux.conf' "$TMP_DIR/preview"
! grep -q 'Would check/install packages' "$TMP_DIR/preview"

run_install --only vimrc,tmux > /dev/null
cmp "$REPO_DIR/.vimrc" "$TEST_HOME/.vimrc"
cmp "$REPO_DIR/.tmux.conf" "$TEST_HOME/.tmux.conf"
grep -qx 'original vim' "$TEST_HOME/.vimrc.backup.20000101000000"
grep -qx 'original tmux' "$TEST_HOME/.tmux.conf.backup.20000101000000"
grep -qx 'untouched bash' "$TEST_HOME/.bashrc"
test ! -e "$TEST_HOME/wiki"
test ! -e "$TEST_HOME/.local/bin"
test -f "$TEST_HOME/.local/state/dotfiles/checksums"
test ! -s "$TEST_LOG"

run_install --only vimrc,tmux > /dev/null
test ! -e "$TEST_HOME/.vimrc.backup.20000101000000.1"
printf 'second vim\n' > "$TEST_HOME/.vimrc"
run_install --only vimrc > /dev/null
grep -qx 'original vim' "$TEST_HOME/.vimrc.backup.20000101000000"
grep -qx 'second vim' "$TEST_HOME/.vimrc.backup.20000101000000.1"

new_home links
printf 'external config\n' > "$TMP_DIR/external"
ln -s "$TMP_DIR/external" "$TEST_HOME/.vimrc"
run_install --only vimrc > /dev/null
test ! -L "$TEST_HOME/.vimrc"
test -L "$TEST_HOME/.vimrc.backup.20000101000000"
grep -qx 'external config' "$TMP_DIR/external"
cmp "$REPO_DIR/.vimrc" "$TEST_HOME/.vimrc"
ln -s "$TMP_DIR/missing" "$TEST_HOME/.tmux.conf"
run_install --only tmux > /dev/null
test -L "$TEST_HOME/.tmux.conf.backup.20000101000000"
test ! -e "$TMP_DIR/missing"

new_home bashconfig
printf 'original bashrc\n' > "$TEST_HOME/.bashrc"
printf 'original profile\n' > "$TEST_HOME/.profile"
run_install --only bash > /dev/null
grep -qx 'original bashrc' "$TEST_HOME/.bashrc.backup.20000101000000"
grep -qx 'original profile' "$TEST_HOME/.profile.backup.20000101000000"
cmp "$REPO_DIR/.bash_aliases" "$TEST_HOME/.bash_aliases"
run_install --only bash > /dev/null
test ! -e "$TEST_HOME/.bashrc.backup.20000101000000.1"
test ! -e "$TEST_HOME/.profile.backup.20000101000000.1"

new_home startup-link
ln -s "$TMP_DIR/external" "$TEST_HOME/.bashrc"
if run_install --only bash > /dev/null 2>&1; then exit 1; fi
test -L "$TEST_HOME/.bashrc"
grep -qx 'external config' "$TMP_DIR/external"

new_home profile-link
printf 'original bashrc\n' > "$TEST_HOME/.bashrc"
ln -s "$TMP_DIR/external" "$TEST_HOME/.profile"
if run_install --only bash > /dev/null 2>&1; then exit 1; fi
grep -qx 'original bashrc' "$TEST_HOME/.bashrc"
test ! -e "$TEST_HOME/.bashrc.backup.20000101000000"
test ! -e "$TEST_HOME/.bash_aliases"

new_home backup-failure
printf 'keep me\n' > "$TEST_HOME/.vimrc"
if FAIL_BACKUP=true run_install --only vimrc > /dev/null 2>&1; then exit 1; fi
grep -qx 'keep me' "$TEST_HOME/.vimrc"
test -z "$(find "$TEST_HOME" -name '*.tmp.*' -print)"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

new_home move-failure
printf 'keep on failed move\n' > "$TEST_HOME/.vimrc"
if FAIL_MOVE=true run_install --only vimrc > /dev/null 2>&1; then exit 1; fi
grep -qx 'keep on failed move' "$TEST_HOME/.vimrc"
grep -qx 'keep on failed move' "$TEST_HOME/.vimrc.backup.20000101000000"
test -z "$(find "$TEST_HOME" -name '*.tmp.*' -print)"

new_home directory-target
mkdir "$TEST_HOME/.vimrc"
if run_install --only vimrc > /dev/null 2>&1; then exit 1; fi
test -d "$TEST_HOME/.vimrc"

new_home invalid
for args in '' '--yes' '--dry-run' '--only' '--only vimrc,,tmux' '--only ,vimrc' '--only vimrc,' '--only unknown' '--all --only vimrc' '--unknown-flag'; do
    # These are fixed test cases, not user-provided shell input.
    read -r -a arguments <<< "$args"
    if run_install "${arguments[@]}" </dev/null > /dev/null 2>&1; then exit 1; fi
done
run_install --help </dev/null > "$TMP_DIR/help-output"
grep -q '^Usage: ./install.sh' "$TMP_DIR/help-output"
REPO_VER=$(tr -d '[:space:]' < "$REPO_DIR/VERSION")
[ "$(run_install --version </dev/null)" = "dotfiles v${REPO_VER}" ]
[ "$(run_install -v </dev/null)" = "dotfiles v${REPO_VER}" ]
test -z "$(find "$TEST_HOME" -mindepth 1 -print)"
test ! -s "$TEST_LOG"

new_home nvmconfig
mkdir "$TEST_HOME/.nvm"
printf 'nvm() { :; }\n' > "$TEST_HOME/.nvm/nvm.sh"
printf 'prefix=/old\nregistry=https://example.invalid/\n' > "$TEST_HOME/.npmrc"
run_install --only tools > /dev/null
grep -qx 'prefix=/old' "$TEST_HOME/.npmrc.backup.20000101000000"
! grep -q '^prefix=' "$TEST_HOME/.npmrc"
run_install --only tools > /dev/null
test ! -e "$TEST_HOME/.npmrc.backup.20000101000000.1"

new_home codespaces
CODESPACES=true run_install --dry-run </dev/null > "$TMP_DIR/codespaces-output"
grep -q 'Would check/install packages' "$TMP_DIR/codespaces-output"
test -z "$(find "$TEST_HOME" -mindepth 1 -print)"
test ! -s "$TEST_LOG"

new_home plugins
for plugin in vim-sensible vim-surround vim-commentary vim-fugitive vim-repeat vimwiki vim-wakatime fzf fzf.vim; do
    mkdir -p "$TEST_HOME/.vim/pack/plugins/start/$plugin"
done
run_install --only vim-plugins > /dev/null
test -d "$TEST_HOME/wiki"
test ! -e "$TEST_HOME/.vimrc"
test ! -e "$TEST_HOME/.local/bin"
test ! -e "$TEST_HOME/.local/state/dotfiles/checksums"
grep -qx "$REPO_VER" "$TEST_HOME/.local/state/dotfiles/version"
test ! -s "$TEST_LOG"

new_home missing-git
command() {
    if [ "$1" = -v ] && [ "$2" = git ]; then return 1; fi
    builtin command "$@"
}
export -f command
if run_install --only vim-plugins > /dev/null 2>&1; then exit 1; fi
unset -f command
test -z "$(find "$TEST_HOME" -mindepth 1 -print)"

new_home npmconfig
printf 'registry=https://example.invalid/\n' > "$TEST_HOME/.npmrc"
TEST_PREFIX=/different run_install --only tools > /dev/null
grep -qx 'registry=https://example.invalid/' "$TEST_HOME/.npmrc.backup.20000101000000"
grep -q "^prefix=$TEST_HOME/.npm-global$" "$TEST_HOME/.npmrc"
run_install --only tools > /dev/null
test ! -e "$TEST_HOME/.npmrc.backup.20000101000000.1"

new_home npm-link
ln -s "$TMP_DIR/external" "$TEST_HOME/.npmrc"
if TEST_PREFIX=/different run_install --only tools > /dev/null 2>&1; then exit 1; fi
test -L "$TEST_HOME/.npmrc"
grep -qx 'external config' "$TMP_DIR/external"

new_home rootmode
export TEST_UID=0 SUDO_USER=testuser
run_install --all --yes --dry-run > /dev/null
test ! -s "$TEST_LOG"
run_install --only vimrc > /dev/null
cmp "$REPO_DIR/.vimrc" "$TEST_HOME/.vimrc"
grep -q '^sudo -n -u testuser ' "$TEST_LOG"
! grep -q '^chown ' "$TEST_LOG"
export TEST_UID=1234
unset SUDO_USER

new_home root-uid1000
export TEST_UID=0
unset SUDO_USER
run_install --only tmux > /dev/null
cmp "$REPO_DIR/.tmux.conf" "$TEST_HOME/.tmux.conf"
grep -q '^sudo -n -u uid1000user ' "$TEST_LOG"
export TEST_UID=1234

new_home tmux-fresh
run_install --only tmux > /dev/null
cmp "$REPO_DIR/.tmux.conf" "$TEST_HOME/.tmux.conf"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"
printf '# local tmux tweak\n' >> "$TEST_HOME/.tmux.conf"
run_install --only tmux > /dev/null
cmp "$REPO_DIR/.tmux.conf" "$TEST_HOME/.tmux.conf"
test -f "$TEST_HOME/.tmux.conf.backup.20000101000000"
run_install --only tmux > /dev/null
test ! -e "$TEST_HOME/.tmux.conf.backup.20000101000000.1"

new_home tmux-directory
mkdir "$TEST_HOME/.tmux.conf"
if run_install --only tmux > /dev/null 2>&1; then exit 1; fi
test -d "$TEST_HOME/.tmux.conf"

new_home install-tmux
export TEST_TMUX_BIN="$TMP_DIR/bin-notmux"
mkdir -p "$TEST_TMUX_BIN"
for tool in bash date dirname mkdir touch cmp cp grep chmod ls wc head basename uname cut awk ln mktemp mv rm cat find; do
    ln -s "$(command -v "$tool")" "$TEST_TMUX_BIN/$tool"
done
for tool in id whoami getent sudo npm git apt-get curl chown timew todo fzf wget unzip vim node tb ghq; do
    ln -s "$TMP_DIR/bin/mock" "$TEST_TMUX_BIN/$tool"
done
ALLOW_APT_TMUX=true PATH="$TEST_TMUX_BIN" run_install --only tools > /dev/null
test -x "$TEST_TMUX_BIN/tmux"
grep -q '^apt-get install .* tmux ' "$TEST_LOG"
ALLOW_APT_TMUX=true PATH="$TEST_TMUX_BIN" run_install --only tools > /dev/null
test "$(grep -c '^apt-get install ' "$TEST_LOG")" -eq 1
unset TEST_TMUX_BIN

new_home no-apt
command() {
    if [ "$1" = -v ] && { [ "$2" = tmux ] || [ "$2" = apt-get ]; }; then
        return 1
    fi
    builtin command "$@"
}
export -f command
run_install --only tools > "$TMP_DIR/no-apt-out"
unset -f command
grep -q 'apt-get not detected.*tmux' "$TMP_DIR/no-apt-out"

new_home bash-empty
run_install --only bash > /dev/null
cmp "$REPO_DIR/.bash_aliases" "$TEST_HOME/.bash_aliases"
test ! -e "$TEST_HOME/.bashrc"
test ! -e "$TEST_HOME/.profile"

new_home bash-partial-path
printf 'export PATH="$HOME/.npm-global/bin:$PATH"\n' > "$TEST_HOME/.bashrc"
run_install --only bash > /dev/null
test -f "$TEST_HOME/.bashrc.backup.20000101000000"
grep -q '\.bash_aliases' "$TEST_HOME/.bashrc"
test "$(grep -c '\.npm-global/bin' "$TEST_HOME/.bashrc")" -eq 1

new_home bash-partial-aliases
printf 'if [ -f ~/.bash_aliases ]; then . ~/.bash_aliases; fi\n' > "$TEST_HOME/.bashrc"
run_install --only bash > /dev/null
test -f "$TEST_HOME/.bashrc.backup.20000101000000"
grep -q '\.npm-global/bin' "$TEST_HOME/.bashrc"
test "$(grep -c '\.bash_aliases' "$TEST_HOME/.bashrc")" -eq 1

new_home codespaces-only
CODESPACES=true run_install --only tmux </dev/null > /dev/null
cmp "$REPO_DIR/.tmux.conf" "$TEST_HOME/.tmux.conf"
test ! -e "$TEST_HOME/.vimrc"
test ! -e "$TEST_HOME/.bash_aliases"
test ! -s "$TEST_LOG"

new_home managed-updates
REPO_COPY="$TMP_DIR/repo-copy"
mkdir -p "$REPO_COPY"
cp "$REPO_DIR/install.sh" "$REPO_DIR/VERSION" "$REPO_DIR/.vimrc" "$REPO_DIR/.tmux.conf" "$REPO_DIR/.bash_aliases" "$REPO_COPY/"
run_copy_install() {
    (cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$REPO_COPY/install.sh" "$@")
}

run_copy_install --only vimrc,tmux > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -f "$TEST_HOME/.local/state/dotfiles/checksums"
grep -qx "$REPO_VER" "$TEST_HOME/.local/state/dotfiles/version"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

# Repo updates .vimrc -> dry-run reports no backup needed, install replaces without backup
printf '\n" repo update v2\n' >> "$REPO_COPY/.vimrc"
before=$(find "$TEST_HOME" -printf '%P %m %s %T@ %l\n' | sort)
run_copy_install --only vimrc --dry-run > "$TMP_DIR/managed-preview"
after=$(find "$TEST_HOME" -printf '%P %m %s %T@ %l\n' | sort)
test "$before" = "$after"
grep -q 'Would update managed \.vimrc.*no backup needed' "$TMP_DIR/managed-preview"

run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

# Second consecutive repo update still skips backup (checksum updated)
printf '\n" repo update v3\n' >> "$REPO_COPY/.vimrc"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

# Local user edit -> dry-run reports backup, install creates backup
printf '\n" local user edit\n' >> "$TEST_HOME/.vimrc"
run_copy_install --only vimrc --dry-run > "$TMP_DIR/local-preview"
grep -q 'Would back up .*\.vimrc' "$TMP_DIR/local-preview"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
grep -q '" local user edit' "$TEST_HOME/.vimrc.backup.20000101000000"

new_home managed-sync-register
cp "$REPO_COPY/.tmux.conf" "$TEST_HOME/.tmux.conf"
run_copy_install --only tmux > /dev/null
test -f "$TEST_HOME/.local/state/dotfiles/checksums"
printf '\n# repo tmux update\n' >> "$REPO_COPY/.tmux.conf"
run_copy_install --only tmux > /dev/null
cmp "$REPO_COPY/.tmux.conf" "$TEST_HOME/.tmux.conf"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

new_home managed-git-history
GIT_REPO="$TMP_DIR/git-repo"
mkdir -p "$GIT_REPO"
cp "$REPO_DIR/install.sh" "$GIT_REPO/"
printf '" vimrc v1\n' > "$GIT_REPO/.vimrc"
/usr/bin/git -C "$GIT_REPO" init -q
/usr/bin/git -C "$GIT_REPO" config user.name testuser
/usr/bin/git -C "$GIT_REPO" config user.email test@example.invalid
/usr/bin/git -C "$GIT_REPO" add install.sh .vimrc
/usr/bin/git -C "$GIT_REPO" commit -q -m "initial"
printf '" vimrc v2\n' > "$GIT_REPO/.vimrc"
/usr/bin/git -C "$GIT_REPO" add .vimrc
/usr/bin/git -C "$GIT_REPO" commit -q -m "update vimrc"

# Existing file matching older git commit (no checksums file yet) -> no backup
printf '" vimrc v1\n' > "$TEST_HOME/.vimrc"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$GIT_REPO/install.sh" --only vimrc --dry-run) > "$TMP_DIR/git-preview"
grep -q 'Would update managed \.vimrc.*no backup needed' "$TMP_DIR/git-preview"
test ! -e "$TEST_HOME/.local"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$GIT_REPO/install.sh" --only vimrc) > /dev/null
cmp "$GIT_REPO/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"
test -f "$TEST_HOME/.local/state/dotfiles/checksums"

# Symlink pointing to an old git-managed file still gets backed up as a symlink
new_home managed-symlink
printf '" vimrc v1\n' > "$TMP_DIR/v1-target"
ln -s "$TMP_DIR/v1-target" "$TEST_HOME/.vimrc"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$GIT_REPO/install.sh" --only vimrc) > /dev/null
test ! -L "$TEST_HOME/.vimrc"
test -L "$TEST_HOME/.vimrc.backup.20000101000000"
grep -qx '" vimrc v1' "$TMP_DIR/v1-target"

# Symlinked checksums file is never overwritten
new_home state-symlink
mkdir -p "$TEST_HOME/.local/state/dotfiles"
printf 'keep external\n' > "$TMP_DIR/ext-state"
ln -s "$TMP_DIR/ext-state" "$TEST_HOME/.local/state/dotfiles/checksums"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -L "$TEST_HOME/.local/state/dotfiles/checksums"
grep -qx 'keep external' "$TMP_DIR/ext-state"

# Missing sha256sum/shasum falls back safely to backup without failing
new_home no-sha256
printf 'old content\n' > "$TEST_HOME/.vimrc"
command() {
    if [ "$1" = -v ] && { [ "$2" = sha256sum ] || [ "$2" = shasum ]; }; then
        return 1
    fi
    builtin command "$@"
}
export -f command
run_copy_install --only vimrc > /dev/null
unset -f command
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
grep -qx 'old content' "$TEST_HOME/.vimrc.backup.20000101000000"

# Multi-dotfile checksum preservation, no duplicates, idempotent rerun, and repo rollback
new_home managed-multi
run_copy_install --only vimrc,tmux,bash > /dev/null
tmux_entry=$(grep ' \.tmux\.conf$' "$TEST_HOME/.local/state/dotfiles/checksums")
aliases_entry=$(grep ' \.bash_aliases$' "$TEST_HOME/.local/state/dotfiles/checksums")
cp "$REPO_COPY/.vimrc" "$TMP_DIR/vimrc-before-update"
printf '\n" multi update\n' >> "$REPO_COPY/.vimrc"
run_copy_install --only vimrc > /dev/null
test "$(grep -c ' \.vimrc$' "$TEST_HOME/.local/state/dotfiles/checksums")" -eq 1
grep -qxF "$tmux_entry" "$TEST_HOME/.local/state/dotfiles/checksums"
grep -qxF "$aliases_entry" "$TEST_HOME/.local/state/dotfiles/checksums"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

# Idempotent rerun does not rewrite checksums or version files
before_state=$(find "$TEST_HOME/.local/state/dotfiles/checksums" "$TEST_HOME/.local/state/dotfiles/version" -printf '%p %s %T@\n' | sort)
run_copy_install --only vimrc > /dev/null
after_state=$(find "$TEST_HOME/.local/state/dotfiles/checksums" "$TEST_HOME/.local/state/dotfiles/version" -printf '%p %s %T@\n' | sort)
test "$before_state" = "$after_state"

# Repo rollback (revert .vimrc back to previous content) updates without backup
cp "$TMP_DIR/vimrc-before-update" "$REPO_COPY/.vimrc"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

# .bash_aliases managed update & dry-run preview vs local edit
new_home managed-bash-aliases
printf 'original bashrc\n' > "$TEST_HOME/.bashrc"
run_copy_install --only bash > /dev/null
rm -f "$TEST_HOME/.bashrc.backup."*
printf '\n# repo aliases update\n' >> "$REPO_COPY/.bash_aliases"
run_copy_install --only bash --dry-run > "$TMP_DIR/bash-managed-preview"
grep -q 'Would update managed \.bash_aliases.*no backup needed' "$TMP_DIR/bash-managed-preview"
run_copy_install --only bash > /dev/null
cmp "$REPO_COPY/.bash_aliases" "$TEST_HOME/.bash_aliases"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"
printf '\n# local aliases edit\n' >> "$TEST_HOME/.bash_aliases"
run_copy_install --only bash > /dev/null
cmp "$REPO_COPY/.bash_aliases" "$TEST_HOME/.bash_aliases"
grep -q '# local aliases edit' "$TEST_HOME/.bash_aliases.backup.20000101000000"
test -z "$(find "$TEST_HOME" -name '.bashrc.backup.*' -print)"

# Cross-dotfile isolation: committed .tmux.conf content inside ~/.vimrc must NOT count as managed .vimrc
new_home managed-cross-file
GIT_CROSS="$TMP_DIR/git-cross"
mkdir -p "$GIT_CROSS"
cp "$REPO_DIR/install.sh" "$GIT_CROSS/"
printf '" real vimrc\n' > "$GIT_CROSS/.vimrc"
printf '# real tmux\n' > "$GIT_CROSS/.tmux.conf"
/usr/bin/git -C "$GIT_CROSS" init -q
/usr/bin/git -C "$GIT_CROSS" config user.name testuser
/usr/bin/git -C "$GIT_CROSS" config user.email test@example.invalid
/usr/bin/git -C "$GIT_CROSS" add install.sh .vimrc .tmux.conf
/usr/bin/git -C "$GIT_CROSS" commit -q -m "initial"
cp "$GIT_CROSS/.tmux.conf" "$TEST_HOME/.vimrc"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$GIT_CROSS/install.sh" --only vimrc) > /dev/null
cmp "$GIT_CROSS/.vimrc" "$TEST_HOME/.vimrc"
grep -qx '# real tmux' "$TEST_HOME/.vimrc.backup.20000101000000"

# Empty 0-byte target file is treated as unmanaged and backed up
new_home managed-empty-file
: > "$TEST_HOME/.vimrc"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$GIT_CROSS/install.sh" --only vimrc) > /dev/null
cmp "$GIT_CROSS/.vimrc" "$TEST_HOME/.vimrc"
test -f "$TEST_HOME/.vimrc.backup.20000101000000"
test ! -s "$TEST_HOME/.vimrc.backup.20000101000000"

# Corrupted / malformed checksums file triggers safe backup and self-heals
new_home managed-corrupt-state
mkdir -p "$TEST_HOME/.local/state/dotfiles"
printf 'not-a-valid-hash  .vimrc\ngarbage line with extra fields\n\n' > "$TEST_HOME/.local/state/dotfiles/checksums"
printf 'existing vim\n' > "$TEST_HOME/.vimrc"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
grep -qx 'existing vim' "$TEST_HOME/.vimrc.backup.20000101000000"
grep -qE '^[0-9a-f]{64}  \.vimrc$' "$TEST_HOME/.local/state/dotfiles/checksums"

# Invalid state directory / ancestor symlink / file / dir-at-checksums are safely skipped
new_home state-dir-symlink
mkdir -p "$TMP_DIR/ext-state-dir" "$TEST_HOME/.local/state"
ln -s "$TMP_DIR/ext-state-dir" "$TEST_HOME/.local/state/dotfiles"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TMP_DIR/ext-state-dir" -mindepth 1 -print)"

new_home state-parent-symlink
mkdir -p "$TMP_DIR/ext-parent-dir" "$TEST_HOME/.local"
ln -s "$TMP_DIR/ext-parent-dir" "$TEST_HOME/.local/state"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TMP_DIR/ext-parent-dir" -mindepth 1 -print)"

new_home state-dir-is-file
mkdir -p "$TEST_HOME/.local/state"
printf 'keep file\n' > "$TEST_HOME/.local/state/dotfiles"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
grep -qx 'keep file' "$TEST_HOME/.local/state/dotfiles"

new_home state-checksums-is-dir
mkdir -p "$TEST_HOME/.local/state/dotfiles/checksums"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -d "$TEST_HOME/.local/state/dotfiles/checksums"

# Symlinked version state file is never overwritten
new_home state-version-symlink
mkdir -p "$TEST_HOME/.local/state/dotfiles"
printf 'keep version\n' > "$TMP_DIR/ext-version"
ln -s "$TMP_DIR/ext-version" "$TEST_HOME/.local/state/dotfiles/version"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -L "$TEST_HOME/.local/state/dotfiles/version"
grep -qx 'keep version' "$TMP_DIR/ext-version"

# Missing VERSION file in repo falls back gracefully without failing install
new_home no-version-file
REPO_NOVER="$TMP_DIR/repo-nover"
mkdir -p "$REPO_NOVER"
cp "$REPO_DIR/install.sh" "$REPO_DIR/.vimrc" "$REPO_NOVER/"
[ "$(HOME="$TEST_HOME" bash "$REPO_NOVER/install.sh" --version </dev/null)" = "dotfiles unknown" ]
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$REPO_NOVER/install.sh" --only vimrc) > /dev/null
cmp "$REPO_NOVER/.vimrc" "$TEST_HOME/.vimrc"
test ! -e "$TEST_HOME/.local/state/dotfiles/version"

# Failed move during managed update preserves original file and checksum; retry still skips backup
new_home managed-move-failure
run_copy_install --only vimrc > /dev/null
orig_hash=$(grep ' \.vimrc$' "$TEST_HOME/.local/state/dotfiles/checksums")
cp "$TEST_HOME/.vimrc" "$TMP_DIR/vimrc-orig"
printf '\n" pending update\n' >> "$REPO_COPY/.vimrc"
if FAIL_MOVE=true run_copy_install --only vimrc > /dev/null 2>&1; then exit 1; fi
cmp "$TMP_DIR/vimrc-orig" "$TEST_HOME/.vimrc"
grep -qxF "$orig_hash" "$TEST_HOME/.local/state/dotfiles/checksums"
test -z "$(find "$TEST_HOME" -name '*.tmp.*' -print)"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"
run_copy_install --only vimrc > /dev/null
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"

# Shallow git clone without older commit history falls back safely to backup
new_home managed-shallow-git
SHALLOW_REPO="$TMP_DIR/shallow-repo"
/usr/bin/git clone --depth 1 -q "file://$GIT_REPO" "$SHALLOW_REPO"
printf '" vimrc v1\n' > "$TEST_HOME/.vimrc"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$SHALLOW_REPO/install.sh" --only vimrc) > /dev/null
cmp "$SHALLOW_REPO/.vimrc" "$TEST_HOME/.vimrc"
grep -qx '" vimrc v1' "$TEST_HOME/.vimrc.backup.20000101000000"

# Missing git binary: checksum-tracked update still skips backup; untracked falls back to backup
new_home managed-no-git
run_copy_install --only vimrc > /dev/null
printf '\n" no-git update\n' >> "$REPO_COPY/.vimrc"
printf 'untracked tmux\n' > "$TEST_HOME/.tmux.conf"
command() {
    if [ "$1" = -v ] && [ "$2" = git ]; then return 1; fi
    builtin command "$@"
}
export -f command
run_copy_install --only vimrc,tmux > /dev/null
unset -f command
cmp "$REPO_COPY/.vimrc" "$TEST_HOME/.vimrc"
cmp "$REPO_COPY/.tmux.conf" "$TEST_HOME/.tmux.conf"
test -z "$(find "$TEST_HOME" -name '.vimrc.backup.*' -print)"
grep -qx 'untracked tmux' "$TEST_HOME/.tmux.conf.backup.20000101000000"

# Root mode: dry-run never calls sudo; real managed update writes checksums and version via sudo as target user
new_home managed-root
cp "$REPO_DIR/VERSION" "$GIT_REPO/VERSION"
export TEST_UID=0 SUDO_USER=testuser
printf '" vimrc v1\n' > "$TEST_HOME/.vimrc"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$GIT_REPO/install.sh" --only vimrc --dry-run) > "$TMP_DIR/root-managed-preview"
grep -q 'Would update managed \.vimrc.*no backup needed' "$TMP_DIR/root-managed-preview"
test ! -s "$TEST_LOG"
(cd "$TMP_DIR/work" && HOME="$TEST_HOME" bash "$GIT_REPO/install.sh" --only vimrc) > /dev/null
cmp "$GIT_REPO/.vimrc" "$TEST_HOME/.vimrc"
test -z "$(find "$TEST_HOME" -name '*.backup.*' -print)"
test -f "$TEST_HOME/.local/state/dotfiles/checksums"
grep -qx "$REPO_VER" "$TEST_HOME/.local/state/dotfiles/version"
grep -q '^sudo -n -u testuser .*checksums' "$TEST_LOG"
grep -q '^sudo -n -u testuser .*version' "$TEST_LOG"
! grep -q '^chown ' "$TEST_LOG"
export TEST_UID=1234
unset SUDO_USER

if command -v python3 >/dev/null; then
    python3 - "$REPO_DIR/install.sh" "$TMP_DIR" <<'PY'
import os
import pty
import select
import signal
import subprocess
import sys
import time

installer, root = sys.argv[1:]
cases = [
    ("empty", [], b"\n", 0, False),
    ("cancel", [], b"vimrc,tmux\nn\n", 0, False),
    ("confirm", [], b"vimrc,tmux\ny\n", 0, True),
    ("yes", ["--yes"], b"vimrc,tmux\n", 0, True),
    ("invalid", [], b"unknown\n", 1, False),
]
for name, args, data, expected, installed in cases:
    home = os.path.join(root, "interactive-" + name)
    os.mkdir(home)
    env = os.environ.copy()
    env.update(HOME=home, TEST_HOME=home, TEST_UID="1234")
    env.pop("CODESPACES", None)
    master, slave = pty.openpty()
    process = subprocess.Popen(
        ["bash", installer, *args], stdin=slave, stdout=slave, stderr=slave,
        cwd=os.path.join(root, "work"), env=env, start_new_session=True,
    )
    os.close(slave)
    os.write(master, data)
    deadline = time.monotonic() + 10
    while process.poll() is None and time.monotonic() < deadline:
        if select.select([master], [], [], 0.1)[0]:
            try:
                if not os.read(master, 65536):
                    break
            except OSError:
                break
    remaining = deadline - time.monotonic()
    if process.poll() is None and remaining > 0:
        try:
            process.wait(timeout=remaining)
        except subprocess.TimeoutExpired:
            pass
    if process.poll() is None:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()
        raise SystemExit(f"interactive {name} timed out")
    os.close(master)
    files = set(os.listdir(home))
    expected_files = {".vimrc", ".tmux.conf", ".local"} if installed else set()
    if process.returncode != expected or files != expected_files or os.path.exists(os.path.join(home, ".local", "bin")):
        raise SystemExit(f"interactive {name}: exit {process.returncode}, files {files}")
PY
fi

echo "Installer selection and backup checks passed"
