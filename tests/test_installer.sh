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
    git|curl|chown)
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
test ! -e "$TEST_HOME/.local"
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
test ! -e "$TEST_HOME/.local"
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
                os.read(master, 65536)
            except OSError:
                break
    if process.poll() is None:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()
        raise SystemExit(f"interactive {name} timed out")
    os.close(master)
    files = set(os.listdir(home))
    if process.returncode != expected or files != ({".vimrc", ".tmux.conf"} if installed else set()):
        raise SystemExit(f"interactive {name}: exit {process.returncode}, files {files}")
PY
fi

echo "Installer selection and backup checks passed"
